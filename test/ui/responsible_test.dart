import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qa_lens/src/data/memory_capture_repository.dart';
import 'package:qa_lens/src/domain/capture.dart';
import 'package:qa_lens/src/qa_lens_config.dart';
import 'package:qa_lens/src/qa_lens_controller.dart';
import 'package:qa_lens/src/services/route_resolver.dart';
import 'package:qa_lens/src/ui/floating_button.dart';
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

void main() {
  late _Repository repository;
  late QaLensController controller;
  late QaLensBackDispatcher back;

  setUp(() {
    FabDock.session = const FabDock();
    repository = _Repository();
    back = QaLensBackDispatcher();
    controller = QaLensController(
      repository: repository,
      config: const QaLensConfig(),
      route: () => const RouteSnapshot(RouteInfo(path: '/home'), null),
    );
  });

  Finder field([String label = 'Responsible']) => find.widgetWithText(TextField, label);
  String typed(WidgetTester tester, [String label = 'Responsible']) =>
      tester.widget<TextField>(field(label)).controller!.text;
  Finder arrow([String tooltip = 'Choose a department']) => find.byTooltip(tooltip);

  Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> openSheet(WidgetTester tester, {String locale = 'en'}) async {
    usePhone(tester);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: QaLensOverlay(controller: controller, back: back, locale: Locale(locale)),
      ),
    );
    unawaited(controller.capture());
    await tester.pumpAndSettle();
  }

  /// The departments in the open menu, top to bottom.
  List<String?> offered(WidgetTester tester) => [
    for (final item in tester.widgetList<PopupMenuItem<String>>(find.byType(PopupMenuItem<String>))) item.value,
  ];

  Future<void> unmount(WidgetTester tester) => tester.pumpWidget(const SizedBox());

  testWidgets('it is Unknown until a department is named, and that is not saved as a department', (tester) async {
    await openSheet(tester);
    expect(typed(tester), 'Unknown');

    await tapAndSettle(tester, find.text('Save capture'));

    expect(controller.captures.single.responsible, isNull);
    expect(controller.departments, QaLensConfig.defaultReportDepartments);
    unawaited(controller.openCaptures());
    await tester.pumpAndSettle();
    expect(find.text('Responsible: \u2068Unknown\u2069'), findsOneWidget);
    await unmount(tester);
  });

  for (final text in ['', 'unknown ', 'غير معروف']) {
    testWidgets('"$text" is saved as unknown', (tester) async {
      await openSheet(tester);
      await tester.enterText(field(), text);
      await tapAndSettle(tester, find.text('Save capture'));

      expect(controller.captures.single.responsible, isNull);
      await unmount(tester);
    });
  }

  testWidgets('a tap selects Unknown so typing replaces it, but not a department already named', (tester) async {
    await openSheet(tester);
    TextSelection selection() => tester.widget<TextField>(field()).controller!.selection;

    await tapAndSettle(tester, field());
    expect(selection(), const TextSelection(baseOffset: 0, extentOffset: 'Unknown'.length));

    await tester.enterText(field(), 'Backend');
    await tester.pumpAndSettle(const Duration(seconds: 1));
    await tapAndSettle(tester, field());
    expect(selection().isCollapsed, isTrue);
    await unmount(tester);
  });

  testWidgets('a screen reader opening the field selects Unknown too, so typing replaces it', (tester) async {
    final semantics = tester.ensureSemantics();
    await openSheet(tester);
    await tester.ensureVisible(field());
    await tester.pumpAndSettle();

    // Activates the field the way TalkBack and VoiceOver do: no pointer.
    final node = tester.getSemantics(find.descendant(of: field(), matching: find.byType(EditableText)));
    node.owner!.performAction(node.id, SemanticsAction.tap);
    await tester.pumpAndSettle();

    expect(
      tester.widget<TextField>(field()).controller!.selection,
      const TextSelection(baseOffset: 0, extentOffset: 'Unknown'.length),
    );
    semantics.dispose();
    await unmount(tester);
  });

  testWidgets('a name is cut at 40 characters', (tester) async {
    await openSheet(tester);
    await tester.enterText(field(), 'a' * 41);
    expect(typed(tester), 'a' * 40);
    await unmount(tester);
  });

  testWidgets('closing a new capture asks before dropping a typed department, not a picked one', (tester) async {
    await openSheet(tester);
    await tester.enterText(field(), 'Core Banking');
    await tapAndSettle(tester, find.byTooltip('Close'));
    expect(find.text('Discard this capture?'), findsOneWidget);
    expect(find.text('What you entered for this capture will be lost.'), findsOneWidget);
    await tapAndSettle(tester, find.text('Keep editing'));
    expect(typed(tester), 'Core Banking');

    await tapAndSettle(tester, arrow());
    await tapAndSettle(tester, find.text('Backend'));
    await tapAndSettle(tester, find.byTooltip('Close'));
    expect(find.text('Discard this capture?'), findsNothing);
    expect(find.text('New capture'), findsNothing);
    await unmount(tester);
  });

  testWidgets("a department is picked from the app's list, and the menu marks it", (tester) async {
    await openSheet(tester);

    await tapAndSettle(tester, arrow());
    expect(offered(tester), ['Unknown', 'UAT', 'QA', 'Backend', 'FrontEnd']);
    final unknown = find.widgetWithText(PopupMenuItem<String>, 'Unknown');
    expect(find.descendant(of: unknown, matching: find.byIcon(Icons.check)), findsOneWidget);
    await tapAndSettle(tester, find.text('Backend'));
    expect(typed(tester), 'Backend');

    await tapAndSettle(tester, arrow());
    final backend = find.widgetWithText(PopupMenuItem<String>, 'Backend');
    expect(find.descendant(of: backend, matching: find.byIcon(Icons.check)), findsOneWidget);
    expect(find.byIcon(Icons.check), findsOneWidget);
    expect(tester.getSemantics(find.text('Backend').last), isSemantics(label: 'Backend', isSelected: true));
    expect(tester.getSemantics(find.text('UAT')), isSemantics(label: 'UAT', isSelected: false));
    await tapAndSettle(tester, find.text('UAT'));

    await tapAndSettle(tester, find.text('Save capture'));
    expect(controller.captures.single.responsible, 'UAT');
    await unmount(tester);
  });

  testWidgets('any other department can be typed, and is offered on the next capture', (tester) async {
    await openSheet(tester);
    await tester.enterText(field(), ' Core Banking ');
    await tapAndSettle(tester, find.text('Save capture'));
    expect(controller.captures.single.responsible, 'Core Banking');

    unawaited(controller.capture());
    await tester.pumpAndSettle();
    expect(typed(tester), 'Unknown', reason: 'the next bug may be for someone else');
    await tapAndSettle(tester, arrow());

    expect(offered(tester), ['Unknown', 'UAT', 'QA', 'Backend', 'FrontEnd', 'Core Banking']);
    await unmount(tester);
  });

  testWidgets('back closes the menu and leaves the sheet open', (tester) async {
    await openSheet(tester);
    await tapAndSettle(tester, arrow());
    expect(offered(tester), isNotEmpty);

    await back.handle();
    await tester.pumpAndSettle();

    expect(offered(tester), isEmpty);
    expect(find.text('New capture'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('it comes back when the save failed', (tester) async {
    repository.failSave = true;
    await openSheet(tester);
    await tester.enterText(field(), 'Backend');
    await tapAndSettle(tester, find.text('Save capture'));

    expect(find.text('New capture'), findsOneWidget);
    expect(typed(tester), 'Backend');
    await unmount(tester);
  });

  testWidgets('a saved capture shows it; editing asks before dropping a change, and can set it back to Unknown', (
    tester,
  ) async {
    await openSheet(tester);
    await tester.enterText(field(), 'Backend');
    await tapAndSettle(tester, find.text('Save capture'));
    unawaited(controller.openCaptures());
    await tester.pumpAndSettle();
    await tapAndSettle(tester, find.text('/home'));
    expect(find.text('Responsible: \u2068Backend\u2069'), findsOneWidget);

    await tapAndSettle(tester, find.byTooltip('Edit capture'));
    expect(typed(tester), 'Backend');
    await tester.enterText(field(), '');
    await tapAndSettle(tester, find.text('Cancel'));
    expect(find.text('Discard changes?'), findsOneWidget);
    await tapAndSettle(tester, find.text('Keep editing'));
    await tapAndSettle(tester, find.text('Save changes'));

    expect(controller.captures.single.responsible, isNull);
    expect(find.text('Responsible: \u2068Unknown\u2069'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('in Arabic the field is Arabic, with the arrow on the left; a Latin name still reads left to right', (
    tester,
  ) async {
    const label = 'القسم المسؤول';
    await openSheet(tester, locale: 'ar');
    expect(find.text('القسم الذي عليه إصلاح المشكلة.'), findsOneWidget);
    final button = arrow('اختيار قسم');
    expect(tester.getCenter(button).dx, lessThan(tester.getCenter(field(label)).dx));

    TextDirection direction() => tester
        .state<EditableTextState>(find.descendant(of: field(label), matching: find.byType(EditableText)))
        .renderEditable
        .textDirection;
    expect(typed(tester, label), 'غير معروف');
    expect(direction(), TextDirection.rtl);

    await tapAndSettle(tester, button);
    await tapAndSettle(tester, find.text('Backend'));
    expect(typed(tester, label), 'Backend');
    expect(direction(), TextDirection.ltr);
    expect(tester.widget<TextField>(field(label)).textAlign, TextAlign.right, reason: 'under its label, not the arrow');

    await tester.enterText(field(label), 'الخدمات المصرفية');
    await tester.pump();
    expect(direction(), TextDirection.rtl);
    await unmount(tester);
  });

  testWidgets('the arrow is a full touch target, and large text does not break the sheet', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await openSheet(tester);

    expect(tester.takeException(), isNull);
    final size = tester.getSize(find.ancestor(of: arrow(), matching: find.byType(PopupMenuButton<String>)));
    expect(size.shortestSide, greaterThanOrEqualTo(48));
    await unmount(tester);
  });
}
