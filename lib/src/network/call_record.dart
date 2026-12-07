import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import '../domain/capture.dart';
import '../domain/response_rule.dart';
import 'redactor.dart';

/// Keeps at most [limit] bytes of a body and remembers whether more came.
/// With a [digest], every byte, kept or not, is also fed to it.
class BodyBuffer {
  BodyBuffer(this.limit, {this.digest});

  final int limit;
  final _bytes = BytesBuilder(copy: false);
  final RequestDigest? digest;
  int total = 0;

  bool get truncated => total > limit;
  bool get isEmpty => total == 0;

  void add(List<int> chunk) {
    digest?.add(chunk);
    final room = limit - _bytes.length;
    if (room > 0) _bytes.add(chunk.length <= room ? List<int>.of(chunk) : chunk.sublist(0, room));
    total += chunk.length;
  }

  Uint8List get bytes => _bytes.toBytes();
}

/// A salted 64-bit FNV-1a hash of a call's raw method, URL and whole request
/// body, fed as the call is recorded. Two calls that differ only in a value
/// redaction masks (a phone number, an OTP) get different hashes, so they
/// are not taken for duplicates. Only the hash leaves this class.
///
/// The 64 bits are kept as two 32-bit halves so every step stays exact on
/// the web too, where ints are doubles.
class RequestDigest {
  RequestDigest(String method, Uri uri) {
    add(_salt);
    add(utf8.encode('${method.toUpperCase()} $uri\n'));
  }

  /// New on every app start, so a hash cannot be matched against hashes of
  /// guessed values (all phone numbers, all 6-digit OTPs).
  static final List<int> _salt = [for (var i = 0; i < 16; i++) Random.secure().nextInt(256)];

  static const _word = 0x100000000;

  // The FNV-1a 64-bit offset basis, 0xcbf29ce484222325.
  int _hi = 0xcbf29ce4;
  int _lo = 0x84222325;

  void add(List<int> bytes) {
    for (final byte in bytes) {
      final lo = _lo ^ (byte & 0xff);
      // Times the FNV prime 0x100000001b3, modulo 2^64: h * 0x1b3 + (h << 40).
      final low = lo * 0x1b3;
      _hi = (_hi * 0x1b3 + low ~/ _word + lo * 0x100) % _word;
      _lo = low % _word;
    }
  }

  /// The hash as 16 hex digits.
  String get value => '${_hi.toRadixString(16).padLeft(8, '0')}${_lo.toRadixString(16).padLeft(8, '0')}';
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
       requestBody = BodyBuffer(bodyLimit, digest: RequestDigest(method, uri)),
       responseBody = BodyBuffer(bodyLimit),
       _clock = Stopwatch()..start();

  final int id;
  final String method;
  final Uri uri;
  final DateTime startedAt;

  /// The screen the call started on. Weak, so popped screens can be freed.
  /// Set a frame late for a call started while a new screen is being built
  /// (see [CallLog.afterBuild]).
  WeakReference<Object>? route;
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
    return _imagePath.hasMatch(uri.path);
  }

  static final _imagePath = RegExp(r'\.(png|jpe?g|gif|webp|svg|ico|bmp|avif)$', caseSensitive: false);

  bool startedOn(Object routeToken) => identical(route?.target, routeToken);

  void markResponse() => duration = _clock.elapsed;

  void markDone() => duration = _clock.elapsed;

  void markError(Object e) {
    error = '$e';
    duration = _clock.elapsed;
  }

  CapturedCall snapshot(Redactor redactor, {List<QaResponseRule> rules = const []}) {
    final masked = MaskCounter();
    final shownUri = redactor.redactUri(uri, masked);
    final received = _text(responseBody, responseContentType);
    final shownBody = redactor.redactBody(received, masked);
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
      responseBody: shownBody,
      verdicts: judgeResponse(rules, body: received, shown: shownBody, url: uri),
      responseBodyTruncated: responseBody.truncated,
      error: _maskError(redactor, shownUri),
      masked: masked.count,
      requestFingerprint: requestBody.digest?.value,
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
  /// shortens them on its own. [maxCalls] bounds the memory used; images
  /// are dropped before other calls when it is reached.
  CallLog({this.maxCalls = 300, this.bodyLimit = defaultBodyLimit});

  static const defaultBodyLimit = 64 * 1024;

  final int maxCalls;
  int bodyLimit;

  /// Returns the current screen's route object. Set by the wrapper; until
  /// then calls are recorded untagged.
  Object? Function() currentRoute = () => null;

  /// Runs its callback once the frame being built is done and returns true,
  /// or returns false when no frame is being built. A screen's `initState`
  /// runs while its route is still being put in place, so a call it starts
  /// is given its screen after that frame. Set by the wrapper.
  bool Function(void Function() then) afterBuild = _never;

  static bool _never(void Function() then) => false;

  final _records = <CallRecord>[];
  int _nextId = 1;

  List<CallRecord> get records => List.unmodifiable(_records);

  CallRecord start(String method, Uri uri) {
    final record = CallRecord(id: _nextId++, method: method, uri: uri, route: null, bodyLimit: bodyLimit);
    void tag() {
      final route = currentRoute();
      record.route = route == null ? null : WeakReference(route);
    }

    if (!afterBuild(tag)) tag();
    _records.add(record);
    if (_records.length > maxCalls) _dropOne();
    return record;
  }

  /// Image downloads are only counted, not listed, so a screen full of them
  /// must not push the API calls out: the oldest image goes first, and the
  /// oldest call only when no image is left.
  void _dropOne() {
    final image = _records.indexWhere((r) => r.isImage);
    _records.removeAt(image < 0 ? 0 : image);
  }

  /// Calls that started on [route], oldest first.
  List<CallRecord> callsOn(Object route) => [
    for (final r in _records)
      if (r.startedOn(route)) r,
  ];

  void clear() => _records.clear();
}
