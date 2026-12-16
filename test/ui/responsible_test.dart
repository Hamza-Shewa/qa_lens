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

  Finder box(String department) => find.ancestor(
    of: find.text(department),
    matching: find.byWidgetPredicate((w) => w is InkWell && w.child is ConstrainedBox),
  );
  Finder other([String label = 'Another department']) => find.widgetWithText(TextField, label);

  /// The departments on offer, in order, and whether each is ticked.
  Map<String, bool> boxes(WidgetTester tester) => {
    for (final row in find.ancestor(of: find.byType(Checkbox), matching: find.byType(Row)).evaluate())
      if (find.descendant(of: find.byWidget(row.widget), matching: find.byType(Text)) case final name)
        tester.widget<Text>(name).data!: tester
            .widget<Checkbox>(find.descendant(of: find.byWidget(row.widget), matching: find.byType(Checkbox)))
            .value!,
  };
  List<String> ticked(WidgetTester tester) => [
    for (final MapEntry(:key, :value) in boxes(tester).entries)
      if (value) key,
  ];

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

  Future<void> unmount(WidgetTester tester) => tester.pumpWidget(const SizedBox());

  testWidgets('nothing is ticked at first, and that is saved and shown as Unknown', (tester) async {
    await openSheet(tester);
    expect(boxes(tester), {'UAT': false, 'QA': false, 'Backend': false, 'FrontEnd': false, 'UI/UX': false});

    await tapAndSettle(tester, find.text('Save capture'));

    expect(controller.captures.single.responsible, isEmpty);
    unawaited(controller.openCaptures());
    await tester.pumpAndSettle();
    expect(find.text('Responsible: \u2068Unknown\u2069'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('the checkboxes do not push Blocker out of sight on a phone', (tester) async {
    controller = QaLensController(
      repository: repository,
      config: const QaLensConfig(),
      route: () => const RouteSnapshot(RouteInfo(path: '/home'), null),
      screenshot: () async => screenshotPng(),
    );
    await openSheet(tester);
    // An iPhone 18 Pro, with its status bar and home indicator.
    tester.view.physicalSize = const Size(402, 874) * 3;
    const insets = FakeViewPadding(top: 62 * 3, bottom: 34 * 3);
    tester.view.padding = insets;
    tester.view.viewPadding = insets;
    await tester.pumpAndSettle();
    expect(find.text('Mark up'), findsOneWidget);

    // Not hidden under the buttons at the bottom of the sheet.
    final fold = tester.getRect(find.byType(SingleChildScrollView)).bottom;
    expect(tester.getRect(find.byType(Switch)).bottom, lessThan(fold));
    await unmount(tester);
  });

  testWidgets('several can be ticked, by the name or the box, and are saved in the order shown', (tester) async {
    await openSheet(tester);
    await tapAndSettle(tester, find.text('FrontEnd'));
    await tapAndSettle(tester, find.descendant(of: box('Backend'), matching: find.byType(Checkbox)));
    await tapAndSettle(tester, find.text('QA'));
    await tapAndSettle(tester, find.text('QA'));
    expect(ticked(tester), ['Backend', 'FrontEnd']);

    await tapAndSettle(tester, find.text('Save capture'));

    expect(controller.captures.single.responsible, ['Backend', 'FrontEnd']);
    unawaited(controller.openCaptures());
    await tester.pumpAndSettle();
    expect(find.text('Responsible: \u2068Backend\u2069 · \u2068FrontEnd\u2069'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('another department gets a ticked box, next to the others, and is offered on the next capture', (
    tester,
  ) async {
    await openSheet(tester);
    await tapAndSettle(tester, find.text('FrontEnd'));
    await tester.enterText(other(), ' DevOps ');
    await tester.pump();
    await tapAndSettle(tester, find.byTooltip('Add department'));
    expect(boxes(tester), {
      'UAT': false,
      'QA': false,
      'Backend': false,
      'FrontEnd': true,
      'UI/UX': false,
      'DevOps': true,
    });
    expect(tester.widget<TextField>(other()).controller!.text, isEmpty);

    await tapAndSettle(tester, find.text('Save capture'));
    expect(controller.captures.single.responsible, ['FrontEnd', 'DevOps']);

    unawaited(controller.capture());
    await tester.pumpAndSettle();
    expect(boxes(tester).keys, ['UAT', 'QA', 'Backend', 'FrontEnd', 'UI/UX', 'DevOps']);
    expect(ticked(tester), isEmpty, reason: 'the next bug may be for someone else');
    await unmount(tester);
  });

  testWidgets("the keyboard's Done adds it too, and one already listed is ticked, not listed twice", (tester) async {
    await openSheet(tester);
    await tester.enterText(other(), 'backend');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(boxes(tester), {'UAT': false, 'QA': false, 'Backend': true, 'FrontEnd': false, 'UI/UX': false});
    await unmount(tester);
  });

  testWidgets('one typed but not added is saved as well', (tester) async {
    await openSheet(tester);
    await tapAndSettle(tester, find.text('Backend'));
    await tester.enterText(other(), 'Core Banking');
    await tapAndSettle(tester, find.text('Save capture'));

    expect(controller.captures.single.responsible, ['Backend', 'Core Banking']);
    await unmount(tester);
  });

  for (final text in ['  ', 'unknown ', 'غير معروف']) {
    testWidgets('"$text" is not a department: it cannot be added or saved', (tester) async {
      await openSheet(tester);
      await tester.enterText(other(), text);
      await tester.pump();
      final add = find.ancestor(of: find.byIcon(Icons.add), matching: find.byType(IconButton));
      expect(tester.widget<IconButton>(add).onPressed, isNull);
      await tapAndSettle(tester, find.text('Save capture'));

      expect(controller.captures.single.responsible, isEmpty);
      await unmount(tester);
    });
  }

  testWidgets('a name is cut at 40 characters', (tester) async {
    await openSheet(tester);
    await tester.enterText(other(), 'a' * 41);
    expect(tester.widget<TextField>(other()).controller!.text, 'a' * 40);
    await unmount(tester);
  });

  testWidgets('closing a new capture asks before dropping a typed department, not a ticked one', (tester) async {
    await openSheet(tester);
    await tester.enterText(other(), 'Core Banking');
    await tapAndSettle(tester, find.byTooltip('Close'));
    expect(find.text('Discard this capture?'), findsOneWidget);
    expect(find.text('What you entered for this capture will be lost.'), findsOneWidget);
    await tapAndSettle(tester, find.text('Keep editing'));

    await tapAndSettle(tester, find.byTooltip('Add department'));
    await tapAndSettle(tester, find.byTooltip('Close'));
    expect(find.text('Discard this capture?'), findsOneWidget, reason: 'added, it is still one typed out');
    await tapAndSettle(tester, find.text('Keep editing'));

    await tapAndSettle(tester, find.text('Core Banking'));
    await tapAndSettle(tester, find.text('Backend'));
    await tapAndSettle(tester, find.byTooltip('Close'));
    expect(find.text('Discard this capture?'), findsNothing);
    expect(find.text('New capture'), findsNothing);
    await unmount(tester);
  });

  testWidgets('the ticks come back when the save failed, an added department included', (tester) async {
    repository.failSave = true;
    await openSheet(tester);
    await tapAndSettle(tester, find.text('Backend'));
    await tester.enterText(other(), 'DevOps');
    await tapAndSettle(tester, find.text('Save capture'));

    expect(find.text('New capture'), findsOneWidget);
    expect(ticked(tester), ['Backend', 'DevOps']);
    await unmount(tester);
  });

  testWidgets('editing shows the saved ticks, asks before dropping a change, and can go back to Unknown', (
    tester,
  ) async {
    await openSheet(tester);
    await tapAndSettle(tester, find.text('Backend'));
    await tapAndSettle(tester, find.text('FrontEnd'));
    await tapAndSettle(tester, find.text('Save capture'));
    unawaited(controller.openCaptures());
    await tester.pumpAndSettle();
    await tapAndSettle(tester, find.text('/home'));
    expect(find.text('Responsible: \u2068Backend\u2069 · \u2068FrontEnd\u2069'), findsOneWidget);

    await tapAndSettle(tester, find.byTooltip('Edit capture'));
    expect(ticked(tester), ['Backend', 'FrontEnd']);
    await tapAndSettle(tester, find.text('Backend'));
    await tapAndSettle(tester, find.text('Cancel'));
    expect(find.text('Discard changes?'), findsOneWidget);
    await tapAndSettle(tester, find.text('Keep editing'));
    await tapAndSettle(tester, find.text('FrontEnd'));
    await tapAndSettle(tester, find.text('Save changes'));

    expect(controller.captures.single.responsible, isEmpty);
    expect(find.text('Responsible: \u2068Unknown\u2069'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('ticking a box and unticking it again is not a change to ask about', (tester) async {
    await openSheet(tester);
    await tapAndSettle(tester, find.text('FrontEnd'));
    await tapAndSettle(tester, find.text('Save capture'));
    unawaited(controller.openCaptures());
    await tester.pumpAndSettle();
    await tapAndSettle(tester, find.text('/home'));
    await tapAndSettle(tester, find.byTooltip('Edit capture'));

    await tapAndSettle(tester, find.text('FrontEnd'));
    await tapAndSettle(tester, find.text('Backend'));
    await tapAndSettle(tester, find.text('Backend'));
    await tapAndSettle(tester, find.text('FrontEnd'));
    await tapAndSettle(tester, find.text('Cancel'));

    expect(find.text('Discard changes?'), findsNothing);
    expect(find.text('Edit capture'), findsNothing);
    await unmount(tester);
  });

  testWidgets('a screen reader hears each as one checkbox with its state, and can toggle it', (tester) async {
    final semantics = tester.ensureSemantics();
    await openSheet(tester);
    await tester.ensureVisible(find.text('Backend'));
    await tester.pumpAndSettle();

    expect(tester.getSemantics(find.text('Responsible')), isSemantics(label: 'Responsible', isHeader: true));
    SemanticsNode node() => tester.getSemantics(find.text('Backend'));
    expect(node(), isSemantics(label: 'Backend', hasCheckedState: true, isChecked: false, hasTapAction: true));
    node().owner!.performAction(node().id, SemanticsAction.tap);
    await tester.pumpAndSettle();

    expect(node(), isSemantics(label: 'Backend', hasCheckedState: true, isChecked: true, hasTapAction: true));
    semantics.dispose();
    await unmount(tester);
  });

  testWidgets('in Arabic the boxes run from the right, and a name keeps its own direction', (tester) async {
    await openSheet(tester, locale: 'ar');
    expect(find.text('القسم المسؤول'), findsOneWidget);
    expect(find.textContaining('حدّد كل قسم'), findsOneWidget);
    expect(tester.getCenter(find.text('QA')).dx, lessThan(tester.getCenter(find.text('UAT')).dx));
    final uat = find.descendant(of: box('UAT'), matching: find.byType(Checkbox));
    expect(tester.getCenter(uat).dx, greaterThan(tester.getCenter(find.text('UAT')).dx));

    TextField field() => tester.widget<TextField>(other('قسم آخر'));
    expect(field().textDirection, TextDirection.rtl);
    await tester.enterText(other('قسم آخر'), 'DevOps');
    await tester.pump();
    expect(field().textDirection, TextDirection.ltr);
    expect(field().textAlign, TextAlign.right, reason: 'under its label, not the button');
    await tapAndSettle(tester, find.byTooltip('إضافة القسم'));
    expect(ticked(tester), ['DevOps']);
    await unmount(tester);
  });

  testWidgets('each box is a full touch target', (tester) async {
    await openSheet(tester);
    for (final name in boxes(tester).keys) {
      expect(tester.getSize(box(name)).shortestSide, greaterThanOrEqualTo(48), reason: name);
    }
    await unmount(tester);
  });

  testWidgets('a long name in large text does not break the sheet', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await openSheet(tester);
    await tester.enterText(other(), List.filled(8, 'Desk').join(' '));
    await tester.pump();
    await tapAndSettle(tester, find.byTooltip('Add department'));

    expect(tester.takeException(), isNull);
    expect(ticked(tester), hasLength(1));
    await unmount(tester);
  });
}
