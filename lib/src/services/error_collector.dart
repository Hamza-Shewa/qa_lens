import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:tidy_log/tidy_log.dart';

import '../domain/capture.dart';

/// Finds where in the app's code the widget behind an error was created.
typedef WidgetLocator = ({String location, String widget})? Function(
  FlutterErrorDetails details, {
  List<String>? projectPackages,
});

/// Collects build, layout and paint errors (overflows above all) and
/// uncaught errors, each against the screen it happened on.
///
/// It sits in front of the handlers that were there before (tidy_log,
/// Crashlytics, Sentry, Flutter's own console output) and always passes
/// every error on to them.
class ErrorCollector {
  ErrorCollector({
    required this._currentRoute,
    this._locate = TidyLog.locate,
    this.projectPackages,
    this.maxEntries = 200,
    DateTime Function()? clock,
    this.afterBuild = _never,
  }) : _clock = clock ?? DateTime.now;

  final Object? Function() _currentRoute;
  final WidgetLocator _locate;

  /// Updated when QaLens is rebuilt with other options.
  List<String>? projectPackages;
  final int maxEntries;
  final DateTime Function() _clock;

  /// Runs `then` once the frame being built is done and returns true, or
  /// returns false when no frame is being built. An error thrown while a new
  /// screen is built (its `build`, `initState`, first layout) happens before
  /// that screen is in place, so it is filed after the frame, against the
  /// screen it broke. Set by the wrapper, like [CallLog.afterBuild].
  bool Function(void Function() then) afterBuild;

  static bool _never(void Function() then) => false;

  final _layout = <_Entry<LayoutIssue>>[];
  final _errors = <_Entry<CapturedError>>[];

  // Each handler qa_lens put in place, oldest first, each with the handler
  // that was there before it. There is more than one when the app set its own
  // after qa_lens started (a crash reporter set up late, say):
  // [reinstallIfReplaced] then wraps the app's handler too.
  final _flutterLayers = <(FlutterExceptionHandler, FlutterExceptionHandler?)>[];
  final _platformLayers = <(ErrorCallback, ErrorCallback?)>[];
  bool _active = false;

  // The error being handled now. An app handler that chains to an older
  // qa_lens handler would otherwise record it twice.
  Object? _handling;

  bool get installed => _active;

  void install() {
    if (_active) return;
    _active = true;
    _wrapFlutter();
    _wrapPlatform();
  }

  /// Wraps the handlers again if the app replaced them since: without this,
  /// an app that sets `FlutterError.onError` after qa_lens started, without
  /// calling the one before, would leave qa_lens collecting nothing. QaLens
  /// calls this once per frame.
  void reinstallIfReplaced() {
    if (!_active) return;
    if (!_flutterLayers.any((l) => identical(l.$1, FlutterError.onError))) {
      TidyLog.i('FlutterError.onError was replaced; qa_lens wraps the new handler', tag: 'qa_lens');
      _wrapFlutter();
    }
    if (!_platformLayers.any((l) => identical(l.$1, PlatformDispatcher.instance.onError))) {
      TidyLog.i('PlatformDispatcher.onError was replaced; qa_lens wraps the new handler', tag: 'qa_lens');
      _wrapPlatform();
    }
  }

  void _wrapFlutter() {
    final previous = FlutterError.onError;
    void handler(FlutterErrorDetails details) {
      if (_active && !identical(_handling, details)) _guard(() => recordFlutterError(details));
      final outer = _handling;
      _handling = details;
      try {
        if (previous != null) {
          previous(details);
        } else {
          FlutterError.presentError(details);
        }
      } finally {
        _handling = outer;
      }
    }

    _flutterLayers.add((handler, previous));
    FlutterError.onError = handler;
  }

  void _wrapPlatform() {
    final dispatcher = PlatformDispatcher.instance;
    final previous = dispatcher.onError;
    bool handler(Object error, StackTrace stack) {
      if (_active && !identical(_handling, error)) _guard(() => recordError(error, stack));
      final outer = _handling;
      _handling = error;
      try {
        // Unhandled stays unhandled unless an earlier handler took it.
        return previous?.call(error, stack) ?? false;
      } finally {
        _handling = outer;
      }
    }

    _platformLayers.add((handler, previous));
    dispatcher.onError = handler;
  }

