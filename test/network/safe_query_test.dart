import 'package:flutter_test/flutter_test.dart';
import 'package:qa_lens/src/network/safe_query.dart';

void main() {
  test('good escapes, + and repeated names decode like Uri.queryParametersAll', () {
    final uri = Uri.parse('https://x/s?q=caf%C3%A9+au+lait&tag=a&tag=b&flag');
    expect(queryParametersAllSafely(uri), uri.queryParametersAll);
    expect(queryParametersAllSafely(uri), {
      'q': ['café au lait'],
      'tag': ['a', 'b'],
      'flag': [''],
    });
  });

  test('a name or value that is not UTF-8 is kept raw, the rest still decoded', () {
    expect(queryParametersAllSafely(Uri.parse('https://x/s?q=%E9&n%E9=1&city=Tr%C3%ADpoli')), {
      'q': ['%E9'],
      'n%E9': ['1'],
      'city': ['Trípoli'],
    });
  });

  test('single components fall back to the raw text', () {
    expect(decodeQueryComponentSafely('a%20b+c'), 'a b c');
    expect(decodeQueryComponentSafely('%E9'), '%E9');
    expect(decodeQueryComponentSafely('%ZZ'), '%ZZ');
  });

  test('no query gives an empty map', () {
    expect(queryParametersAllSafely(Uri.parse('https://x/s')), isEmpty);
    expect(queryParametersAllSafely(Uri.parse('https://x/s?')), isEmpty);
  });
}
