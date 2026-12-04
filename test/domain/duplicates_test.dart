import 'package:flutter_test/flutter_test.dart';
import 'package:qa_lens/src/domain/capture.dart';
import 'package:qa_lens/src/domain/duplicates.dart';

final t0 = DateTime.utc(2026, 12, 4, 10);

CapturedCall call(int id, int ms, {String method = 'GET', String path = '/ads', String? body, String? fingerprint}) =>
    CapturedCall(
      id: id,
      method: method,
      uri: Uri.parse('https://qa.example.com$path'),
      startedAt: t0.add(Duration(milliseconds: ms)),
      requestBody: body,
      requestFingerprint: fingerprint,
    );

void main() {
  test('the same call twice within the window: the second is a possible duplicate', () {
    final result = markDuplicates([call(1, 0), call(2, 300)]);

    expect(result[0].possibleDuplicate, isFalse);
    expect(result[0].duplicateRun, 2);
    expect(result[1].possibleDuplicate, isTrue);
    expect(result[1].duplicateOf, 1);
    expect(result[1].duplicateRun, 2);
  });

  test('the same call again after the window is not flagged', () {
    final result = markDuplicates([call(1, 0), call(2, 1500)]);
    expect(result.where((c) => c.possibleDuplicate), isEmpty);
    expect(result.every((c) => c.duplicateRun == 1), isTrue);
  });

  test('exactly at the window edge still counts', () {
    expect(markDuplicates([call(1, 0), call(2, 1000)])[1].possibleDuplicate, isTrue);
  });

  test('a run is chained: each repeat is measured from the one before', () {
    final result = markDuplicates([call(1, 0), call(2, 800), call(3, 1600)]);

    expect(result.map((c) => c.duplicateOf), [null, 1, 1]);
    expect(result.map((c) => c.duplicateRun), [3, 3, 3]);
  });

  test('a different method, URL or body is a different call', () {
    final result = markDuplicates([
      call(1, 0),
      call(2, 100, method: 'POST'),
      call(3, 200, path: '/ads?page=2'),
      call(4, 300, body: '{"a":1}'),
      call(5, 400, body: '{"a":2}'),
    ]);
    expect(result.where((c) => c.possibleDuplicate), isEmpty);
  });

  test('an identical call with another call in between is not flagged', () {
    final result = markDuplicates([call(1, 0), call(2, 100, path: '/me'), call(3, 200)]);
    expect(result.where((c) => c.possibleDuplicate), isEmpty);
    expect(result.every((c) => c.duplicateRun == 1), isTrue);
  });

  test('a call in between ends one run and the next repeat starts another', () {
    final result = markDuplicates([call(1, 0), call(2, 100), call(3, 200, path: '/me'), call(4, 300), call(5, 400)]);
    expect(result.map((c) => c.duplicateOf), [null, 1, null, null, 4]);
    expect(result.map((c) => c.duplicateRun), [2, 2, 1, 2, 2]);
  });

  test('the window can be changed', () {
    final calls = [call(1, 0), call(2, 1500)];
    expect(markDuplicates(calls, window: const Duration(seconds: 2))[1].possibleDuplicate, isTrue);
  });

  test('the original order is kept even when calls are out of time order', () {
    final result = markDuplicates([call(2, 300), call(1, 0)]);
    expect(result.map((c) => c.id), [2, 1]);
    expect(result[0].duplicateOf, 1);
  });

  test('the capture counts its possible duplicates and they survive JSON', () {
    final capture = Capture(
      id: 'c',
      createdAt: t0,
      route: RouteInfo.unknown,
      environment: CaptureEnvironment.current(),
      calls: markDuplicates([call(1, 0), call(2, 10), call(3, 20)]),
    );
    expect(capture.possibleDuplicates, 2);
    expect(Capture.fromJson(capture.toJson()).calls.map((c) => c.duplicateOf), [null, 1, 1]);
  });

  group('finding 10: the raw-call fingerprint', () {
    test('calls that look the same once masked but have different fingerprints are not flagged', () {
      final result = markDuplicates([
        call(1, 0, path: '/ads?phone=***', fingerprint: 'a'),
        call(2, 100, path: '/ads?phone=***', fingerprint: 'b'),
      ]);
      expect(result.where((c) => c.possibleDuplicate), isEmpty);
      expect(result.map((c) => c.duplicateRun), [1, 1]);
    });

    test('calls with the same fingerprint are flagged and keep the fingerprint', () {
      final result = markDuplicates([call(1, 0, fingerprint: 'a'), call(2, 100, fingerprint: 'a')]);
      expect(result.map((c) => c.duplicateOf), [null, 1]);
      expect(result.map((c) => c.requestFingerprint), ['a', 'a']);
    });

    test('without a fingerprint (captures saved before it existed) the shown values are compared', () {
      final result = markDuplicates([call(1, 0), call(2, 100), call(3, 200, body: 'x')]);
      expect(result.map((c) => c.duplicateOf), [null, 1, null]);
    });

    test('the fingerprint is not saved in the JSON', () {
      final json = call(1, 0, fingerprint: 'abc').toJson();
      expect(json.keys, isNot(contains('requestFingerprint')));
      expect(CapturedCall.fromJson(json).requestFingerprint, isNull);
    });
  });
}
