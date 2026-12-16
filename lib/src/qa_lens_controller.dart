import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:tidy_log/tidy_log.dart';

import 'domain/capture.dart';
import 'data/memory_capture_repository.dart';
import 'domain/capture_repository.dart';
import 'domain/report_parties.dart';
import 'domain/duplicates.dart';
import 'network/call_record.dart';
import 'network/redactor.dart';
import 'qa_lens_config.dart';
import 'services/error_collector.dart';
import 'services/route_resolver.dart';

/// What a capture holds before the tester saves it: everything but the note,
/// the responsible department and the blocker flag.
@immutable
class CaptureDraft {
  const CaptureDraft({
    required this.id,
    required this.createdAt,
    required this.route,
    required this.environment,
    this.calls = const [],
    this.hiddenImageCalls = 0,
    this.layoutIssues = const [],
    this.errors = const [],
    this.screenshotPng,
  });

  final String id;
  final DateTime createdAt;
  final RouteInfo route;
  final CaptureEnvironment environment;
  final List<CapturedCall> calls;
  final int hiddenImageCalls;
  final List<LayoutIssue> layoutIssues;
  final List<CapturedError> errors;
  final Uint8List? screenshotPng;

  /// A saved capture opened again, to edit what was entered about it.
  CaptureDraft.of(Capture capture, {Uint8List? screenshotPng})
    : this(
        id: capture.id,
        createdAt: capture.createdAt,
        route: capture.route,
        environment: capture.environment,
        calls: capture.calls,
        hiddenImageCalls: capture.hiddenImageCalls,
        layoutIssues: capture.layoutIssues,
        errors: capture.errors,
        screenshotPng: screenshotPng,
      );

  /// The same draft with another screenshot, such as the one the tester
  /// marked up.
  CaptureDraft withScreenshot(Uint8List? png) => CaptureDraft(
    id: id,
    createdAt: createdAt,
    route: route,
    environment: environment,
    calls: calls,
    hiddenImageCalls: hiddenImageCalls,
    layoutIssues: layoutIssues,
    errors: errors,
    screenshotPng: png,
  );

  Capture toCapture({String? note, String? responsible, bool blocker = false}) => Capture(
    id: id,
    createdAt: createdAt,
    route: route,
    environment: environment,
    calls: calls,
    hiddenImageCalls: hiddenImageCalls,
    layoutIssues: layoutIssues,
    errors: errors,
    hasScreenshot: screenshotPng != null,
  ).reviewed(note: note, responsible: responsible, blocker: blocker);
}

/// The screens qa_lens opens. Set by the QaLens overlay.
abstract interface class QaLensUi {
  Future<void> capture();
  Future<void> openCaptures();
}

/// Captures screens and keeps the saved captures.
///
/// Get it with `QaLens.of(context)` to start a capture or open the list from
/// your own button, shake handler or debug menu. When QaLens is disabled the
/// controller does nothing.
class QaLensController extends ChangeNotifier {
  QaLensController({
    required this._repository,
    required this._config,
    required this._route,
    this._calls,
    this._errors,
    Future<Uint8List?> Function()? screenshot,
    ({String? screen, String? locale, bool? darkMode}) Function()? device,
    this._networkCapture = true,
    DateTime Function()? clock,
  }) : _screenshot = screenshot ?? _noScreenshot,
       _device = device ?? _noDevice,
       _clock = clock ?? DateTime.now,
       enabled = true;

  /// A controller for a disabled QaLens: every action is ignored.
  QaLensController.disabled()
    : _repository = MemoryCaptureRepository(),
      _config = const QaLensConfig(),
      _route = (() => RouteSnapshot.empty),
      _calls = null,
      _errors = null,
      _screenshot = _noScreenshot,
      _device = _noDevice,
      _networkCapture = false,
      _clock = DateTime.now,
      enabled = false;

  final CaptureRepository _repository;

  /// The options in use. QaLens sets it again when the app rebuilds it with
  /// other options, so a change (turning `redact` on from remote config,
  /// say) applies to the next capture.
  QaLensConfig get config => _config;
  QaLensConfig _config;
  set config(QaLensConfig value) {
    if (value == _config) return;
    _config = value;
    notifyListeners();
  }

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  /// A read or write started before QaLens was turned off may end after it,
  /// when there is no one left to tell.
  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  final RouteSnapshot Function() _route;
  final CallLog? _calls;
  final ErrorCollector? _errors;

  /// The collector this controller reads errors from, for tests.
  @visibleForTesting
  ErrorCollector? get debugErrors => _errors;

  final Future<Uint8List?> Function() _screenshot;
  final ({String? screen, String? locale, bool? darkMode}) Function() _device;
  final bool _networkCapture;
  final DateTime Function() _clock;

  /// False when QaLens is turned off for this build.
  final bool enabled;

  QaLensUi? _ui;
  List<Capture> _captures = const [];
  bool _loaded = false;
  int _seq = 0;
  ({Capture capture, Uint8List? png})? _lastDeleted;

