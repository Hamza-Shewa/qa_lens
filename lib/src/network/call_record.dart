import 'dart:convert';
import 'dart:typed_data';

import '../domain/capture.dart';
import 'redactor.dart';

/// Keeps at most [limit] bytes of a body and remembers whether more came.
class BodyBuffer {
  BodyBuffer(this.limit);

  final int limit;
  final _bytes = BytesBuilder(copy: false);
  int total = 0;

  bool get truncated => total > limit;
  bool get isEmpty => total == 0;

  void add(List<int> chunk) {
    final room = limit - _bytes.length;
    if (room > 0) _bytes.add(chunk.length <= room ? List<int>.of(chunk) : chunk.sublist(0, room));
    total += chunk.length;
  }

  Uint8List get bytes => _bytes.toBytes();
}

/// A call as it is being recorded. Filled in by the recording request and
/// response; turned into a [CapturedCall] when a capture is taken.
class CallRecord {
  CallRecord({
    required this.id,
    required this.method,
    required this.uri,
    required this.route,
    required int bodyLimit,
    DateTime? startedAt,
  }) : startedAt = startedAt ?? DateTime.now(),
       requestBody = BodyBuffer(bodyLimit),
       responseBody = BodyBuffer(bodyLimit),
       _clock = Stopwatch()..start();

  final int id;
  final String method;
  final Uri uri;
  final DateTime startedAt;

  /// The screen the call started on. Weak, so popped screens can be freed.
  final WeakReference<Object>? route;
  final Stopwatch _clock;

  Map<String, String> requestHeaders = const {};
  final BodyBuffer requestBody;
  String? requestContentType;

  int? statusCode;
  Map<String, String> responseHeaders = const {};
  final BodyBuffer responseBody;
  String? responseContentType;

  Duration? duration;
  String? error;

  /// Image downloads are counted, not listed, unless asked for.
  bool get isImage {
    final type = responseContentType ?? '';
    if (type.startsWith('image/')) return true;
    return RegExp(r'\.(png|jpe?g|gif|webp|svg|ico|bmp|avif)$', caseSensitive: false).hasMatch(uri.path);
  }

  bool startedOn(Object routeToken) => identical(route?.target, routeToken);

  void markResponse() => duration = _clock.elapsed;

  void markDone() => duration = _clock.elapsed;

  void markError(Object e) {
    error = '$e';
    duration = _clock.elapsed;
  }

  CapturedCall snapshot(Redactor redactor) {
    final masked = MaskCounter();
    final shownUri = redactor.redactUri(uri, masked);
    return CapturedCall(
      id: id,
      method: method,
      uri: shownUri,
      startedAt: startedAt,
      duration: duration,
      statusCode: statusCode,
      requestHeaders: redactor.redactHeaders(requestHeaders, masked),
      requestBody: redactor.redactBody(_text(requestBody, requestContentType), masked),
      requestBodyTruncated: requestBody.truncated,
      responseHeaders: redactor.redactHeaders(responseHeaders, masked),
      responseBody: redactor.redactBody(_text(responseBody, responseContentType), masked),
      responseBodyTruncated: responseBody.truncated,
      error: _maskError(redactor, shownUri),
      masked: masked.count,
    );
  }

  /// The error text often names the URL (`HttpException: ..., uri = ...`):
  /// the call's own URL is swapped for the masked one, then any other URL or
  /// key/value secret in the text is masked too. Not added to the count: the
  /// same values are already counted in the URL.
  String? _maskError(Redactor redactor, Uri shownUri) {
    final text = error;
    if (text == null || !redactor.enabled) return text;
    final raw = uri.toString();
    final swapped = raw == shownUri.toString() ? text : text.replaceAll(raw, shownUri.toString());
    return redactor.redactMessage(swapped);
  }

  static String? _text(BodyBuffer body, String? contentType) {
    if (body.isEmpty) return null;
    final type = (contentType ?? '').toLowerCase();
    final textual =
        type.isEmpty ||
        type.startsWith('text/') ||
        type.contains('json') ||
        type.contains('xml') ||
        type.contains('javascript') ||
        type.contains('x-www-form-urlencoded') ||
        type.contains('graphql');
    if (!textual) return '<${body.total} bytes of $type>';
    final text = utf8.decode(body.bytes, allowMalformed: true);
    // A body with no content type that is not text, such as raw bytes.
    if (type.isEmpty && text.contains('�')) return '<${body.total} bytes>';
    return text;
  }
}

/// The calls the app made, newest last, each tagged with the screen it
/// started on.
class CallLog {
  /// Bodies are kept up to [bodyLimit] bytes each (64 KB by default) so the
  /// expanded request and the HTML report can show them whole; the PDF
  /// shortens them on its own. [maxCalls] bounds the memory used.
  CallLog({this.maxCalls = 300, this.bodyLimit = defaultBodyLimit});

  static const defaultBodyLimit = 64 * 1024;

  final int maxCalls;
  int bodyLimit;

  /// Returns the current screen's route object. Set by the wrapper; until
  /// then calls are recorded untagged.
  Object? Function() currentRoute = () => null;

  final _records = <CallRecord>[];
  int _nextId = 1;

  List<CallRecord> get records => List.unmodifiable(_records);

  CallRecord start(String method, Uri uri) {
    final route = currentRoute();
    final record = CallRecord(
      id: _nextId++,
      method: method,
      uri: uri,
      route: route == null ? null : WeakReference(route),
      bodyLimit: bodyLimit,
    );
    _records.add(record);
    if (_records.length > maxCalls) _records.removeAt(0);
    return record;
  }

  /// Calls that started on [route], oldest first.
  List<CallRecord> callsOn(Object route) => [
    for (final r in _records)
      if (r.startedOn(route)) r,
  ];

  void clear() => _records.clear();
}
