import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tidy_log/tidy_log.dart';

import '../qa_lens_controller.dart';
import '../report/report_service.dart';
import 'capture_sheet.dart';
import 'captures_page.dart';
import 'floating_button.dart';
import 'l10n/qa_strings.dart';
import 'report_button.dart';
import 'theme/qa_colors.dart';
import 'theme/qa_lens_theme.dart';

/// Lets the QaLens widget, which registers before the host app, hand the
/// system back button to the overlay first.
class QaLensBackDispatcher {
  Future<bool> Function()? onBack;

  Future<bool> handle() async => await onBack?.call() ?? false;
}

/// qa_lens's own layer above the app: the floating button, the capture
/// flash and toast, and a navigator for its sheets and pages.
///
/// It has its own theme, locale and text direction, so the host app's theme
/// never applies, and it sits outside the screenshot boundary, so none of it
/// is ever in a capture.
class QaLensOverlay extends StatefulWidget {
  const QaLensOverlay({super.key, required this.controller, required this.back, this.showButton = true, this.locale});

  final QaLensController controller;
  final QaLensBackDispatcher back;
  final bool showButton;

  /// Overrides the device language (English or Arabic).
  final Locale? locale;

  /// English, unless the device's first language is Arabic.
  static Locale localeFor(List<Locale> device) =>
      device.isNotEmpty && device.first.languageCode == 'ar' ? const Locale('ar') : const Locale('en');

  @override
  State<QaLensOverlay> createState() => _QaLensOverlayState();
}

class _QaLensOverlayState extends State<QaLensOverlay> with SingleTickerProviderStateMixin implements QaLensUi {
  final _panel = GlobalKey<NavigatorState>();
  late final _flash = AnimationController(vsync: this, duration: const Duration(milliseconds: 150));
  late final _observer = _PanelObserver(_onPanelDepth);
  int _depth = 0;
  bool _busy = false;
  String? _toast;
  Timer? _toastTimer;

  bool get _panelOpen => _depth > 0;

  @override
  void initState() {
    super.initState();
    widget.controller.attach(this);
    widget.controller.addListener(_onCaptures);
    widget.back.onBack = _onBack;
  }

  @override
  void didUpdateWidget(QaLensOverlay old) {
    super.didUpdateWidget(old);
    if (!identical(old.controller, widget.controller)) {
      old.controller
        ..attach(null)
        ..removeListener(_onCaptures);
      widget.controller
        ..attach(this)
        ..addListener(_onCaptures);
    }
    widget.back.onBack = _onBack;
  }

  @override
  void dispose() {
    widget.controller
      ..attach(null)
      ..removeListener(_onCaptures);
    if (widget.back.onBack == _onBack) widget.back.onBack = null;
    _toastTimer?.cancel();
    _flash.dispose();
    super.dispose();
  }

  void _onCaptures() => setState(() {});

