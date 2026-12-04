import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qa_lens/src/ui/theme/qa_colors.dart';
import 'package:qa_lens/src/ui/theme/qa_lens_theme.dart';

/// WCAG 2.x contrast ratio.
double contrast(Color a, Color b) {
  double lum(Color c) {
    double ch(double v) => v <= 0.04045 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
    return 0.2126 * ch(c.r) + 0.7152 * ch(c.g) + 0.0722 * ch(c.b);
  }

  final (l1, l2) = (lum(a), lum(b));
  return (math.max(l1, l2) + 0.05) / (math.min(l1, l2) + 0.05);
}

void main() {
  for (final (name, c) in [('light', QaColors.light), ('dark', QaColors.dark)]) {
    group('$name tokens meet the contrast the design promises', () {
      final text = {
        'text on card': (c.text, c.card),
        'text on surface': (c.text, c.surface),
        'muted on card': (c.muted, c.card),
        'muted on surface': (c.muted, c.surface),
        'accent on card': (c.accent, c.card),
        'onAccent on accent': (c.onAccent, c.accent),
        'onBlocker on blockerFill': (c.onBlocker, c.blockerFill),
        'blockerText on card': (c.blockerText, c.card),
        'blockerText on blockerTint': (c.blockerText, c.blockerTint),
        '2xx on tint': (c.status2xx, c.status2xxTint),
        '3xx on tint': (c.status3xx, c.status3xxTint),
        '4xx on tint': (c.status4xx, c.status4xxTint),
        '5xx on tint': (c.status5xx, c.status5xxTint),
        '4xx on card': (c.status4xx, c.card),
        'onInverse on inverse': (c.onInverse, c.inverse),
        'inverseAction on inverse': (c.inverseAction, c.inverse),
        'text on accentTint': (c.text, c.accentTint),
        'muted on accentTint': (c.muted, c.accentTint),
      };
      for (final MapEntry(key: pair, value: (fg, bg)) in text.entries) {
        test('$pair ≥ 4.5', () => expect(contrast(fg, bg), greaterThanOrEqualTo(4.5)));
      }
      final nonText = {
        'control on card': (c.control, c.card),
        'focus on surface': (c.focus, c.surface),
        '4xx outline on surface': (c.status4xx, c.surface),
        'accent radio on accentTint': (c.accent, c.accentTint),
      };
      for (final MapEntry(key: pair, value: (fg, bg)) in nonText.entries) {
        test('$pair ≥ 3', () => expect(contrast(fg, bg), greaterThanOrEqualTo(3)));
      }
    });
  }

  test('status colours follow the code class, and a call with no status is an error', () {
    const c = QaColors.light;
    expect(c.status(204).text, c.status2xx);
    expect(c.status(304).text, c.status3xx);
    expect(c.status(404).text, c.status4xx);
    expect(c.status(503).text, c.status5xx);
    expect(c.status(null).text, c.status5xx);
  });

  test('the theme follows the brightness and carries the matching tokens', () {
    expect(QaLensTheme.of(Brightness.dark).extension<QaColors>(), same(QaColors.dark));
    expect(QaLensTheme.of(Brightness.light).extension<QaColors>(), same(QaColors.light));
    expect(QaLensTheme.of(Brightness.dark).colorScheme.primary, QaColors.dark.accent);
  });

  test('text uses the bundled fonts, with Arabic as the fallback', () {
    final body = QaLensTheme.of(Brightness.light).textTheme.bodyLarge!;
    expect(body.fontFamily, 'packages/qa_lens/IBMPlexSans');
    expect(body.fontFamilyFallback, ['packages/qa_lens/IBMPlexSansArabic']);
    expect(body.fontSize, 16, reason: 'inputs are at least 16');
  });

  testWidgets('buttons are at least 48 dp tall and mono text uses JetBrains Mono', (tester) async {
    late TextStyle mono;
    await tester.pumpWidget(
      MaterialApp(
        theme: QaLensTheme.of(Brightness.light),
        home: Builder(
          builder: (context) {
            mono = QaLensTheme.monoStyle(context, size: 12);
            return Column(
              children: [
                FilledButton(onPressed: () {}, child: const Text('Save')),
                TextButton(onPressed: () {}, child: const Text('Undo')),
                IconButton(onPressed: () {}, icon: const Icon(Icons.close)),
              ],
            );
          },
        ),
      ),
    );
    for (final finder in [find.byType(FilledButton), find.byType(TextButton), find.byType(IconButton)]) {
      expect(tester.getSize(finder).height, greaterThanOrEqualTo(48));
    }
    expect(tester.getSize(find.byType(IconButton)).width, greaterThanOrEqualTo(48));
    expect(mono.fontFamily, 'packages/qa_lens/JetBrainsMono');
    expect(mono.color, QaColors.light.text);
  });
}
