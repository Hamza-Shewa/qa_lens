import 'package:flutter/foundation.dart';

import 'departments.dart';

/// What a `QaResponseRule` says a response means. The first four names match
/// the outcomes of `http_rules` in `tidy_log.yaml`.
///
/// Listed from least to most severe: when several rules judge one call, the
/// most severe outcome decides it.
enum QaOutcome {
  /// The call did what it was asked.
  success,

  /// Worth knowing, not a failure. Shown in blue.
  info,

  /// Not a failure, but worth a look. Shown in amber.
  warning,

  /// The call failed, whatever its status code, for example a validation or
  /// business error: counted as failed and shown in red. Either side can be
  /// at fault, so its cause is unknown unless the rule's `causes` or
  /// `causeWhen`, or the tester, says.
  error,

  /// The backend itself broke, whatever its status code: counted as failed,
  /// shown in red and flagged as a backend issue, like an HTTP 5xx, unless
  /// the rule or the tester gives another cause.
  serverError;

  /// Counted as a failed call.
  bool get failed => this == error || this == serverError;
}

/// Which side most likely caused a failed call. See [CapturedCall.issue].
enum QaIssueOrigin {
  /// The app sent a request the backend refused (4xx), or a rule or the
  /// tester says so.
  app,

  /// The backend failed (5xx), a response rule says
  /// [QaOutcome.serverError], or a rule or the tester says so.
  backend,

  /// No response arrived: offline, timed out, DNS or TLS failed, or HTTP 408;
  /// or a rule or the tester says so.
  network,

  /// A response rule says [QaOutcome.error] but gives no cause, and the
  /// tester has not picked one: either side could be at fault.
  unknown,
}

/// Where the app was when something happened.
@immutable
class RouteInfo {
  const RouteInfo({required this.path, this.location});

  /// The navigator stack joined into one path, outer navigators first,
  /// for example `/login/home/ads/ad`. Always present.
  final String path;

  /// The router's current URL (go_router, auto_route, `MaterialApp.router`),
  /// query included. Null for apps that only use `Navigator`. It can name a
  /// lower screen: go_router's `push` and a plain `Navigator.push` leave the
  /// URL as it was.
  final String? location;

  /// What a person should read first: always the screen on top.
  String get display => path;

  static const unknown = RouteInfo(path: '/');

  Map<String, Object?> toJson() => {'path': path, 'location': location};

  factory RouteInfo.fromJson(Map<String, Object?> json) => RouteInfo(
    path: json['path'] as String? ?? '/',
    location: json['location'] as String?,
  );

  @override
  bool operator ==(Object other) =>
      other is RouteInfo && other.path == path && other.location == location;

  @override
  int get hashCode => Object.hash(path, location);

  @override
  String toString() => display;
}

/// What a `QaResponseRule` read in a response body.
@immutable
class CallVerdict {
  const CallVerdict({
    required this.outcome,
    required this.reason,
    this.message,
    this.name,
    this.cause,
  });

  final QaOutcome outcome;

  /// The field that decided and its value: `type = 2`.
  final String reason;

  /// The backend's own text about it, when the rule names one.
  final String? message;

  /// The rule's `name`, when it has one.
  final String? name;

  /// Who is at fault, as the rule's `causes` or `causeWhen` says. Only set
  /// when [outcome] is a failure; null when the rule does not say.
  final QaIssueOrigin? cause;

  /// What the verdict's chip says: the rule's name, or else [reason].
  String get label => name ?? reason;

  Map<String, Object?> toJson() => {
    'outcome': outcome.name,
    'reason': reason,
    'message': message,
    'name': name,
    'cause': cause?.name,
  };

  factory CallVerdict.fromJson(Map<String, Object?> json) => CallVerdict(
    outcome: QaOutcome.values.asNameMap()[json['outcome']] ?? QaOutcome.info,
    reason: json['reason'] as String? ?? '',
    message: json['message'] as String?,
    name: json['name'] as String?,
    cause: QaIssueOrigin.values.asNameMap()[json['cause']],
  );

  @override
  bool operator ==(Object other) =>
      other is CallVerdict &&
      other.outcome == outcome &&
      other.reason == reason &&
      other.message == message &&
      other.name == name &&
      other.cause == cause;

