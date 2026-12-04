import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qa_lens/src/data/memory_capture_repository.dart';
import 'package:qa_lens/src/domain/capture.dart';
import 'package:qa_lens/src/qa_lens_config.dart';
import 'package:qa_lens/src/qa_lens_controller.dart';
import 'package:qa_lens/src/report/report_fonts.dart';
import 'package:qa_lens/src/report/report_service.dart';
import 'package:qa_lens/src/services/route_resolver.dart';
import 'package:qa_lens/src/ui/l10n/qa_strings.dart';
import 'package:qa_lens/src/ui/report_button.dart';
import 'package:qa_lens/src/ui/theme/qa_lens_theme.dart';

import '../report/report_service_test.dart' show FakeSharer, info;

const outOfSpace = FileSystemException('Cannot write', '/r.pdf', OSError('No space left on device', 28));

void main() {
  late QaLensController controller;
  late FakeSharer sharer;
  late List<ReportFormat> built;

  /// Holds the build open until completed, to see the busy state.
  Completer<void>? gate;
  Object? buildError;

  Future<Uint8List> fakeBuild(ReportFormat format) async {
    built.add(format);
    if (gate case final gate?) await gate.future;
    if (buildError case final error?) throw error;
    return Uint8List(1);
  }

  Future<void> pump(WidgetTester tester, {QaLensConfig config = const QaLensConfig(), Locale? locale}) async {
    controller = QaLensController(
      repository: MemoryCaptureRepository(),
      config: config,
      route: () => RouteSnapshot.empty,
    );
    await tester.runAsync(() async {
      await controller.load();
      for (final id in ['a', 'b']) {
        await controller.save(
          CaptureDraft(
            id: id,
            createdAt: DateTime(2026, 12, 4, 14, id == 'a' ? 1 : 2),
            route: RouteInfo(path: '/$id'),
            environment: const CaptureEnvironment(buildMode: 'debug', layoutChecks: true, networkCapture: true),
          ),
        );
      }
    });
    final service = ReportService(
      controller: controller,
      sharer: sharer,
      fonts: () async => const ReportFonts({}),
      info: (_) async => info(),
      buildPdf: (_) => fakeBuild(ReportFormat.pdf),
      buildHtml: (_) => fakeBuild(ReportFormat.html),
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

  setUp(() {
    sharer = FakeSharer();
    built = [];
    gate = null;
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
      await tester.pump();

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

      expect(built, [ReportFormat.pdf, ReportFormat.html]);
      expect(sheet(), findsNothing);
    });

    testWidgets('a full device says to free space', (tester) async {
      await pump(tester);
      await tester.tap(find.text('Generate report'));
      await tester.pumpAndSettle();
      buildError = outOfSpace;

      await tester.tap(find.text('Generate PDF'));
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
      await tester.pump();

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

    testWidgets('a failure shows in place, without suggesting another format', (tester) async {
      await pump(tester, config: const QaLensConfig(pdfReport: false));
      buildError = StateError('boom');

      await tester.tap(find.text('Generate HTML report'));
      await tester.pumpAndSettle();

      expect(find.text("Couldn't create the HTML report"), findsOneWidget);
      expect(find.text('Something went wrong while building it. Try again.'), findsOneWidget);
      expect(find.byIcon(Icons.refresh), findsOneWidget);

      buildError = null;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();

      expect(built, [ReportFormat.html, ReportFormat.html]);
      expect(find.text("Couldn't create the HTML report"), findsNothing);
      expect(sharer.shared, hasLength(1));
    });
  });
}
