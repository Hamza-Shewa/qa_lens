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
import 'package:qa_lens/src/ui/captures_page.dart';
import 'package:qa_lens/src/ui/floating_button.dart';
import 'package:qa_lens/src/ui/markup/markup_page.dart';
import 'package:qa_lens/src/ui/qa_lens_overlay.dart';

import 'markup/markup_harness.dart';

class _Repository extends MemoryCaptureRepository {
  bool failSave = false;

  @override
  Future<void> save(Capture capture, {Uint8List? screenshotPng}) {
    if (failSave) return Future.error(const FileSystemException('No space left on device'));
    return super.save(capture, screenshotPng: screenshotPng);
  }
}

CaptureDraft draft(String id, int minute, {Uint8List? png}) => CaptureDraft(
  id: id,
  createdAt: DateTime(2026, 12, 7, 10, minute),
  route: RouteInfo(path: '/$id'),
  environment: const CaptureEnvironment(buildMode: 'debug', layoutChecks: true, networkCapture: true),
  screenshotPng: png,
);

void main() {
  late _Repository repository;
  late QaLensController controller;

  setUp(() {
    FabDock.session = const FabDock();
    repository = _Repository();
    controller = QaLensController(
      repository: repository,
      config: const QaLensConfig(),
      route: () => RouteSnapshot.empty,
    );
  });

  Future<Capture> stored(String id) async => (await repository.loadAll()).singleWhere((c) => c.id == id);

  Future<void> unmount(WidgetTester tester) => tester.pumpWidget(const SizedBox());

  /// Saves an older capture "login" and a newer one "home", then opens the
  /// detail page of "login".
  Future<void> openDetail(WidgetTester tester, {String locale = 'en', Uint8List? png}) async {
    usePhone(tester);
    await controller.load();
    await controller.save(draft('login', 0, png: png), note: 'Price shows 0');
    await controller.save(draft('home', 1), note: 'Home is slow');
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: QaLensOverlay(controller: controller, back: QaLensBackDispatcher(), locale: Locale(locale)),
      ),
    );
    unawaited(controller.openCaptures());
    await tester.pumpAndSettle();
    await tester.tap(find.text('/login'));
    await tester.pumpAndSettle();
  }

  Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  String typed(WidgetTester tester) => tester.widget<TextField>(find.byType(TextField).first).controller!.text;

  testWidgets('the sheet opens with what was saved, and saving changes it in place', (tester) async {
    await openDetail(tester);
    await tapAndSettle(tester, find.byTooltip('Edit capture'));

    expect(find.text('Edit capture'), findsOneWidget);
    expect(find.text('New capture'), findsNothing);
    expect(find.byTooltip('Open captures'), findsNothing);
    expect(typed(tester), 'Price shows 0');
    expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);

    await tester.enterText(find.byType(TextField).first, 'Price shows -1');
    await tapAndSettle(tester, find.byType(Switch));
    await tapAndSettle(tester, find.text('Save changes'));

    expect(find.text('Changes saved'), findsOneWidget);
    expect(find.text('Price shows -1'), findsOneWidget);
    expect(find.text('Price shows 0'), findsNothing);
    final login = await stored('login');
    expect((login.note, login.blocker), ('Price shows -1', true));
    expect([for (final c in controller.captures) c.id], ['home', 'login']);
    await unmount(tester);
  });

  testWidgets('clearing the note removes it', (tester) async {
    await openDetail(tester);
    await tapAndSettle(tester, find.byTooltip('Edit capture'));

    await tester.enterText(find.byType(TextField).first, '  ');
    await tapAndSettle(tester, find.text('Save changes'));

    expect((await stored('login')).note, isNull);
    expect(find.text('No note'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('leaving with nothing changed asks nothing', (tester) async {
    await openDetail(tester);
    await tapAndSettle(tester, find.byTooltip('Edit capture'));

    await tapAndSettle(tester, find.text('Cancel'));

    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(TextField), findsNothing);
    expect(find.byTooltip('Edit capture'), findsOneWidget);
    await unmount(tester);
  });

  for (final (name, change) in <(String, Future<void> Function(WidgetTester))>[
    ('the note', (tester) => tester.enterText(find.byType(TextField).first, 'Other')),
    ('a removed note', (tester) => tester.enterText(find.byType(TextField).first, '')),
    ('the blocker flag', (tester) => tester.tap(find.byType(Switch))),
  ]) {
    testWidgets('leaving after changing $name asks first, and discarding keeps what was saved', (tester) async {
      await openDetail(tester);
      await tapAndSettle(tester, find.byTooltip('Edit capture'));
      await change(tester);
      await tester.pumpAndSettle();

      await tapAndSettle(tester, find.byTooltip('Close'));
      expect(find.text('Discard changes?'), findsOneWidget);
      expect(find.text('Your changes to this capture will be lost.'), findsOneWidget);
      await tapAndSettle(tester, find.text('Discard'));

      expect(find.byType(TextField), findsNothing);
      final login = await stored('login');
      expect((login.note, login.blocker), ('Price shows 0', false));
      await unmount(tester);
    });
  }

  testWidgets('when saving fails the sheet comes back with the changes, and a retry saves them', (tester) async {
    await openDetail(tester);
    await tapAndSettle(tester, find.byTooltip('Edit capture'));
    await tester.enterText(find.byType(TextField).first, 'Price shows -1');
    repository.failSave = true;

    await tapAndSettle(tester, find.text('Save changes'));

    expect(find.text("Couldn't save the capture. The device may be low on storage."), findsOneWidget);
    expect(find.text('Changes saved'), findsNothing);
    expect(typed(tester), 'Price shows -1');
    expect((await stored('login')).note, 'Price shows 0');
    // Still unsaved, so leaving still asks.
    await tapAndSettle(tester, find.byTooltip('Close'));
    await tapAndSettle(tester, find.text('Keep editing'));

    repository.failSave = false;
    await tapAndSettle(tester, find.text('Save changes'));
    expect((await stored('login')).note, 'Price shows -1');
    await unmount(tester);
  });

  testWidgets('marking up a saved screenshot replaces it, and the page shows the new one', (tester) async {
    final original = screenshotPng();
    await openDetail(tester, png: original);
    await tapAndSettle(tester, find.byTooltip('Edit capture'));

    await tapAndSettle(tester, find.text('Mark up'));
    await tapTool(tester, 'Hide');
    await drawOn(tester, const Offset(50, 100), const Offset(250, 300));
    await tester.tap(find.text('Done'));
    await waitUntil(tester, () => find.byType(MarkupPage).evaluate().isEmpty);
    await tapAndSettle(tester, find.text('Save changes'));

    final saved = (await repository.screenshot('login'))!;
    expect(pixel(decode(saved), 100, 200), black);
    expect(pixel(decode(saved), 100, 600), green);
    final onPage = tester.widget<Image>(find.byType(Image).last).image as ResizeImage;
    expect((onPage.imageProvider as MemoryImage).bytes, saved);
    await unmount(tester);
  });

  testWidgets('deleting after an edit and undoing brings back the edited capture', (tester) async {
    await openDetail(tester);
    await tapAndSettle(tester, find.byTooltip('Edit capture'));
    await tester.enterText(find.byType(TextField).first, 'Price shows -1');
    await tapAndSettle(tester, find.text('Save changes'));

    await tapAndSettle(tester, find.byTooltip('Delete capture'));
    expect([for (final c in controller.captures) c.id], ['home']);
    await tapAndSettle(tester, find.text('Undo'));

    expect((await stored('login')).note, 'Price shows -1');
    await unmount(tester);
  });

  testWidgets('in Arabic the editor is Arabic and right to left', (tester) async {
    await openDetail(tester, locale: 'ar');
    await tapAndSettle(tester, find.byTooltip('تعديل اللقطة'));

    expect(find.text('تعديل اللقطة'), findsOneWidget);
    expect(find.text('حفظ التغييرات'), findsOneWidget);
    expect(Directionality.of(tester.element(find.text('حفظ التغييرات'))), TextDirection.rtl);
    // The English note inside it still reads left to right.
    expect(
      tester
          .state<EditableTextState>(
            find.descendant(of: find.byType(TextField).first, matching: find.byType(EditableText)),
          )
          .renderEditable
          .textDirection,
      TextDirection.ltr,
    );
    await unmount(tester);
  });

  testWidgets('the list keeps one screenshot per capture, however often it is edited', (tester) async {
    await openDetail(tester, png: Uint8List.fromList([1, 2, 3]));
    for (var i = 0; i < 3; i++) {
      await controller.update(controller.captures.last, note: 'Edit $i', responsible: const [], blocker: false);
      await tester.pumpAndSettle();
    }

    final list = tester.state(find.byType(CapturesPage, skipOffstage: false)) as dynamic;
    expect(list.debugThumbnailCount, 2);
    await unmount(tester);
  });
}
