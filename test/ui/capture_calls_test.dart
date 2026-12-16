import 'dart:async';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qa_lens/src/domain/capture.dart';
import 'package:qa_lens/src/qa_lens_controller.dart';
import 'package:qa_lens/src/ui/calls_page.dart';
import 'package:qa_lens/src/ui/capture_sheet.dart';
import 'package:qa_lens/src/ui/l10n/qa_strings.dart';
import 'package:qa_lens/src/ui/theme/qa_lens_theme.dart';

CapturedCall call(int id, String path, {int status = 200}) => CapturedCall(
  id: id,
  method: 'GET',
  uri: Uri.parse('https://qa.example.com$path'),
  startedAt: DateTime(2026, 12, 7, 10, 0, id),
  duration: const Duration(milliseconds: 120),
  statusCode: status,
);

CaptureDraft draft({List<CapturedCall> calls = const [], bool redacted = true}) => CaptureDraft(
  id: 'a',
  createdAt: DateTime(2026, 12, 7, 10),
  route: const RouteInfo(path: '/home'),
  environment: CaptureEnvironment(buildMode: 'debug', layoutChecks: true, networkCapture: true, redacted: redacted),
  calls: calls,
);

void main() {
  final calls = [call(1, '/api/ads'), call(2, '/api/pay', status: 500)];

  Future<void> pumpSheet(WidgetTester tester, CaptureDraft draft, {String locale = 'en'}) async {
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        theme: QaLensTheme.of(Brightness.light),
        locale: Locale(locale),
        supportedLocales: const [Locale('en'), Locale('ar')],
        localizationsDelegates: const [QaStrings.delegate, ...GlobalMaterialLocalizations.delegates],
        home: const Scaffold(),
      ),
    );
    unawaited(navigator.currentState!.push(captureSheetRoute(navigator.currentContext!, draft, departments: const [])));
    await tester.pumpAndSettle();
  }

  Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('the calls open from the sheet, and going back keeps the note', (tester) async {
    await pumpSheet(tester, draft(calls: calls));
    await tester.enterText(find.byType(TextField).first, 'Payment fails');

    await tapAndSettle(tester, find.text('2 HTTP calls'));

    expect(find.byType(CallsPage), findsOneWidget);
    expect(find.text('/api/ads'), findsOneWidget);
    expect(find.text('/api/pay'), findsOneWidget);
    // A call expands to the whole request, as on a saved capture.
    await tapAndSettle(tester, find.text('/api/pay'));
    expect(find.text('GET https://qa.example.com/api/pay'), findsOneWidget);

    await tapAndSettle(tester, find.byType(BackButton));
    expect(find.byType(CallsPage), findsNothing);
    expect(tester.widget<TextField>(find.byType(TextField).first).controller!.text, 'Payment fails');
  });

  testWidgets('the row is a 48 dp button for screen readers', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpSheet(tester, draft(calls: calls));

    final row = find.ancestor(of: find.text('2 HTTP calls'), matching: find.byType(InkWell));
    expect(tester.getSize(row).height, greaterThanOrEqualTo(48));
    expect(
      tester.getSemantics(find.text('2 HTTP calls')),
      isSemantics(isButton: true, hasTapAction: true, label: '2 HTTP calls\n1 failed'),
    );
    semantics.dispose();
  });

  testWidgets('with no calls there is nothing to open', (tester) async {
    await pumpSheet(tester, draft());

    expect(find.byIcon(Icons.chevron_right), findsNothing);
    await tapAndSettle(tester, find.text('0 HTTP calls'));
    expect(find.byType(CallsPage), findsNothing);
  });

  testWidgets('calls that were not masked are marked as showing secrets', (tester) async {
    await pumpSheet(tester, draft(calls: calls, redacted: false));
    await tapAndSettle(tester, find.text('2 HTTP calls'));

    expect(find.text(const QaStringsEn().secretsVisible), findsOneWidget);
  });

  testWidgets('a 200 the body calls a failure is counted and says why', (tester) async {
    final rejected = CapturedCall(
      id: 3,
      method: 'POST',
      uri: Uri.parse('https://qa.example.com/api/transfer'),
      startedAt: DateTime(2026, 12, 7, 10),
      duration: const Duration(milliseconds: 90),
      statusCode: 200,
      verdicts: [const CallVerdict(outcome: QaOutcome.error, reason: 'type = 2', message: 'الرصيد غير كاف')],
    );
    await pumpSheet(tester, draft(calls: [call(1, '/api/ads'), rejected]));
    expect(find.text('1 failed'), findsOneWidget);

    await tapAndSettle(tester, find.text('2 HTTP calls'));

    // "200" without "OK": the body says otherwise.
    expect(find.text('200'), findsOneWidget);
    expect(find.text('200 OK'), findsOneWidget);
    expect(tester.widget<Text>(find.text('الرصيد غير كاف')).textDirection, TextDirection.rtl);
    // The watcher's chip, and no blame without a cause.
    expect(find.text('\u2068type = 2\u2069 · Error'), findsOneWidget);
    expect(find.text('Cause unknown'), findsOneWidget);

    await tapAndSettle(tester, find.text('/api/transfer'));
    expect(find.text('Response says'), findsOneWidget);
    expect(find.text('type = 2 · Error'), findsOneWidget);
    expect(find.text('Cause'), findsOneWidget);
    // The expanded request shows the message in its own direction too.
    expect(tester.widgetList<Text>(find.text('الرصيد غير كاف')).map((t) => t.textDirection), [
      TextDirection.rtl,
      TextDirection.rtl,
    ]);
  });

  testWidgets('in Arabic the calls page is right to left', (tester) async {
    await pumpSheet(tester, draft(calls: calls), locale: 'ar');
    await tapAndSettle(tester, find.text(const QaStringsAr().httpCalls(2)));

    final title = find.text('${const QaStringsAr().httpCallsTitle} · 2');
    expect(title, findsOneWidget);
    expect(Directionality.of(tester.element(title)), TextDirection.rtl);
  });

  // Where [part] of the text found by [finder] is drawn, from its left edge.
  Rect drawn(WidgetTester tester, Finder finder, String part) {
    final paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(of: finder, matching: find.byType(RichText), matchRoot: true),
    );
    final start = paragraph.text.toPlainText().indexOf(part);
    final boxes = paragraph.getBoxesForSelection(TextSelection(baseOffset: start, extentOffset: start + part.length));
    return boxes.first.toRect();
  }

  CapturedCall watched({int status = 200}) => CapturedCall(
    id: 4,
    method: 'GET',
    uri: Uri.parse('https://qa.example.com/api/balance'),
    startedAt: DateTime(2026, 12, 7, 10),
    duration: const Duration(milliseconds: 90),
    statusCode: status,
    verdicts: const [
      CallVerdict(outcome: QaOutcome.success, reason: 'meta.ok = true', name: 'Envelope'),
      CallVerdict(outcome: QaOutcome.serverError, reason: 'type = 3', message: 'Internal failure'),
    ],
  );

  testWidgets('every watcher has its own chip, and a server error is a backend issue', (tester) async {
    await pumpSheet(tester, draft(calls: [watched()]));
    expect(find.text('1 failed'), findsOneWidget);
    await tapAndSettle(tester, find.text('1 HTTP call'));

    // A named watcher shows its name; one without shows its field.
    expect(find.text('\u2068Envelope\u2069 · Success'), findsOneWidget);
    expect(find.text('\u2068type = 3\u2069 · Server error'), findsOneWidget);
    expect(find.text('Backend issue'), findsOneWidget);
    expect(find.text('Internal failure'), findsOneWidget);
    // The server error decides the status chip: red, not "200 OK".
    expect(find.text('200'), findsOneWidget);

    await tapAndSettle(tester, find.text('/api/balance'));
    expect(find.text('Envelope'), findsOneWidget);
    expect(find.text('meta.ok = true · Success'), findsOneWidget);
    expect(find.text('type = 3 · Server error'), findsOneWidget);
  });

  testWidgets('a call that did not fail has watcher chips but no issue chip', (tester) async {
    final fine = CapturedCall(
      id: 5,
      method: 'GET',
      uri: Uri.parse('https://qa.example.com/api/ok'),
      startedAt: DateTime(2026, 12, 7, 10),
      statusCode: 200,
      verdicts: const [CallVerdict(outcome: QaOutcome.warning, reason: 'type = 4')],
    );
    await pumpSheet(tester, draft(calls: [fine]));
    await tapAndSettle(tester, find.text('1 HTTP call'));

    expect(find.text('\u2068type = 4\u2069 · Warning'), findsOneWidget);
    expect(find.textContaining('issue'), findsNothing);
  });

  testWidgets('in Arabic the watcher and issue chips are in Arabic, the field left to right', (tester) async {
    await pumpSheet(tester, draft(calls: [watched()]), locale: 'ar');
    await tapAndSettle(tester, find.text(const QaStringsAr().httpCalls(1)));

    expect(find.text('\u2068type = 3\u2069 · خطأ في الخادم'), findsOneWidget);
    expect(find.text('مشكلة في الخادم'), findsOneWidget);
    final chip = find.text('\u2068type = 3\u2069 · خطأ في الخادم');
    expect(Directionality.of(tester.element(chip)), TextDirection.rtl);
    // The isolated field keeps its own order: "type" left of "3".
    expect(drawn(tester, chip, 'type').left, lessThan(drawn(tester, chip, '3').left));
  });

  CapturedCall withCause({QaIssueOrigin? rule, QaIssueOrigin? tester}) => CapturedCall(
    id: 6,
    method: 'GET',
    uri: Uri.parse('https://qa.example.com/api/kyc'),
    startedAt: DateTime(2026, 12, 7, 10),
    statusCode: 200,
    verdicts: [CallVerdict(outcome: QaOutcome.error, reason: 'type = 2', cause: rule)],
    testerCause: tester,
  );

  testWidgets('the cause a rule sets is shown, and one the tester set says so', (tester) async {
    await pumpSheet(tester, draft(calls: [withCause(rule: QaIssueOrigin.backend)]));
    await tapAndSettle(tester, find.text('1 HTTP call'));
    expect(find.text('Backend issue'), findsOneWidget);

    await pumpSheet(
      tester,
      draft(
        calls: [withCause(rule: QaIssueOrigin.backend, tester: QaIssueOrigin.app)],
      ),
    );
    await tapAndSettle(tester, find.text('1 HTTP call'));
    expect(find.text('App issue · set by tester'), findsOneWidget);
    expect(find.text('Backend issue'), findsNothing);
    // A capture still in the sheet is not saved yet: nothing to change.
    await tapAndSettle(tester, find.text('/api/kyc'));
    expect(find.text('Change cause'), findsNothing);
  });

  testWidgets('in Arabic the unknown and tester causes are in Arabic', (tester) async {
    await pumpSheet(
      tester,
      draft(
        calls: [
          withCause(),
          withCause(tester: QaIssueOrigin.network),
        ],
      ),
      locale: 'ar',
    );
    await tapAndSettle(tester, find.text(const QaStringsAr().httpCalls(2)));

    expect(find.text('السبب غير معروف'), findsOneWidget);
    expect(find.text('مشكلة في الشبكة · حدده المختبِر'), findsOneWidget);
  });

  testWidgets('in Arabic a duration still reads number first', (tester) async {
    await pumpSheet(tester, draft(calls: [calls.first]), locale: 'ar');
    await tapAndSettle(tester, find.text(const QaStringsAr().httpCalls(1)));

    final duration = find.textContaining('120 ms');
    expect(drawn(tester, duration, '120').left, lessThan(drawn(tester, duration, 'ms').left));
  });

  testWidgets('an English server message starts on the screen\'s side of an Arabic screen', (tester) async {
    final rejected = CapturedCall(
      id: 3,
      method: 'POST',
      uri: Uri.parse('https://qa.example.com/api/transfer'),
      startedAt: DateTime(2026, 12, 7, 10),
      statusCode: 200,
      verdicts: [const CallVerdict(outcome: QaOutcome.error, reason: 'type = 2', message: 'No funds')],
    );
    await pumpSheet(tester, draft(calls: [rejected]), locale: 'ar');
    await tapAndSettle(tester, find.text(const QaStringsAr().httpCalls(1)));

    final message = find.text('No funds');
    expect(tester.widget<Text>(message).textDirection, TextDirection.ltr);
    expect(drawn(tester, message, 'No funds').right, moreOrLessEquals(tester.getSize(message).width, epsilon: 1));
  });
}
