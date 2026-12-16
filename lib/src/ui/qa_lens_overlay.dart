import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tidy_log/tidy_log.dart';

import '../domain/capture.dart';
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
/// system back button and back swipe to the overlay first.
class QaLensBackDispatcher {
  Future<bool> Function()? onBack;

  /// True while a qa_lens sheet or page is open.
  bool Function()? isOpen;

  bool get open => isOpen?.call() ?? false;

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
  bool _editing = false;
  _ToastMessage? _toast;
  Timer? _toastTimer;

  bool get _panelOpen => _depth > 0;

  @override
  void initState() {
    super.initState();
    widget.controller.attach(this);
    widget.controller.addListener(_onCaptures);
    widget.back
      ..onBack = _onBack
      ..isOpen = _isOpen;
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
    widget.back
      ..onBack = _onBack
      ..isOpen = _isOpen;
  }

  @override
  void dispose() {
    widget.controller
      ..attach(null)
      ..removeListener(_onCaptures);
    if (widget.back.onBack == _onBack) {
      widget.back
        ..onBack = null
        ..isOpen = null;
    }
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

  bool _isOpen() => _panelOpen;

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
      if (mounted) _showToast((s) => s.captureFailed, error: true);
      return;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    CaptureReview? review;
    while (true) {
      final context = _panel.currentContext;
      if (!mounted || context == null || !context.mounted) return;
      review = await _push(
        captureSheetRoute(
          context,
          draft,
          departments: widget.controller.departments,
          onOpenCaptures: openCaptures,
          initial: review,
        ),
      );
      if (review == null) return;
      try {
        // A marked-up screenshot replaces the captured one. The draft
        // itself keeps the original, so a retry can still undo the marks.
        final markup = review.markup;
        final toSave = markup == null ? draft : draft.withScreenshot(markup.png);
        await widget.controller.save(
          toSave,
          note: review.note,
          responsible: review.responsible,
          blocker: review.blocker,
        );
        if (mounted) _showToast((s) => s.captureSaved);
        return;
      } on Object catch (error, stack) {
        // The sheet has closed by now. Say so, and open it again with what
        // the tester typed, so they can retry or discard it themselves.
        TidyLog.e('Could not save the capture', tag: 'qa_lens', error: error, stackTrace: stack);
        if (!mounted) return;
        _showToast((s) => s.saveFailed, error: true);
      }
    }
  }

  /// Opens the capture sheet on a saved capture.
  Future<void> _edit(Capture capture) async {
    // A second tap while the screenshot is being read must not stack sheets.
    if (_editing) return;
    _editing = true;
    try {
      Uint8List? png;
      try {
        if (capture.hasScreenshot) png = await widget.controller.screenshotOf(capture.id);
      } on Object catch (error, stack) {
        // What the tester entered can still be edited.
        TidyLog.w('Could not read the screenshot', tag: 'qa_lens', error: error, stackTrace: stack);
      }
      final draft = CaptureDraft.of(capture, screenshotPng: png);
      final saved = CaptureReview(note: capture.note, responsible: capture.responsible, blocker: capture.blocker);
      CaptureReview? review;
      while (true) {
        final context = _panel.currentContext;
        if (!mounted || context == null || !context.mounted) return;
        review = await _push(
          captureSheetRoute(context, draft, departments: widget.controller.departments, saved: saved, initial: review),
        );
        if (review == null) return;
        try {
          final updated = await widget.controller.update(
            capture,
            note: review.note,
            responsible: review.responsible,
            blocker: review.blocker,
            screenshotPng: review.markup?.png,
          );
          // Null: the capture was deleted meanwhile, and stays deleted.
          if (updated != null && mounted) _showToast((s) => s.changesSaved);
          return;
        } on Object catch (error, stack) {
          TidyLog.e('Could not save the changes', tag: 'qa_lens', error: error, stackTrace: stack);
          if (!mounted) return;
          _showToast((s) => s.saveFailed, error: true);
        }
      }
    } finally {
      _editing = false;
    }
  }

  @override
  Future<void> openCaptures() async {
    if (_observer.isOpen(CapturesPage.routeName)) return;
    // The first read failed (storage not ready, say): try again. If it still
    // fails, the list says the captures could not be loaded.
    if (widget.controller.loadError != null) {
      await widget.controller.load();
      if (!mounted) return;
    }
    await _push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: CapturesPage.routeName),
        builder: (_) => CapturesPage(
          controller: widget.controller,
          reportButton: ReportButton(service: ReportService(controller: widget.controller)),
          onEdit: _edit,
        ),
      ),
    );
  }

  /// [text] is read at build time, in qa_lens's own language: this State's
  /// context is above the Localizations that the overlay builds.
  void _showToast(String Function(QaStrings) text, {bool error = false}) {
    _toastTimer?.cancel();
    setState(() => _toast = (text: text, error: error));
    // Errors stay longer: they are longer, and they matter more.
    _toastTimer = Timer(Duration(seconds: error ? 5 : 2), () {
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
            final toast = _busy ? strings.capturing : _toast?.text(strings);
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
                        // Beside the app, not inside its WidgetsApp, so the
                        // keyboard shortcuts text fields rely on come from
                        // here. Without them, Android keyboards could not
                        // delete English: they send backspace as a key event.
                        child: Shortcuts(
                          shortcuts: WidgetsApp.defaultShortcuts,
                          child: DefaultTextEditingShortcuts(
                            child: Actions(
                              actions: WidgetsApp.defaultActions,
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
                      ),
                    ),
                  ),
                  if (toast != null)
                    PositionedDirectional(
                      top: MediaQuery.paddingOf(context).top + 16,
                      start: 16,
                      end: 16,
                      child: Center(
                        child: _Toast(message: toast, busy: _busy, error: !_busy && (_toast?.error ?? false)),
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

typedef _ToastMessage = ({String Function(QaStrings) text, bool error});

class _Toast extends StatelessWidget {
  const _Toast({required this.message, required this.busy, this.error = false});

  final String message;
  final bool busy;

  /// Something failed: an error icon instead of the check mark.
  final bool error;

  @override
  Widget build(BuildContext context) {
    final colors = QaColors.of(context);
    return IgnorePointer(
      child: Semantics(
        liveRegion: true,
        child: Container(
          constraints: const BoxConstraints(minHeight: 40),
          padding: const EdgeInsetsDirectional.only(start: 14, end: 18, top: 8, bottom: 8),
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
                Icon(error ? Icons.error_outline : Icons.check_circle_outline, size: 20, color: colors.inverseAction),
              const SizedBox(width: 8),
              // Error messages are long; they wrap rather than overflow.
              Flexible(
                child: Text(message, style: Theme.of(context).textTheme.labelLarge!.copyWith(color: colors.onInverse)),
              ),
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