  /// Set while a read or write is running. They run one at a time: a delete
  /// that comes while an edit is being saved happens after it, not before.
  Future<void>? _busy;

  Future<T> _inTurn<T>(Future<T> Function() work) async {
    // When nothing runs, [work] starts at once, in the caller's zone.
    for (var busy = _busy; busy != null; busy = _busy) {
      await busy;
    }
    final done = Completer<void>();
    _busy = done.future;
    try {
      return await work();
    } finally {
      _busy = null;
      done.complete();
    }
  }

  /// Saved captures, newest first.
  List<Capture> get captures => _captures;

  /// The departments to offer: the app's own, then the others testers typed
  /// as responsible on the saved captures, each once whatever its case.
  List<String> get departments {
    final seen = <String>{};
    return [
      for (final name in [...config.reportDepartments, for (final c in _captures) ?c.responsible])
        if (seen.add(name.trim().toLowerCase())) name.trim(),
    ];
  }

  /// True once the saved captures have been read.
  bool get loaded => _loaded;

  /// Captures the current screen: takes the screenshot, then asks the tester
  /// for a note, the responsible department and the blocker flag.
  Future<void> capture() async => _ui?.capture();

  /// Opens the list of saved captures.
  Future<void> openCaptures() async => _ui?.openCaptures();

  /// Connects the screens that [capture] and [openCaptures] open.
  void attach(QaLensUi? ui) => _ui = ui;

  /// Why the last [load] failed, or null when it worked. While it is set,
  /// an empty [captures] means "could not be read", not "none saved".
  Object? get loadError => _loadError;
  Object? _loadError;

  /// Reads the saved captures. On failure [loadError] is set and the list
  /// is left as it was; call it again to retry.
  Future<void> load() async {
    if (!enabled) return;
    return _inTurn(() async {
      try {
        _captures = await _repository.loadAll();
        _loadError = null;
      } on Object catch (error, stack) {
        _loadError = error;
        TidyLog.e('Could not read saved captures', tag: 'qa_lens', error: error, stackTrace: stack);
      }
      _loaded = true;
      notifyListeners();
    });
  }

  /// Collects what is on screen right now. Nothing is saved yet.
  Future<CaptureDraft> draft() async {
    final createdAt = _clock();
    final snapshot = _route();
    // With a dialog open, the page under it is on screen too: its calls and
    // errors are often what the dialog is about.
    final onScreen = snapshot.shown;
    final records = [for (final route in onScreen) ...?_calls?.callsOn(route)]..sort((a, b) => a.id.compareTo(b.id));
    final shown = config.captureImageRequests ? records : records.where((r) => !r.isImage).toList();
    final redactor = config.redact ? const Redactor() : Redactor.none;
    final calls = markDuplicates([
      for (final r in shown) r.snapshot(redactor, rules: config.responseRules),
    ], window: config.duplicateWindow);
    final device = _device();
    final screenshot = await _screenshot();
    return CaptureDraft(
      id: '${createdAt.microsecondsSinceEpoch}-${_seq++}',
      createdAt: createdAt,
      route: _maskRoute(snapshot.info, redactor),
      environment: CaptureEnvironment(
        buildMode: CaptureEnvironment.current().buildMode,
        layoutChecks: kDebugMode,
        networkCapture: _networkCapture,
        redacted: config.redact,
        screen: device.screen,
        locale: device.locale,
        darkMode: device.darkMode,
      ),
      calls: calls,
      hiddenImageCalls: records.length - shown.length,
      layoutIssues: [
        for (final route in onScreen)
          for (final issue in _errors?.layoutIssuesOn(route) ?? const <LayoutIssue>[])
            _maskLayoutIssue(issue, redactor),
      ],
      errors: [
        for (final route in onScreen)
          for (final error in _errors?.errorsOn(route) ?? const <CapturedError>[]) _maskError(error, redactor),
      ],
      screenshotPng: screenshot,
    );
  }

  /// The router URL can carry a secret in its query (`/reset?token=...`).
  static RouteInfo _maskRoute(RouteInfo info, Redactor redactor) {
    final path = redactor.redactLocation(info.path) ?? info.path;
    final location = redactor.redactLocation(info.location);
    return path == info.path && location == info.location ? info : RouteInfo(path: path, location: location);
  }

  /// Messages can quote a URL or a request (`GET https://...?token=...`).
  static LayoutIssue _maskLayoutIssue(LayoutIssue issue, Redactor redactor) {
    final message = redactor.redactMessage(issue.message);
    return message == issue.message
        ? issue
        : LayoutIssue(
            kind: issue.kind,
            message: message,
            firstSeen: issue.firstSeen,
            location: issue.location,
            widget: issue.widget,
            count: issue.count,
          );
  }

