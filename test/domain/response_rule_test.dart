import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qa_lens/qa_lens.dart';
import 'package:qa_lens/src/data/memory_capture_repository.dart';
import 'package:qa_lens/src/network/call_record.dart';
import 'package:qa_lens/src/network/redactor.dart';
import 'package:qa_lens/src/services/route_resolver.dart';

/// A response envelope whose `type` field carries the real result.
const envelope = QaResponseRule(
  field: 'type',
  values: {1: QaOutcome.success, 2: QaOutcome.error, 3: QaOutcome.info},
  otherwise: QaOutcome.error,
  message: 'messages',
);

CallRecord record(
  Object? body, {
  int status = 200,
  int bodyLimit = 64 * 1024,
  String url = 'https://qa.example.com/api/pay',
}) {
  final record = CallRecord(id: 1, method: 'POST', uri: Uri.parse(url), route: null, bodyLimit: bodyLimit);
  record
    ..statusCode = status
    ..responseContentType = 'application/json'
    ..markDone();
  record.responseBody.add(utf8.encode(body is String ? body : jsonEncode(body)));
  return record;
}

CapturedCall judged(
  Object? body, {
  int status = 200,
  List<QaResponseRule> rules = const [envelope],
  Redactor redactor = const Redactor(),
  int bodyLimit = 64 * 1024,
  String url = 'https://qa.example.com/api/pay',
}) => record(body, status: status, bodyLimit: bodyLimit, url: url).snapshot(redactor, rules: rules);

