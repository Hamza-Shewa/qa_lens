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

  test('keys are matched by word, in any spelling (design §9)', () {
    for (final key in [
      'accessToken',
      'refresh_token',
      'new-password',
      'otp',
      'pin',
      'phoneNumber',
      'card_number',
      'cvv',
      'iban',
      'nationalId',
      'national_id',
      'client_secret',
      'api_key',
    ]) {
      expect(redactor.isSensitiveKey(key), isTrue, reason: key);
    }
  });

  test('words that only contain a sensitive word are kept', () {
    for (final key in ['shipping', 'spinner', 'company', 'opinion', 'keyboard', 'id', 'name']) {
      expect(redactor.isSensitiveKey(key), isFalse, reason: key);
    }
  });

  test('token and secret headers are masked, other headers kept', () {
    expect(
      redactor.redactHeaders({'x-auth-token': 't', 'X-Client-Secret': 's', 'Set-Cookie': 'c', 'x-request-id': '7'}),
      {'x-auth-token': '***', 'X-Client-Secret': '***', 'Set-Cookie': '***', 'x-request-id': '7'},
    );
  });

  test('query parameters are masked by key', () {
    final uri = redactor.redactUri(Uri.parse('https://x/verify?otp=123456&phone=0911&page=2'));
    expect(uri.queryParameters, {'otp': '***', 'phone': '***', 'page': '2'});
  });

  test('a sensitive key holding an object is masked whole', () {
    expect(redactor.redactBody('{"card":{"number":"4111","exp":"12/28"},"amount":5}'), '{"card":"***","amount":5}');
  });

  test('the counter counts every masked value', () {
    final counter = MaskCounter();
    redactor.redactHeaders({'Authorization': 'a', 'Accept': 'b'}, counter);
    redactor.redactUri(Uri.parse('https://x/?pin=1&q=2'), counter);
    redactor.redactBody('{"password":"p","otp":"1","user":"u"}', counter);
    redactor.redactBody('user=sam&token=abc', counter);
    expect(counter.count, 5);
  });

  test('a call snapshot records how many values were masked', () {
    final log = CallLog();
    final record = log.start('POST', Uri.parse('https://x/login?otp=1'))
      ..requestHeaders = {'authorization': 'Bearer t'}
      ..requestBody.add('{"password":"p"}'.codeUnits);
    expect(record.snapshot(redactor).masked, 3);
    expect(record.snapshot(Redactor.none).masked, 0);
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
