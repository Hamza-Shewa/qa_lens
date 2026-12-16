import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qa_lens/src/data/memory_capture_repository.dart';
import 'package:qa_lens/src/domain/capture.dart';
import 'package:qa_lens/src/domain/report_parties.dart';
import 'package:qa_lens/src/qa_lens_config.dart';
import 'package:qa_lens/src/qa_lens_controller.dart';
import 'package:qa_lens/src/report/report_fonts.dart';
import 'package:qa_lens/src/report/report_service.dart';
import 'package:qa_lens/src/services/route_resolver.dart';
import 'package:qa_lens/src/ui/l10n/qa_strings.dart';
import 'package:qa_lens/src/ui/report_button.dart';
import 'package:qa_lens/src/ui/report_parties_dialog.dart';
import 'package:qa_lens/src/ui/theme/qa_lens_theme.dart';

import '../report/report_service_test.dart' show FakeSharer, info;

const ramziToYounes = ReportParties(
  from: ReportParty(name: 'Ramzi', department: 'QA'),
  to: ReportParty(name: 'Younes', department: 'Backend'),
);

const outOfSpace = FileSystemException('Cannot write', '/r.pdf', OSError('No space left on device', 28));

void main() {
  late QaLensController controller;
  late FakeSharer sharer;
  late List<ReportFormat> built;
  late List<ReportJob> jobs;

  late ReportService service;

  /// Holds the build open until completed, to see the busy state.
  Completer<void>? gate;

  /// Holds the screenshot step open, before progress reaches the last capture.
  Completer<void>? screenshotGate;
  Object? buildError;

  Future<Uint8List> fakeBuild(ReportFormat format) async {
    built.add(format);
    if (gate case final gate?) await gate.future;
    if (buildError case final error?) throw error;
    return Uint8List(1);
  }

  Future<void> pump(
    WidgetTester tester, {
    QaLensConfig config = const QaLensConfig(),
    Locale? locale,
    bool screenshot = false,
    ReportParties? remembered = ramziToYounes,
  }) async {
    controller = QaLensController(
      repository: MemoryCaptureRepository(),
      config: config,
      route: () => RouteSnapshot.empty,
    );
    await tester.runAsync(() async {
      await controller.load();
      if (remembered != null) await controller.rememberReportParties(remembered);
      for (final id in ['a', 'b']) {
        await controller.save(
          CaptureDraft(
            id: id,
            createdAt: DateTime(2026, 12, 4, 14, id == 'a' ? 1 : 2),
            route: RouteInfo(path: '/$id'),
            environment: const CaptureEnvironment(buildMode: 'debug', layoutChecks: true, networkCapture: true),
            screenshotPng: screenshot && id == 'a' ? Uint8List.fromList([1, 2, 3]) : null,
          ),
        );
      }
    });
    service = ReportService(
      controller: controller,
      sharer: sharer,
      fonts: () async => const ReportFonts({}),
      info: (_) async => info(),
      preparePdf: (png) async {
        if (screenshotGate case final gate?) await gate.future;
        return png;
      },
      buildPdf: (job) {
        jobs.add(job);
        return fakeBuild(ReportFormat.pdf);
      },
      buildHtml: (job) {
        jobs.add(job);
        return fakeBuild(ReportFormat.html);
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: QaLensTheme.of(Brightness.light),
        locale: locale ?? const Locale('en'),
        supportedLocales: const [Locale('en'), Locale('ar')],
        localizationsDelegates: const [QaStrings.delegate, ...GlobalMaterialLocalizations.delegates],
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: ReportButton(service: service),
            ),
          ),
        ),
      ),
    );
  }

  Finder sheet() => find.byType(ReportSheet);
  Finder prompt() => find.byType(ReportPartiesDialog);

  /// Confirms the From and To filled in from last time. Pumps without
  /// settling, so a build held open can be seen.
  Future<void> confirmParties(WidgetTester tester) async {
    await tester.pumpAndSettle();
    expect(prompt(), findsOneWidget, reason: 'every report asks who it is from and to');
    await tester.tap(find.text('Continue'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  setUp(() {
    sharer = FakeSharer();
    built = [];
    jobs = [];
    gate = null;
    screenshotGate = null;
    buildError = null;
    ReportService.lastFormat = null;
  });

  group('with both report types', () {
    testWidgets('the button opens the format sheet with PDF picked', (tester) async {
      await pump(tester);

      await tester.tap(find.text('Generate report'));
      await tester.pumpAndSettle();

      expect(sheet(), findsOneWidget);
      expect(find.text('Report format'), findsNothing, reason: 'a group label, not visible text');
      expect(find.bySemanticsLabel('Report format'), findsOneWidget);
      expect(find.text('2 captures · blockers first'), findsOneWidget);
      expect(find.text('Summary, best for sharing'), findsOneWidget);
      expect(find.text('Everything, click a request to see it in full'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Generate PDF'), findsOneWidget);
      expect(built, isEmpty, reason: 'nothing is built until the tester confirms');
    });

    testWidgets('tapping a card picks it, and the button follows', (tester) async {
      await pump(tester);
      await tester.tap(find.text('Generate report'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Everything, click a request to see it in full'));
      await tester.pump();

      expect(find.widgetWithText(FilledButton, 'Generate HTML'), findsOneWidget);
      final radios = tester.widgetList<RadioGroup<ReportFormat>>(find.byType(RadioGroup<ReportFormat>));
      expect(radios.single.groupValue, ReportFormat.html);
    });

    testWidgets('while it builds, the choice is locked, the sheet stays, and progress shows', (tester) async {
      await pump(tester);
      await tester.tap(find.text('Generate report'));
      await tester.pumpAndSettle();
      gate = Completer();

      await tester.tap(find.text('Everything, click a request to see it in full'));
      await tester.pump();
      await tester.tap(find.text('Generate HTML'));
      await confirmParties(tester);

      expect(find.text('Generating HTML… 2/2'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.tap(find.text('Summary, best for sharing'));
      await tester.pump();
      expect(find.text('Generating HTML… 2/2'), findsOneWidget, reason: 'the PDF card is disabled while busy');
      expect(tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.close)).onPressed, isNull);

      final route = ModalRoute.of(tester.element(sheet()))!;
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(route.isCurrent, isTrue, reason: 'back does not close it while busy');

      gate!.complete();
      await tester.pumpAndSettle();

      expect(built, [ReportFormat.html]);
      expect(sharer.shared.single.file.mimeType, 'text/html');
      expect(sharer.shared.single.origin, isNotNull, reason: 'iPad needs an anchor for the share sheet');
      expect(sheet(), findsNothing, reason: 'it closes once the share sheet is open');
    });

    testWidgets('the sheet opens on the format picked last time', (tester) async {
      ReportService.lastFormat = ReportFormat.html;
      await pump(tester);

      await tester.tap(find.text('Generate report'));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(FilledButton, 'Generate HTML'), findsOneWidget);
    });

    testWidgets('a failure keeps the sheet open with the reason and a retry', (tester) async {
      await pump(tester);
      await tester.tap(find.text('Generate report'));
      await tester.pumpAndSettle();
      buildError = StateError('layout failed');

      await tester.tap(find.text('Generate PDF'));
      await confirmParties(tester);
      await tester.pumpAndSettle();

      expect(sheet(), findsOneWidget);
      expect(find.text("Couldn't create the report"), findsOneWidget);
      expect(find.text('Something went wrong while building it. Try again, or try the other format.'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Try again'), findsOneWidget);
      expect(sharer.shared, isEmpty);

      // The options work again, and a retry that works closes the sheet.
      buildError = null;
      await tester.tap(find.text('Everything, click a request to see it in full'));
      await tester.pump();
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();

      expect(prompt(), findsNothing, reason: 'a retry keeps the From and To just given');
      expect(built, [ReportFormat.pdf, ReportFormat.html]);
      expect(jobs.last.info.from?.name, 'Ramzi');
      expect(sheet(), findsNothing);
    });

    testWidgets('a full device says to free space', (tester) async {
      await pump(tester);
      await tester.tap(find.text('Generate report'));
      await tester.pumpAndSettle();
      buildError = outOfSpace;

      await tester.tap(find.text('Generate PDF'));
      await confirmParties(tester);
      await tester.pumpAndSettle();

      expect(find.text('The device may be low on storage. Free some space and try again.'), findsOneWidget);
    });

    testWidgets('in Arabic the sheet is right to left', (tester) async {
      await pump(tester, locale: const Locale('ar'));

      await tester.tap(find.text('إنشاء التقرير'));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(FilledButton, 'إنشاء PDF'), findsOneWidget);
      expect(find.text('ملخص، الأنسب للمشاركة'), findsOneWidget);
      expect(Directionality.of(tester.element(find.text('ملخص، الأنسب للمشاركة'))), TextDirection.rtl);
      final pdf = tester.getCenter(find.text('PDF'));
      final radio = tester.getCenter(find.byType(Radio<ReportFormat>).first);
      expect(radio.dx, lessThan(pdf.dx), reason: 'the radio sits at the end, which is the left in RTL');
    });
  });

  group('with one report type', () {
    testWidgets('the button names the format and builds it without a sheet', (tester) async {
      await pump(tester, config: const QaLensConfig(htmlReport: false));
      gate = Completer();

      expect(find.text('Generate PDF report'), findsOneWidget);
      await tester.tap(find.text('Generate PDF report'));
      await confirmParties(tester);

      expect(sheet(), findsNothing);
      expect(find.text('Generating PDF… 2/2'), findsOneWidget);
      await tester.tap(find.text('Generating PDF… 2/2'));
      await tester.pump();

      gate!.complete();
      await tester.pumpAndSettle();

      expect(built, [ReportFormat.pdf], reason: 'a tap while busy does not start a second build');
      expect(sharer.shared.single.file.mimeType, 'application/pdf');
      expect(find.text('Generate PDF report'), findsOneWidget);
    });

    testWidgets('if the button goes away mid-build, the report is still shared, without an error', (tester) async {
      // The list can lose its button while a report builds: "Clear all", or
      // the overlay closing. Here it goes while the screenshots are read,
      // so progress is still to come.
      await pump(tester, config: const QaLensConfig(htmlReport: false), screenshot: true);
      screenshotGate = Completer();
      await tester.tap(find.text('Generate PDF report'));
      await confirmParties(tester);
      expect(find.text('Generating PDF… 1/2'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      screenshotGate!.complete();
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(built, [ReportFormat.pdf]);
      expect(sharer.shared.single.file.mimeType, 'application/pdf');
    });

    testWidgets('back does not leave the list while the report builds, as with the sheet', (tester) async {
      await pump(tester, config: const QaLensConfig(htmlReport: false));
      unawaited(
        tester
            .state<NavigatorState>(find.byType(Navigator))
            .push(
              MaterialPageRoute<void>(
                builder: (_) => Scaffold(body: ReportButton(service: service)),
              ),
            ),
      );
      await tester.pumpAndSettle();
      final list = ModalRoute.of(tester.element(find.text('Generate PDF report')))!;
      gate = Completer();

      await tester.tap(find.text('Generate PDF report'));
      await confirmParties(tester);
      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(milliseconds: 500));
      expect(list.isCurrent, isTrue, reason: 'back is held while busy');

      gate!.complete();
      await tester.pumpAndSettle();
      expect(sharer.shared, hasLength(1));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(list.isActive, isFalse, reason: 'once done, back works again');
    });

    testWidgets('a failure shows in place, without suggesting another format', (tester) async {
      await pump(tester, config: const QaLensConfig(pdfReport: false));
      buildError = StateError('boom');

      await tester.tap(find.text('Generate HTML report'));
      await confirmParties(tester);
      await tester.pumpAndSettle();

      expect(find.text("Couldn't create the HTML report"), findsOneWidget);
      expect(find.text('Something went wrong while building it. Try again.'), findsOneWidget);
      expect(find.byIcon(Icons.refresh), findsOneWidget);

      buildError = null;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();

      expect(prompt(), findsNothing, reason: 'a retry keeps the From and To just given');
      expect(built, [ReportFormat.html, ReportFormat.html]);
      expect(find.text("Couldn't create the HTML report"), findsNothing);
      expect(sharer.shared, hasLength(1));
    });
  });

  group('From and To', () {
    const onePdf = QaLensConfig(htmlReport: false);
    Finder name(int i) => find.widgetWithText(TextField, 'Name').at(i);
    Finder department(int i) => find.widgetWithText(TextField, 'Department').at(i);
    Finder arrow(int i) => find.byTooltip('Choose a department').at(i);
    String departmentText(WidgetTester tester, int i) => tester.widget<TextField>(department(i)).controller!.text;
    FilledButton continueButton(WidgetTester tester) =>
        tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Continue'));

    Future<void> pick(WidgetTester tester, int field, String value) async {
      await tester.tap(arrow(field));
      await tester.pumpAndSettle();
      await tester.tap(find.text(value).last);
      await tester.pumpAndSettle();
    }

    testWidgets('are asked before anything is built, and both are needed', (tester) async {
      await pump(tester, config: onePdf, remembered: null);

      await tester.tap(find.text('Generate PDF report'));
      await tester.pumpAndSettle();

      expect(find.text('Who is this report from and to?'), findsOneWidget);
      expect(find.text('From'), findsOneWidget);
      expect(find.text('To'), findsOneWidget);
      expect(continueButton(tester).onPressed, isNull);
      expect(built, isEmpty);

      await tester.enterText(name(0), '  Ramzi ');
      await pick(tester, 0, 'QA');
      await tester.enterText(name(1), 'Younes');
      await tester.pumpAndSettle();
      expect(continueButton(tester).onPressed, isNull, reason: 'the To department is still missing');

      await pick(tester, 1, 'Backend');
      expect(continueButton(tester).onPressed, isNotNull);
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      expect(built, [ReportFormat.pdf]);
      expect(jobs.single.info.from, const ReportParty(name: 'Ramzi', department: 'QA'));
      expect(jobs.single.info.to, const ReportParty(name: 'Younes', department: 'Backend'));
      expect(await tester.runAsync(controller.lastReportParties), ramziToYounes, reason: 'kept for next time');
    });

    testWidgets('a blank name does not count', (tester) async {
      await pump(tester, config: onePdf);
      await tester.tap(find.text('Generate PDF report'));
      await tester.pumpAndSettle();
      expect(continueButton(tester).onPressed, isNotNull);

      await tester.enterText(name(1), '   ');
      await tester.pumpAndSettle();

      expect(continueButton(tester).onPressed, isNull);
    });

    testWidgets('the last From and To are filled in', (tester) async {
      await pump(tester, config: onePdf);

      await tester.tap(find.text('Generate PDF report'));
      await tester.pumpAndSettle();

      expect(tester.widget<TextField>(name(0)).controller!.text, 'Ramzi');
      expect(tester.widget<TextField>(name(1)).controller!.text, 'Younes');
      expect(departmentText(tester, 0), 'QA');
      expect(departmentText(tester, 1), 'Backend');
    });

    testWidgets('the departments are UAT, QA, Backend, FrontEnd and UI/UX, in that order', (tester) async {
      await pump(tester, config: onePdf, remembered: null);
      await tester.tap(find.text('Generate PDF report'));
      await tester.pumpAndSettle();

      await tester.tap(arrow(0));
      await tester.pumpAndSettle();

      final items = tester.widgetList<PopupMenuItem<String>>(find.byType(PopupMenuItem<String>));
      expect(items.map((i) => i.value).toList(), ['UAT', 'QA', 'Backend', 'FrontEnd', 'UI/UX']);
    });

    testWidgets('the menu marks the department picked, and back closes it but not the question', (tester) async {
      await pump(tester, config: onePdf);
      await tester.tap(find.text('Generate PDF report'));
      await tester.pumpAndSettle();
      await tester.tap(arrow(1));
      await tester.pumpAndSettle();

      final backend = find.widgetWithText(PopupMenuItem<String>, 'Backend');
      expect(find.descendant(of: backend, matching: find.byIcon(Icons.check)), findsOneWidget);
      expect(find.byIcon(Icons.check), findsOneWidget);
      expect(tester.getSemantics(find.text('Backend').last), isSemantics(label: 'Backend', isSelected: true));
      expect(tester.getSemantics(find.text('UAT')), isSemantics(label: 'UAT', isSelected: false));

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(backend, findsNothing);
      expect(prompt(), findsOneWidget);
    });

    testWidgets('a department is cut at 40 characters, and its arrow is a full touch target', (tester) async {
      await pump(tester, config: onePdf);
      await tester.tap(find.text('Generate PDF report'));
      await tester.pumpAndSettle();

      await tester.enterText(department(0), 'a' * 41);
      expect(departmentText(tester, 0), 'a' * 40);
      final button = find.ancestor(of: arrow(0), matching: find.byType(PopupMenuButton<String>));
      expect(tester.getSize(button).shortestSide, greaterThanOrEqualTo(48));
    });

    testWidgets('an app can offer its own departments; one remembered that is not among them is kept', (tester) async {
      await pump(tester, config: const QaLensConfig(htmlReport: false, reportDepartments: ['QA', 'Mobile']));
      await tester.tap(find.text('Generate PDF report'));
      await tester.pumpAndSettle();

      expect(departmentText(tester, 1), 'Backend');
      expect(continueButton(tester).onPressed, isNotNull);

      await pick(tester, 1, 'Mobile');
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(jobs.single.info.to, const ReportParty(name: 'Younes', department: 'Mobile'));
    });

    testWidgets('a department can be typed, and is remembered like any other', (tester) async {
      await pump(tester, config: onePdf);
      await tester.tap(find.text('Generate PDF report'));
      await tester.pumpAndSettle();

      await tester.enterText(department(1), '   ');
      await tester.pumpAndSettle();
      expect(continueButton(tester).onPressed, isNull, reason: 'a blank department does not count');

      await tester.enterText(department(1), ' Core Banking ');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      const typed = ReportParty(name: 'Younes', department: 'Core Banking');
      expect(jobs.single.info.to, typed);
      expect((await tester.runAsync(controller.lastReportParties))!.to, typed);
    });

    testWidgets('the keyboard goes from field to field, past the arrow of From', (tester) async {
      await pump(tester, config: onePdf);
      await tester.tap(find.text('Generate PDF report'));
      await tester.pumpAndSettle();
      bool focused(Finder field) => tester
          .state<EditableTextState>(find.descendant(of: field, matching: find.byType(EditableText)))
          .widget
          .focusNode
          .hasFocus;

      await tester.showKeyboard(name(0));
      for (final next in [department(0), name(1), department(1)]) {
        await tester.testTextInput.receiveAction(TextInputAction.next);
        await tester.pumpAndSettle();
        expect(focused(next), isTrue);
        expect(tester.testTextInput.isVisible, isTrue);
      }
      expect(tester.widget<TextField>(department(0)).textInputAction, TextInputAction.next);
      expect(tester.widget<TextField>(department(1)).textInputAction, TextInputAction.done);
    });

    testWidgets('Cancel builds nothing', (tester) async {
      await pump(tester, config: onePdf);
      await tester.tap(find.text('Generate PDF report'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(prompt(), findsNothing);
      expect(built, isEmpty);
      expect(find.text('Generate PDF report'), findsOneWidget);
    });

    testWidgets('from the format sheet, the sheet stays under the question', (tester) async {
      await pump(tester);
      await tester.tap(find.text('Generate report'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Generate PDF'));
      await tester.pumpAndSettle();
      expect(prompt(), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(sheet(), findsOneWidget);
      expect(built, isEmpty);
    });

    testWidgets('a name keeps its own direction: Arabic right to left on an English screen', (tester) async {
      await pump(tester, config: onePdf);
      await tester.tap(find.text('Generate PDF report'));
      await tester.pumpAndSettle();

      await tester.enterText(name(1), 'يونس');
      await tester.pumpAndSettle();

      expect(tester.widget<TextField>(name(1)).textDirection, TextDirection.rtl);
      expect(tester.widget<TextField>(name(0)).textDirection, TextDirection.ltr);
    });

    testWidgets('in Arabic the question is Arabic and right to left', (tester) async {
      await pump(tester, config: onePdf, locale: const Locale('ar'));
      await tester.tap(find.text('إنشاء تقرير PDF'));
      await tester.pumpAndSettle();

      final title = find.text('من أعدّ التقرير ولمن؟');
      expect(title, findsOneWidget);
      expect(Directionality.of(tester.element(title)), TextDirection.rtl);
      expect(find.text('من'), findsOneWidget);
      expect(find.text('إلى'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'الاسم'), findsNWidgets(2));
      expect(find.widgetWithText(FilledButton, 'متابعة'), findsOneWidget);

      // A Latin department reads left to right, but under its label.
      final latin = tester.widget<TextField>(find.widgetWithText(TextField, 'القسم').first);
      expect(latin.controller!.text, 'QA');
      expect(latin.textDirection, TextDirection.ltr);
      expect(latin.textAlign, TextAlign.right);
    });
  });
}
