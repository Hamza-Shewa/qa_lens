import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_standards_ui_test/flutter_standards_ui_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qa_lens/qa_lens.dart';
import 'package:qa_lens/src/ui/calls_page.dart';
import 'package:qa_lens/src/ui/capture_detail_page.dart';
import 'package:qa_lens/src/ui/l10n/qa_strings.dart';
import 'package:qa_lens/src/ui/theme/qa_lens_theme.dart';

final _time = DateTime(2026, 12, 4, 14, 38, 12);

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

CapturedCall _call(int id, {int status = 200, QaIssueOrigin? testerCause}) =>
    CapturedCall(
      id: id,
      method: 'GET',
      uri: Uri.parse('https://qa.example.com/api/ads?page=$id'),
      startedAt: _time,
      duration: const Duration(milliseconds: 120),
      statusCode: status,
      requestHeaders: const {'Accept': 'json'},
      responseHeaders: const {'Server': 'test'},
      requestBody: 'request $id',
      responseBody: [for (var i = 0; i < 30; i++) 'line $i'].join('\n'),
      testerCause: testerCause,
    );

final _capture = Capture(
  id: 'a',
  createdAt: _time,
  route: const RouteInfo(path: '/home/ads'),
  environment: const CaptureEnvironment(
    buildMode: 'debug',
    layoutChecks: true,
    networkCapture: true,
  ),
  // Numbered since the app started, so not from 0.
  calls: [
    _call(57, status: 500, testerCause: QaIssueOrigin.app),
    _call(58),
  ],
  layoutIssues: [
    LayoutIssue(
      kind: LayoutIssueKind.overflow,
      message: 'Overflowed by 12 pixels',
      firstSeen: _time,
    ),
  ],
  errors: [
    CapturedError(message: 'Bad state', stack: '#0 first', time: _time),
    CapturedError(message: 'Null check', stack: '#0 second', time: _time),
  ],
);

