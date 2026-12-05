import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:qa_lens/src/ui/l10n/qa_strings.dart';
import 'package:qa_lens/src/ui/markup/markup_page.dart';
import 'package:qa_lens/src/ui/theme/qa_lens_theme.dart';

/// A tall screenshot, so the editor shows it with bars at the sides: the
/// left half green, the right half blue. Encoded with package:image, not
/// with Flutter, so a PNG that Flutter wrote again never matches it by chance.
const imageWidth = 300;
const imageHeight = 900;
const green = [0, 160, 0];
const blue = [0, 0, 200];
const red = [0xDC, 0x26, 0x26];
const black = [0, 0, 0];

Uint8List screenshotPng() {
  final image = img.Image(width: imageWidth, height: imageHeight);
  img.fill(image, color: img.ColorRgb8(green[0], green[1], green[2]));
  img.fillRect(image, x1: 150, y1: 0, x2: imageWidth - 1, y2: imageHeight - 1, color: img.ColorRgb8(0, 0, 200));
  return img.encodePng(image);
}

/// The RGB of the pixel at ([x], [y]).
List<int> pixel(img.Image image, int x, int y) {
  final p = image.getPixel(x, y);
  return [p.r.toInt(), p.g.toInt(), p.b.toInt()];
}

img.Image decode(Uint8List png) => img.decodePng(png)!;

/// A phone: 400 × 800 logical pixels.
void usePhone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1200, 2400);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

/// An app with qa_lens's theme and strings, to push the editor on.
Widget editorApp(
  GlobalKey<NavigatorState> navigator, {
  Brightness brightness = Brightness.light,
  Locale locale = const Locale('en'),
}) => MaterialApp(
  navigatorKey: navigator,
  theme: QaLensTheme.of(brightness),
  locale: locale,
  supportedLocales: const [Locale('en'), Locale('ar')],
  localizationsDelegates: const [QaStrings.delegate, ...GlobalMaterialLocalizations.delegates],
  home: const Scaffold(),
);

/// Where image pixel [p] is on screen, worked out from where the image is
/// drawn, not from the editor's own mapping.
Offset onScreen(WidgetTester tester, Offset p) {
  final rect = tester.getRect(find.byKey(MarkupPage.imageKey));
  return rect.topLeft + p * (rect.width / imageWidth);
}

/// Drags a finger from image pixel [from] to [to].
Future<void> drawOn(WidgetTester tester, Offset from, Offset to) async {
  final a = onScreen(tester, from);
  final b = onScreen(tester, to);
  final gesture = await tester.startGesture(a);
  for (var i = 1; i <= 10; i++) {
    await gesture.moveTo(Offset.lerp(a, b, i / 10)!);
  }
  await gesture.up();
  await tester.pump();
}

/// Lets real async work (decoding, `toImage`, PNG encoding) finish, a frame
/// at a time, until [done] holds.
Future<void> waitUntil(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 100 && !done(); i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    // Fake time moves too, so a closing page finishes its transition.
    await tester.pump(const Duration(milliseconds: 20));
  }
  expect(done(), isTrue, reason: 'the async work finished');
  await tester.pumpAndSettle();
}

/// Taps a toolbar button by its tooltip or label.
Future<void> tapTool(WidgetTester tester, String name) async {
  final byTooltip = find.byTooltip(name);
  await tester.tap(byTooltip.evaluate().isNotEmpty ? byTooltip : find.text(name));
  await tester.pump();
}
