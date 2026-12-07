import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart' show PredictiveBackEvent;
import 'package:flutter/widgets.dart';
import 'package:tidy_log/tidy_log.dart';

import 'domain/capture_repository.dart';
import 'domain/response_rule.dart';
import 'network/call_record.dart';
import 'platform/platform.dart';
import 'qa_lens_config.dart';
import 'qa_lens_controller.dart';
import 'services/error_collector.dart';
import 'services/route_resolver.dart';
import 'ui/qa_lens_overlay.dart';

/// Wrap the app with QaLens to capture any screen for a bug report:
///
/// ```dart
/// runApp(QaLens(
///   enabled: flavor == 'qa', // default: kDebugMode
///   child: const MyApp(),    // MaterialApp, MaterialApp.router, GetMaterialApp…
/// ));
/// ```
///
/// A floating button captures the screen with its full route, a screenshot,
/// the HTTP calls made on it, and its overflow and uncaught errors. The
/// tester adds a note and a blocker flag; captures are saved on the device
/// and shared as a PDF or HTML report. Nothing else needs wiring: no
/// navigator observer and no HTTP interceptor.
///
/// When [enabled] is false QaLens builds [child] as it is and installs
/// nothing.
class QaLens extends StatefulWidget {
  QaLens({
    super.key,
    required this.child,
    this.enabled = kDebugMode,
    bool redact = true,
    bool pdfReport = true,
    bool htmlReport = true,
    Duration duplicateWindow = const Duration(seconds: 1),
    int maxBodyBytes = CallLog.defaultBodyLimit,
    bool captureImageRequests = false,
    List<String>? projectPackages,
    List<QaResponseRule> responseRules = const [],
    List<String> reportDepartments = QaLensConfig.defaultReportDepartments,
    this.showButton = true,
    this.locale,
    @visibleForTesting this.repository,
  }) : config = QaLensConfig(
         redact: redact,
         pdfReport: pdfReport,
         htmlReport: htmlReport,
         duplicateWindow: duplicateWindow,
         maxBodyBytes: maxBodyBytes,
         captureImageRequests: captureImageRequests,
         projectPackages: projectPackages,
         responseRules: responseRules,
         reportDepartments: reportDepartments,
       );

  final Widget child;

  /// Turns QaLens on. Defaults to debug builds; use a flavor check to turn
  /// it on in QA builds too.
  final bool enabled;

  /// Show the floating button. Turn it off to trigger captures from your
  /// own button with `QaLens.of(context).capture()`.
  final bool showButton;

  /// The language of qa_lens's own screens, English or Arabic. Defaults to
  /// the device language.
  final Locale? locale;

  /// Where captures are kept. Defaults to files in the app's support folder
  /// (memory on the web).
  final CaptureRepository? repository;

  final QaLensConfig config;

  /// Captures HTTP clients created before `runApp`, such as a package:http
  /// `Client()` built in `main()`. Call it as the first line of `main`; it is
  /// only needed for clients made that early.
  ///
  /// Pass the same [enabled] as to [QaLens] (it has the same default,
  /// debug builds only). When false it does nothing, so a production build
  /// neither wraps its HTTP clients nor keeps their calls in memory.
  static void install({bool enabled = kDebugMode}) {
    if (enabled) installNetworkCapture(_sharedLog);
  }

  /// The controller of the nearest QaLens. Use it to start a capture or open
  /// the list from your own UI. Without an enabled QaLens above, every call
  /// on it does nothing.
  static QaLensController of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_QaLensScope>()?.controller ?? _disabled;

  static final _disabled = QaLensController.disabled();
  static final CallLog _sharedLog = CallLog();

  @override
  State<QaLens> createState() => _QaLensState();
}

class _QaLensState extends State<QaLens> {
  final _boundary = GlobalKey();
  final _app = GlobalKey();
  final _back = QaLensBackDispatcher();
  _BackObserver? _backObserver;
  ErrorCollector? _errors;
  QaLensController? _controller;

  @override
  void initState() {
    super.initState();
    if (widget.enabled) _start();
  }

