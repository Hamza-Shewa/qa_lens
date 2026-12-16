import 'dart:async';

import 'package:flutter/rendering.dart' show RenderEditable;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qa_lens/src/data/memory_capture_repository.dart';
import 'package:qa_lens/src/qa_lens_config.dart';
import 'package:qa_lens/src/qa_lens_controller.dart';
import 'package:qa_lens/src/services/route_resolver.dart';
import 'package:qa_lens/src/ui/floating_button.dart';
import 'package:qa_lens/src/ui/qa_lens_overlay.dart';

const english = 'Login button fails.';
const arabic = 'الزر لا يعمل.';

void main() {
  late QaLensController controller;

  setUp(() {
    FabDock.session = const FabDock();
    controller = QaLensController(
      repository: MemoryCaptureRepository(),
      config: const QaLensConfig(),
      route: () => RouteSnapshot.empty,
    );
  });

  Future<void> pumpOverlay(WidgetTester tester, String locale) => tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: QaLensOverlay(controller: controller, back: QaLensBackDispatcher(), locale: Locale(locale)),
    ),
  );

  Future<void> unmount(WidgetTester tester) => tester.pumpWidget(const SizedBox());

  RenderEditable editable(WidgetTester tester) =>
      tester.state<EditableTextState>(find.byType(EditableText).first).renderEditable;

  /// The direction the field lays out what was typed in.
  TextDirection fieldDirection(WidgetTester tester) => editable(tester).textDirection;

  double caretX(WidgetTester tester, int offset) =>
      editable(tester).getLocalRectForCaret(TextPosition(offset: offset)).left;

  for (final (locale, note, direction) in [
    ('ar', english, TextDirection.ltr),
    ('en', arabic, TextDirection.rtl),
    ('ar', arabic, TextDirection.rtl),
    ('en', english, TextDirection.ltr),
    // Digits and punctuation do not decide; the first letter does.
    ('en', '500: $arabic', TextDirection.rtl),
    ('ar', '(2) $english', TextDirection.ltr),
  ]) {
    testWidgets('in "$locale", the field reads "$note" ${direction.name}', (tester) async {
      await pumpOverlay(tester, locale);
      unawaited(controller.capture());
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, note);
      await tester.pumpAndSettle();

      expect(fieldDirection(tester), direction);
      await unmount(tester);
    });
  }

  // Deleting a word leaves the space before it. In a field that runs the
  // wrong way that space, and the cursor with it, jumps to the far end.
  for (final (locale, word, forwards) in [('ar', 'Login', 1), ('en', 'الزر', -1)]) {
    testWidgets('in "$locale", the cursor stays next to "$word" after the following word is deleted', (tester) async {
      await pumpOverlay(tester, locale);
      unawaited(controller.capture());
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, '$word ');
      await tester.pumpAndSettle();

      final afterSpace = caretX(tester, word.length + 1);
      final afterWord = caretX(tester, word.length);
      expect((afterSpace - afterWord) * forwards, inExclusiveRange(0, 20));
      await unmount(tester);
    });
  }

  testWidgets('with no letter typed, the field follows the screen language', (tester) async {
    await pumpOverlay(tester, 'ar');
    unawaited(controller.capture());
    await tester.pumpAndSettle();
    expect(fieldDirection(tester), TextDirection.rtl);

    await tester.enterText(find.byType(TextField).first, english);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '123');
    await tester.pumpAndSettle();

    expect(fieldDirection(tester), TextDirection.rtl);
    await unmount(tester);
  });

  testWidgets('a saved English note reads left to right in the Arabic list and detail page', (tester) async {
    await pumpOverlay(tester, 'ar');
    unawaited(controller.capture());
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, english);
    await tester.tap(find.text('حفظ اللقطة'));
    await tester.pumpAndSettle();

    unawaited(controller.openCaptures());
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.text(english)).textDirection, TextDirection.ltr);

    await tester.tap(find.text(english));
    await tester.pumpAndSettle();
    expect(tester.widget<SelectableText>(find.byType(SelectableText)).textDirection, TextDirection.ltr);
    await unmount(tester);
  });
}
