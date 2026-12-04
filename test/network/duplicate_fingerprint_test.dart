import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:qa_lens/src/domain/capture.dart';
import 'package:qa_lens/src/domain/duplicates.dart';
import 'package:qa_lens/src/network/call_record.dart';
import 'package:qa_lens/src/network/qa_http_overrides.dart';
import 'package:qa_lens/src/network/redactor.dart';

/// Finding 10: a possible duplicate is decided on the raw call, not on the
/// masked one, so two calls that differ only in a masked value are not
/// flagged.
void main() {
  const masking = Redactor();

  /// Records the calls back to back and marks duplicates the way the
  /// controller does: on masked snapshots.
  List<CapturedCall> marked(CallLog log, List<CallRecord Function(CallLog log)> calls) {
    final records = [for (final start in calls) start(log)];
    return markDuplicates([for (final r in records) r.snapshot(masking)]);
  }

  CallRecord Function(CallLog) get(String url) =>
      (log) => log.start('GET', Uri.parse(url));

  CallRecord Function(CallLog) post(String url, List<int> body, {String type = 'application/json'}) =>
      (log) => log.start('POST', Uri.parse(url))
        ..requestContentType = type
        ..requestBody.add(body);

  test('?phone=111 then ?phone=222: masked the same, but not a duplicate', () {
    final calls = marked(CallLog(), [get('https://qa/x?phone=111'), get('https://qa/x?phone=222')]);

    expect(calls.map((c) => c.uri.query), ['phone=***', 'phone=***'], reason: 'both are shown masked');
    expect(calls.where((c) => c.possibleDuplicate), isEmpty);
    expect(calls.map((c) => c.duplicateRun), [1, 1]);
  });

  test('the same masked value sent twice is still a possible duplicate', () {
    final calls = marked(CallLog(), [get('https://qa/x?phone=111'), get('https://qa/x?phone=111')]);

    expect(calls.map((c) => c.duplicateOf), [null, calls.first.id]);
    expect(calls.map((c) => c.duplicateRun), [2, 2]);
  });

  test('two different OTPs or passwords in the body are not duplicates', () {
    final calls = marked(CallLog(), [
      post('https://qa/verify', utf8.encode('{"otp":"1111"}')),
      post('https://qa/verify', utf8.encode('{"otp":"2222"}')),
      post('https://qa/login', utf8.encode('{"password":"a"}')),
      post('https://qa/login', utf8.encode('{"password":"b"}')),
    ]);

    expect(calls[0].requestBody, calls[1].requestBody, reason: 'masked bodies look the same');
    expect(calls.where((c) => c.possibleDuplicate), isEmpty);
  });

  test('same-size binary uploads with different bytes are not duplicates; the same bytes are', () {
    const type = 'application/octet-stream';
    final calls = marked(CallLog(), [
      post('https://qa/upload', [1, 2, 3, 4], type: type),
      post('https://qa/upload', [5, 6, 7, 8], type: type),
      post('https://qa/upload', [5, 6, 7, 8], type: type),
    ]);

    expect(calls[0].requestBody, calls[1].requestBody, reason: 'both are shown as "<4 bytes of ...>"');
    expect(calls.map((c) => c.duplicateOf), [null, null, calls[1].id]);
  });

  test('bodies equal in the first 64 KB but not after are not duplicates', () {
    final head = List<int>.filled(CallLog.defaultBodyLimit, 0x61);
    final calls = marked(CallLog(), [
      post('https://qa/big', [...head, 0x62], type: 'text/plain'),
      post('https://qa/big', [...head, 0x63], type: 'text/plain'),
    ]);

    expect(calls.every((c) => c.requestBodyTruncated), isTrue);
    expect(calls[0].requestBody, calls[1].requestBody, reason: 'the kept 64 KB are the same');
    expect(calls.where((c) => c.possibleDuplicate), isEmpty);
  });

  test('a body sent in chunks matches the same body sent at once', () {
    final calls = marked(CallLog(), [
      post('https://qa/x', utf8.encode('{"otp":"1234"}')),
      (log) => log.start('POST', Uri.parse('https://qa/x'))
        ..requestContentType = 'application/json'
        ..requestBody.add(utf8.encode('{"otp":'))
        ..requestBody.add(utf8.encode('"1234"}')),
    ]);

    expect(calls[1].duplicateOf, calls[0].id);
  });

  test('the raw values never reach the snapshot or its JSON, only the masked ones', () {
    final record = CallLog().start('POST', Uri.parse('https://qa/x?phone=5551234'))
      ..requestContentType = 'application/json'
      ..requestBody.add(utf8.encode('{"otp":"987654"}'));

    final snapshot = record.snapshot(masking);
    final json = jsonEncode(snapshot.toJson());

    expect(json, isNot(contains('5551234')));
    expect(json, isNot(contains('987654')));
    expect(json, isNot(contains('ingerprint')), reason: 'the fingerprint is not saved');
    expect(CapturedCall.fromJson(snapshot.toJson()).requestFingerprint, isNull);
    expect(snapshot.requestFingerprint, isNotNull);
    expect(snapshot.requestFingerprint, isNot(contains('5551234')));
  });

  group('through a real HttpClient', () {
    late HttpServer server;
    late CallLog log;
    late Uri base;

    setUp(() async {
      HttpOverrides.global = null;
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        await request.drain<void>();
        request.response.headers.contentType = ContentType.json;
        request.response.write('{"ok":true}');
        await request.response.close();
      });
      base = Uri.parse('http://${server.address.host}:${server.port}');
      log = CallLog();
      QaHttpOverrides.install(log);
    });

    tearDown(() async {
      HttpOverrides.global = null;
      await server.close(force: true);
    });

    List<CapturedCall> snapshots() => markDuplicates([for (final r in log.records) r.snapshot(masking)]);

    test('two OTPs posted one after the other are not flagged', () async {
      final headers = {'content-type': 'application/json'};
      await http.post(base.resolve('/verify?phone=111'), headers: headers, body: '{"otp":"1111"}');
      await http.post(base.resolve('/verify?phone=111'), headers: headers, body: '{"otp":"2222"}');

      final calls = snapshots();
      expect(calls, hasLength(2));
      expect(calls[0].requestBody, calls[1].requestBody);
      expect(calls.where((c) => c.possibleDuplicate), isEmpty);
    });

    test('the same request sent twice is flagged', () async {
      final headers = {'content-type': 'application/json'};
      await http.post(base.resolve('/verify?phone=111'), headers: headers, body: '{"otp":"1111"}');
      await http.post(base.resolve('/verify?phone=111'), headers: headers, body: '{"otp":"1111"}');

      final calls = snapshots();
      expect(calls.map((c) => c.duplicateRun), [2, 2]);
      expect(calls[1].duplicateOf, calls[0].id);
    });
  });
}
