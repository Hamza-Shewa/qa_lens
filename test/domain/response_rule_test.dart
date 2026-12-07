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
  values: {1: HttpOutcome.success, 2: HttpOutcome.error, 3: HttpOutcome.info},
  otherwise: HttpOutcome.error,
  message: 'messages',
);

CallRecord record(Object? body, {int status = 200, int bodyLimit = 64 * 1024}) {
  final record = CallRecord(
    id: 1,
    method: 'POST',
    uri: Uri.parse('https://qa.example.com/api/pay'),
    route: null,
    bodyLimit: bodyLimit,
  );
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
}) => record(body, status: status, bodyLimit: bodyLimit).snapshot(redactor, rules: rules);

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
    ({'type': 1}, HttpOutcome.success, false, 200),
    ({'type': '1'}, HttpOutcome.success, false, 200),
    ({'type': 3}, HttpOutcome.info, false, 300),
    // Any other value is an error, as `otherwise` says.
    ({'type': 9}, HttpOutcome.error, true, 599),
    ({'type': null}, HttpOutcome.error, true, 599),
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
        QaResponseRule(field: 'status', values: {'WARNING': HttpOutcome.warning}),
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

  test('nested paths, and the first rule with a verdict wins', () {
    final call = judged(
      {
        'meta': {
          'codes': ['E1'],
        },
        'type': 1,
      },
      rules: const [
        QaResponseRule(field: 'missing', otherwise: HttpOutcome.warning),
        QaResponseRule(field: 'meta.codes.0', values: {'e1': HttpOutcome.error}),
        envelope,
      ],
    );

    expect((call.verdict!.outcome, call.verdict!.reason), (HttpOutcome.error, 'meta.codes.0 = E1'));
  });

  test('the verdict is decided on the real value but never shows a masked one', () {
    const rules = [
      QaResponseRule(field: 'token', values: {'expired': HttpOutcome.error}, message: 'password'),
    ];
    final call = judged({'token': 'expired', 'password': 'hunter2'}, rules: rules);

    expect(call.verdict!.outcome, HttpOutcome.error);
    final shown = '${call.verdict!.reason} ${call.verdict!.message}';
    expect(shown, isNot(contains('expired')));
    expect(shown, isNot(contains('hunter2')));
    expect(shown, contains('***'));
  });

  test('the verdict is saved with the call', () {
    final call = judged({'type': 2, 'messages': 'No'});

    final read = CapturedCall.fromJson((jsonDecode(jsonEncode(call.toJson())) as Map).cast<String, Object?>());

    expect(
      (read.failed, read.verdict!.outcome, read.verdict!.reason, read.verdict!.message),
      (true, HttpOutcome.error, 'type = 2', 'No'),
    );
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