  @override
  int get hashCode => Object.hash(outcome, reason, message, name, cause);

  @override
  String toString() => '${outcome.name}: $label';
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
    this.duplicateOf,
    this.duplicateRun = 1,
    this.masked = 0,
    this.requestFingerprint,
    this.verdicts = const [],
    this.testerCause,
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

  /// The id of the first call in a run of identical calls made back to back,
  /// when this call repeats it. Null for the first call and for calls that
  /// are not repeats. See `markDuplicates`.
  final int? duplicateOf;

  /// How many identical calls the run this call belongs to has (1 when the
  /// call is not part of a run).
  final int duplicateRun;

  /// How many header, query and body values redaction replaced with `***`.
  final int masked;

  /// A hash of the raw, unmasked method, URL and whole request body, taken
  /// when the call was recorded, so `markDuplicates` can tell apart calls
  /// that only look the same once masked (`?phone=111` and `?phone=222`).
  /// Only the hash is kept, with a salt that changes on every app start.
  /// Kept in memory only: not in [toJson], so null for saved captures.
  final String? requestFingerprint;

  /// What each response rule that found its field read in the body, in the
  /// order of the rules. Empty without a rule for it.
  final List<CallVerdict> verdicts;

  /// The cause the tester picked for this call, which outranks every other
  /// sign. Null to leave it to the status and the rules. Only counts while
  /// the call [failed].
  final QaIssueOrigin? testerCause;

  /// The verdict that decides the call: the most severe of [verdicts], the
  /// first one on a tie. Null without any.
  CallVerdict? get verdict {
    CallVerdict? worst;
    for (final v in verdicts) {
      if (worst == null || v.outcome.index > worst.outcome.index) worst = v;
    }
    return worst;
  }

  /// A repeat of the call just before it: possibly sent twice by mistake.
  bool get possibleDuplicate => duplicateOf != null;

  CapturedCall markedDuplicate({int? of, required int run}) =>
      _copy(of, run, testerCause);

  /// This call with the cause the tester picked; null hands it back to the
  /// status and the rules.
  CapturedCall withTesterCause(QaIssueOrigin? cause) =>
      _copy(duplicateOf, duplicateRun, cause);

  CapturedCall _copy(
    int? duplicateOf,
    int duplicateRun,
    QaIssueOrigin? testerCause,
  ) => CapturedCall(
    id: id,
    method: method,
    uri: uri,
    startedAt: startedAt,
    duration: duration,
    statusCode: statusCode,
    requestHeaders: requestHeaders,
    requestBody: requestBody,
    requestBodyTruncated: requestBodyTruncated,
    responseHeaders: responseHeaders,
    responseBody: responseBody,
    responseBodyTruncated: responseBodyTruncated,
    error: error,
    duplicateOf: duplicateOf,
    duplicateRun: duplicateRun,
    masked: masked,
    requestFingerprint: requestFingerprint,
    verdicts: verdicts,
    testerCause: testerCause,
  );

  /// True when the call had not finished when the screen was captured.
  bool get pending => duration == null && error == null;

  /// A network error, a 4xx/5xx response, or a response whose body says it
  /// failed.
  bool get failed =>
      error != null ||
      (statusCode != null && statusCode! >= 400) ||
      (verdict?.outcome.failed ?? false);

  /// Which side most likely caused the call to fail; null when it did not
  /// fail. In order:
  ///
  /// 1. the cause the tester picked, [testerCause];
  /// 2. no response, or HTTP 408: [QaIssueOrigin.network];
  /// 3. the cause the deciding rule gives, from its `causes` or `causeWhen`;
  /// 4. HTTP 5xx: backend; HTTP 4xx: app;
  /// 5. a rule that says [QaOutcome.serverError]: backend; one that says
  ///    [QaOutcome.error]: [QaIssueOrigin.unknown], as either side could be
  ///    at fault;
  /// 6. otherwise a response arrived and reading it failed in the app.
  QaIssueOrigin? get issue {
    if (!failed) return null;
    if (testerCause case final cause?) return cause;
    final code = statusCode;
    if (code == null || code == 408) return QaIssueOrigin.network;
    final decided = verdict;
    final failure = decided != null && decided.outcome.failed ? decided : null;
    if (failure?.cause case final cause?) return cause;
    if (code >= 500) return QaIssueOrigin.backend;
    if (code >= 400) return QaIssueOrigin.app;
    return switch (failure?.outcome) {
      QaOutcome.serverError => QaIssueOrigin.backend,
      QaOutcome.error => QaIssueOrigin.unknown,
      _ => QaIssueOrigin.app,
    };
  }

