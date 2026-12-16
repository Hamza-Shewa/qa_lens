import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:qa_lens/src/domain/capture.dart';

Capture sample() => Capture(
  id: 'c1',
  createdAt: DateTime.utc(2026, 12, 4, 10, 30),
  route: const RouteInfo(path: '/login/home/ads/ad', location: '/ads/7?tab=info'),
  environment: const CaptureEnvironment(
    buildMode: 'debug',
    layoutChecks: true,
    networkCapture: true,
    screen: '1080×2400 @2.6x',
    locale: 'ar-LY',
    darkMode: true,
  ),
  note: 'الزر لا يعمل',
  responsible: 'Backend',
  blocker: true,
  hiddenImageCalls: 3,
  hasScreenshot: true,
  calls: [
    CapturedCall(
      id: 1,
      method: 'POST',
      uri: Uri.parse('https://qa.example.com/ads?page=2'),
      startedAt: DateTime.utc(2026, 12, 4, 10, 29),
      duration: const Duration(milliseconds: 412),
      statusCode: 500,
      requestHeaders: const {'content-type': 'application/json'},
      requestBody: '{"a":1}',
      responseBody: 'boom',
      responseBodyTruncated: true,
    ),
    CapturedCall(id: 2, method: 'GET', uri: Uri.parse('https://qa.example.com/me'), startedAt: DateTime.utc(2026)),
  ],
  layoutIssues: [
    LayoutIssue(
      kind: LayoutIssueKind.overflow,
      message: 'A RenderFlex overflowed by 42 pixels on the right.',
      location: 'lib/ads/ad_page.dart:42:7',
      widget: 'Row',
      count: 2,
      firstSeen: DateTime.utc(2026, 12, 4, 10, 29, 30),
    ),
  ],
  errors: [CapturedError(message: 'Bad state: no ad', stack: '#0 main', time: DateTime.utc(2026), count: 4)],
);

void main() {
  test('a capture survives a JSON round trip unchanged', () {
    final original = sample();
    final restored = Capture.fromJson((jsonDecode(jsonEncode(original.toJson())) as Map).cast<String, Object?>());

    expect(restored.toJson(), original.toJson());
    expect(restored.route.display, '/ads/7?tab=info');
    expect(restored.note, 'الزر لا يعمل');
    expect(restored.responsible, 'Backend');
    expect(restored.blocker, isTrue);
    expect(restored.calls.first.duration, const Duration(milliseconds: 412));
    expect(restored.layoutIssues.single.kind, LayoutIssueKind.overflow);
    expect(restored.environment.screen, '1080×2400 @2.6x');
    expect(restored.environment.locale, 'ar-LY');
    expect(restored.environment.darkMode, isTrue);
  });

  test('a capture saved before there was a responsible department still loads, with none', () {
    final json = sample().toJson()..remove('responsible');

    expect(Capture.fromJson(json).responsible, isNull);
  });

  test('a review trims the responsible department, and a blank one removes it', () {
    Capture reviewed(String? responsible) => sample().reviewed(note: 'n', responsible: responsible, blocker: false);

    expect(reviewed(' Core Banking ').responsible, 'Core Banking');
    expect(reviewed('  ').responsible, isNull);
    expect(reviewed(null).responsible, isNull);
  });

  test('changing the cause of a call or the note keeps the responsible department', () {
    expect(sample().withCallCause(1, QaIssueOrigin.app).responsible, 'Backend');
    expect(sample().copyWith(note: 'other').responsible, 'Backend');
  });

  test('a call with a 4xx/5xx status or an error counts as failed', () {
    final calls = sample().calls;
    expect(calls[0].failed, isTrue);
    expect(calls[1].failed, isFalse);
    expect(sample().failedCalls, 1);
  });

  test('a call with no duration and no error is pending', () {
    expect(sample().calls[1].pending, isTrue);
    expect(sample().calls[0].pending, isFalse);
  });

  test('route display falls back to the stack path without a router', () {
    expect(const RouteInfo(path: '/login/home').display, '/login/home');
  });

  test('a new capture is not a blocker unless set', () {
    final capture = Capture(
      id: 'x',
      createdAt: DateTime.utc(2026),
      route: RouteInfo.unknown,
      environment: CaptureEnvironment.current(),
    );
    expect(capture.blocker, isFalse);
  });

  test('an unknown layout issue kind reads back as other', () {
    final json = sample().layoutIssues.single.toJson()..['kind'] = 'somethingNew';
    expect(LayoutIssue.fromJson(json).kind, LayoutIssueKind.other);
  });
}
