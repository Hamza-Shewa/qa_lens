import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qa_lens/src/data/memory_capture_repository.dart';
import 'package:qa_lens/src/domain/capture.dart';
import 'package:qa_lens/src/domain/report_parties.dart';
import 'package:qa_lens/src/domain/response_rule.dart';
import 'package:qa_lens/src/network/call_record.dart';
import 'package:qa_lens/src/qa_lens_config.dart';
import 'package:qa_lens/src/qa_lens_controller.dart';
import 'package:qa_lens/src/services/error_collector.dart';
import 'package:qa_lens/src/services/route_resolver.dart';

/// A dialog, as far as the capture cares: a route that does not hide the
/// page under it.
class _Popup extends PopupRoute<void> {
  @override
  Color? get barrierColor => null;
  @override
  bool get barrierDismissible => true;
  @override
  String? get barrierLabel => null;
  @override
  Duration get transitionDuration => Duration.zero;
  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation) =>
      const SizedBox();
}

class _Route extends PageRouteBuilder<void> {
  _Route() : super(pageBuilder: (_, _, _) => const SizedBox());
}

/// Fails the first [failures] reads, like a storage folder that is not
/// ready yet.
class _FlakyRepository extends MemoryCaptureRepository {
  _FlakyRepository(this.failures);

  int failures;

  @override
  Future<List<Capture>> loadAll() {
    if (failures > 0) {
      failures--;
      return Future.error(const FileSystemException('Permission denied'));
    }
    return super.loadAll();
  }
}

/// Holds the first read until [gate] completes.
class _SlowLoadRepository extends MemoryCaptureRepository {
  final gate = Completer<void>();

  @override
  Future<List<Capture>> loadAll() async {
    await gate.future;
    return super.loadAll();
  }
}

/// Holds every save until [gate] completes, like a slow disk.
class _SlowRepository extends MemoryCaptureRepository {
  Completer<void>? gate;

  @override
  Future<void> save(Capture capture, {Uint8List? screenshotPng}) async {
    await gate?.future;
    return super.save(capture, screenshotPng: screenshotPng);
  }
}

/// Fails the next save when [failNextSave] is set, like a full disk.
class _FullDiskRepository extends MemoryCaptureRepository {
  bool failNextSave = false;

  @override
  Future<void> save(Capture capture, {Uint8List? screenshotPng}) {
    if (failNextSave) {
      failNextSave = false;
      return Future.error(const FileSystemException('No space left on device'));
    }
    return super.save(capture, screenshotPng: screenshotPng);
  }
}

/// Storage whose report settings file cannot be read or written.
class _NoSettingsRepository extends MemoryCaptureRepository {
  @override
  Future<ReportParties?> loadReportParties() => Future.error(const FileSystemException('Permission denied'));

  @override
  Future<void> saveReportParties(ReportParties parties) => Future.error(const FileSystemException('Disk full'));
}

