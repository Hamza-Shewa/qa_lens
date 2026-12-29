import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/semantics.dart' show SemanticsAction;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qa_lens/src/data/memory_capture_repository.dart';
import 'package:qa_lens/src/domain/capture.dart';
import 'package:qa_lens/src/qa_lens_config.dart';
import 'package:qa_lens/src/qa_lens_controller.dart';
import 'package:qa_lens/src/services/route_resolver.dart';
import 'package:qa_lens/src/ui/capture_detail_page.dart';
import 'package:qa_lens/src/ui/captures_page.dart';
import 'package:qa_lens/src/ui/l10n/qa_strings.dart';
import 'package:qa_lens/src/ui/theme/qa_colors.dart';
import 'package:qa_lens/src/ui/theme/qa_lens_theme.dart';

final t0 = DateTime(2026, 12, 4, 14, 38, 12);

/// Storage that cannot be read, like a folder the app may not open.
class _UnreadableRepository extends MemoryCaptureRepository {
  @override
  Future<List<Capture>> loadAll() =>
      Future.error(const FileSystemException('Permission denied'));
}

/// Storage that refuses writes while [failing] is set, like a full disk.
class _BrokenRepository extends MemoryCaptureRepository {
  bool failing = false;

  Future<void> _check() => failing
      ? Future.error(const FileSystemException('No space left on device'))
      : Future.value();

  @override
  Future<void> delete(String captureId) =>
      _check().then((_) => super.delete(captureId));

  @override
  Future<void> clear() => _check().then((_) => super.clear());

  @override
  Future<void> save(Capture capture, {Uint8List? screenshotPng}) =>
      _check().then((_) => super.save(capture, screenshotPng: screenshotPng));
}

CapturedCall call(
  int id, {
  int? status = 200,
  String path = '/api/ads',
  Map<String, String> headers = const {},
  String? body,
  int? duplicateOf,
  int run = 1,
  int masked = 0,
}) => CapturedCall(
  id: id,
  method: 'GET',
  uri: Uri.parse('https://qa.example.com$path'),
  startedAt: t0.add(Duration(milliseconds: id * 100)),
  duration: const Duration(milliseconds: 120),
  statusCode: status,
  requestHeaders: headers,
  responseBody: body,
  duplicateOf: duplicateOf,
  duplicateRun: run,
  masked: masked,
);

CaptureDraft draft(
  String id, {
  required DateTime at,
  String path = '/home',
  String? location,
  List<CapturedCall> calls = const [],
  bool redacted = true,
}) => CaptureDraft(
  id: id,
  createdAt: at,
  route: RouteInfo(path: path, location: location),
  environment: CaptureEnvironment(
    buildMode: 'debug',
    layoutChecks: true,
    networkCapture: true,
    redacted: redacted,
  ),
  calls: calls,
);