  void _onPanelDepth(int depth) {
    void apply() {
      if (!mounted || depth == _depth) return;
      // With predictive back (Android 16+), Android sends back to Flutter
      // only if told to. The app's MaterialApp decides that from its own
      // navigator and says no on its root screen, which would close the
      // app instead of qa_lens's page. It is left on when the page closes:
      // back still works (Flutter hands it to Android when nothing pops),
      // and the app sets it again on its next navigation.
      if (_depth == 0 && depth > 0) unawaited(SystemNavigator.setFrameworkHandlesBack(true));
      setState(() => _depth = depth);
    }

    // The navigator can report a change while it builds.
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) => apply());
    } else {
      apply();
    }
  }

  Future<bool> _onBack() async {
    if (!_panelOpen) return false;
    await _panel.currentState?.maybePop();
    return true;
  }

  Future<T?> _push<T>(Route<T> route) {
    final navigator = _panel.currentState;
    if (navigator == null) return Future.value();
    return navigator.push(route);
  }

  @override
  Future<void> capture() async {
    if (_busy || _panelOpen) return;
    setState(() => _busy = true);
    if (!MediaQuery.disableAnimationsOf(context)) unawaited(_flash.forward(from: 0).then((_) => _flash.value = 0));
    final CaptureDraft draft;
    try {
      draft = await widget.controller.draft();
    } on Object catch (error, stack) {
      TidyLog.e('Could not capture the screen', tag: 'qa_lens', error: error, stackTrace: stack);
      return;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    final navigatorContext = _panel.currentContext;
    if (navigatorContext == null || !navigatorContext.mounted) return;
    final review = await _push(captureSheetRoute(navigatorContext, draft, onOpenCaptures: openCaptures));
    if (review == null) return;
    try {
      await widget.controller.save(draft, note: review.note, blocker: review.blocker);
      if (mounted) _showToast(QaStrings.of(context).captureSaved);
    } on Object catch (error, stack) {
      TidyLog.e('Could not save the capture', tag: 'qa_lens', error: error, stackTrace: stack);
    }
  }

  @override
  Future<void> openCaptures() async {
    if (_observer.isOpen(CapturesPage.routeName)) return;
    await _push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: CapturesPage.routeName),
        builder: (_) => CapturesPage(
          controller: widget.controller,
          reportButton: ReportButton(service: ReportService(controller: widget.controller)),
        ),
      ),
    );
  }

  void _showToast(String message) {
    _toastTimer?.cancel();
    setState(() => _toast = message);
    _toastTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _toast = null);
    });
  }

  @override
  Widget build(BuildContext context) {
    final locale = widget.locale ?? QaLensOverlay.localeFor(WidgetsBinding.instance.platformDispatcher.locales);
    return Localizations(
      locale: locale,
      delegates: const [QaStrings.delegate, ...GlobalMaterialLocalizations.delegates],
      child: Theme(
        data: QaLensTheme.of(MediaQuery.platformBrightnessOf(context)),
        child: Builder(
          builder: (context) {
            final strings = QaStrings.of(context);
            final colors = QaColors.of(context);
            final toast = _busy ? strings.capturing : _toast;
            return Directionality(
              textDirection: strings.direction,
              child: Stack(
                children: [
                  if (widget.showButton)
                    Positioned.fill(
                      child: ExcludeSemantics(
                        excluding: _panelOpen,
                        child: QaFloatingButton(
                          count: widget.controller.captures.length,
                          busy: _busy,
                          onCapture: capture,
                          onOpenCaptures: openCaptures,
                        ),
                      ),
                    ),
                  Positioned.fill(
                    child: IgnorePointer(
                      child: FadeTransition(
                        opacity: ReverseAnimation(CurvedAnimation(parent: _flash, curve: Curves.easeOut)),
                        child: AnimatedBuilder(
                          animation: _flash,
                          builder: (_, child) => _flash.isAnimating ? child! : const SizedBox.shrink(),
                          child: ColoredBox(color: colors.flash),
                        ),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: BlockSemantics(
                      blocking: _panelOpen,
                      child: IgnorePointer(
                        ignoring: !_panelOpen,
                        child: ScaffoldMessenger(
                          child: HeroControllerScope.none(
                            child: Navigator(
                              key: _panel,
                              observers: [_observer],
                              onGenerateInitialRoutes: (_, _) => [_EmptyRoute()],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (toast != null)
                    PositionedDirectional(
                      top: MediaQuery.paddingOf(context).top + 16,
                      start: 16,
                      end: 16,
                      child: Center(
                        child: _Toast(message: toast, busy: _busy),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _Toast extends StatelessWidget {
  const _Toast({required this.message, required this.busy});

  final String message;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final colors = QaColors.of(context);
    return IgnorePointer(
      child: Semantics(
        liveRegion: true,
        child: Container(
          constraints: const BoxConstraints(minHeight: 40),
          padding: const EdgeInsetsDirectional.only(start: 14, end: 18),
          decoration: BoxDecoration(
            color: colors.inverse,
            borderRadius: BorderRadius.circular(20),
            boxShadow: const [BoxShadow(color: Color(0x33000000), offset: Offset(0, 4), blurRadius: 12)],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (busy)
                SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2.5, color: colors.inverseAction),
                )
              else
                Icon(Icons.check_circle_outline, size: 20, color: colors.inverseAction),
              const SizedBox(width: 8),
              Text(message, style: Theme.of(context).textTheme.labelLarge!.copyWith(color: colors.onInverse)),
            ],
          ),
        ),
      ),
    );
  }
}

/// The panel navigator's bottom route: shows nothing, so the app stays
/// visible and usable until a sheet or page is pushed on top.
///
/// Not a ModalRoute: a modal route's barrier blocks the semantics of
/// everything below it, which would hide the whole app from screen readers.
class _EmptyRoute extends OverlayRoute<void> {
  @override
  Iterable<OverlayEntry> createOverlayEntries() => [OverlayEntry(builder: (_) => const SizedBox.shrink())];
}

class _PanelObserver extends NavigatorObserver {
  _PanelObserver(this._onDepth);

  final void Function(int depth) _onDepth;
  final _routes = <Route<Object?>>[];

  bool isOpen(String name) => _routes.any((r) => r.settings.name == name);

  @override
  void didPush(Route<Object?> route, Route<Object?>? previousRoute) {
    if (route is _EmptyRoute) return;
    _routes.add(route);
    _onDepth(_routes.length);
  }

  @override
  void didPop(Route<Object?> route, Route<Object?>? previousRoute) => _drop(route);

  @override
  void didRemove(Route<Object?> route, Route<Object?>? previousRoute) => _drop(route);

  @override
  void didReplace({Route<Object?>? newRoute, Route<Object?>? oldRoute}) {
    if (oldRoute != null) _routes.remove(oldRoute);
    if (newRoute != null && newRoute is! _EmptyRoute) _routes.add(newRoute);
    _onDepth(_routes.length);
  }

  void _drop(Route<Object?> route) {
    if (_routes.remove(route)) _onDepth(_routes.length);
  }
}
