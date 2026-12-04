import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:qa_lens/src/network/call_record.dart';
import 'package:qa_lens/src/network/qa_http_overrides.dart';
import 'package:qa_lens/src/network/redactor.dart';

/// A real local server: GET /json, POST /echo, /big (5000 bytes), /image, /drop (connection cut), /fail (500).
Future<HttpServer> startServer() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) async {
    final body = await utf8.decoder.bind(request).join();
    final response = request.response;
    switch (request.uri.path) {
      case '/json':
        response.headers.contentType = ContentType.json;
        response.write('{"ok":true}');
      case '/echo':
        response.headers.contentType = ContentType.json;
        response.write(body);
      case '/big':
        response.headers.contentType = ContentType.text;
        response.write('x' * 5000);
      case '/image':
        response.headers.contentType = ContentType('image', 'png');
        response.add([137, 80, 78, 71]);
      case '/drop':
        final socket = await response.detachSocket(writeHeaders: false);
        socket.destroy();
        return;
      case '/fail':
        response.statusCode = 500;
        response.headers.contentType = ContentType.text;
        response.write('boom');
    }
    await response.close();
  });
  return server;
}

class CountingOverrides extends HttpOverrides {
  int created = 0;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    created++;
    return super.createHttpClient(context)..userAgent = 'app-overrides';
  }
}