void main() {
  setUpAll(loadAppFonts);

  late List<String> done;
  late List<String> copied;

  Future<void> pumpPage(WidgetTester tester) async {
    done = [];
    copied = [];
    // Tall enough that nothing has to be scrolled to.
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(400, 6000);
    addTearDown(tester.view.reset);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add(
            (call.arguments as Map<Object?, Object?>)['text']! as String,
          );
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: QaLensTheme.of(Brightness.light),
        localizationsDelegates: const [
          QaStrings.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              final deleted = await Navigator.of(context).push<bool>(
                MaterialPageRoute(
                  builder: (_) => CaptureDetailPage(
                    capture: _capture,
                    screenshot: Future.value(_png),
                    onEdit: () => done.add('edit'),
                    onSetCause: (call, cause) =>
                        done.add('${call.id}: ${cause?.name}'),
                  ),
                ),
              );
              if (deleted ?? false) done.add('delete');
            },
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  /// Taps as an automated test does: the middle of the one control with [id].
  /// The node with the ID is the control itself, not one around it.
  Future<void> tapId(WidgetTester tester, String id) async {
    final control = find.bySemanticsIdentifier(id);
    expect(control, findsOneWidget, reason: id);
    expect(
      tester.getSemantics(control),
      isSemantics(hasTapAction: true),
      reason: id,
    );
    await tester.tap(control);
    await tester.pumpAndSettle();
  }

  testWidgets('edit and both delete buttons', (tester) async {
    await pumpPage(tester);
    await tapId(tester, 'qa_lens.capture_detail.edit');
    expect(done, ['edit']);

    await tapId(tester, 'qa_lens.capture_detail.delete');
    expect(done, ['edit', 'delete']);

    await pumpPage(tester);
    await tapId(tester, 'qa_lens.capture_detail.delete_bottom');
    expect(done, ['delete']);
  });

  testWidgets('the screenshot opens in full and closes', (tester) async {
    await pumpPage(tester);
    await tapId(tester, 'qa_lens.capture_detail.screenshot');
    expect(find.byType(InteractiveViewer), findsOneWidget);

    await tapId(tester, 'qa_lens.screenshot.close');
    expect(find.byType(InteractiveViewer), findsNothing);
  });

  testWidgets('back closes the page and deletes nothing', (tester) async {
    await pumpPage(tester);
    await tapId(tester, 'qa_lens.capture_detail.back');
    expect(find.byType(CaptureDetailPage), findsNothing);
    expect(done, isEmpty);
  });

  testWidgets('back and close keep the size and place of a bare button', (
    tester,
  ) async {
    const place = Rect.fromLTWH(4, 4, 48, 48);
    await pumpPage(tester);
    expect(tester.getRect(find.byType(BackButton)), place);

    await tapId(tester, 'qa_lens.capture_detail.screenshot');
    expect(tester.getRect(find.byType(IconButton)), place);
  });

  testWidgets('an open call is read after its own row', (tester) async {
    await pumpPage(tester);
    await tapId(tester, 'qa_lens.call.row_0');
    final read = tester.semantics.simulatedAccessibilityTraversal().toList();
    final row = read.indexWhere((node) => node.label.startsWith('500 Server'));
    final url = read.indexWhere((node) => node.label.startsWith('URL'));
    final next = read.indexWhere((node) => node.label.contains('page=58'));
    expect(row, isNonNegative);
    expect(url, greaterThan(row));
    expect(next, greaterThan(url));
  });

  testWidgets('the row of a call tells a screen reader if it is open', (
    tester,
  ) async {
    await pumpPage(tester);
    final row = find.bySemanticsIdentifier('qa_lens.call.row_0');
    expect(
      tester.getSemantics(row),
      isSemantics(
        hasExpandedState: true,
        isExpanded: false,
        hasTapAction: true,
      ),
    );

    expect(tester.getSemantics(row).label, contains('500 Server error'));

    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(row),
      isSemantics(hasExpandedState: true, isExpanded: true),
    );
  });

  testWidgets('a section closes and opens', (tester) async {
    await pumpPage(tester);
    final calls = find.bySemanticsIdentifier('qa_lens.capture_detail.calls');
    expect(tester.getSemantics(calls), isSemantics(isExpanded: true));
    await tapId(tester, 'qa_lens.capture_detail.calls');
    expect(tester.getSemantics(calls), isSemantics(isExpanded: false));
    expect(find.byType(CallTile), findsNothing);

    await tapId(tester, 'qa_lens.capture_detail.calls');
    expect(find.byType(CallTile), findsNWidgets(2));

    await tapId(tester, 'qa_lens.capture_detail.layout_issues');
    expect(find.text('Overflowed by 12 pixels'), findsNothing);
    await tapId(tester, 'qa_lens.capture_detail.errors');
    expect(find.text('Bad state'), findsNothing);
  });

  testWidgets('a call opens by its row or its arrow, and hides', (
    tester,
  ) async {
    await pumpPage(tester);
    await tapId(tester, 'qa_lens.call.row_0');
    expect(find.text('request 57'), findsOneWidget);
    expect(find.text('request 58'), findsNothing);

    await tapId(tester, 'qa_lens.call.toggle_1');
    expect(find.text('request 58'), findsOneWidget);

    await tapId(tester, 'qa_lens.call.hide_0');
    expect(find.text('request 57'), findsNothing);
    expect(find.text('request 58'), findsOneWidget);
  });

  testWidgets('each block of each open call is copied on its own', (
    tester,
  ) async {
    await pumpPage(tester);
    await tapId(tester, 'qa_lens.call.row_0');
    await tapId(tester, 'qa_lens.call.row_1');
    for (final id in [
      'url_0',
      'request_headers_0',
      'query_0',
      'request_body_0',
      'response_headers_0',
      'response_body_0',
      'request_body_1',
    ]) {
      await tapId(tester, 'qa_lens.call.copy_$id');
    }
    expect(copied, [
      'GET https://qa.example.com/api/ads?page=57',
      'Accept: json',
      'page=57',
      'request 57',
      'Server: test',
      _call(57).responseBody,
      'request 58',
    ]);
  });

  testWidgets('a long body is shown in full', (tester) async {
    await pumpPage(tester);
    await tapId(tester, 'qa_lens.call.row_0');
    expect(find.text('line 29'), findsNothing);

    await tapId(tester, 'qa_lens.call.show_all_response_body_0');
    expect(find.text('line 29'), findsOneWidget);
  });

  testWidgets('every cause can be picked', (tester) async {
    await pumpPage(tester);
    await tapId(tester, 'qa_lens.call.row_0');
    for (final choice in ['app', 'backend', 'network', 'from_rules']) {
      await tapId(tester, 'qa_lens.call.change_cause_0');
      await tapId(tester, 'qa_lens.change_cause.$choice');
    }
    expect(done, ['57: app', '57: backend', '57: network', '57: null']);
  });

  testWidgets('the stack of each error is copied', (tester) async {
    await pumpPage(tester);
    await tapId(tester, 'qa_lens.capture_detail.copy_stack_0');
    await tapId(tester, 'qa_lens.capture_detail.copy_stack_1');
    expect(copied, ['#0 first', '#0 second']);
  });

  testWidgets('a screen reader reads a section title before what is in it', (
    tester,
  ) async {
    await pumpPage(tester);
    final read = tester.semantics
        .simulatedAccessibilityTraversal()
        .map((node) => node.label)
        .toList();
    final title = read.indexOf('Errors · 2');
    expect(title, isNonNegative);
    expect(read[title + 1], contains('Bad state'));
    expect(read[title + 1], isNot(contains('Null check')));
  });

  testWidgets('the calls of an unsaved capture have the same IDs', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: QaLensTheme.of(Brightness.light),
        localizationsDelegates: const [
          QaStrings.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: const Scaffold(),
      ),
    );
    unawaited(
      tester
          .state<NavigatorState>(find.byType(Navigator))
          .push(
            MaterialPageRoute<void>(
              builder: (_) => CallsPage(calls: _capture.calls, redacted: true),
            ),
          ),
    );
    await tester.pumpAndSettle();
    await tapId(tester, 'qa_lens.call.row_1');
    expect(find.text('request 58'), findsOneWidget);

    await tapId(tester, 'qa_lens.calls.back');
    expect(find.byType(CallsPage), findsNothing);
  });
}