void main() {
  test('a 200 whose body says it failed is a failed call, with the reason', () {
    final call = judged({
      'type': 2,
      'messages': ['Insufficient balance', 'second'],
    });

    expect(call.failed, isTrue);
    expect(call.statusCode, 200);
    expect(call.toneStatus, 599);
    expect(call.overruled, isTrue);
    expect((call.verdict!.reason, call.verdict!.message), ('type = 2', 'Insufficient balance'));
  });

  for (final (body, outcome, failed, tone) in [
    ({'type': 1}, QaOutcome.success, false, 200),
    ({'type': '1'}, QaOutcome.success, false, 200),
    ({'type': 3}, QaOutcome.info, false, 300),
    // Any other value is an error, as `otherwise` says.
    ({'type': 9}, QaOutcome.error, true, 599),
    ({'type': null}, QaOutcome.error, true, 599),
  ]) {
    test('$body is $outcome', () {
      final call = judged(body);

      expect(call.verdict!.outcome, outcome);
      expect(call.failed, failed);
      expect(call.toneStatus, tone);
    });
  }

  test('a warning is coloured as one but is not a failure', () {
    final call = judged(
      {'status': 'warning'},
      rules: const [
        QaResponseRule(field: 'status', values: {'WARNING': QaOutcome.warning}),
      ],
    );

    expect((call.failed, call.toneStatus), (false, 400));
  });

  test('a response without the field, or not JSON, is left to its status', () {
    for (final body in <Object>[
      {'data': 1},
      'type: 2',
      '[{"type": 2}]',
    ]) {
      final call = judged(body);
      expect(call.verdict, isNull, reason: '$body');
      expect(call.failed, isFalse, reason: '$body');
    }
  });

  test('a body cut short by the size limit cannot be judged', () {
    final call = judged({'type': 2, 'pad': 'x' * 100}, bodyLimit: 40);

    expect(call.responseBodyTruncated, isTrue);
    expect(call.verdict, isNull);
  });

  test('a rule never clears an HTTP error', () {
    final call = judged({'type': 1}, status: 500);

    expect((call.failed, call.toneStatus, call.overruled), (true, 500, false));
  });

  test('every rule with an opinion gives a verdict, and the most severe decides', () {
    final call = judged(
      {
        'meta': {
          'codes': ['E1'],
        },
        'type': 1,
      },
      rules: const [
        QaResponseRule(field: 'missing', otherwise: QaOutcome.warning),
        envelope,
        QaResponseRule(field: 'meta.codes.0', values: {'e1': QaOutcome.error}, name: 'Codes'),
      ],
    );

    // In the order of the rules; the rule without its field says nothing.
    expect(call.verdicts.map((v) => (v.outcome, v.label)), [
      (QaOutcome.success, 'type = 1'),
      (QaOutcome.error, 'Codes'),
    ]);
    expect((call.verdict!.outcome, call.verdict!.reason), (QaOutcome.error, 'meta.codes.0 = E1'));
    expect(call.failed, isTrue);
  });

  test('on a tie, the first rule decides', () {
    final call = judged(
      {'a': 1, 'b': 1},
      rules: const [
        QaResponseRule(field: 'a', otherwise: QaOutcome.warning, name: 'A'),
        QaResponseRule(field: 'b', otherwise: QaOutcome.warning, name: 'B'),
      ],
    );

    expect(call.verdict!.name, 'A');
  });

  group('server error', () {
    const backend = QaResponseRule(
      field: 'type',
      values: {1: QaOutcome.success, 2: QaOutcome.error, 3: QaOutcome.serverError},
    );

    test('a 200 whose body says the server failed is a failed backend issue', () {
      final call = judged({'type': 3}, rules: const [backend]);

      expect(call.verdict!.outcome, QaOutcome.serverError);
      expect((call.failed, call.toneStatus, call.overruled), (true, 599, true));
      expect(call.issue, QaIssueOrigin.backend);
    });

    test('a 200 whose body says error, with no cause set, has an unknown cause', () {
      // An error can be either side's: the rule has to say, or the tester.
      expect(judged({'type': 2}, rules: const [backend]).issue, QaIssueOrigin.unknown);
    });

    test('a server error outranks an error from another rule', () {
      final call = judged(
        {'type': 3, 'code': 'E'},
        rules: const [
          QaResponseRule(field: 'code', otherwise: QaOutcome.error),
          backend,
        ],
      );

      expect(call.issue, QaIssueOrigin.backend);
    });

    test('a call that did not fail has no issue', () {
      expect(judged({'type': 1}, rules: const [backend]).issue, isNull);
    });
  });

  group('cause', () {
    const kyc = 'https://qa.example.com/api/CustomerInfo/GetCustomerKycInfo';
    const result = QaResponseRule(
      name: 'Result',
      field: 'type',
      values: {1: QaOutcome.success, 2: QaOutcome.error, 3: QaOutcome.serverError},
      message: 'messages',
      causes: {2: QaIssueOrigin.app},
      causeWhen: [
        QaCauseMatch(messageContains: 'لايوجد بيانات', cause: QaIssueOrigin.backend),
        QaCauseMatch(urlContains: '/customerinfo/', messageContains: 'blocked', cause: QaIssueOrigin.network),
      ],
    );

    CapturedCall withResult(
      Object? body, {
      int status = 200,
      String url = 'https://qa.example.com/api/AfradAuth/Signin',
    }) => judged(body, status: status, url: url, rules: const [result]);

    test('a value gives its cause', () {
      final call = withResult({
        'type': 2,
        'messages': ['معلومات_حساب_غير_صحيحة.ar-LY'],
      });

      expect((call.verdict!.cause, call.issue), (QaIssueOrigin.app, QaIssueOrigin.app));
    });

    test('a value matches its cause as it matches its outcome', () {
      expect(withResult({'type': '2'}).issue, QaIssueOrigin.app);
    });

    test('a message match gives another cause, whichever message of the list says it', () {
      final call = withResult({
        'type': 2,
        'messages': ['first', 'لايوجد بيانات.ar-LY.ar-LY'],
      }, url: kyc);

      expect((call.verdict!.cause, call.issue), (QaIssueOrigin.backend, QaIssueOrigin.backend));
    });

    test('every part of a match has to match, without case', () {
      expect(withResult({'type': 2, 'messages': 'Account BLOCKED'}, url: kyc).issue, QaIssueOrigin.network);
      // The message alone, or the URL alone, is not enough.
      expect(withResult({'type': 2, 'messages': 'Account blocked'}).issue, QaIssueOrigin.app);
      expect(withResult({'type': 2, 'messages': 'Other'}, url: kyc).issue, QaIssueOrigin.app);
    });

    test('a URL match works without a message', () {
      const rule = QaResponseRule(
        field: 'type',
        values: {2: QaOutcome.error},
        causeWhen: [QaCauseMatch(urlContains: 'getcustomerkycinfo', cause: QaIssueOrigin.backend)],
      );

      expect(judged({'type': 2}, url: kyc, rules: const [rule]).issue, QaIssueOrigin.backend);
      expect(judged({'type': 2}, rules: const [rule]).issue, QaIssueOrigin.unknown);
    });

    test('a match reads the real message, not the masked one', () {
      const rule = QaResponseRule(
        field: 'type',
        values: {2: QaOutcome.error},
        message: 'password',
        causeWhen: [QaCauseMatch(messageContains: 'expired', cause: QaIssueOrigin.backend)],
      );

      final call = judged({'type': 2, 'password': 'expired'}, rules: const [rule]);

      expect(call.issue, QaIssueOrigin.backend);
      expect(call.verdict!.message, isNot(contains('expired')));
    });

    test('a cause only comes with a failure', () {
      const rule = QaResponseRule(
        field: 'type',
        values: {1: QaOutcome.success, 4: QaOutcome.warning},
        causes: {1: QaIssueOrigin.backend, 4: QaIssueOrigin.app},
      );

      for (final type in [1, 4]) {
        final call = judged({'type': type}, rules: const [rule]);
        expect((call.verdict!.cause, call.issue), (null, null), reason: 'type $type');
      }
    });

    test('a server error with no cause set is a backend issue', () {
      expect(withResult({'type': 3}).issue, QaIssueOrigin.backend);
    });

    test('a cause a rule sets outranks the guess from a 4xx or 5xx', () {
      final call = withResult({'type': 2, 'messages': 'لايوجد بيانات'}, status: 404);
      expect(call.issue, QaIssueOrigin.backend);
      expect(withResult({'type': 2}, status: 500).issue, QaIssueOrigin.app);
      // Without one the status still decides.
      expect(withResult({'type': 9}, status: 404).issue, QaIssueOrigin.app);
    });

    test('the cause is saved with the verdict, and a capture saved by 0.2.0 reads', () {
      final call = withResult({'type': 2, 'messages': 'لايوجد بيانات'});
      final read = CapturedCall.fromJson((jsonDecode(jsonEncode(call.toJson())) as Map).cast<String, Object?>());

      expect(read.verdicts, call.verdicts);
      expect(read.issue, QaIssueOrigin.backend);

      final old = CallVerdict.fromJson({'outcome': 'serverError', 'reason': 'type = 3'});
      expect(old.cause, isNull);
    });
  });

  group('cause set by the tester', () {
    final error = judged({'type': 2});

    test('outranks the rules and the status', () {
      for (final call in [
        error,
        judged({'type': 1}, status: 500),
        judged({'type': 3}, status: 408),
      ]) {
        final set = call.withTesterCause(QaIssueOrigin.backend);
        expect((set.issue, set.causeSetByTester), (QaIssueOrigin.backend, true), reason: '${call.statusCode}');
      }
    });

    test('null hands the call back to the rules', () {
      final set = error.withTesterCause(QaIssueOrigin.app);

      final cleared = set.withTesterCause(null);

      expect((cleared.issue, cleared.causeSetByTester), (QaIssueOrigin.unknown, false));
    });

    test('says nothing about a call that did not fail', () {
      final fine = judged({'type': 1}).withTesterCause(QaIssueOrigin.backend);

      expect((fine.issue, fine.causeSetByTester), (null, false));
    });

    test('is saved, and keeps everything else about the call', () {
      final set = error.markedDuplicate(of: 7, run: 2).withTesterCause(QaIssueOrigin.network);

      final read = CapturedCall.fromJson((jsonDecode(jsonEncode(set.toJson())) as Map).cast<String, Object?>());

      expect((read.testerCause, read.issue), (QaIssueOrigin.network, QaIssueOrigin.network));
      expect((read.duplicateOf, read.duplicateRun), (7, 2));
      expect(read.verdicts, error.verdicts);
      expect(read.toJson(), set.toJson());
      expect(set.requestFingerprint, error.requestFingerprint);
    });
  });

  test('the HTTP status says which side failed before any rule', () {
    for (final (status, origin) in [
      (500, QaIssueOrigin.backend),
      (503, QaIssueOrigin.backend),
      (404, QaIssueOrigin.app),
      (401, QaIssueOrigin.app),
      (408, QaIssueOrigin.network),
    ]) {
      // `type = 3` would say backend; the status speaks first.
      final call = judged({'type': 1}, status: status);
      expect(call.issue, origin, reason: '$status');
    }
    final offline = CapturedCall(id: 1, method: 'GET', uri: Uri(), startedAt: DateTime(2026), error: 'SocketException');
    expect(offline.issue, QaIssueOrigin.network);
  });

  test('the verdict is decided on the real value but never shows a masked one', () {
    const rules = [
      QaResponseRule(field: 'token', values: {'expired': QaOutcome.error}, message: 'password'),
    ];
    final call = judged({'token': 'expired', 'password': 'hunter2'}, rules: rules);

    expect(call.verdict!.outcome, QaOutcome.error);
    final shown = '${call.verdict!.reason} ${call.verdict!.message}';
    expect(shown, isNot(contains('expired')));
    expect(shown, isNot(contains('hunter2')));
    expect(shown, contains('***'));
  });

  test('the verdicts are saved with the call, names included', () {
    final call = judged(
      {'type': 2, 'messages': 'No'},
      rules: const [
        envelope,
        QaResponseRule(field: 'type', values: {2: QaOutcome.serverError}, name: 'Backend'),
      ],
    );

    final read = CapturedCall.fromJson((jsonDecode(jsonEncode(call.toJson())) as Map).cast<String, Object?>());

    expect(read.verdicts, call.verdicts);
    expect(read.verdicts.map((v) => (v.name, v.message)), [(null, 'No'), ('Backend', null)]);
    expect((read.failed, read.issue, read.verdict!.name), (true, QaIssueOrigin.backend, 'Backend'));
  });

  test('a call saved by 0.1.x, with one verdict, still reads', () {
    final read = CapturedCall.fromJson({
      'id': 1,
      'method': 'GET',
      'uri': 'https://qa.example.com/a',
      'startedAt': '2026-12-01T10:00:00.000',
      'statusCode': 200,
      'verdict': {'outcome': 'error', 'reason': 'type = 2', 'message': 'No'},
    });

    expect(read.verdicts, [const CallVerdict(outcome: QaOutcome.error, reason: 'type = 2', message: 'No')]);
    expect(read.failed, isTrue);
  });

  test('a capture applies the rules from the config', () async {
    final log = CallLog();
    final route = MaterialPageRoute<void>(builder: (_) => const SizedBox());
    log.currentRoute = () => route;
    final started = log.start('GET', Uri.parse('https://qa.example.com/api/pay'));
    started
      ..statusCode = 200
      ..markDone();
    started.responseBody.add(utf8.encode('{"type": 2}'));
    final controller = QaLensController(
      repository: MemoryCaptureRepository(),
      config: const QaLensConfig(responseRules: [envelope]),
      route: () => RouteSnapshot(const RouteInfo(path: '/pay'), route),
      calls: log,
    );

    final draft = await controller.draft();

    expect(draft.calls.single.failed, isTrue);
  });
}
