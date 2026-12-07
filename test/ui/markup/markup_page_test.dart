import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qa_lens/src/ui/markup/markup.dart';
import 'package:qa_lens/src/ui/markup/markup_page.dart';
import 'package:qa_lens/src/ui/theme/qa_colors.dart';

import 'markup_harness.dart';

void main() {
  late GlobalKey<NavigatorState> navigator;
  late Uint8List original;

  setUp(() {
    navigator = GlobalKey<NavigatorState>();
    original = screenshotPng();
  });

  /// Opens the editor on [original] and keeps what it pops with.
  Future<_Opened> start(
    WidgetTester tester, {
    Brightness brightness = Brightness.light,
    Locale locale = const Locale('en'),
  }) async {
    usePhone(tester);
    await tester.pumpWidget(editorApp(navigator, brightness: brightness, locale: locale));
    final opened = _Opened();
    unawaited(
      navigator.currentState!.push(markupRoute(original)).then((v) {
        opened
          ..value = v
          ..closed = true;
      }),
    );
    await tester.pumpAndSettle();
    return opened;
  }

  /// Taps [label] (Done) and waits for the marked-up PNG.
  Future<MarkupResult?> finish(WidgetTester tester, _Opened opened, {String label = 'Done'}) async {
    await tester.tap(find.text(label));
    await waitUntil(tester, () => opened.closed);
    return opened.value;
  }

  testWidgets('the editor shows the screenshot letterboxed, with the tools and Pen and red picked', (tester) async {
    await start(tester);

    final image = tester.widget<Image>(
      find.descendant(of: find.byKey(MarkupPage.imageKey), matching: find.byType(Image)),
    );
    expect(identical((image.image as MemoryImage).bytes, original), isTrue);
    final rect = tester.getRect(find.byKey(MarkupPage.imageKey));
    expect(rect.width / rect.height, closeTo(imageWidth / imageHeight, 0.01), reason: 'the shape is kept');
    expect(rect.left, greaterThan(16), reason: 'a tall image has bars at the sides');
    for (final label in ['Pen', 'Box', 'Arrow', 'Hide']) {
      expect(find.text(label), findsOneWidget);
    }
    for (final tooltip in ['Cancel', 'Undo', 'Clear all marks', 'Red', 'Yellow', 'Blue', 'Black']) {
      expect(find.byTooltip(tooltip), findsOneWidget);
    }
    expect(
      tester.getSemantics(find.text('Pen')),
      isSemantics(label: 'Pen', isSelected: true, isButton: true, isInMutuallyExclusiveGroup: true, hasTapAction: true),
    );
    expect(tester.getSemantics(find.text('Box')), isSemantics(label: 'Box', isSelected: false));
    expect(tester.getSemantics(find.byTooltip('Red')), isSemantics(tooltip: 'Red', isSelected: true));
    expect(tester.getSemantics(find.byTooltip('Blue')), isSemantics(tooltip: 'Blue', isSelected: false));
    // Its own boundary, right around it: the route and Scaffold have others.
    Element? parent;
    tester.element(find.byKey(MarkupPage.imageKey)).visitAncestorElements((e) {
      parent = e;
      return false;
    });
    expect(parent?.widget, isA<RepaintBoundary>(), reason: 'the canvas repaints on its own');
  });

  testWidgets('every toolbar control is at least 48 dp', (tester) async {
    await start(tester);

    for (final f in [
      find.byTooltip('Cancel'),
      find.byTooltip('Undo'),
      find.byTooltip('Clear all marks'),
      find.byTooltip('Red'),
      find.byTooltip('Black'),
      find.widgetWithText(FilledButton, 'Done'),
    ]) {
      final size = tester.getSize(f);
      expect(size.width, greaterThanOrEqualTo(48), reason: '$f');
      expect(size.height, greaterThanOrEqualTo(48), reason: '$f');
    }
    final pen = tester.getSize(find.ancestor(of: find.text('Pen'), matching: find.byType(InkWell)));
    expect(pen.height, greaterThanOrEqualTo(48));
  });

  testWidgets('a pen stroke and Done give a new PNG the size of the original, with the stroke in red', (tester) async {
    final result = await start(tester);

    await drawOn(tester, const Offset(50, 100), const Offset(250, 100));
    final value = await finish(tester, result);

    expect(value, isNotNull);
    expect(value!.marks, hasLength(1));
    expect(value.png, isNot(equals(original)));
    final out = decode(value.png);
    expect([out.width, out.height], [imageWidth, imageHeight]);
    expect(pixel(out, 150, 100), red, reason: 'on the stroke');
    expect(pixel(out, 100, 400), green, reason: 'away from the stroke, the screenshot is unchanged');
    expect(pixel(out, 200, 400), blue);
  });

  testWidgets('a Hide box makes the pixels under it solid black, and only those', (tester) async {
    final result = await start(tester);

    await tapTool(tester, 'Hide');
    expect(find.text('Covers the area with a solid black box. The pixels under it are not kept.'), findsOneWidget);
    expect(find.byTooltip('Red'), findsNothing, reason: 'Hide is always black, so no colours are offered');
    await drawOn(tester, const Offset(40, 200), const Offset(260, 500));
    final value = await finish(tester, result);

    final out = decode(value!.png);
    for (final p in [const Offset(41, 201), const Offset(150, 350), const Offset(100, 300), const Offset(259, 499)]) {
      expect(pixel(out, p.dx.toInt(), p.dy.toInt()), black, reason: 'inside the box at $p');
    }
    expect(pixel(out, 20, 350), green, reason: 'left of the box');
    expect(pixel(out, 280, 350), blue, reason: 'right of the box');
    expect(pixel(out, 100, 150), green, reason: 'above the box');
    expect(pixel(out, 100, 600), green, reason: 'below the box');
  });

  testWidgets('Undo removes the last mark only', (tester) async {
    final result = await start(tester);
    expect(tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.undo_outlined)).onPressed, isNull);

    await drawOn(tester, const Offset(50, 100), const Offset(250, 100));
    await tapTool(tester, 'Hide');
    await drawOn(tester, const Offset(40, 200), const Offset(260, 500));
    await tapTool(tester, 'Undo');
    final value = await finish(tester, result);

    expect(value!.marks.single.tool, MarkupTool.pen);
    final out = decode(value.png);
    expect(pixel(out, 150, 100), red, reason: 'the first mark stays');
    expect(pixel(out, 100, 350), green, reason: 'the Hide box is gone');
  });

  testWidgets('after Clear, Done returns the original bytes, the very same object', (tester) async {
    final result = await start(tester);

    await drawOn(tester, const Offset(50, 100), const Offset(250, 100));
    await tapTool(tester, 'Clear all marks');
    expect(
      tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.undo_outlined)).onPressed,
      isNotNull,
      reason: 'Clear can be undone',
    );
    final value = await finish(tester, result);

    expect(value!.marks, isEmpty);
    expect(identical(value.png, original), isTrue);
  });

  testWidgets('Cancel with no marks closes at once and returns nothing', (tester) async {
    final result = await start(tester);

    await tester.tap(find.byTooltip('Cancel'));
    await tester.pumpAndSettle();

    expect(find.text('Discard your mark-up?'), findsNothing);
    expect(result.closed, isTrue);
    expect(result.value, isNull);
  });

  testWidgets('Cancel with marks asks first; Discard returns nothing', (tester) async {
    final result = await start(tester);
    await drawOn(tester, const Offset(50, 100), const Offset(250, 100));

    await tester.tap(find.byTooltip('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Discard your mark-up?'), findsOneWidget);
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();

    expect(result.closed, isTrue);
    expect(result.value, isNull);
    expect(find.byType(MarkupPage), findsNothing);
  });

  testWidgets('back with marks asks first; Keep editing keeps the marks, Discard closes', (tester) async {
    final result = await start(tester);
    await drawOn(tester, const Offset(50, 100), const Offset(250, 100));

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Discard your mark-up?'), findsOneWidget);
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();

    expect(find.byType(MarkupPage), findsOneWidget);
    expect(result.closed, isFalse);
    expect(
      tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.layers_clear_outlined)).onPressed,
      isNotNull,
      reason: 'the mark is still there',
    );

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(result.closed, isTrue);
    expect(result.value, isNull);
  });

  testWidgets('back with no marks closes without asking', (tester) async {
    final result = await start(tester);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.text('Discard your mark-up?'), findsNothing);
    expect(result.closed, isTrue);
  });

  testWidgets('in Arabic the strings are Arabic and the toolbar mirrors, but the image does not', (tester) async {
    final result = await start(tester, locale: const Locale('ar'));

    expect(find.text('تحرير لقطة الشاشة'), findsOneWidget);
    for (final label in ['قلم', 'مربع', 'سهم', 'إخفاء', 'تم']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.text('Pen'), findsNothing);
    expect(
      tester.getCenter(find.text('قلم')).dx,
      greaterThan(tester.getCenter(find.text('إخفاء')).dx),
      reason: 'Pen comes first, on the right',
    );
    expect(
      tester.getCenter(find.byTooltip('أحمر')).dx,
      greaterThan(tester.getCenter(find.byTooltip('أسود')).dx),
      reason: 'the colours mirror too',
    );
    expect(Directionality.of(tester.element(find.byKey(MarkupPage.imageKey))), TextDirection.ltr);

    // A Hide box on the left of the screen covers the left of the image.
    await tester.tap(find.text('إخفاء'));
    await tester.pump();
    await drawOn(tester, const Offset(20, 200), const Offset(120, 400));
    final value = await finish(tester, result, label: 'تم');

    final out = decode(value!.png);
    expect(pixel(out, 70, 300), black);
    expect(pixel(out, 230, 300), blue, reason: 'the right of the image is untouched');
  });

  testWidgets('in Arabic, Cancel with marks asks in Arabic', (tester) async {
    await start(tester, locale: const Locale('ar'));
    await drawOn(tester, const Offset(50, 100), const Offset(250, 100));

    await tester.tap(find.byTooltip('إلغاء'));
    await tester.pumpAndSettle();

    expect(find.text('تجاهل التعديلات على الصورة؟'), findsOneWidget);
    expect(find.text('ستبقى لقطة الشاشة كما كانت.'), findsOneWidget);
  });

  for (final brightness in Brightness.values) {
    testWidgets('renders in ${brightness.name} mode with that theme\'s tokens', (tester) async {
      await start(tester, brightness: brightness);
      final colors = brightness == Brightness.dark ? QaColors.dark : QaColors.light;

      expect(tester.takeException(), isNull);
      final scaffold = tester.widget<Scaffold>(
        find.descendant(of: find.byType(MarkupPage), matching: find.byType(Scaffold)),
      );
      expect(Theme.of(tester.element(find.byWidget(scaffold))).scaffoldBackgroundColor, colors.surface);
      final canvasBackground = tester.widget<ColoredBox>(
        find.ancestor(of: find.byKey(MarkupPage.imageKey), matching: find.byType(ColoredBox)).first,
      );
      expect(canvasBackground.color, colors.sunken);
      final selectedTool = tester.widget<Material>(
        find.ancestor(of: find.text('Pen'), matching: find.byType(Material)).first,
      );
      expect(selectedTool.color, colors.accentTint);
      final otherTool = tester.widget<Material>(
        find.ancestor(of: find.text('Box'), matching: find.byType(Material)).first,
      );
      expect(otherTool.color, isNot(colors.accentTint));
    });
  }
}

class _Opened {
  MarkupResult? value;
  bool closed = false;
}