  @override
  void didUpdateWidget(QaLens old) {
    super.didUpdateWidget(old);
    if (widget.enabled != old.enabled) {
      widget.enabled ? _start() : _stop();
    } else if (widget.enabled) {
      // Options changed while running (remote config, hot reload) apply now.
      QaLens._sharedLog.bodyLimit = widget.config.maxBodyBytes;
      _errors?.projectPackages = widget.config.projectPackages;
      _controller?.config = widget.config;
    }
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  void _start() {
    // Registered before the app's own WidgetsApp (this initState runs before
    // the child's), so a qa_lens sheet or page gets the back button first.
    // See _BackObserver for the back swipe.
    _backObserver = _BackObserver(_back, () => _app.currentContext);
    WidgetsBinding.instance.addObserver(_backObserver!);

    final routes = RouteResolver(() => _app.currentContext as Element?);
    Object? currentRoute() => routes.resolve().current;

    final log = QaLens._sharedLog
      ..bodyLimit = widget.config.maxBodyBytes
      ..currentRoute = currentRoute
      ..afterBuild = _afterBuild;
    installNetworkCapture(log);
    _capturing = true;
    if (!_frameHook) {
      _frameHook = true;
      SchedulerBinding.instance.addPersistentFrameCallback(_keepHooks);
    }

    final errors = _errors = _liveErrors = ErrorCollector(
      currentRoute: currentRoute,
      projectPackages: widget.config.projectPackages,
      afterBuild: _afterBuild,
    )..install();

    _controller = QaLensController(
      repository: widget.repository ?? defaultRepository(),
      config: widget.config,
      route: routes.resolveNow,
      calls: log,
      errors: errors,
      screenshot: _screenshot,
      device: _device,
      networkCapture: networkCaptureSupported,
    );
    unawaited(_controller!.load());
  }

  /// An app that sets `HttpOverrides.global`, `FlutterError.onError` or
  /// `PlatformDispatcher.onError` after QaLens started (to accept a QA
  /// server's certificate, or a crash reporter set up late) is wrapped again
  /// on the next frame. Persistent frame callbacks cannot be removed, so
  /// there is one for the process and [_capturing] turns it off.
  static void _keepHooks(Duration _) {
    if (!_capturing) return;
    installNetworkCapture(QaLens._sharedLog);
    _liveErrors?.reinstallIfReplaced();
  }

  static ErrorCollector? _liveErrors;

  static bool _afterBuild(void Function() then) {
    final scheduler = SchedulerBinding.instance;
    if (scheduler.schedulerPhase != SchedulerPhase.persistentCallbacks) return false;
    scheduler.addPostFrameCallback((_) => then());
    return true;
  }

  static bool _frameHook = false;
  static bool _capturing = false;

  void _stop() {
    if (_backObserver case final observer?) {
      observer.release();
      WidgetsBinding.instance.removeObserver(observer);
    }
    _backObserver = null;
    _capturing = false;
    uninstallNetworkCapture();
    QaLens._sharedLog.currentRoute = () => null;
    QaLens._sharedLog.afterBuild = (_) => false;
    QaLens._sharedLog.clear();
    _errors?.uninstall();
    if (identical(_liveErrors, _errors)) _liveErrors = null;
    _errors = null;
    _controller?.dispose();
    _controller = null;
  }

  ({String? screen, String? locale, bool? darkMode}) _device() {
    if (!mounted) return (screen: null, locale: null, darkMode: null);
    final view = View.of(context);
    final size = view.physicalSize;
    final ratio = view.devicePixelRatio;
    final dispatcher = view.platformDispatcher;
    return (
      screen:
          '${size.width.round()}×${size.height.round()} @${ratio.toStringAsFixed(ratio == ratio.roundToDouble() ? 0 : 1)}x',
      locale: dispatcher.locale.toLanguageTag(),
      darkMode: dispatcher.platformBrightness == Brightness.dark,
    );
  }

  Future<Uint8List?> _screenshot() async {
    final boundary = _boundary.currentContext?.findRenderObject();
    if (boundary is! RenderRepaintBoundary || !boundary.attached) return null;
    try {
      if (boundary.debugNeedsPaint) await SchedulerBinding.instance.endOfFrame;
      if (!mounted) return null;
      // At most 2x keeps a full screen around 1 MB as PNG.
      final ratio = math.min(View.of(context).devicePixelRatio, 2.0);
      final image = await boundary.toImage(pixelRatio: ratio);
      try {
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        return data?.buffer.asUint8List();
      } finally {
        image.dispose();
      }
    } on Object catch (error, stack) {
      TidyLog.w('Could not take the screenshot', tag: 'qa_lens', error: error, stackTrace: stack);
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final on = widget.enabled && controller != null;
    // The same tree whether on or off, so turning QaLens on or off only adds
    // or removes qa_lens's layer and never rebuilds the app from scratch.
    return _QaLensScope(
      controller: on ? controller : QaLens._disabled,
      child: Stack(
        textDirection: TextDirection.ltr,
        fit: StackFit.expand,
        children: [
          // Only the app is inside the screenshot; qa_lens's own layer is not.
          RepaintBoundary(
            key: _boundary,
            child: KeyedSubtree(key: _app, child: widget.child),
          ),
          if (on)
            QaLensOverlay(controller: controller, back: _back, showButton: widget.showButton, locale: widget.locale),
        ],
      ),
    );
  }
}

class _QaLensScope extends InheritedWidget {
  const _QaLensScope({required this.controller, required super.child});

  final QaLensController controller;

  @override
  bool updateShouldNotify(_QaLensScope old) => !identical(old.controller, controller);
}

/// Hands the back button and the Android back swipe to qa_lens's own
/// sheet or page while one is open.
///
/// A back button or key reaches [didPopRoute]; observers are asked in the
/// order they registered, and this one registers before the app's. A
/// predictive back swipe does not: every observer that claims it in
/// [handleStartBackGesture] gets the commit, and the app's
/// `PredictiveBackPageTransitionsBuilder` claims it for the app's current
/// page whenever that page could pop. So while qa_lens is open, this
/// observer claims the swipe, and for the length of the swipe it marks
/// the app's poppable pages as not poppable, which makes their claim
/// decline. On commit it closes qa_lens's top sheet or page, with the same
/// checks as the back button (a typed note asks first).
class _BackObserver with WidgetsBindingObserver {
  _BackObserver(this._back, this._app);

  final QaLensBackDispatcher _back;

  /// The app's subtree, to find its navigators.
  final BuildContext? Function() _app;

  final _hold = _HoldPop();
  final _held = <ModalRoute<Object?>>[];

  @override
  Future<bool> didPopRoute() => _back.handle();

  @override
  bool handleStartBackGesture(PredictiveBackEvent backEvent) {
    release();
    if (!_back.open) return false;
    _holdAppPages();
    return true;
  }

  @override
  void handleCommitBackGesture() {
    release();
    unawaited(_back.handle());
  }

  @override
  void handleCancelBackGesture() => release();

  /// Hands the app's pages back their own pop behaviour.
  void release() {
    for (final route in _held) {
      route.unregisterPopEntry(_hold);
    }
    _held.clear();
  }

  void _holdAppPages() {
    final app = _app();
    if (app is! Element || !app.mounted) return;
    void visit(Element element) {
      if (element case StatefulElement(state: final NavigatorState navigator)) {
        Route<Object?>? top;
        // Reads the top route; popUntil pops nothing when the first route
        // it is shown matches.
        navigator.popUntil((route) {
          top = route;
          return true;
        });
        if (top case final ModalRoute<Object?> route when route.isCurrent && route.popGestureEnabled) {
          route.registerPopEntry(_hold);
          _held.add(route);
        }
      }
      element.visitChildren(visit);
    }

    app.visitChildren(visit);
  }
}

/// Makes a route refuse to pop while registered.
class _HoldPop extends PopEntry<Object?> {
  @override
  final ValueListenable<bool> canPopNotifier = ValueNotifier(false);
}
