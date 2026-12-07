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
      for (final key in [
        'id',
        'title',
        'page',
        'pages',
        'ids',
        'name',
        'status',
        'address',
        'shipping',
        'company',
        'userId',
        'accountId',
        'code',
      ]) {
        expect(redactor.isSensitiveKey(key), isFalse, reason: key);
      }
      // Error codes and ordinary ids survive both the JSON pass and the
      // text pass for cut-off bodies.
      const body =
          '{"code":404,"error":{"code":"NOT_FOUND","status":500},"accountId":"acc_1","userId":7,'
          '"title":"Ad","page":2,"items":["a","b"]}';
      expect(redactor.redactBody(body), body);
      expect(redactor.redactBody('$body,"bio":"lo'), '$body,"bio":"lo');
      expect(redactor.redactBody('code=404&page=2'), 'code=***&page=2', reason: 'a code parameter is always masked');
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

    test('an XML secret in CDATA or in nested elements is masked whole', () {
      expect(
        redactor.redactBody('<login><user>sam</user><password><![CDATA[hunter2]]></password></login>'),
        '<login><user>sam</user><password>***</password></login>',
      );
      expect(
        redactor.redactBody(
          '<request><secret type="otp"><value>9134</value><ttl>60</ttl></secret><user>sam</user></request>',
        ),
        '<request><secret type="otp">***</secret><user>sam</user></request>',
      );
      // Deep inside elements that are not secret.
      expect(redactor.redactBody('<a><b><token>\n  <v>abc</v>\n</token></b></a>'), '<a><b><token>***</token></b></a>');
      final counter = MaskCounter();
      redactor.redactBody('<r><password><![CDATA[x]]></password><pin>1234</pin></r>', counter);
      expect(counter.count, 2);
    });

    test('key=value secrets are masked anywhere in a text, not only at its start', () {
      expect(redactor.redactMessage('Login failed: password=hunter2 for sam'), 'Login failed: password=*** for sam');
      expect(redactor.redactBody('user=sam\npassword=hunter2\npin=1234'), 'user=sam\npassword=***\npin=***');
      // Not a secret, and not a pair: kept.
      expect(redactor.redactMessage('count=3, a = b'), 'count=3, a = b');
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

  group('review 2, finding 2: escaped JSON in a body', () {
    // Server-rendered HTML with JSON pushed into a script: every `\"` used
    // to start a scan to the end of the string (quadratic).
    String escapedPage(int size) {
      final unit = r'\"a\":\"b\",';
      return '<script>self.push("${unit * (size ~/ unit.length)}")</script>';
    }

    test('a 64 KB body of escaped JSON is masked in well under a second', () {
      final body = escapedPage(64 * 1024);
      final watch = Stopwatch()..start();
      final masked = redactor.redactBody(body);
      watch.stop();
      expect(masked, body);
      expect(watch.elapsedMilliseconds, lessThan(500));
    });

    test('a secret next to the escaped JSON is still masked, and fast', () {
      final page = escapedPage(64 * 1024);
      final body = '<html>$page<script>window.cfg = {"user":"sam","password":"x"};</script></html>';
      final watch = Stopwatch()..start();
      final masked = redactor.redactBody(body);
      watch.stop();
      expect(masked, '<html>$page<script>window.cfg = {"user":"sam","password":"***"};</script></html>');
      expect(watch.elapsedMilliseconds, lessThan(500));
    });

    test('the text pass still finds keys after a stray quote', () {
      expect(
        redactor.redactText('it is 5" long, {"password":"x","user":"sam"}'),
        'it is 5" long, {"password":"***","user":"sam"}',
      );
    });
  });

  group('review 2, finding 4: header values that hold a URL', () {
    test('Location, Referer and Link keep their path but lose the token', () {
      final counter = MaskCounter();
      final masked = redactor.redactHeaders({
        'Location': 'https://a.com/cb?access_token=SECRET1&state=ok',
        'Referer': 'https://a.com/reset?token=SECRET2',
        'Link': '<https://a.com/p?api_key=SECRET3&page=2>; rel="next"',
        'Content-Location': '/reset?token=SECRET4&step=2',
        'Access-Control-Allow-Origin': 'https://app.example.com',
        'Accept': 'json',
      }, counter);
      expect(masked, {
        'Location': 'https://a.com/cb?access_token=***&state=ok',
        'Referer': 'https://a.com/reset?token=***',
        'Link': '<https://a.com/p?api_key=***&page=2>; rel="next"',
        'Content-Location': '/reset?token=***&step=2',
        'Access-Control-Allow-Origin': 'https://app.example.com',
        'Accept': 'json',
      });
      expect(counter.count, 4);
    });

    test('Redactor.none keeps header values that hold a URL', () {
      expect(Redactor.none.redactHeaders({'Location': 'https://a.com/cb?token=S'}), {
        'Location': 'https://a.com/cb?token=S',
      });
    });
  });

  group('review 2, finding 5: secret names and shapes', () {
    const jwt = 'eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxIn0.c2lnbmF0dXJl';

    test('OTP keys are masked; a bare code only when it looks like one', () {
      for (final key in ['verificationCode', 'smsCode', 'totp', 'mfaCode', 'twoFactorCode', 'otp_code']) {
        expect(redactor.isSensitiveKey(key), isTrue, reason: key);
      }
      expect(
        redactor.redactBody('{"phone":"0911","code":"482913","n":{"code":"A1B2C3"},"x":{"code":482913}}'),
        '{"phone":"***","code":"***","n":{"code":"***"},"x":{"code":"***"}}',
      );
      expect(
        redactor.redactBody('{"code":404,"e":{"code":"NOT_FOUND"},"c":{"code":"ABCD"},"d":{"code":"12"}}'),
        '{"code":404,"e":{"code":"NOT_FOUND"},"c":{"code":"ABCD"},"d":{"code":"12"}}',
      );
      // The same in a cut-off body.
      expect(
        redactor.redactBody('{"code":"482913","e":{"code":"NOT_FOUND"},"s":404,"x":{"code":482913},"b":"lo'),
        '{"code":"***","e":{"code":"NOT_FOUND"},"s":404,"x":{"code":"***"},"b":"lo',
      );
      expect(
        redactor.redactBody('{"verificationCode":"1234","smsCode":"5678"}'),
        '{"verificationCode":"***","smsCode":"***"}',
      );
    });

    test('code in an OAuth callback URL is masked', () {
      final uri = redactor.redactUri(Uri.parse('https://a.com/cb?code=4%2F0AXabc&state=ok'));
      expect(uri.query, 'code=***&state=ok');
      expect(redactor.redactLocation('/cb?code=4%2F0AX&state=ok'), '/cb?code=***&state=ok');
    });

    test('a JWT under an ordinary key is masked, in parsed and cut-off JSON', () {
      expect(
        redactor.redactBody('{"refresh":"$jwt","access":"$jwt","list":["$jwt","ok"],"user":"sam"}'),
        '{"refresh":"***","access":"***","list":["***","ok"],"user":"sam"}',
      );
      expect(
        redactor.redactBody('{"refresh":"$jwt","list":["$jwt","ok"],"user":"sam","bio":"lo'),
        '{"refresh":"***","list":["***","ok"],"user":"sam","bio":"lo',
      );
    });

    test('a header whose last word is key is masked', () {
      expect(
        redactor.redactHeaders({
          'Ocp-Apim-Subscription-Key': 'k1',
          'X-Functions-Key': 'k2',
          'X-Goog-Api-Key': 'k3',
          'Idempotency-Key': '3f1c',
          'Keep-Alive': 'timeout=5',
          'X-Trace': jwt,
        }),
        {
          'Ocp-Apim-Subscription-Key': '***',
          'X-Functions-Key': '***',
          'X-Goog-Api-Key': '***',
          'Idempotency-Key': '3f1c',
          'Keep-Alive': 'timeout=5',
          'X-Trace': '***',
        },
      );
    });

    test('ID-style keys are masked; plain ids are kept', () {
      for (final key in [
        'idNumber',
        'id_number',
        'civil_id',
        'civilId',
        'passportNumber',
        'passport_no',
        'account_number',
        'accountNumber',
        'accountnumber',
        'securityAnswer',
        'seed',
        'seedPhrase',
        'mnemonic',
      ]) {
        expect(redactor.isSensitiveKey(key), isTrue, reason: key);
      }
      for (final key in ['id', 'userId', 'accountId', 'account', 'orderNumber', 'number']) {
        expect(redactor.isSensitiveKey(key), isFalse, reason: key);
      }
    });

    test('name/value pairs naming a secret mask the value', () {
      expect(
        redactor.redactBody(
          '[{"name":"password","value":"hunter2"},{"key":"otp","value":"1234"},{"name":"lang","value":"ar"}]',
        ),
        '[{"name":"password","value":"***"},{"key":"***","value":"***"},{"name":"lang","value":"ar"}]',
      );
      expect(redactor.redactBody('[{"value":"hunter2","Name":"password"}]'), '[{"value":"***","Name":"password"}]');
      // Cut off: name before value is caught; another object in between stops it.
      expect(
        redactor.redactBody('[{"name":"password","value":"hunter2"},{"name":"lang"},{"value":"ar"},{"x":"lo'),
        '[{"name":"password","value":"***"},{"name":"lang"},{"value":"ar"},{"x":"lo',
      );
      expect(
        redactor.redactBody('[{"name":"password","type":"text"},{"value":"ar"},{"x":"lo'),
        '[{"name":"password","type":"text"},{"value":"ar"},{"x":"lo',
      );
    });
  });

  group('review 2, finding 6: CORS headers', () {
    test('Access-Control headers name other headers and are kept', () {
      final headers = {
        'Access-Control-Allow-Headers': 'Authorization, X-Api-Key',
        'Access-Control-Expose-Headers': 'X-Session-Id, Set-Cookie',
        'Access-Control-Allow-Credentials': 'true',
      };
      expect(redactor.redactHeaders(headers), headers);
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