void main() {
  final t0 = DateTime(2026, 12, 4, 14, 38, 12);
  late _Route home;
  late _Route ad;
  late Object? current;
  // The routes still showing under [current], when it is a dialog.
  var below = <Route<Object?>>[];
  late DateTime now;
  late CallLog log;
  late ErrorCollector errors;
  late MemoryCaptureRepository repository;
  final png = Uint8List.fromList([137, 80, 78, 71]);

  QaLensController controller({QaLensConfig config = const QaLensConfig()}) => QaLensController(
    repository: repository,
    config: config,
    route: () => RouteSnapshot(const RouteInfo(path: '/home/ads/ad'), current as Route<Object?>?, below: below),
    calls: log,
    errors: errors,
    screenshot: () async => png,
    clock: () => now,
  );

  setUp(() {
    home = _Route();
    ad = _Route();
    current = home;
    below = [];
    now = t0;
    log = CallLog()..currentRoute = () => current;
    errors = ErrorCollector(currentRoute: () => current, locate: (_, {projectPackages}) => null);
    repository = MemoryCaptureRepository();
  });

  group('draft', () {
    test('takes only the calls made on the current screen', () async {
      log.start('GET', Uri.parse('https://qa/home'));
      current = ad;
      log.start('GET', Uri.parse('https://qa/ads/1'));

      final draft = await controller().draft();

      expect(draft.calls.map((c) => c.uri.path), ['/ads/1']);
      expect(draft.route.path, '/home/ads/ad');
      expect(draft.screenshotPng, png);
    });

    test('with a dialog open, the page under it is captured too', () async {
      log.start('GET', Uri.parse('https://qa/home'));
      current = ad;
      log.start('POST', Uri.parse('https://qa/pay'));
      errors.recordError(StateError('on the page'), null);
      // The page's error dialog opens; a Retry is made from it.
      final dialog = _Popup();
      current = dialog;
      below = [ad];
      log.start('POST', Uri.parse('https://qa/pay/retry'));
      errors.recordError(StateError('in the dialog'), null);

      final draft = await controller().draft();

      expect(draft.calls.map((c) => c.uri.path), ['/pay', '/pay/retry']);
      expect(draft.errors.map((e) => e.message), ['Bad state: on the page', 'Bad state: in the dialog']);
    });

    test('masks secrets by default and keeps them with redact: false', () async {
      log.start('POST', Uri.parse('https://qa/login')).requestHeaders = {'Authorization': 'Bearer abc'};

      final masked = await controller().draft();
      final open = await controller(config: const QaLensConfig(redact: false)).draft();

      expect(masked.calls.single.requestHeaders['Authorization'], '***');
      expect(masked.calls.single.masked, 1);
      expect(masked.environment.redacted, isTrue);
      expect(open.calls.single.requestHeaders['Authorization'], 'Bearer abc');
      expect(open.environment.redacted, isFalse);
    });

    test('image downloads are counted but not listed, unless asked for', () async {
      log
        ..start('GET', Uri.parse('https://qa/logo.png'))
        ..start('GET', Uri.parse('https://qa/ads'));

      final draft = await controller().draft();
      final withImages = await controller(config: const QaLensConfig(captureImageRequests: true)).draft();

      expect(draft.calls.map((c) => c.uri.path), ['/ads']);
      expect(draft.hiddenImageCalls, 1);
      expect(withImages.calls, hasLength(2));
      expect(withImages.hiddenImageCalls, 0);
    });

    test('back-to-back identical calls are flagged as possible duplicates', () async {
      log
        ..start('GET', Uri.parse('https://qa/ads'))
        ..start('GET', Uri.parse('https://qa/ads'));

      final draft = await controller().draft();

      expect(draft.calls.map((c) => c.possibleDuplicate), [false, true]);
    });

    test('layout issues and errors come from the current screen only', () async {
      errors.recordError(StateError('on home'), null);
      current = ad;
      errors
        ..recordError(StateError('on ad'), null)
        ..recordFlutterError(
          FlutterErrorDetails(
            exception: FlutterError('A RenderFlex overflowed by 12 pixels on the right.'),
            library: 'rendering library',
          ),
        );

      final draft = await controller().draft();

      expect(draft.errors.map((e) => e.message), ['Bad state: on ad']);
      expect(draft.layoutIssues.single.kind, LayoutIssueKind.overflow);
    });

    test('before the first route there is nothing to collect', () async {
      current = null;
      log.start('GET', Uri.parse('https://qa/early'));

      final draft = await controller().draft();

      expect(draft.calls, isEmpty);
      expect(draft.errors, isEmpty);
    });

    test('the screen size, locale and dark mode at capture time go into the environment', () async {
      final draft = await QaLensController(
        repository: repository,
        config: const QaLensConfig(redact: false),
        route: () => RouteSnapshot(const RouteInfo(path: '/home'), current as Route<Object?>?),
        device: () => (screen: '1080×2400 @2.6x', locale: 'ar-LY', darkMode: true),
      ).draft();

      expect(draft.environment.screen, '1080×2400 @2.6x');
      expect(draft.environment.locale, 'ar-LY');
      expect(draft.environment.darkMode, isTrue);
      expect(draft.environment.redacted, isFalse);
    });
  });

  group('saving', () {
    test('a capture is not a blocker unless chosen, and a blank note is no note', () async {
      final c = controller();
      final saved = await c.save(await c.draft(), note: '   ');

      expect(saved!.blocker, isFalse);
      expect(saved.note, isNull);
      expect(saved.hasScreenshot, isTrue);
      expect(await repository.screenshot(saved.id), png);
    });

    test('the note is trimmed and the newest capture comes first', () async {
      final c = controller();
      final first = await c.save(await c.draft());
      now = t0.add(const Duration(minutes: 1));
      final second = await c.save(await c.draft(), note: '  Price shows 0  ', blocker: true);

      expect(c.captures.map((x) => x.id), [second!.id, first!.id]);
      expect(second.note, 'Price shows 0');
      expect(second.blocker, isTrue);
      expect((await repository.loadAll()).map((x) => x.id), [second.id, first.id]);
    });

    test('saved captures are read back on load', () async {
      final c = controller();
      await c.save(await c.draft(), note: 'kept');

      final reopened = controller();
      expect(reopened.loaded, isFalse);
      await reopened.load();

      expect(reopened.loaded, isTrue);
      expect(reopened.captures.single.note, 'kept');
    });

    test('delete can be undone, screenshot included', () async {
      final c = controller();
      final saved = (await c.save(await c.draft()))!;
      var notified = 0;
      c.addListener(() => notified++);

      await c.delete(saved);
      expect(c.captures, isEmpty);
      expect(await repository.screenshot(saved.id), isNull);

      await c.undoDelete();
      expect(c.captures.single.id, saved.id);
      expect(await repository.screenshot(saved.id), png);
      expect(notified, 2);
    });

    test('deleting the same capture twice (a double tap) keeps its screenshot for Undo', () async {
      final c = controller();
      final saved = (await c.save(await c.draft()))!;

      await Future.wait([c.delete(saved), c.delete(saved)]);
      await c.undoDelete();

      expect(c.captures.single.id, saved.id);
      expect(await repository.screenshot(saved.id), png);
    });

    test('an Undo that fails to save can be tried again', () async {
      final disk = _FullDiskRepository();
      repository = disk;
      final c = controller();
      final saved = (await c.save(await c.draft()))!;
      await c.delete(saved);

      disk.failNextSave = true;
      await expectLater(c.undoDelete(), throwsA(isA<FileSystemException>()));
      expect(c.captures, isEmpty);

      await c.undoDelete();
      expect(c.captures.single.id, saved.id);
      expect(await repository.screenshot(saved.id), png);
    });

    test('a capture deleted while its edit is saving stays deleted, and Undo brings back the edit', () async {
      final slow = _SlowRepository();
      repository = slow;
      final c = controller();
      final saved = (await c.save(await c.draft(), note: 'old'))!;

      slow.gate = Completer();
      final editing = c.update(saved, note: 'new', responsible: const [], blocker: true);
      final deleting = c.delete(saved);
      slow.gate!.complete();
      await Future.wait([editing, deleting]);

      expect(c.captures, isEmpty);
      expect(await repository.loadAll(), isEmpty, reason: 'it would come back after a restart');

      await c.undoDelete();
      expect(c.captures.single.note, 'new');
      expect((await repository.loadAll()).single.note, 'new');
    });

    test('Clear all while an edit is saving leaves nothing behind', () async {
      final slow = _SlowRepository();
      repository = slow;
      final c = controller();
      final saved = (await c.save(await c.draft(), note: 'old'))!;

      slow.gate = Completer();
      final editing = c.update(saved, note: 'new', responsible: const [], blocker: false);
      final clearing = c.clear();
      slow.gate!.complete();
      await Future.wait([editing, clearing]);

      expect(c.captures, isEmpty);
      expect(await repository.loadAll(), isEmpty);
    });

    test('an edit of a capture that is already deleted saves nothing', () async {
      final c = controller();
      final saved = (await c.save(await c.draft(), note: 'old'))!;
      await c.delete(saved);

      expect(await c.update(saved, note: 'new', responsible: const [], blocker: true), isNull);
      expect(c.captures, isEmpty);
      expect(await repository.loadAll(), isEmpty);
    });

    group('responsible departments', () {
      test('are saved with a capture, changed by an edit, and removed by an empty one', () async {
        final c = controller();
        final saved = (await c.save(await c.draft(), responsible: [' Backend ', 'FrontEnd']))!;
        expect((await repository.loadAll()).single.responsible, ['Backend', 'FrontEnd']);

        await c.update(saved, note: null, responsible: ['Core Banking'], blocker: false);
        expect((await repository.loadAll()).single.responsible, ['Core Banking']);

        await c.update(saved, note: null, responsible: const [], blocker: false);
        expect((await repository.loadAll()).single.responsible, isEmpty);
      });

      test("the departments on offer are the app's, then the ones typed on captures, each once", () async {
        final c = controller();
        expect(c.departments, QaLensConfig.defaultReportDepartments);

        await c.save(await c.draft(), responsible: ['Core Banking', 'QA']);
        await c.save(await c.draft(), responsible: ['backend', 'Mobile']);
        await c.save(await c.draft(), responsible: ['core banking']);
        await c.save(await c.draft());

        // Newest first; "backend" is the app's "Backend".
        expect(c.departments, ['UAT', 'QA', 'Backend', 'FrontEnd', 'UI/UX', 'core banking', 'Mobile']);
      });
    });

    group('cause set by the tester', () {
      const rules = QaLensConfig(
        responseRules: [
          QaResponseRule(field: 'type', values: {2: QaOutcome.error}),
        ],
      );

      Future<Capture> savedWithError(QaLensController c) async {
        final call = log.start('GET', Uri.parse('https://qa/api/kyc'))
          ..statusCode = 200
          ..markDone();
        call.responseBody.add(utf8.encode('{"type": 2}'));
        log.start('GET', Uri.parse('https://qa/api/ok'))
          ..statusCode = 200
          ..markDone();
        return (await c.save(await c.draft(), note: 'kept', blocker: true))!;
      }

      test('is saved on that call only, and the rest of the capture stays', () async {
        final c = controller(config: rules);
        final saved = await savedWithError(c);
        final failed = saved.calls.firstWhere((call) => call.failed);
        expect(failed.issue, QaIssueOrigin.unknown);
        var notified = 0;
        c.addListener(() => notified++);

        final updated = await c.setCallCause(saved, failed.id, QaIssueOrigin.backend);

        expect(updated!.calls.map((call) => call.testerCause), [
          for (final call in saved.calls) call.id == failed.id ? QaIssueOrigin.backend : null,
        ]);
        expect((updated.id, updated.note, updated.blocker, updated.hasScreenshot), (saved.id, 'kept', true, true));
        expect(c.captures.single, same(updated));
        expect(notified, 1);
        final reopened = controller(config: rules);
        await reopened.load();
        expect(reopened.captures.single.calls.firstWhere((call) => call.failed).issue, QaIssueOrigin.backend);
        expect(await repository.screenshot(saved.id), png);
      });

      test('null hands the call back to the rules', () async {
        final c = controller(config: rules);
        final saved = await savedWithError(c);
        final id = saved.calls.firstWhere((call) => call.failed).id;
        final set = await c.setCallCause(saved, id, QaIssueOrigin.app);

        final cleared = await c.setCallCause(set!, id, null);

        expect(cleared!.calls.firstWhere((call) => call.id == id).issue, QaIssueOrigin.unknown);
        expect((await repository.loadAll()).single.calls.every((call) => call.testerCause == null), isTrue);
      });

      test('of a capture that is already deleted saves nothing', () async {
        final c = controller(config: rules);
        final saved = await savedWithError(c);
        await c.delete(saved);

        expect(await c.setCallCause(saved, saved.calls.first.id, QaIssueOrigin.app), isNull);
        expect(await repository.loadAll(), isEmpty);
      });
    });

    test('clear removes everything and nothing is left to undo', () async {
      final c = controller();
      final saved = (await c.save(await c.draft()))!;
      await c.delete(saved);
      await c.save(await c.draft());

      await c.clear();
      await c.undoDelete();

      expect(c.captures, isEmpty);
      expect(await repository.loadAll(), isEmpty);
    });
  });

  group('turned off while working', () {
    test('a read that ends after QaLens was turned off does nothing', () async {
      final slow = _SlowLoadRepository();
      repository = slow;
      final c = controller();

      final loading = c.load();
      c.dispose();
      slow.gate.complete();

      await expectLater(loading, completes);
    });

    test('a save that ends after QaLens was turned off does not throw', () async {
      final slow = _SlowRepository()..gate = Completer();
      repository = slow;
      final c = controller();

      final saving = c.save(await c.draft());
      c.dispose();
      slow.gate!.complete();

      await expectLater(saving, completes);
    });
  });

  group('load', () {
    test('a failed read is reported, not shown as an empty list, and a later load clears it', () async {
      final flaky = _FlakyRepository(1);
      await flaky.save(
        Capture(
          id: 'kept',
          createdAt: t0,
          route: const RouteInfo(path: '/ads'),
          environment: const CaptureEnvironment(buildMode: 'debug', layoutChecks: true, networkCapture: true),
        ),
      );
      final c = QaLensController(repository: flaky, config: const QaLensConfig(), route: () => RouteSnapshot.empty);
      var notified = 0;
      c.addListener(() => notified++);

      await c.load();
      expect(c.loadError, isA<FileSystemException>());
      expect(c.loaded, isTrue);
      expect(c.captures, isEmpty);
      expect(notified, 1);

      await c.load();
      expect(c.loadError, isNull);
      expect(c.captures.single.id, 'kept');
      expect(notified, 2);
    });

    test('a successful load has no error', () async {
      final c = controller();
      await c.load();
      expect(c.loadError, isNull);
    });
  });

  group('report From and To', () {
    const parties = ReportParties(
      from: ReportParty(name: 'Ramzi', department: 'QA'),
      to: ReportParty(name: 'Younes', department: 'Backend'),
    );

    test('are remembered for the next report', () async {
      final c = controller();
      expect(await c.lastReportParties(), isNull);

      await c.rememberReportParties(parties);

      expect(await controller().lastReportParties(), parties, reason: 'kept by the storage, not the controller');
    });

    test('storage that fails costs only the prefill, never the report', () async {
      repository = _NoSettingsRepository();
      final c = controller();

      await expectLater(c.rememberReportParties(parties), completes);
      expect(await c.lastReportParties(), isNull);
    });
  });

  test('a disabled controller ignores every action', () async {
    final c = QaLensController.disabled();
    final draft = await c.draft();

    expect(await c.save(draft), isNull);
    await c.load();
    await c.capture();
    expect(c.captures, isEmpty);
    expect(c.enabled, isFalse);
    await c.rememberReportParties(
      const ReportParties(
        from: ReportParty(name: 'a', department: 'QA'),
        to: ReportParty(name: 'b', department: 'QA'),
      ),
    );
    expect(await c.lastReportParties(), isNull);
  });
}
