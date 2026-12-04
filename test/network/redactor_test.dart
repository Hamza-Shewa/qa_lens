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

  group('finding 3: secret spellings', () {
    test('lowercase compounds, digits, plurals and extra words are masked as keys', () {
      for (final key in [
        'refreshtoken',
        'confirmpassword',
        'cardnumber',
        'phonenumber',
        'password2',
        'passcode',
        'jwt',
        'sessionId',
        'authorization',
        'tokens',
        'cards',
        'user%5Bpassword%5D',
        'user%5Bpin%5D',
        'user[password]',
        'X-Session-Id',
      ]) {
        expect(redactor.isSensitiveKey(key), isTrue, reason: key);
      }
    });

    test('ordinary keys are still kept', () {
      for (final key in ['id', 'title', 'page', 'pages', 'ids', 'name', 'status', 'address', 'shipping', 'company']) {
        expect(redactor.isSensitiveKey(key), isFalse, reason: key);
      }
    });

    test('the same spellings are masked in JSON, query and form bodies', () {
      expect(
        redactor.redactBody(
          '{"refreshtoken":"r1","confirmpassword":"p2","cardnumber":"4111","phonenumber":"0911",'
          '"password2":"p3","passcode":"1234","jwt":"eyJ","sessionId":"s1","authorization":"Bearer b",'
          '"tokens":["t1","t2"],"cards":[{"number":"4242"}],"id":7,"title":"Ad","page":2}',
        ),
        '{"refreshtoken":"***","confirmpassword":"***","cardnumber":"***","phonenumber":"***",'
        '"password2":"***","passcode":"***","jwt":"***","sessionId":"***","authorization":"***",'
        '"tokens":"***","cards":"***","id":7,"title":"Ad","page":2}',
      );
      final uri = redactor.redactUri(Uri.parse('https://x/a?refreshtoken=r1&sessionId=s1&jwt=j&page=2&id=3'));
      expect(uri.query, 'refreshtoken=***&sessionId=***&jwt=***&page=2&id=3');
      expect(
        redactor.redactBody('user%5Bpassword%5D=hunter2&user%5Bpin%5D=0000&user%5Bname%5D=sam&title=x'),
        'user%5Bpassword%5D=***&user%5Bpin%5D=***&user%5Bname%5D=sam&title=x',
      );
    });

    test('XML elements holding a secret are masked, others kept', () {
      expect(
        redactor.redactBody('<login><user>sam</user><password>hunter2</password><ns:otp>1234</ns:otp></login>'),
        '<login><user>sam</user><password>***</password><ns:otp>***</ns:otp></login>',
      );
      expect(redactor.redactBody('<req><password>hunt'), '<req><password>***');
    });

    test('in cut-off JSON an array or object under a secret key is masked whole', () {
      final array = redactor.redactBody('{"phone":["A","B"],"name":"sam","bio":"lo');
      expect(array, '{"phone":"***","name":"sam","bio":"lo');
      final object = redactor.redactBody('{"card":{"number":"4111","exp":"12/28"},"x":1,"b":"c');
      expect(object, '{"card":"***","x":1,"b":"c');
      final open = redactor.redactBody('{"name":"sam","tokens":["A","B');
      expect(open, isNot(contains('B')));
      expect(open, startsWith('{"name":"sam","tokens":"***"'));
      expect(redactor.redactBody('{"data":{"id":1,"pin":"0000"},"z":"'), '{"data":{"id":1,"pin":"***"},"z":"');
    });

    test('headers named with a secret word are masked', () {
      final masked = redactor.redactHeaders({
        'X-Authorization': 'a',
        'X-Password': 'b',
        'X-OTP': 'c',
        'X-Access-Key': 'd',
        'X-Session-Id': 'e',
        'Accept': 'json',
        'Content-Type': 'application/json',
        'x-request-id': '7',
        'Content-Length': '12',
      });
      expect(masked, {
        'X-Authorization': '***',
        'X-Password': '***',
        'X-OTP': '***',
        'X-Access-Key': '***',
        'X-Session-Id': '***',
        'Accept': 'json',
        'Content-Type': 'application/json',
        'x-request-id': '7',
        'Content-Length': '12',
      });
    });
  });

  group('finding 4: other parts of a URL and free text', () {
    test('the password in user:password@host is masked, the user kept', () {
      final counter = MaskCounter();
      final uri = redactor.redactUri(Uri.parse('https://sam:hunter2@x.com/a?page=1'), counter);
      expect(uri.toString(), 'https://sam:***@x.com/a?page=1');
      expect(counter.count, 1);
    });

    test('userinfo without a password is treated as a token', () {
      expect(redactor.redactUri(Uri.parse('https://ghp_abc123@x.com/a')).toString(), 'https://***@x.com/a');
    });

    test('secrets in the fragment are masked like query parameters', () {
      final uri = redactor.redactUri(Uri.parse('https://x.com/cb#access_token=AT1&state=ok&expires_in=3600'));
      expect(uri.fragment, 'access_token=***&state=ok&expires_in=3600');
    });

    test('JWTs and long random path segments are masked; ids, UUIDs and words kept', () {
      const jwt = 'eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxIn0.c2lnbmF0dXJl';
      const random = 'Zq3xV9mK2pL7wR4tY8nB1cD6fG0hJ5sA';
      const uuid = '123e4567-e89b-12d3-a456-426614174000';
      final uri = redactor.redactUri(
        Uri.parse('https://x.com/reset/$random/confirm/$jwt/ads/8812/$uuid/very-long-human-readable-slug-for-an-ad'),
      );
      expect(uri.path, '/reset/***/confirm/***/ads/8812/$uuid/very-long-human-readable-slug-for-an-ad');
    });

    test('a URL inside free text is masked; text without one is unchanged', () {
      expect(
        redactor.redactMessage(
          'HttpException: Connection closed, uri = http://127.0.0.1:5000/x?token=SECRET&page=2, try again',
        ),
        'HttpException: Connection closed, uri = http://127.0.0.1:5000/x?token=***&page=2, try again',
      );
      expect(redactor.redactMessage('Bad state: no element'), 'Bad state: no element');
      expect(
        redactor.redactMessage('failed: {"password":"hunter2","user":"sam"}'),
        'failed: {"password":"***","user":"sam"}',
      );
      expect(Redactor.none.redactMessage('uri = http://x/?token=S'), 'uri = http://x/?token=S');
    });

    test('a router location keeps its path and masks its query', () {
      expect(redactor.redactLocation('/reset?token=abc&step=2'), '/reset?token=***&step=2');
      expect(redactor.redactLocation('/ads/8812?tab=info'), '/ads/8812?tab=info');
      expect(redactor.redactLocation(null), isNull);
      expect(Redactor.none.redactLocation('/reset?token=abc'), '/reset?token=abc');
    });
  });

  group('finding 7: bad percent-escapes', () {
    test('a query key or value that is not UTF-8 does not stop the snapshot', () {
      final log = CallLog();
      final badKey = log.start('GET', Uri.parse('https://x/s?q%E9=1&token=abc'));
      final badValue = log.start('GET', Uri.parse('https://x/s?q=%E9&otp=12'));

      expect(badKey.snapshot(redactor).uri.query, 'q%E9=1&token=***');
      expect(badValue.snapshot(redactor).uri.query, 'q=%E9&otp=***');
    });

    test('a bad escape in a secret key is still read and masked', () {
      expect(redactor.redactUri(Uri.parse('https://x/s?password%E9=abc')).query, 'password%E9=***');
    });
  });

  group('finding 2: the error text of a failed call', () {
    test("the call's URL in the error is replaced by the masked one", () {
      final log = CallLog();
      final record = log.start('GET', Uri.parse('http://127.0.0.1:5000/x?token=SECRET'))
        ..markError('HttpException: Connection closed, uri = http://127.0.0.1:5000/x?token=SECRET');

      final snapshot = record.snapshot(redactor);
      expect(snapshot.error, 'HttpException: Connection closed, uri = http://127.0.0.1:5000/x?token=***');
      expect(record.snapshot(Redactor.none).error, contains('token=SECRET'));
    });

    test('other URLs in the error are masked too', () {
      final record = CallLog().start('GET', Uri.parse('http://a/x'))
        ..markError('redirect to https://b/login?session_id=S1 failed');
      expect(record.snapshot(redactor).error, 'redirect to https://b/login?session_id=*** failed');
    });
  });
}
