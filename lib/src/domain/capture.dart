import 'package:flutter/foundation.dart';

/// Where the app was when something happened.
@immutable
class RouteInfo {
  const RouteInfo({required this.path, this.location});

  /// The navigator stack joined into one path, outer navigators first,
  /// for example `/login/home/ads/ad`. Always present.
  final String path;

  /// The router's current URL (go_router, auto_route, `MaterialApp.router`),
  /// query included. Null for apps that only use `Navigator`.
  final String? location;

  /// What a person should read first: the real URL when there is one.
  String get display => location ?? path;

  static const unknown = RouteInfo(path: '/');

  Map<String, Object?> toJson() => {'path': path, 'location': location};

  factory RouteInfo.fromJson(Map<String, Object?> json) =>
      RouteInfo(path: json['path'] as String? ?? '/', location: json['location'] as String?);

  @override
  bool operator ==(Object other) => other is RouteInfo && other.path == path && other.location == location;

  @override
  int get hashCode => Object.hash(path, location);

  @override
  String toString() => display;
}

/// One HTTP call made while a screen was showing.
@immutable
class CapturedCall {
  const CapturedCall({
    required this.id,
    required this.method,
    required this.uri,
    required this.startedAt,
    this.duration,
    this.statusCode,
    this.requestHeaders = const {},
    this.requestBody,
    this.requestBodyTruncated = false,
    this.responseHeaders = const {},
    this.responseBody,
    this.responseBodyTruncated = false,
    this.error,
  });

  final int id;
  final String method;
  final Uri uri;
  final DateTime startedAt;

  /// Null while the call is still running.
  final Duration? duration;
  final int? statusCode;
  final Map<String, String> requestHeaders;
  final String? requestBody;
  final bool requestBodyTruncated;
  final Map<String, String> responseHeaders;
  final String? responseBody;
  final bool responseBodyTruncated;

  /// The exception text when the call failed without a response.
  final String? error;

  /// True when the call had not finished when the screen was captured.
  bool get pending => duration == null && error == null;

  /// A network error or a 4xx/5xx response.
  bool get failed => error != null || (statusCode != null && statusCode! >= 400);

  Map<String, Object?> toJson() => {
    'id': id,
    'method': method,
    'uri': uri.toString(),
    'startedAt': startedAt.toIso8601String(),
    'durationMs': duration?.inMilliseconds,
    'statusCode': statusCode,
    'requestHeaders': requestHeaders,
    'requestBody': requestBody,
    'requestBodyTruncated': requestBodyTruncated,
    'responseHeaders': responseHeaders,
    'responseBody': responseBody,
    'responseBodyTruncated': responseBodyTruncated,
    'error': error,
  };

  factory CapturedCall.fromJson(Map<String, Object?> json) {
    final ms = json['durationMs'] as int?;
    return CapturedCall(
      id: json['id'] as int,
      method: json['method'] as String,
      uri: Uri.parse(json['uri'] as String),
      startedAt: DateTime.parse(json['startedAt'] as String),
      duration: ms == null ? null : Duration(milliseconds: ms),
      statusCode: json['statusCode'] as int?,
      requestHeaders: _stringMap(json['requestHeaders']),
      requestBody: json['requestBody'] as String?,
      requestBodyTruncated: json['requestBodyTruncated'] as bool? ?? false,
      responseHeaders: _stringMap(json['responseHeaders']),
      responseBody: json['responseBody'] as String?,
      responseBodyTruncated: json['responseBodyTruncated'] as bool? ?? false,
      error: json['error'] as String?,
    );
  }
}

/// What kind of screen-breaking error a [LayoutIssue] is.
enum LayoutIssueKind {
  /// "A RenderFlex overflowed by 42 pixels on the bottom."
  overflow,

  /// Unbounded width or height given to a widget that needs a limit.
  unbounded,

  /// "RenderBox was not laid out", usually after another layout error.
  notLaidOut,

  /// Any other error reported while building, laying out or painting.
  other,
}

/// A build, layout or paint error seen on a screen.
@immutable
class LayoutIssue {
  const LayoutIssue({
    required this.kind,
    required this.message,
    required this.firstSeen,
    this.location,
    this.widget,
    this.count = 1,
  });

  final LayoutIssueKind kind;

  /// The first line of Flutter's message.
  final String message;

  /// `lib/ads/ad_page.dart:42:7` in the app's own code, when Flutter knows it
  /// (debug builds only).
  final String? location;

  /// The widget type at [location], for example `Row`.
  final String? widget;

  /// How many times the same error was reported on the screen.
  final int count;
  final DateTime firstSeen;

  LayoutIssue copyWith({int? count}) => LayoutIssue(
    kind: kind,
    message: message,
    firstSeen: firstSeen,
    location: location,
    widget: widget,
    count: count ?? this.count,
  );

  Map<String, Object?> toJson() => {
    'kind': kind.name,
    'message': message,
    'location': location,
    'widget': widget,
    'count': count,
    'firstSeen': firstSeen.toIso8601String(),
  };

  factory LayoutIssue.fromJson(Map<String, Object?> json) => LayoutIssue(
    kind: LayoutIssueKind.values.asNameMap()[json['kind']] ?? LayoutIssueKind.other,
    message: json['message'] as String,
    location: json['location'] as String?,
    widget: json['widget'] as String?,
    count: json['count'] as int? ?? 1,
    firstSeen: DateTime.parse(json['firstSeen'] as String),
  );
}