  static CapturedError _maskError(CapturedError error, Redactor redactor) {
    final message = redactor.redactMessage(error.message);
    return message == error.message
        ? error
        : CapturedError(message: message, time: error.time, stack: error.stack, count: error.count);
  }

  Future<Capture?> save(CaptureDraft draft, {String? note, String? responsible, bool blocker = false}) async {
    if (!enabled) return null;
    final capture = draft.toCapture(note: note, responsible: responsible, blocker: blocker);
    return _inTurn(() async {
      await _repository.save(capture, screenshotPng: draft.screenshotPng);
      _captures = [capture, ..._captures.where((c) => c.id != capture.id)];
      notifyListeners();
      return capture;
    });
  }

  /// Sets the note and the responsible department (null for none) and the
  /// blocker flag of a saved capture and, when [screenshotPng] is given,
  /// replaces its screenshot. The capture keeps its place in the list.
  /// Returns null, and saves nothing, when the capture is no longer in
  /// [captures].
  Future<Capture?> update(
    Capture capture, {
    required String? note,
    required String? responsible,
    required bool blocker,
    Uint8List? screenshotPng,
  }) async {
    if (!enabled) return null;
    return _inTurn(() async {
      // Deleted since the editor opened: writing it would bring it back.
      if (!_captures.any((c) => c.id == capture.id)) return null;
      final updated = capture.reviewed(
        note: note,
        responsible: responsible,
        blocker: blocker,
        hasScreenshot: capture.hasScreenshot || screenshotPng != null,
      );
      await _repository.save(updated, screenshotPng: screenshotPng);
      _captures = [for (final c in _captures) c.id == updated.id ? updated : c];
      notifyListeners();
      return updated;
    });
  }

  /// Saves [cause] as the tester's pick for the call [callId] of [capture];
  /// null hands that call back to the status and the rules. Starts from the
  /// capture as saved now, so an edit made meanwhile is kept. Returns null,
  /// and saves nothing, when the capture is no longer in [captures].
  Future<Capture?> setCallCause(Capture capture, int callId, QaIssueOrigin? cause) async {
    if (!enabled) return null;
    return _inTurn(() async {
      final current = _captures.where((c) => c.id == capture.id).firstOrNull;
      // Deleted meanwhile: writing it would bring it back.
      if (current == null) return null;
      final updated = current.withCallCause(callId, cause);
      await _repository.save(updated);
      _captures = [for (final c in _captures) c.id == updated.id ? updated : c];
      notifyListeners();
      return updated;
    });
  }

  Future<Uint8List?> screenshotOf(String captureId) => _repository.screenshot(captureId);

  /// The From and To of the last report, to fill in the next one. Null when
  /// there is none or it cannot be read: that only costs the prefill.
  Future<ReportParties?> lastReportParties() async {
    if (!enabled) return null;
    try {
      return await _repository.loadReportParties();
    } on Object catch (error, stack) {
      TidyLog.w('Could not read the last report From and To', tag: 'qa_lens', error: error, stackTrace: stack);
      return null;
    }
  }

  /// Keeps [parties] for the next report. A failure is logged, not thrown:
  /// the report itself does not need it.
  Future<void> rememberReportParties(ReportParties parties) async {
    if (!enabled) return;
    try {
      await _repository.saveReportParties(parties);
    } on Object catch (error, stack) {
      TidyLog.w('Could not keep the report From and To', tag: 'qa_lens', error: error, stackTrace: stack);
    }
  }

  /// Deletes [capture]; [undoDelete] brings back the last one deleted.
  Future<void> delete(Capture capture) async {
    if (!enabled) return;
    return _inTurn(() async {
      // An edit saved just before may have changed it: Undo brings back that.
      final latest = _captures.where((c) => c.id == capture.id).firstOrNull;
      // Already deleted (a double tap): its files are gone, and reading them
      // would replace what Undo brings back with a copy without screenshot.
      if (latest == null) return;
      final png = latest.hasScreenshot ? await _repository.screenshot(latest.id) : null;
      await _repository.delete(latest.id);
      _lastDeleted = (capture: latest, png: png);
      _captures = [
        for (final c in _captures)
          if (c.id != latest.id) c,
      ];
      notifyListeners();
    });
  }

  Future<void> undoDelete() => _inTurn(() async {
    final deleted = _lastDeleted;
    if (deleted == null) return;
    await _repository.save(deleted.capture, screenshotPng: deleted.png);
    // Only once saved: after a failed save, Undo can be tried again.
    _lastDeleted = null;
    _captures = [..._captures, deleted.capture]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    notifyListeners();
  });

  Future<void> clear() async {
    if (!enabled) return;
    return _inTurn(() async {
      await _repository.clear();
      _lastDeleted = null;
      _captures = const [];
      notifyListeners();
    });
  }

  static Future<Uint8List?> _noScreenshot() async => null;

  static ({String? screen, String? locale, bool? darkMode}) _noDevice() => (screen: null, locale: null, darkMode: null);
}
