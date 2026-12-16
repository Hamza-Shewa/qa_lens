import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qa_lens/src/data/memory_capture_repository.dart';
import 'package:qa_lens/src/qa_lens_config.dart';
import 'package:qa_lens/src/qa_lens_controller.dart';
import 'package:qa_lens/src/services/route_resolver.dart';
import 'package:qa_lens/src/ui/floating_button.dart';
import 'package:qa_lens/src/ui/qa_lens_overlay.dart';

/// The capture sheet lives in qa_lens's own navigator, beside the app rather
/// than inside its `MaterialApp`, so it gets none of the app's text editing
/// shortcuts. Android keyboards send backspace in English as a key event:
/// without the shortcuts it was dropped, and only Arabic, which keyboards
/// delete through the text input connection, could be deleted.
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

  Future<void> openSheet(WidgetTester tester, String locale) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: QaLensOverlay(controller: controller, back: QaLensBackDispatcher(), locale: Locale(locale)),
      ),
    );
    unawaited(controller.capture());
    await tester.pumpAndSettle();
  }

  String note(WidgetTester tester) => tester.widget<TextField>(find.byType(TextField).first).controller!.text;

  for (final (locale, typed) in [('en', 'Abc'), ('ar', 'Abc'), ('ar', 'نص'), ('en', 'نص')]) {
    testWidgets('in "$locale", the backspace key deletes the last letter of "$typed"', (tester) async {
      await openSheet(tester, locale);
      await tester.enterText(find.byType(TextField).first, typed);
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pump();

      expect(note(tester), typed.substring(0, typed.length - 1));
    });
  }

  testWidgets('arrow keys, forward delete and select all work in the note', (tester) async {
    await openSheet(tester, 'en');
    await tester.enterText(find.byType(TextField).first, 'Abc');
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pump();
    expect(note(tester), 'Ab');

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pump();
    expect(note(tester), isEmpty);
  });
}
