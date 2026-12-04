import 'package:flutter_test/flutter_test.dart';
import 'package:qa_lens/src/network/call_record.dart';
import 'package:qa_lens/src/network/redactor.dart';

void main() {
  const redactor = Redactor();

  test('nested JSON fields are masked, others kept', () {
    expect(
      redactor.redactBody('{"data":{"access_token":"t1","items":[{"Password":"p"}],"id":3}}'),
      '{"data":{"access_token":"***","items":[{"Password":"***"}],"id":3}}',
    );
  });

  test('a body cut short by the size limit is still masked', () {
    final cut = redactor.redactBody('{"user":"sam","refresh_token":"abcdef","bio":"lo');
    expect(cut, isNot(contains('abcdef')));
    expect(cut, contains('"refresh_token":"***"'));
  });

  test('form bodies are masked', () {
    expect(redactor.redactBody('user=sam&password=hunter2&x=1'), 'user=sam&password=***&x=1');
  });

  test('header names match regardless of case', () {
    expect(redactor.redactHeaders({'Authorization': 'Bearer x', 'Accept': 'json'}), {
      'Authorization': '***',
      'Accept': 'json',
    });
  });

  test('Redactor.none leaves everything as is', () {
    expect(Redactor.none.redactBody('{"password":"p"}'), '{"password":"p"}');
  });

  test('the body buffer keeps only the limit but counts everything', () {
    final buffer = BodyBuffer(4)
      ..add([1, 2, 3])
      ..add([4, 5, 6]);
    expect(buffer.bytes, [1, 2, 3, 4]);
    expect(buffer.total, 6);
    expect(buffer.truncated, isTrue);
  });

  test('by default a 5 KB body is kept whole, so it can be shown in full', () {
    final log = CallLog();
    final record = log.start('GET', Uri.parse('https://x/big'))..responseBody.add(List.filled(5000, 120));
    expect(record.responseBody.truncated, isFalse);
    expect(record.snapshot(Redactor.none).responseBody, hasLength(5000));
  });

  test('the call log keeps at most maxCalls, dropping the oldest', () {
    final log = CallLog(maxCalls: 2);
    for (var i = 0; i < 3; i++) {
      log.start('GET', Uri.parse('https://x/$i'));
    }
    expect(log.records.map((r) => r.uri.path), ['/1', '/2']);
  });
}
