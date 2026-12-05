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
import 'package:qa_lens/src/ui/markup/markup_page.dart';
import 'package:qa_lens/src/ui/qa_lens_overlay.dart';

import 'markup_harness.dart';

/// Storage whose saves can be made to fail, like a full disk.
class _Repository extends MemoryCaptureRepository {
  bool failSave = false;

  @override
  Future<void> save(Capture capture, {Uint8List? screenshotPng}) {
    if (failSave) return Future.error(const FileSystemException('No space left on device'));
    return super.save(capture, screenshotPng: screenshotPng);
  }
}

void main() {
  late _Repository repository;
  late Uint8List original;

  setUp(() {
    repository = _Repository();
    original = screenshotPng();
    FabDock.session = const FabDock();
  });

  QaLensController controller({bool screenshot = true}) => QaLensController(
    repository: repository,
    config: const QaLensConfig(),
    route: () => RouteSnapshot.empty,
    screenshot: () async => screenshot ? original : null,
  );

  /// Opens the capture sheet, the way the floating button does.
  Future<QaLensController> openSheet(
    WidgetTester tester, {
    bool screenshot = true,
    Locale locale = const Locale('en'),
  }) async {
    usePhone(tester);
    final c = controller(screenshot: screenshot);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: QaLensOverlay(controller: c, back: QaLensBackDispatcher(), locale: locale),
      ),
    );
    unawaited(c.capture());
    await tester.pumpAndSettle();
    return c;
  }

  /// The bytes of the thumbnail the sheet shows.
  Uint8List thumbnail(WidgetTester tester) {
    final image = tester.widget<Image>(find.byWidgetPredicate((w) => w is Image && w.width == 56 && w.height == 100));
    return ((image.image as ResizeImage).imageProvider as MemoryImage).bytes;
  }

  Future<void> markUpWithHide(WidgetTester tester) async {
    await tester.tap(find.text('Mark up'));
    await tester.pumpAndSettle();
    await tapTool(tester, 'Hide');
    await drawOn(tester, const Offset(40, 200), const Offset(260, 500));
    await tester.tap(find.text('Done'));
    await waitUntil(tester, () => find.byType(MarkupPage).evaluate().isEmpty);
  }

  Future<void> unmount(WidgetTester tester) => tester.pumpWidget(const SizedBox());

  testWidgets('the sheet has a Mark up button that opens the editor on the screenshot', (tester) async {
    await openSheet(tester);

    final button = find.text('Mark up');
    expect(button, findsOneWidget);
    expect(tester.getSemantics(button), isSemantics(label: 'Mark up screenshot', isButton: true));
    final buttonSize = tester.getSize(find.ancestor(of: button, matching: find.byType(TextButton)));
    expect(buttonSize.height, greaterThanOrEqualTo(48));

    await tester.tap(button);
    await tester.pumpAndSettle();

    final page = tester.widget<MarkupPage>(find.byType(MarkupPage));
    expect(identical(page.png, original), isTrue);
    expect(find.text('Mark up screenshot'), findsOneWidget, reason: 'the editor title');
    expect(find.text('New capture'), findsNothing, reason: 'the editor is full screen, above the sheet');
    await unmount(tester);
  });

  testWidgets('with no screenshot there is no Mark up button', (tester) async {
    await openSheet(tester, screenshot: false);

    expect(find.text('New capture'), findsOneWidget);
    expect(find.text('Mark up'), findsNothing);
    await unmount(tester);
  });

  testWidgets('saving after a mark-up stores the marked-up image, and the thumbnail shows it', (tester) async {
    final c = await openSheet(tester);

    await markUpWithHide(tester);
    final shown = thumbnail(tester);
    expect(identical(shown, original), isFalse, reason: 'the thumbnail is the marked-up image');
    await tester.tap(find.text('Save capture'));
    await tester.pumpAndSettle();

    final saved = c.captures.single;
    expect(saved.hasScreenshot, isTrue);
    final stored = (await repository.screenshot(saved.id))!;
    expect(identical(stored, shown), isTrue);
    final out = decode(stored);
    expect([out.width, out.height], [imageWidth, imageHeight]);
    expect(pixel(out, 150, 350), black, reason: 'the hidden area is stored hidden');
    expect(pixel(out, 20, 350), green);
    await unmount(tester);
  });

  testWidgets('Cancel in the editor keeps the original, and the original is saved', (tester) async {
    final c = await openSheet(tester);

    await tester.tap(find.text('Mark up'));
    await tester.pumpAndSettle();
    await drawOn(tester, const Offset(50, 100), const Offset(250, 100));
    await tester.tap(find.byTooltip('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();

    expect(find.byType(MarkupPage), findsNothing);
    expect(identical(thumbnail(tester), original), isTrue);
    await tester.tap(find.text('Save capture'));
    await tester.pumpAndSettle();
    expect(identical(await repository.screenshot(c.captures.single.id), original), isTrue);
    await unmount(tester);
  });

  testWidgets('opening the editor again shows the earlier marks, and they can still be undone', (tester) async {
    final c = await openSheet(tester);
    await markUpWithHide(tester);

    await tester.tap(find.text('Mark up'));
    await tester.pumpAndSettle();
    final page = tester.widget<MarkupPage>(find.byType(MarkupPage));
    expect(identical(page.png, original), isTrue, reason: 'the editor starts from the unmarked screenshot');
    expect(page.marks, hasLength(1));
    await tapTool(tester, 'Undo');
    await tester.tap(find.text('Done'));
    await waitUntil(tester, () => find.byType(MarkupPage).evaluate().isEmpty);

    expect(identical(thumbnail(tester), original), isTrue);
    await tester.tap(find.text('Save capture'));
    await tester.pumpAndSettle();
    expect(identical(await repository.screenshot(c.captures.single.id), original), isTrue);
    await unmount(tester);
  });

  testWidgets('closing the sheet after a mark-up asks first', (tester) async {
    await openSheet(tester);
    await markUpWithHide(tester);

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    expect(find.text('Discard this capture?'), findsOneWidget);
    expect(find.text('Your mark-up on the screenshot will be lost.'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('when the save fails, the sheet comes back with the mark-up and a retry saves it', (tester) async {
    final c = await openSheet(tester);
    await markUpWithHide(tester);
    final marked = thumbnail(tester);
    repository.failSave = true;

    await tester.tap(find.text('Save capture'));
    await tester.pumpAndSettle();
    expect(find.text('New capture'), findsOneWidget);
    expect(identical(thumbnail(tester), marked), isTrue);

    repository.failSave = false;
    await tester.tap(find.text('Save capture'));
    await tester.pumpAndSettle();
    expect(identical(await repository.screenshot(c.captures.single.id), marked), isTrue);
    await unmount(tester);
  });

  testWidgets('in Arabic the button and the discard question are Arabic', (tester) async {
    await openSheet(tester, locale: const Locale('ar'));

    expect(find.text('تحرير'), findsOneWidget);
    expect(find.text('Mark up'), findsNothing);
    await tester.tap(find.text('تحرير'));
    await tester.pumpAndSettle();
    expect(find.text('تحرير لقطة الشاشة'), findsOneWidget);
    await tester.tap(find.text('إخفاء'));
    await tester.pump();
    await drawOn(tester, const Offset(40, 200), const Offset(260, 500));
    await tester.tap(find.text('تم'));
    await waitUntil(tester, () => find.byType(MarkupPage).evaluate().isEmpty);

    await tester.tap(find.byTooltip('إغلاق'));
    await tester.pumpAndSettle();
    expect(find.text('ستُفقد تعديلاتك على لقطة الشاشة.'), findsOneWidget);
    await unmount(tester);
  });
}
