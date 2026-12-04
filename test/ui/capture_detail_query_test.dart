import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qa_lens/src/data/memory_capture_repository.dart';
import 'package:qa_lens/src/domain/capture.dart';
import 'package:qa_lens/src/qa_lens_config.dart';
import 'package:qa_lens/src/qa_lens_controller.dart';
import 'package:qa_lens/src/services/route_resolver.dart';
import 'package:qa_lens/src/ui/captures_page.dart';
import 'package:qa_lens/src/ui/l10n/qa_strings.dart';
import 'package:qa_lens/src/ui/theme/qa_lens_theme.dart';

/// Review finding 7: a query that is not valid UTF-8 once decoded
/// (`?q=%E9`, Latin-1) must not break the expanded request.
void main() {
  final t0 = DateTime(2026, 12, 4, 14, 38, 12);

  testWidgets('a bad percent-escape in the query is listed raw next to the other parameters', (tester) async {
    final controller = QaLensController(
      repository: MemoryCaptureRepository(),
      config: const QaLensConfig(),
      route: () => RouteSnapshot.empty,
    );
    await controller.load();
    await tester.pumpWidget(
      MaterialApp(
        theme: QaLensTheme.of(Brightness.light),
        supportedLocales: const [Locale('en'), Locale('ar')],
        localizationsDelegates: const [QaStrings.delegate, ...GlobalMaterialLocalizations.delegates],
        home: CapturesPage(
          controller: controller,
          reportButton: FilledButton(onPressed: () {}, child: const Text('Generate report')),
        ),
      ),
    );
    await tester.runAsync(() async {
      await controller.save(
        CaptureDraft(
          id: 'odd',
          createdAt: t0,
          route: const RouteInfo(path: '/search'),
          environment: const CaptureEnvironment(buildMode: 'debug', layoutChecks: true, networkCapture: true),
          calls: [
            CapturedCall(
              id: 1,
              method: 'GET',
              uri: Uri.parse('https://qa.example.com/search?q=%E9&page=2'),
              startedAt: t0,
              duration: const Duration(milliseconds: 90),
              statusCode: 500,
            ),
          ],
        ),
        note: 'Search breaks',
      );
    });
    await tester.pumpAndSettle();

    await tester.tap(find.text('Search breaks'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Show full request').first);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Query parameters · 2'), findsOneWidget);
    expect(find.text('q=%E9'), findsOneWidget);
    expect(find.text('page=2'), findsOneWidget);
  });
}
