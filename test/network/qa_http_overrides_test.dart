import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:qa_lens/src/domain/duplicates.dart';
import 'package:qa_lens/src/network/call_record.dart';
import 'package:qa_lens/src/network/qa_http_overrides.dart';
import 'package:qa_lens/src/network/recording_http_client.dart';
import 'package:qa_lens/src/network/redactor.dart';

/// An app override that, like many bad-certificate setups, asks the
/// overrides that were installed before it for the client.
class DelegatingOverrides extends HttpOverrides {
  DelegatingOverrides(this.previous);

  final HttpOverrides? previous;
  int created = 0;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    created++;
    final client = previous?.createHttpClient(context) ?? super.createHttpClient(context);
    return client..userAgent = 'delegating-app';
  }
}

/// Finding 19: an app override that delegates to qa_lens's overrides must
/// not get its client wrapped, and each request recorded, twice.
void main() {
  late HttpServer server;
  late Uri base;
  late CallLog log;

  setUp(() async {
    HttpOverrides.global = null;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      request.response.write('ok');
      await request.response.close();
    });
    base = Uri.parse('http://${server.address.host}:${server.port}');
    log = CallLog();
  });

  tearDown(() async {
    HttpOverrides.global = null;
    await server.close(force: true);
  });

  test('an app override set after qa_lens that delegates to it records each request once', () async {
    QaHttpOverrides.install(log);
    final app = DelegatingOverrides(HttpOverrides.current);
    HttpOverrides.global = app;
    final reinstalled = QaHttpOverrides.install(log);
    expect(reinstalled.previous, same(app), reason: 'qa_lens wraps the app override again');

    final response = await http.get(base.resolve('/a'));

    expect(response.body, 'ok');
    expect(app.created, 1, reason: "the app's override still creates the client");
    expect(log.records, hasLength(1));
    final calls = markDuplicates([for (final r in log.records) r.snapshot(Redactor.none)]);
    expect(calls.where((c) => c.possibleDuplicate), isEmpty);
  });

  test('the client the app gets is wrapped once and keeps the app settings', () {
    QaHttpOverrides.install(log);
    HttpOverrides.global = DelegatingOverrides(HttpOverrides.current);
    QaHttpOverrides.install(log);

    final client = HttpClient();
    addTearDown(client.close);

    expect(client, isA<RecordingHttpClient>());
    expect(client.userAgent, 'delegating-app');
  });

  test('two requests through the delegating override are two calls, not four', () async {
    QaHttpOverrides.install(log);
    HttpOverrides.global = DelegatingOverrides(HttpOverrides.current);
    QaHttpOverrides.install(log);

    await http.get(base.resolve('/a'));
    await http.get(base.resolve('/b'));

    expect(log.records.map((r) => r.uri.path), ['/a', '/b']);
  });
}
