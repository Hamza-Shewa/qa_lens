import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qa_lens/src/data/memory_capture_repository.dart';
import 'package:qa_lens/src/domain/capture.dart';
import 'package:qa_lens/src/qa_lens_config.dart';
import 'package:qa_lens/src/qa_lens_controller.dart';
import 'package:qa_lens/src/services/route_resolver.dart';
import 'package:qa_lens/src/ui/floating_button.dart';
import 'package:qa_lens/src/ui/qa_lens_overlay.dart';

/// Storage that fails on demand, like a full disk or a folder not ready yet.
class _BrokenRepository extends MemoryCaptureRepository {
  bool failSave = false;
  bool failLoad = false;

  @override
  Future<void> save(Capture capture, {Uint8List? screenshotPng}) {
    if (failSave) return Future.error(const FileSystemException('No space left on device'));
    return super.save(capture, screenshotPng: screenshotPng);
  }

  @override
  Future<List<Capture>> loadAll() {
    if (failLoad) return Future.error(const FileSystemException('Permission denied'));
    return super.loadAll();
  }
}

void main() {
  late _BrokenRepository repository;

  setUp(() {
    repository = _BrokenRepository();
    FabDock.session = const FabDock();
  });

  QaLensController controller({RouteSnapshot Function()? route}) =>
      QaLensController(repository: repository, config: const QaLensConfig(), route: route ?? () => RouteSnapshot.empty);

  Widget overlay(QaLensController c, {Locale locale = const Locale('en')}) => Directionality(
    textDirection: TextDirection.ltr,
    child: QaLensOverlay(controller: c, back: QaLensBackDispatcher(), locale: locale),
  );

  /// Unmounts, which also cancels the toast timer.
  Future<void> unmount(WidgetTester tester) => tester.pumpWidget(const SizedBox());

  group('when the screen cannot be captured', () {
    RouteSnapshot brokenRoute() => throw StateError('route walk failed');

    testWidgets('an error toast says so, and the button works again', (tester) async {
      final c = controller(route: brokenRoute);
      await tester.pumpWidget(overlay(c));

      unawaited(c.capture());
      await tester.pumpAndSettle();

      expect(find.text("Couldn't capture the screen. Try again."), findsOneWidget);
      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      expect(find.text('Capturing…'), findsNothing);
      expect(find.text('New capture'), findsNothing);
      expect(tester.widget<QaFloatingButton>(find.byType(QaFloatingButton)).busy, isFalse);
      await unmount(tester);
    });

    testWidgets('in Arabic the toast is Arabic and right to left', (tester) async {
      final c = controller(route: brokenRoute);
      await tester.pumpWidget(overlay(c, locale: const Locale('ar')));

      unawaited(c.capture());
      await tester.pumpAndSettle();

      final toast = find.text('تعذّر التقاط الشاشة. أعد المحاولة.');
      expect(toast, findsOneWidget);
      expect(Directionality.of(tester.element(toast)), TextDirection.rtl);
      await unmount(tester);
    });
  });

  group('when the capture cannot be saved', () {
    testWidgets('an error toast says so instead of "Capture saved"', (tester) async {
      repository.failSave = true;
      final c = controller();
      await tester.pumpWidget(overlay(c));
      unawaited(c.capture());
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Price shows 0');

      await tester.tap(find.text('Save capture'));
      await tester.pumpAndSettle();

      expect(find.text("Couldn't save the capture. The device may be low on storage."), findsOneWidget);
      expect(find.text('Capture saved'), findsNothing);
      expect(c.captures, isEmpty);
      await unmount(tester);
    });

    testWidgets('the sheet comes back with the note and blocker, and a retry saves them', (tester) async {
      repository.failSave = true;
      final c = controller();
      await tester.pumpWidget(overlay(c));
      unawaited(c.capture());
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Price shows 0');
      await tester.ensureVisible(find.byType(Switch));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save capture'));
      await tester.pumpAndSettle();

      expect(find.text('New capture'), findsOneWidget);
      expect(tester.widget<TextField>(find.byType(TextField).first).controller!.text, 'Price shows 0');
      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
      expect(c.captures, isEmpty);

      repository.failSave = false;
      await tester.tap(find.text('Save capture'));
      await tester.pumpAndSettle();

      expect(find.text('New capture'), findsNothing);
      expect(c.captures, hasLength(1));
      expect(c.captures.single.note, 'Price shows 0');
      expect(c.captures.single.blocker, isTrue);
      await unmount(tester);
    });

    testWidgets('in Arabic the toast is Arabic', (tester) async {
      repository.failSave = true;
      final c = controller();
      await tester.pumpWidget(overlay(c, locale: const Locale('ar')));
      unawaited(c.capture());
      await tester.pumpAndSettle();

      await tester.tap(find.text('حفظ اللقطة'));
      await tester.pumpAndSettle();

      expect(find.text('تعذّر حفظ اللقطة. قد تكون مساحة التخزين ممتلئة.'), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('a long error toast wraps on a narrow screen instead of overflowing', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      repository.failSave = true;
      final c = controller();
      await tester.pumpWidget(overlay(c));
      unawaited(c.capture());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save capture'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text("Couldn't save the capture. The device may be low on storage."), findsOneWidget);
      await unmount(tester);
    });
  });

  testWidgets('in Arabic a saved capture is confirmed in Arabic', (tester) async {
    final c = controller();
    await tester.pumpWidget(overlay(c, locale: const Locale('ar')));
    unawaited(c.capture());
    await tester.pumpAndSettle();

    await tester.tap(find.text('حفظ اللقطة'));
    await tester.pumpAndSettle();

    expect(find.text('حُفظت اللقطة'), findsOneWidget);
    expect(find.text('Capture saved'), findsNothing);
    expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
    await unmount(tester);
  });

  group('when the saved captures cannot be read', () {
    testWidgets('opening the list says they could not be loaded', (tester) async {
      repository.failLoad = true;
      final c = controller();
      await c.load();
      await tester.pumpWidget(overlay(c));

      unawaited(c.openCaptures());
      await tester.pumpAndSettle();

      expect(find.text("Couldn't load your saved captures"), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('opening the list tries again, and shows the captures once they can be read', (tester) async {
      await repository.save(
        Capture(
          id: 'kept',
          createdAt: DateTime(2026, 12, 4, 14, 38),
          route: const RouteInfo(path: '/ads'),
          environment: const CaptureEnvironment(buildMode: 'debug', layoutChecks: true, networkCapture: true),
          note: 'Price shows 0',
        ),
      );
      repository.failLoad = true;
      final c = controller();
      await c.load();
      repository.failLoad = false;
      await tester.pumpWidget(overlay(c));

      unawaited(c.openCaptures());
      await tester.pumpAndSettle();

      expect(find.text('Price shows 0'), findsOneWidget);
      expect(find.text("Couldn't load your saved captures"), findsNothing);
      expect(c.loadError, isNull);
      await unmount(tester);
    });

    testWidgets('in Arabic the toast is Arabic', (tester) async {
      repository.failLoad = true;
      final c = controller();
      await c.load();
      await tester.pumpWidget(overlay(c, locale: const Locale('ar')));

      unawaited(c.openCaptures());
      await tester.pumpAndSettle();

      expect(find.text('تعذّر تحميل اللقطات المحفوظة'), findsOneWidget);
      await unmount(tester);
    });
  });
}