  /// Stops collecting and puts the handlers back where nobody replaced them
  /// since. A qa_lens handler the app still holds only passes errors on.
  void uninstall() {
    _active = false;
    for (final (handler, previous) in _flutterLayers.reversed) {
      if (identical(FlutterError.onError, handler)) FlutterError.onError = previous;
    }
    final dispatcher = PlatformDispatcher.instance;
    for (final (handler, previous) in _platformLayers.reversed) {
      if (identical(dispatcher.onError, handler)) dispatcher.onError = previous;
    }
    _flutterLayers.clear();
    _platformLayers.clear();
  }

  /// Errors from the widgets and rendering libraries break the screen and
  /// count as layout issues; everything else is an uncaught error.
  @visibleForTesting
  void recordFlutterError(FlutterErrorDetails details) {
    final library = details.library ?? '';
    if (!library.contains('widgets') && !library.contains('rendering')) {
      recordError(details.exception, details.stack);
      return;
    }
    final message = _firstLine(details.exceptionAsString());
    final found = _locate(details, projectPackages: projectPackages);
    _add(
      _layout,
      LayoutIssue(
        kind: classify(message),
        message: message,
        location: found?.location,
        widget: found?.widget,
        firstSeen: _clock(),
      ),
      sameAs: (a, b) => a.message == b.message && a.location == b.location,
      bump: (issue) => issue.copyWith(count: issue.count + 1),
    );
  }

  @visibleForTesting
  void recordError(Object error, StackTrace? stack) {
    final trace = stack?.toString().split('\n').where((l) => l.trim().isNotEmpty).take(8).join('\n');
    _add(
      _errors,
      CapturedError(message: _firstLine('$error'), stack: trace, time: _clock()),
      sameAs: (a, b) => a.message == b.message,
      bump: (e) => e.copyWith(count: e.count + 1),
    );
  }

  List<LayoutIssue> layoutIssuesOn(Object route) => [
    for (final e in _layout)
      if (e.on(route)) e.value,
  ];

  List<CapturedError> errorsOn(Object route) => [
    for (final e in _errors)
      if (e.on(route)) e.value,
  ];

  void clear() {
    _layout.clear();
    _errors.clear();
  }

  static LayoutIssueKind classify(String message) {
    final text = message.toLowerCase();
    if (text.contains('overflowed by')) return LayoutIssueKind.overflow;
    if (text.contains('unbounded') || text.contains('infinite size') || text.contains('forces an infinite')) {
      return LayoutIssueKind.unbounded;
    }
    if (text.contains('was not laid out') || text.contains('never been laid out') || text.contains('hassize')) {
      return LayoutIssueKind.notLaidOut;
    }
    return LayoutIssueKind.other;
  }

  void _add<T>(List<_Entry<T>> list, T value, {required bool Function(T a, T b) sameAs, required T Function(T) bump}) {
    void file() => _file(list, value, sameAs: sameAs, bump: bump);
    if (!afterBuild(file)) file();
  }

  void _file<T>(List<_Entry<T>> list, T value, {required bool Function(T a, T b) sameAs, required T Function(T) bump}) {
    final route = _currentRoute();
    for (final entry in list) {
      if (entry.onSame(route) && sameAs(entry.value, value)) {
        entry.value = bump(entry.value);
        return;
      }
    }
    list.add(_Entry(route == null ? null : WeakReference(route), value));
    if (list.length > maxEntries) list.removeAt(0);
  }

  static String _firstLine(String text) {
    final line = text.split('\n').map((l) => l.trim()).firstWhere((l) => l.isNotEmpty, orElse: () => text.trim());
    // Render object ids (`RenderFlex#1a2b3`) differ per run; drop them so the
    // same error groups together.
    return line.replaceAll(RegExp(r'#[0-9a-f]{5}\b'), '');
  }

  /// Recording must never break the app or hide the error from the next
  /// handler.
  static void _guard(void Function() body) {
    try {
      body();
    } on Object catch (error) {
      TidyLog.w('Could not record an error', tag: 'qa_lens', error: error);
    }
  }
}

class _Entry<T> {
  _Entry(this.route, this.value);

  final WeakReference<Object>? route;
  T value;

  bool on(Object current) => identical(route?.target, current);

  bool onSame(Object? current) => current == null ? route == null : on(current);
}
