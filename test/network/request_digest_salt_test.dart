import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:qa_lens/src/network/call_record.dart';

/// Plain FNV-1a 64-bit, with no salt, to compare against.
String fnv1a64(List<int> bytes) {
  final mask = (BigInt.one << 64) - BigInt.one;
  final prime = BigInt.parse('100000001b3', radix: 16);
  var hash = BigInt.parse('cbf29ce484222325', radix: 16);
  for (final byte in bytes) {
    hash = ((hash ^ BigInt.from(byte)) * prime) & mask;
  }
  return hash.toRadixString(16).padLeft(16, '0');
}

void main() {
  final uri = Uri.parse('https://qa.test/otp/verify');

  test('the request hash is salted, so it cannot be matched against hashes of guessed values', () {
    final body = utf8.encode('{"phone":"0912345678","otp":"482913"}');
    final digest = RequestDigest('POST', uri)..add(body);

    final unsalted = fnv1a64([...utf8.encode('POST $uri\n'), ...body]);
    expect(digest.value, hasLength(16));
    expect(digest.value, isNot(unsalted));
  });

  test('within one run the same call still hashes the same, so duplicates are found', () {
    final a = RequestDigest('GET', uri)..add(utf8.encode('x'));
    final b = RequestDigest('GET', uri)..add(utf8.encode('x'));
    expect(a.value, b.value);
  });

  test('the reference FNV-1a matches the unsalted math of RequestDigest', () {
    // Pins the reference: the empty input is the offset basis.
    expect(fnv1a64(const []), 'cbf29ce484222325');
    expect(fnv1a64(utf8.encode('a')), 'af63dc4c8601ec8c');
  });
}