  /// The tester picked the cause of this failed call.
  bool get causeSetByTester => testerCause != null && failed;

  /// The status whose colour the call takes: a [verdict] can make a 200
  /// look like an error or a warning.
  int? get toneStatus {
    final code = statusCode;
    if (failed) return code != null && code >= 400 ? code : 599;
    return switch (verdict?.outcome) {
      QaOutcome.warning => 400,
      QaOutcome.info => 300,
      _ => code,
    };
  }

  /// The [verdict] says something the HTTP status does not, so "OK" next to
  /// the status code would mislead.
  bool get overruled {
    final code = statusCode;
    return code != null &&
        code < 400 &&
        verdict != null &&
        verdict!.outcome != QaOutcome.success;
  }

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
    'duplicateOf': duplicateOf,
    'duplicateRun': duplicateRun,
    'masked': masked,
    'verdicts': [for (final v in verdicts) v.toJson()],
    'testerCause': testerCause?.name,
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
      duplicateOf: json['duplicateOf'] as int?,
      duplicateRun: json['duplicateRun'] as int? ?? 1,
      masked: json['masked'] as int? ?? 0,
      verdicts: switch (json) {
        {'verdicts': final List<Object?> list} => [
          for (final v in list)
            if (v is Map) CallVerdict.fromJson(_map(v)),
        ],
        // Saved by 0.1.x, which kept one verdict.
        {'verdict': final Map<Object?, Object?> one} => [
          CallVerdict.fromJson(_map(one)),
        ],
        _ => const [],
      },
      testerCause: QaIssueOrigin.values.asNameMap()[json['testerCause']],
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
    kind:
        LayoutIssueKind.values.asNameMap()[json['kind']] ??
        LayoutIssueKind.other,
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
  const CapturedError({
    required this.message,
    required this.time,
    this.stack,
    this.count = 1,
  });

  final String message;

  /// The first frames of the stack trace, already trimmed.
  final String? stack;
  final DateTime time;
  final int count;

  CapturedError copyWith({int? count}) => CapturedError(
    message: message,
    time: time,
    stack: stack,
    count: count ?? this.count,
  );

  Map<String, Object?> toJson() => {
    'message': message,
    'stack': stack,
    'time': time.toIso8601String(),
    'count': count,
  };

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
  const CaptureEnvironment({
    required this.buildMode,
    required this.layoutChecks,
    required this.networkCapture,
    this.redacted = true,
    this.screen,
    this.locale,
    this.darkMode,
  });

  /// `debug`, `profile` or `release`.
  final String buildMode;

  /// Flutter reports overflows only in debug builds.
  final bool layoutChecks;

  /// False on the web, where there is no `dart:io` HttpClient to wrap.
  final bool networkCapture;

  /// Whether secrets (tokens, passwords, API keys) were masked before the
  /// capture was saved. Reports say so when they were not.
  final bool redacted;

  /// Physical size and pixel ratio when captured, such as `1080×2400 @2.6x`.
  final String? screen;

  /// The device locale when captured, such as `en-LY`.
  final String? locale;

  /// Whether the device was in dark mode.
  final bool? darkMode;

  static CaptureEnvironment current({bool redacted = true}) =>
      CaptureEnvironment(
        buildMode: kDebugMode
            ? 'debug'
            : kProfileMode
            ? 'profile'
            : 'release',
        layoutChecks: kDebugMode,
        networkCapture: !kIsWeb,
        redacted: redacted,
      );

  Map<String, Object?> toJson() => {
    'buildMode': buildMode,
    'layoutChecks': layoutChecks,
    'networkCapture': networkCapture,
    'redacted': redacted,
    'screen': screen,
    'locale': locale,
    'darkMode': darkMode,
  };