/// An uncaught error (not a layout error) seen on a screen.
@immutable
class CapturedError {
  const CapturedError({required this.message, required this.time, this.stack, this.count = 1});

  final String message;

  /// The first frames of the stack trace, already trimmed.
  final String? stack;
  final DateTime time;
  final int count;

  CapturedError copyWith({int? count}) =>
      CapturedError(message: message, time: time, stack: stack, count: count ?? this.count);

  Map<String, Object?> toJson() => {'message': message, 'stack': stack, 'time': time.toIso8601String(), 'count': count};

  factory CapturedError.fromJson(Map<String, Object?> json) => CapturedError(
    message: json['message'] as String,
    stack: json['stack'] as String?,
    time: DateTime.parse(json['time'] as String),
    count: json['count'] as int? ?? 1,
  );
}

/// What the build could record, so the report can say what is missing
/// rather than show an empty section as if nothing went wrong.
@immutable
class CaptureEnvironment {
  const CaptureEnvironment({required this.buildMode, required this.layoutChecks, required this.networkCapture});

  /// `debug`, `profile` or `release`.
  final String buildMode;

  /// Flutter reports overflows only in debug builds.
  final bool layoutChecks;

  /// False on the web, where there is no `dart:io` HttpClient to wrap.
  final bool networkCapture;

  static CaptureEnvironment get current => CaptureEnvironment(
    buildMode: kDebugMode
        ? 'debug'
        : kProfileMode
        ? 'profile'
        : 'release',
    layoutChecks: kDebugMode,
    networkCapture: !kIsWeb,
  );

  Map<String, Object?> toJson() => {
    'buildMode': buildMode,
    'layoutChecks': layoutChecks,
    'networkCapture': networkCapture,
  };

  factory CaptureEnvironment.fromJson(Map<String, Object?> json) => CaptureEnvironment(
    buildMode: json['buildMode'] as String? ?? 'unknown',
    layoutChecks: json['layoutChecks'] as bool? ?? false,
    networkCapture: json['networkCapture'] as bool? ?? false,
  );
}

/// One saved bug capture: a screen, what happened on it, and the tester's
/// note.
@immutable
class Capture {
  const Capture({
    required this.id,
    required this.createdAt,
    required this.route,
    required this.environment,
    this.note,
    this.blocker = false,
    this.calls = const [],
    this.hiddenImageCalls = 0,
    this.layoutIssues = const [],
    this.errors = const [],
    this.hasScreenshot = false,
  });

  final String id;
  final DateTime createdAt;
  final RouteInfo route;
  final CaptureEnvironment environment;

  /// The tester's note. Null or empty means no note.
  final String? note;

  /// Off unless the tester turns it on.
  final bool blocker;
  final List<CapturedCall> calls;

  /// Image downloads seen on the screen but left out of [calls].
  final int hiddenImageCalls;
  final List<LayoutIssue> layoutIssues;
  final List<CapturedError> errors;
  final bool hasScreenshot;

  int get failedCalls => calls.where((c) => c.failed).length;

  Capture copyWith({String? note, bool? blocker, bool? hasScreenshot}) => Capture(
    id: id,
    createdAt: createdAt,
    route: route,
    environment: environment,
    note: note ?? this.note,
    blocker: blocker ?? this.blocker,
    calls: calls,
    hiddenImageCalls: hiddenImageCalls,
    layoutIssues: layoutIssues,
    errors: errors,
    hasScreenshot: hasScreenshot ?? this.hasScreenshot,
  );

  Map<String, Object?> toJson() => {
    'version': 1,
    'id': id,
    'createdAt': createdAt.toIso8601String(),
    'route': route.toJson(),
    'environment': environment.toJson(),
    'note': note,
    'blocker': blocker,
    'calls': [for (final c in calls) c.toJson()],
    'hiddenImageCalls': hiddenImageCalls,
    'layoutIssues': [for (final i in layoutIssues) i.toJson()],
    'errors': [for (final e in errors) e.toJson()],
    'hasScreenshot': hasScreenshot,
  };

  factory Capture.fromJson(Map<String, Object?> json) => Capture(
    id: json['id'] as String,
    createdAt: DateTime.parse(json['createdAt'] as String),
    route: RouteInfo.fromJson(_map(json['route'])),
    environment: CaptureEnvironment.fromJson(_map(json['environment'])),
    note: json['note'] as String?,
    blocker: json['blocker'] as bool? ?? false,
    calls: [for (final c in _list(json['calls'])) CapturedCall.fromJson(_map(c))],
    hiddenImageCalls: json['hiddenImageCalls'] as int? ?? 0,
    layoutIssues: [for (final i in _list(json['layoutIssues'])) LayoutIssue.fromJson(_map(i))],
    errors: [for (final e in _list(json['errors'])) CapturedError.fromJson(_map(e))],
    hasScreenshot: json['hasScreenshot'] as bool? ?? false,
  );
}

Map<String, Object?> _map(Object? value) => value is Map ? value.cast<String, Object?>() : const <String, Object?>{};

List<Object?> _list(Object? value) => value is List ? value.cast<Object?>() : const <Object?>[];

Map<String, String> _stringMap(Object? value) =>
    value is Map ? {for (final e in value.entries) '${e.key}': '${e.value}'} : const {};