void main() {
  late HttpServer server;
  late CallLog log;
  late Uri base;

  setUp(() async {
    HttpOverrides.global = null;
    server = await startServer();
    base = Uri.parse('http://${server.address.host}:${server.port}');
    log = CallLog(bodyLimit: 100);
    QaHttpOverrides.install(log);
  });

  tearDown(() async {
    HttpOverrides.global = null;
    await server.close(force: true);
  });

  test('a plain HttpClient GET is recorded with status, headers, body and time', () async {
    final client = HttpClient();
    final response = await (await client.getUrl(base.resolve('/json?page=2'))).close();
    final read = await utf8.decoder.bind(response).join();
    client.close();

    expect(read, '{"ok":true}');
    final call = log.records.single;
    expect(call.method, 'GET');
    expect(call.uri.path, '/json');
    expect(call.statusCode, 200);
    expect(call.responseContentType, 'application/json');
    expect(utf8.decode(call.responseBody.bytes), '{"ok":true}');
    expect(call.duration, isNotNull);
    expect(call.snapshot(Redactor.none).pending, isFalse);
  });

  test('Dio is captured without any interceptor, request body included', () async {
    final dio = Dio(BaseOptions(baseUrl: '$base'));
    final response = await dio.post<Map<String, dynamic>>('/echo', data: {'name': 'ad'});

    expect(response.data, {'name': 'ad'});
    final call = log.records.single;
    expect(call.method, 'POST');
    expect(utf8.decode(call.requestBody.bytes), '{"name":"ad"}');
    expect(utf8.decode(call.responseBody.bytes), '{"name":"ad"}');
  });

  test('package:http is captured without any wiring', () async {
    final response = await http.post(
      base.resolve('/echo'),
      body: '{"q":1}',
      headers: {'content-type': 'application/json'},
    );

    expect(response.body, '{"q":1}');
    expect(log.records.single.requestHeaders['content-type'], contains('application/json'));
    expect(utf8.decode(log.records.single.requestBody.bytes), '{"q":1}');
  });

  test('a large body is capped in the record but reaches the app in full', () async {
    final response = await http.get(base.resolve('/big'));

    expect(response.body.length, 5000);
    final call = log.records.single;
    expect(call.responseBody.bytes.length, 100);
    expect(call.responseBody.truncated, isTrue);
    expect(call.snapshot(Redactor.none).responseBodyTruncated, isTrue);
  });

  test('a 500 response is recorded as failed', () async {
    final response = await http.get(base.resolve('/fail'));

    expect(response.statusCode, 500);
    final snapshot = log.records.single.snapshot(Redactor.none);
    expect(snapshot.failed, isTrue);
    expect(snapshot.responseBody, 'boom');
  });

  test('a connection error is recorded and still thrown to the app', () async {
    final closed = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = closed.port;
    await closed.close();

    await expectLater(http.get(Uri.parse('http://127.0.0.1:$port/x')), throwsA(isA<Object>()));

    final snapshot = log.records.single.snapshot(Redactor.none);
    expect(snapshot.error, isNotNull);
    expect(snapshot.failed, isTrue);
    expect(snapshot.pending, isFalse);
  });

  test('image downloads are marked as images', () async {
    await http.get(base.resolve('/image'));
    expect(log.records.single.isImage, isTrue);
  });

  test("the app's own overrides still create the client (bad-cert setups keep working)", () async {
    HttpOverrides.global = null;
    final appOverrides = CountingOverrides();
    HttpOverrides.global = appOverrides;
    QaHttpOverrides.install(log);

    final client = HttpClient();
    await (await client.getUrl(base.resolve('/json'))).close().then((r) => r.drain<void>());

    expect(appOverrides.created, 1);
    expect(client.userAgent, 'app-overrides');
    expect(log.records, hasLength(1));
  });

  test('overrides the app sets later are wrapped again on the next install', () async {
    final appOverrides = CountingOverrides();
    HttpOverrides.global = appOverrides;

    final reinstalled = QaHttpOverrides.install(log);

    expect(HttpOverrides.current, same(reinstalled));
    expect(reinstalled.previous, same(appOverrides));
    expect(QaHttpOverrides.install(log), same(reinstalled), reason: 'installing twice does nothing');
  });

  test('uninstall puts the previous overrides back', () {
    HttpOverrides.global = null;
    final appOverrides = CountingOverrides();
    HttpOverrides.global = appOverrides;

    QaHttpOverrides.install(log).uninstall();

    expect(HttpOverrides.current, same(appOverrides));
  });

  test('each call is tagged with the screen it started on', () async {
    final login = Object();
    final home = Object();

    log.currentRoute = () => login;
    await http.get(base.resolve('/json'));
    log.currentRoute = () => home;
    await http.get(base.resolve('/json?second'));

    expect(log.callsOn(home).map((c) => c.uri.query), ['second']);
    expect(log.callsOn(login), hasLength(1));
  });

  test('secrets are masked in the snapshot', () async {
    await http.post(
      base.resolve('/echo?token=abc&page=1'),
      headers: {'authorization': 'Bearer secret', 'content-type': 'application/json'},
      body: '{"user":"sam","password":"hunter2"}',
    );

    final call = log.records.single.snapshot(const Redactor());
    expect(call.uri.query, 'token=***&page=1');
    expect(call.requestHeaders['authorization'], '***');
    expect(call.requestBody, '{"user":"sam","password":"***"}');
    expect(call.responseBody, isNot(contains('hunter2')));
  });

  test('finding 2: a dropped connection is recorded without the secret in its error text', () async {
    await expectLater(http.get(base.resolve('/drop?token=SECRET&page=2')), throwsA(isA<Object>()));

    final record = log.records.single;
    expect(record.error, contains('token=SECRET'), reason: 'the raw error does carry the URL');
    final call = record.snapshot(const Redactor());
    expect(call.error, isNot(contains('SECRET')));
    expect(call.error, contains('/drop?token=***&page=2'));
    expect(call.uri.query, 'token=***&page=2');
  });

  test('finding 4: host/port/path calls keep the query apart from the path, so it is masked', () async {
    final client = HttpClient();
    final response = await (await client.get(base.host, base.port, '/json?token=X&page=1')).close();
    final body = await utf8.decoder.bind(response).join();
    client.close();

    expect(body, '{"ok":true}', reason: 'the server still sees /json');
    final record = log.records.single;
    expect(record.uri.path, '/json');
    expect(record.uri.query, 'token=X&page=1');
    expect(record.snapshot(const Redactor()).uri.query, 'token=***&page=1');
  });

  test('finding 9: a call still connecting is already in the log, as pending', () async {
    final client = HttpClient()
      ..connectionFactory = (uri, proxyHost, proxyPort) async =>
          ConnectionTask.fromSocket(Completer<Socket>().future, () {});
    unawaited(client.getUrl(base.resolve('/json?page=3')).then<void>((_) {}, onError: (Object _) {}));
    await Future<void>.delayed(const Duration(milliseconds: 20));

    final record = log.records.single;
    expect(record.method, 'GET');
    expect(record.uri.query, 'page=3');
    expect(record.duration, isNull);
    expect(record.snapshot(Redactor.none).pending, isTrue);
    client.close(force: true);
  });

  test('finding 9: a connect failure belongs to the screen it started on and counts the wait', () async {
    final login = Object();
    final home = Object();
    final socket = Completer<Socket>();
    final client = HttpClient()
      ..connectionFactory = (uri, proxyHost, proxyPort) async => ConnectionTask.fromSocket(socket.future, () {});

    log.currentRoute = () => login;
    final opening = client.getUrl(base.resolve('/json'));
    await Future<void>.delayed(const Duration(milliseconds: 30));
    log.currentRoute = () => home;
    socket.completeError(const SocketException('Connection refused'));
    await expectLater(opening, throwsA(isA<SocketException>()));
    client.close(force: true);

    expect(log.records, hasLength(1));
    expect(log.callsOn(login), hasLength(1));
    expect(log.callsOn(home), isEmpty);
    final record = log.records.single;
    expect(record.method, 'GET');
    expect(record.error, contains('Connection refused'));
    expect(record.duration, greaterThanOrEqualTo(const Duration(milliseconds: 30)));
  });
}
