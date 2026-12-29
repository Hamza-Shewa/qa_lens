import 'package:flutter_standards_ui_test/flutter_standards_ui_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qa_lens/qa_lens.dart';
import 'package:qa_lens/src/data/memory_capture_repository.dart';
import 'package:qa_lens/src/services/route_resolver.dart';
import 'package:qa_lens/src/ui/capture_detail_page.dart';
import 'package:qa_lens/src/ui/captures_page.dart';
import 'package:qa_lens/src/ui/l10n/qa_strings.dart';
import 'package:qa_lens/src/ui/theme/qa_lens_theme.dart';

void main() {
  late QaLensController controller;

  setUpAll(loadAppFonts);

  /// Shows /new above /old.
  Future<void> pumpPage(WidgetTester tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final repository = MemoryCaptureRepository();
    for (final (day, path) in [(1, '/old'), (2, '/new')]) {
      await repository.save(
        Capture(
          id: path,
          createdAt: DateTime(2026, 12, day),
          route: RouteInfo(path: path),
          environment: const CaptureEnvironment(
            buildMode: 'debug',
            layoutChecks: true,
            networkCapture: true,
          ),
        ),
      );
    }
    controller = QaLensController(
      repository: repository,
      config: const QaLensConfig(),
      route: () => RouteSnapshot.empty,
    );
    addTearDown(controller.dispose);
    await controller.load();
    await tester.pumpWidget(
      MaterialApp(
        theme: QaLensTheme.of(Brightness.light),
        localizationsDelegates: const [
          QaStrings.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => CapturesPage(controller: controller),
              ),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  /// The one control with [id], as an automated test finds it.
  Finder byId(String id) {
    final control = find.bySemanticsIdentifier('qa_lens.captures.$id');
    expect(control, findsOneWidget, reason: id);
    return control;
  }

  /// The node with the ID is the control itself, not one around it.
  Future<void> tapId(WidgetTester tester, String id) async {
    final control = byId(id);
    expect(
      tester.getSemantics(control),
      isSemantics(hasTapAction: true),
      reason: id,
    );
    await tester.tap(control);
    await tester.pumpAndSettle();
  }

  List<String> paths() => [for (final c in controller.captures) c.route.path];

  testWidgets('a card opens its own capture, the newest is 0', (tester) async {
    await pumpPage(tester);
    await tapId(tester, 'open_1');

    final page = tester.widget<CaptureDetailPage>(
      find.byType(CaptureDetailPage),
    );
    expect(page.capture.route.path, '/old');
  });

  testWidgets('the bin deletes its own capture and Undo brings it back', (
    tester,
  ) async {
    await pumpPage(tester);
    await tapId(tester, 'delete_0');
    expect(paths(), ['/old']);

    await tapId(tester, 'undo');
    expect(paths(), ['/new', '/old']);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('with large text Undo goes under the message', (tester) async {
    await pumpPage(tester);
    tester.view.physicalSize = const Size(320, 844);
    tester.platformDispatcher.textScaleFactorTestValue = 3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    await tester.drag(byId('card_0'), const Offset(-310, 0));
    await tester.pumpAndSettle();

    final message = tester.getRect(find.text('Capture deleted'));
    final undo = tester.getRect(byId('undo'));
    expect(undo.top, greaterThanOrEqualTo(message.bottom));
    expect(undo.right, lessThanOrEqualTo(320));
    await tapId(tester, 'undo');
    expect(paths(), ['/new', '/old']);
  });

  testWidgets('back leaves the list', (tester) async {
    await pumpPage(tester);
    expect(
      tester.getRect(find.byType(BackButton)),
      const Rect.fromLTWH(4, 4, 48, 48),
    );
    await tapId(tester, 'back');
    expect(find.byType(CapturesPage), findsNothing);
    expect(paths(), hasLength(2));
  });

  testWidgets('a card is swiped away', (tester) async {
    await pumpPage(tester);
    await tester.drag(byId('card_1'), const Offset(-380, 0));
    await tester.pumpAndSettle();
    expect(paths(), ['/new']);
  });

  testWidgets('Clear all can be cancelled and confirmed', (tester) async {
    await pumpPage(tester);
    await tapId(tester, 'clear_all');
    await tapId(tester, 'clear_all_cancel');
    expect(paths(), hasLength(2));

    await tapId(tester, 'clear_all');
    await tapId(tester, 'clear_all_confirm');
    expect(paths(), isEmpty);

    await tapId(tester, 'back_to_app');
    expect(find.byType(CapturesPage), findsNothing);
  });

  testWidgets('a screen reader reads each card as before, then its bin', (
    tester,
  ) async {
    await pumpPage(tester);
    final read = [
      for (final node in tester.semantics.simulatedAccessibilityTraversal())
        '${node.label}${node.getSemanticsData().tooltip}',
    ];
    final first = read.indexWhere((label) => label.startsWith('/new.'));
    expect(first, isNonNegative);
    expect(read.sublist(first), [
      startsWith('/new.'),
      'Delete capture',
      startsWith('/old.'),
      'Delete capture',
    ]);
  });
}
