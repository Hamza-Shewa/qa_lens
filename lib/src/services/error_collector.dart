import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:tidy_log/tidy_log.dart';

import '../domain/capture.dart';

/// Finds where in the app's code the widget behind an error was created.
typedef WidgetLocator =
    ({String location, String widget})? Function(FlutterErrorDetails details, {List<String>? projectPackages});

/// Collects build, layout and paint errors (overflows above all) and
/// uncaught errors, each against the screen it happened on.
///
/// It sits in front of the handlers that were there before (tidy_log,
/// Crashlytics, Sentry, Flutter's own console output) and always passes
/// every error on to them.
class ErrorCollector {
  ErrorCollector({
    required Object? Function() currentRoute,
    WidgetLocator locate = TidyLog.locate,
    this.projectPackages,
    this.maxEntries = 200,
    DateTime Function()? clock,
  }) : _currentRoute = currentRoute,
       _locate = locate,
       _clock = clock ?? DateTime.now;

  final Object? Function() _currentRoute;
  final WidgetLocator _locate;
  final List<String>? projectPackages;
  final int maxEntries;
  final DateTime Function() _clock;

  final _layout = <_Entry<LayoutIssue>>[];
  final _errors = <_Entry<CapturedError>>[];

  FlutterExceptionHandler? _previousFlutter;
  ErrorCallback? _previousPlatform;
  FlutterExceptionHandler? _installedFlutter;
  ErrorCallback? _installedPlatform;

  bool get installed => _installedFlutter != null;

  void install() {
    if (installed) return;
    _previousFlutter = FlutterError.onError;
    _installedFlutter = (details) {
      _guard(() => recordFlutterError(details));
      final previous = _previousFlutter;
      if (previous != null) {
        previous(details);
      } else {
        FlutterError.presentError(details);
      }
    };
    FlutterError.onError = _installedFlutter;

    final dispatcher = PlatformDispatcher.instance;
    _previousPlatform = dispatcher.onError;
    _installedPlatform = (error, stack) {
      _guard(() => recordError(error, stack));
      // Unhandled stays unhandled unless an earlier handler took it.
      return _previousPlatform?.call(error, stack) ?? false;
    };
    dispatcher.onError = _installedPlatform;
  }

  /// Puts the earlier handlers back, if nobody replaced these since.
  void uninstall() {
    if (identical(FlutterError.onError, _installedFlutter)) FlutterError.onError = _previousFlutter;
    final dispatcher = PlatformDispatcher.instance;
    if (identical(dispatcher.onError, _installedPlatform)) dispatcher.onError = _previousPlatform;
    _installedFlutter = null;
    _installedPlatform = null;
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