void main() {
  late QaLensController controller;

  Future<void> pumpPage(
    WidgetTester tester, {
    Locale locale = const Locale('en'),
    bool redact = true,
    MemoryCaptureRepository? repository,
  }) async {
    controller = QaLensController(
      repository: repository ?? MemoryCaptureRepository(),
      config: QaLensConfig(redact: redact),
      route: () => RouteSnapshot.empty,
    );
    await controller.load();
    await tester.pumpWidget(
      MaterialApp(
        theme: QaLensTheme.of(Brightness.light),
        locale: locale,
        supportedLocales: const [Locale('en'), Locale('ar')],
        localizationsDelegates: const [
          QaStrings.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: CapturesPage(
          controller: controller,
          reportButton: FilledButton(
            onPressed: () {},
            child: const Text('Generate report'),
          ),
        ),
      ),
    );
  }

  Future<void> seed(WidgetTester tester) async {
    await tester.runAsync(() async {
      await controller.save(
        draft('a', at: t0, path: '/login', calls: [call(1)]),
      );
      await controller.save(
        draft(
          'b',
          at: t0.add(const Duration(minutes: 1)),
          path: '/login/home/ads/ad',
          calls: [
            call(
              2,
              status: 500,
              headers: const {'Authorization': '***'},
              masked: 1,
              body: '{"error":"boom"}',
            ),
            call(3, path: '/api/ads/8812'),
            call(4, path: '/api/ads/8812', duplicateOf: 3, run: 2),
          ],
        ),
        note: 'Price shows 0 LYD',
        blocker: true,
      );
    });
    await tester.pumpAndSettle();
  }

  group('when the saved captures could not be read', () {
    Future<void> pumpFailed(WidgetTester tester, Locale locale) async {
      controller = QaLensController(
        repository: _UnreadableRepository(),
        config: const QaLensConfig(),
        route: () => RouteSnapshot.empty,
      );
      await controller.load();
      await tester.pumpWidget(
        MaterialApp(
          theme: QaLensTheme.of(Brightness.light),
          locale: locale,
          supportedLocales: const [Locale('en'), Locale('ar')],
          localizationsDelegates: const [
            QaStrings.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: CapturesPage(controller: controller),
        ),
      );
    }

    testWidgets('the list says so instead of "No captures yet"', (
      tester,
    ) async {
      await pumpFailed(tester, const Locale('en'));

      expect(find.text("Couldn't load your saved captures"), findsOneWidget);
      expect(
        find.text('Close this list and open it again to try again.'),
        findsOneWidget,
      );
      expect(find.text('No captures yet'), findsNothing);
      expect(find.byIcon(Icons.error_outline), findsOneWidget);
    });

    testWidgets('in Arabic, right to left', (tester) async {
      await pumpFailed(tester, const Locale('ar'));

      final title = find.text('تعذّر تحميل اللقطات المحفوظة');
      expect(title, findsOneWidget);
      expect(
        find.text('أغلق القائمة وافتحها مجددًا لإعادة المحاولة.'),
        findsOneWidget,
      );
      expect(Directionality.of(tester.element(title)), TextDirection.rtl);
    });
  });

  testWidgets('empty: guidance and a way back, no report button or Clear all', (
    tester,
  ) async {
    await pumpPage(tester);

    expect(find.text('No captures yet'), findsOneWidget);
    expect(find.text('Back to the app'), findsOneWidget);
    expect(find.text('Clear all'), findsNothing);
    expect(find.text('Generate report'), findsNothing);
  });

  testWidgets(
    'cards show route, note, time, problems and the blocker chip, newest first',
    (tester) async {
      await pumpPage(tester);
      await seed(tester);

      expect(find.text('2 captures'), findsOneWidget);
      expect(find.text('1 blocker'), findsOneWidget);
      expect(find.text('1 failed call'), findsOneWidget);
      expect(find.text('Price shows 0 LYD'), findsOneWidget);
      expect(find.text('No note'), findsOneWidget);
      expect(find.text('14:39 · 3 calls'), findsOneWidget);
      expect(find.text('1 failed'), findsOneWidget);
      expect(find.text('Blocker'), findsOneWidget);
      expect(find.text('1 possible duplicate'), findsOneWidget);
      expect(find.text('Generate report'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('/login/home/ads/ad')).dy,
        lessThan(tester.getTopLeft(find.text('/login')).dy),
      );
    },
  );

  testWidgets(
    'a card names every responsible department, for screen readers too',
    (tester) async {
      await pumpPage(tester);
      await tester.runAsync(() async {
        await controller.save(
          draft('a', at: t0),
          responsible: ['Backend', 'FrontEnd'],
        );
        await controller.save(draft('b', at: t0, path: '/other'));
      });
      await tester.pumpAndSettle();

      expect(
        find.text('Responsible: \u2068Backend\u2069 · \u2068FrontEnd\u2069'),
        findsOneWidget,
      );
      expect(find.text('Responsible: \u2068Unknown\u2069'), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp(r'Responsible: Backend, FrontEnd$')),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(RegExp(r'Responsible: Unknown$')),
        findsOneWidget,
      );
    },
  );

  testWidgets('swipe to delete, then Undo brings the capture back', (
    tester,
  ) async {
    await pumpPage(tester);
    await seed(tester);

    await tester.drag(find.text('/login'), const Offset(-600, 0));
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pumpAndSettle();
    expect(find.text('/login'), findsNothing);
    expect(find.text('Capture deleted'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pumpAndSettle();
    expect(find.text('/login'), findsOneWidget);
    expect(controller.captures, hasLength(2));
  });

  group('when storage refuses to write', () {
    Future<void> settle(WidgetTester tester) async {
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('a swipe whose delete fails puts the card back and says so', (
      tester,
    ) async {
      final disk = _BrokenRepository();
      await pumpPage(tester, repository: disk);
      await seed(tester);

      disk.failing = true;
      await tester.drag(find.text('/login'), const Offset(-600, 0));
      await settle(tester);

      expect(tester.takeException(), isNull);
      expect(find.text('/login'), findsOneWidget);
      expect(controller.captures, hasLength(2));
      expect(find.text('Could not delete. Try again.'), findsOneWidget);
      expect(find.text('Capture deleted'), findsNothing);
    });

    testWidgets('Clear all that fails says so', (tester) async {
      final disk = _BrokenRepository();
      await pumpPage(tester, repository: disk);
      await seed(tester);

      disk.failing = true;
      await tester.tap(find.text('Clear all'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await settle(tester);

      expect(tester.takeException(), isNull);
      expect(find.text('Could not delete. Try again.'), findsOneWidget);
      expect(controller.captures, hasLength(2));
    });

    testWidgets('an Undo that fails says so, and Undo stays possible', (
      tester,
    ) async {
      final disk = _BrokenRepository();
      await pumpPage(tester, repository: disk, locale: const Locale('ar'));
      await seed(tester);

      await tester.drag(find.text('/login'), const Offset(600, 0));
      await settle(tester);
      expect(find.text('حُذفت اللقطة'), findsOneWidget);

      disk.failing = true;
      await tester.tap(find.text('تراجع'));
      await settle(tester);

      expect(tester.takeException(), isNull);
      expect(find.text('تعذّرت استعادة اللقطة.'), findsOneWidget);
      disk.failing = false;
      await tester.runAsync(controller.undoDelete);
      expect(controller.captures, hasLength(2));
    });
  });

  group('the bin button on each card', () {
    const hint = 'Swipe a capture or tap the bin to delete it. You can undo.';
    const arabicHint =
        'اسحب اللقطة أو اضغط سلة المهملات لحذفها. يمكنك التراجع.';

    Finder cardOf(String route) =>
        find.ancestor(of: find.text(route), matching: find.byType(Card));
    Finder binOf(String route) =>
        find.descendant(of: cardOf(route), matching: find.byType(IconButton));

    Future<void> settleStorage(WidgetTester tester) async {
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pumpAndSettle();
    }

    testWidgets(
      'tapping it deletes that capture without opening it, and Undo brings it back',
      (tester) async {
        await pumpPage(tester);
        await seed(tester);

        await tester.tap(binOf('/login'));
        await settleStorage(tester);

        expect(
          find.byType(CaptureDetailPage),
          findsNothing,
          reason: 'the bin must not open the capture',
        );
        expect(find.text('/login'), findsNothing);
        expect(controller.captures.single.route.path, '/login/home/ads/ad');
        expect(find.text('Capture deleted'), findsOneWidget);

        await tester.tap(find.text('Undo'));
        await settleStorage(tester);
        expect(find.text('/login'), findsOneWidget);
        expect(controller.captures.map((c) => c.route.path), [
          '/login/home/ads/ad',
          '/login',
        ]);
      },
    );

    testWidgets('tapping the rest of the card still opens it', (tester) async {
      await pumpPage(tester);
      await seed(tester);

      await tester.tap(find.text('/login'));
      await tester.pumpAndSettle();

      expect(find.byType(CaptureDetailPage), findsOneWidget);
      expect(controller.captures, hasLength(2));
    });

    testWidgets(
      'the hint shows above the cards in a muted style, and not on the empty list',
      (tester) async {
        await pumpPage(tester);
        expect(find.text('No captures yet'), findsOneWidget);
        expect(find.text(hint), findsNothing);

        await seed(tester);
        expect(find.text(hint), findsOneWidget);
        expect(
          tester.getBottomLeft(find.text(hint)).dy,
          lessThan(tester.getTopLeft(cardOf('/login/home/ads/ad')).dy),
        );
        final style = tester.widget<Text>(find.text(hint)).style!;
        expect(style.color, QaColors.of(tester.element(find.text(hint))).muted);
      },
    );

    testWidgets('it sits at the end side: right in English', (tester) async {
      await pumpPage(tester);
      await seed(tester);

      final card = tester.getRect(cardOf('/login'));
      final bin = tester.getRect(binOf('/login'));
      expect(bin.center.dx, greaterThan(card.center.dx));
      expect(card.right - bin.right, lessThan(12));
    });

    testWidgets(
      'in Arabic the hint is Arabic and the bin sits on the left, the end side',
      (tester) async {
        await pumpPage(tester, locale: const Locale('ar'));
        await seed(tester);

        expect(find.text(arabicHint), findsOneWidget);
        expect(find.text(hint), findsNothing);
        final card = tester.getRect(cardOf('/login'));
        final bin = tester.getRect(binOf('/login'));
        expect(bin.center.dx, lessThan(card.center.dx));
        expect(bin.left - card.left, lessThan(12));
        expect(
          tester.widget<IconButton>(binOf('/login')).tooltip,
          'حذف اللقطة',
        );
      },
    );

    testWidgets('its touch target is at least 48x48', (tester) async {
      await pumpPage(tester);
      await seed(tester);

      final size = tester.getSize(binOf('/login'));
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    });

    testWidgets(
      'screen readers get the bin as its own button, and the card keeps its label and tap',
      (tester) async {
        final handle = tester.ensureSemantics();
        await pumpPage(tester);
        await seed(tester);

        final bin = tester.getSemantics(
          find.descendant(
            of: cardOf('/login'),
            matching: find.byTooltip('Delete capture'),
          ),
        );
        expect(
          bin,
          isSemantics(
            tooltip: 'Delete capture',
            isButton: true,
            hasTapAction: true,
          ),
        );

        final card = tester.getSemantics(find.text('/login'));
        expect(card.id, isNot(bin.id));
        expect(card, isSemantics(isButton: true, hasTapAction: true));
        expect(card.label, startsWith('/login. '));
        expect(card.label, endsWith('No note. Responsible: Unknown'));
        expect(card.label, isNot(contains('Delete capture')));
        expect(card.getSemanticsData().customSemanticsActionIds, hasLength(1));

        // The card's tap opens the capture.
        card.owner!.performAction(card.id, SemanticsAction.tap);
        await tester.pumpAndSettle();
        expect(find.byType(CaptureDetailPage), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();

        // The bin's tap deletes it.
        final binAgain = tester.getSemantics(
          find.descendant(
            of: cardOf('/login'),
            matching: find.byTooltip('Delete capture'),
          ),
        );
        binAgain.owner!.performAction(binAgain.id, SemanticsAction.tap);
        await settleStorage(tester);
        expect(controller.captures.single.route.path, '/login/home/ads/ad');
        handle.dispose();
      },
    );
  });

  testWidgets('Clear all asks first; Cancel keeps everything', (tester) async {
    await pumpPage(tester);
    await seed(tester);

    await tester.tap(find.text('Clear all'));
    await tester.pumpAndSettle();
    expect(find.text('Delete all 2 captures?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(controller.captures, hasLength(2));

    await tester.tap(find.text('Clear all'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pumpAndSettle();
    expect(controller.captures, isEmpty);
    expect(find.text('No captures yet'), findsOneWidget);
  });

  testWidgets(
    'detail: a failed call opens to the full request, masked values counted',
    (tester) async {
      await pumpPage(tester);
      await seed(tester);

      await tester.tap(find.text('Price shows 0 LYD'));
      await tester.pumpAndSettle();
      expect(find.text('HTTP calls · 3'), findsOneWidget);
      expect(
        find.text('500 Server error'),
        findsOneWidget,
        reason: 'a section with a failed call starts open',
      );
      expect(find.text('Possible duplicate ×2'), findsOneWidget);

      await tester.tap(find.byTooltip('Show full request').first);
      await tester.pumpAndSettle();
      expect(find.text('GET https://qa.example.com/api/ads'), findsOneWidget);
      expect(find.text('Authorization: ***'), findsOneWidget);
      expect(find.text('Redaction on: 1 value shown as ***'), findsOneWidget);
      expect(
        find.text('  "error": "boom"'),
        findsOneWidget,
        reason: 'JSON bodies are pretty-printed',
      );

      await tester.ensureVisible(find.text('Hide request'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hide request'));
      await tester.pumpAndSettle();
      expect(find.text('Authorization: ***'), findsNothing);
    },
  );

  group('changing the cause of a failed call', () {
    Future<void> openFailedCall(WidgetTester tester) async {
      await tester.tap(find.text('Price shows 0 LYD'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Show full request').first);
      await tester.pumpAndSettle();
    }

    Future<void> pick(WidgetTester tester, String choice) async {
      await tester.ensureVisible(find.text('Change cause'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Change cause'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(choice).last);
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pumpAndSettle();
    }

    CapturedCall saved(QaLensController controller) => controller.captures
        .firstWhere((c) => c.note != null)
        .calls
        .firstWhere((c) => c.id == 2);

    testWidgets(
      'the tester picks one, it is saved, and the rules can have it back',
      (tester) async {
        await pumpPage(tester);
        await seed(tester);
        await openFailedCall(tester);
        expect(
          find.text('Backend issue'),
          findsNWidgets(2),
          reason: 'the chip and the Cause line',
        );
        expect(
          tester
              .getSize(
                find.ancestor(
                  of: find.text('Change cause'),
                  matching: find.byType(TextButton),
                ),
              )
              .height,
          greaterThanOrEqualTo(48),
        );

        await pick(tester, 'App issue');

        expect(saved(controller).testerCause, QaIssueOrigin.app);
        expect(find.text('App issue · set by tester'), findsNWidgets(2));
        // The page stays on the same call, still open.
        expect(find.text('GET https://qa.example.com/api/ads'), findsOneWidget);

        await pick(tester, 'Let the rules decide');

        expect(saved(controller).testerCause, isNull);
        expect(find.text('Backend issue'), findsNWidgets(2));
      },
    );

    testWidgets(
      'the choices mark the current cause, and only a tester\'s can be handed back',
      (tester) async {
        await pumpPage(tester);
        await seed(tester);
        await openFailedCall(tester);

        await tester.ensureVisible(find.text('Change cause'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Change cause'));
        await tester.pumpAndSettle();

        final sheet = find.byType(BottomSheet);
        expect(
          find.descendant(of: sheet, matching: find.text('App issue')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: sheet, matching: find.text('Network issue')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: sheet,
            matching: find.text('Let the rules decide'),
          ),
          findsNothing,
        );
        final current = find.ancestor(
          of: find.descendant(of: sheet, matching: find.text('Backend issue')),
          matching: find.byType(ListTile),
        );
        expect(tester.widget<ListTile>(current).selected, isTrue);
      },
    );

    testWidgets('a call that did not fail has no cause to change', (
      tester,
    ) async {
      await pumpPage(tester);
      await seed(tester);
      await tester.tap(find.text('Price shows 0 LYD'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Show full request').at(1));
      await tester.pumpAndSettle();

      expect(find.text('Change cause'), findsNothing);
    });

    testWidgets('a cause that cannot be saved says so and changes nothing', (
      tester,
    ) async {
      final disk = _BrokenRepository();
      await pumpPage(tester, repository: disk);
      await seed(tester);
      await openFailedCall(tester);

      disk.failing = true;
      await pick(tester, 'Network issue');

      expect(tester.takeException(), isNull);
      expect(find.text('Could not save the cause.'), findsOneWidget);
      expect(saved(controller).testerCause, isNull);
      expect(find.text('Backend issue'), findsNWidgets(2));
    });

    testWidgets('in Arabic the choices are Arabic', (tester) async {
      await pumpPage(tester, locale: const Locale('ar'));
      await seed(tester);
      await tester.tap(find.text('Price shows 0 LYD'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byTooltip(const QaStringsAr().showFullRequest).first,
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('تغيير السبب'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('تغيير السبب'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('مشكلة في التطبيق').last);
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pumpAndSettle();

      expect(find.text('مشكلة في التطبيق · حدده المختبِر'), findsNWidgets(2));
      expect(
        Directionality.of(tester.element(find.text('تغيير السبب'))),
        TextDirection.rtl,
      );
    });
  });

  testWidgets('deleting from the detail goes back and offers Undo', (
    tester,
  ) async {
    await pumpPage(tester);
    await seed(tester);
    await tester.tap(find.text('Price shows 0 LYD'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Delete capture'));
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Price shows 0 LYD'), findsNothing);
    expect(find.text('Capture deleted'), findsOneWidget);
    expect(controller.captures.single.route.path, '/login');
  });

  testWidgets('long bodies are cut at 20 lines until "Show all"', (
    tester,
  ) async {
    await pumpPage(tester);
    final lines = [for (var i = 0; i < 30; i++) 'line $i'].join('\n');
    await tester.runAsync(
      () => controller.save(
        draft(
          'c',
          at: t0,
          calls: [call(1, status: 404, body: lines)],
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('No note'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Show full request'));
    await tester.pumpAndSettle();

    expect(find.text('line 19'), findsOneWidget);
    expect(find.text('line 20'), findsNothing);
    await tester.ensureVisible(find.text('Show all 30 lines'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show all 30 lines'));
    await tester.pumpAndSettle();
    expect(find.text('line 29'), findsOneWidget);
  });

  for (final locale in const [Locale('en'), Locale('ar')]) {
    testWidgets(
      'a deep route shows its last screen on a phone, then the URL in the details ($locale)',
      (tester) async {
        tester.view
          ..devicePixelRatio = 1
          ..physicalSize = const Size(360, 800);
        addTearDown(tester.view.reset);
        const path = '/bottom-navigation/storeMenu/orderListPage/orderDetails';
        await pumpPage(tester, locale: locale);
        await tester.runAsync(
          () => controller.save(
            draft('deep', at: t0, path: path, location: '/storeMenu'),
          ),
        );
        await tester.pumpAndSettle();

        // Cut to one line, the end of the path is lost: the screen itself.
        final route = tester.renderObject<RenderParagraph>(
          find.descendant(of: find.text(path), matching: find.byType(RichText)),
        );
        expect(route.didExceedMaxLines, isFalse);
        expect(
          route.size.height,
          greaterThan(20),
          reason: 'wrapped, not one line',
        );
        expect(find.text('/storeMenu'), findsNothing);

        await tester.tap(find.text(path));
        await tester.pumpAndSettle();
        expect(find.text(path), findsOneWidget);
        expect(find.text('/storeMenu'), findsOneWidget);
      },
    );
  }

  testWidgets(
    'redaction off: "Secrets visible" on the list and marked lines in the request',
    (tester) async {
      await pumpPage(tester, redact: false);
      await tester.runAsync(
        () => controller.save(
          draft(
            'd',
            at: t0,
            redacted: false,
            calls: [
              call(
                1,
                status: 401,
                headers: const {'Authorization': 'Bearer abc'},
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Secrets visible'), findsOneWidget);
      await tester.tap(find.text('No note'));
      await tester.pumpAndSettle();
      expect(find.text('Secrets visible'), findsOneWidget);
      await tester.tap(find.byTooltip('Show full request'));
      await tester.pumpAndSettle();
      expect(find.text('Authorization: Bearer abc'), findsOneWidget);
      expect(
        find.text('Redaction off: marked values are not masked'),
        findsOneWidget,
      );
    },
  );

  testWidgets('in Arabic the list reads right to left with Arabic counts', (
    tester,
  ) async {
    await pumpPage(tester, locale: const Locale('ar'));
    await seed(tester);

    expect(find.text('اللقطات'), findsOneWidget);
    expect(
      Directionality.of(tester.element(find.text('اللقطات'))),
      TextDirection.rtl,
    );
    expect(find.text('مسح الكل'), findsOneWidget);
    expect(find.text('14:39 · 3 طلبات'), findsOneWidget);
    expect(find.text('تكرارات محتملة: 1'), findsOneWidget);
  });
}