  factory CaptureEnvironment.fromJson(Map<String, Object?> json) =>
      CaptureEnvironment(
        buildMode: json['buildMode'] as String? ?? 'unknown',
        layoutChecks: json['layoutChecks'] as bool? ?? false,
        networkCapture: json['networkCapture'] as bool? ?? false,
        // Older captures were always masked.
        redacted: json['redacted'] as bool? ?? true,
        screen: json['screen'] as String?,
        locale: json['locale'] as String?,
        darkMode: json['darkMode'] as bool?,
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
    this.responsible = const [],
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

  /// The departments that should fix it, or may have to: any of
  /// `QaLensConfig.reportDepartments` and others the tester typed. Empty when
  /// it is unknown.
  final List<String> responsible;

  /// Off unless the tester turns it on.
  final bool blocker;
  final List<CapturedCall> calls;

  /// Image downloads seen on the screen but left out of [calls].
  final int hiddenImageCalls;
  final List<LayoutIssue> layoutIssues;
  final List<CapturedError> errors;
  final bool hasScreenshot;

  int get failedCalls => calls.where((c) => c.failed).length;

  /// Calls flagged as possible duplicates (repeats only, not the first call
  /// of each run).
  int get possibleDuplicates => calls.where((c) => c.possibleDuplicate).length;

  /// This capture with what the tester entered about it. Unlike [copyWith],
  /// a null or blank [note] or an empty [responsible] removes it. A blank
  /// department, or one named twice, is left out.
  Capture reviewed({
    required String? note,
    required List<String> responsible,
    required bool blocker,
    bool? hasScreenshot,
  }) {
    return Capture(
      id: id,
      createdAt: createdAt,
      route: route,
      environment: environment,
      note: _filled(note),
      responsible: departmentNames(responsible),
      blocker: blocker,
      calls: calls,
      hiddenImageCalls: hiddenImageCalls,
      layoutIssues: layoutIssues,
      errors: errors,
      hasScreenshot: hasScreenshot ?? this.hasScreenshot,
    );
  }

  /// This capture with the cause the tester picked for the call [callId];
  /// null hands that call back to the status and the rules.
  Capture withCallCause(int callId, QaIssueOrigin? cause) => Capture(
    id: id,
    createdAt: createdAt,
    route: route,
    environment: environment,
    note: note,
    responsible: responsible,
    blocker: blocker,
    calls: [
      for (final c in calls) c.id == callId ? c.withTesterCause(cause) : c,
    ],
    hiddenImageCalls: hiddenImageCalls,
    layoutIssues: layoutIssues,
    errors: errors,
    hasScreenshot: hasScreenshot,
  );

  Capture copyWith({
    String? note,
    List<String>? responsible,
    bool? blocker,
    bool? hasScreenshot,
  }) => Capture(
    id: id,
    createdAt: createdAt,
    route: route,
    environment: environment,
    note: note ?? this.note,
    responsible: responsible ?? this.responsible,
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
    'responsible': responsible,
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
    responsible: departmentNames(switch (json['responsible']) {
      final List<Object?> names => names.whereType<String>(),
      // Saved by 0.5.0, which kept one department.
      final String name => [name],
      _ => const [],
    }),
    blocker: json['blocker'] as bool? ?? false,
    calls: [
      for (final c in _list(json['calls'])) CapturedCall.fromJson(_map(c)),
    ],
    hiddenImageCalls: json['hiddenImageCalls'] as int? ?? 0,
    layoutIssues: [
      for (final i in _list(json['layoutIssues']))
        LayoutIssue.fromJson(_map(i)),
    ],
    errors: [
      for (final e in _list(json['errors'])) CapturedError.fromJson(_map(e)),
    ],
    hasScreenshot: json['hasScreenshot'] as bool? ?? false,
  );
}

/// [text] without spaces around it; null when nothing is left.
String? _filled(String? text) {
  final trimmed = text?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

Map<String, Object?> _map(Object? value) =>
    value is Map ? value.cast<String, Object?>() : const <String, Object?>{};

List<Object?> _list(Object? value) =>
    value is List ? value.cast<Object?>() : const <Object?>[];

Map<String, String> _stringMap(Object? value) => value is Map
    ? {for (final e in value.entries) '${e.key}': '${e.value}'}
    : const {};
