import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// A made-up classifieds API served from the device itself. The data and
/// the token are fake.
class DemoApi {
  DemoApi._(this._server);

  final HttpServer _server;

  Uri get baseUrl => Uri.parse('http://${_server.address.host}:${_server.port}');

  static Future<DemoApi> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen(_handle);
    return DemoApi._(server);
  }

  static final _ads = [
    for (final (i, title) in [
      'Toyota Corolla 2019',
      '2-bedroom flat, city centre',
      'iPhone 14, 128 GB',
      'Office desk and chair',
      'Mountain bike',
      'Washing machine, 8 kg',
    ].indexed)
      {'id': 8810 + i, 'title': title, 'price': 1250 * (i + 3), 'currency': 'SAR', 'city': 'Riyadh'},
  ];

  static Future<void> _handle(HttpRequest request) async {
    final path = request.uri.path;
    final body = await utf8.decodeStream(request);
    await Future<void>.delayed(Duration(milliseconds: 80 + path.length * 4));

    final (status, json) = switch ((request.method, path.split('/').where((s) => s.isNotEmpty).toList())) {
      ('POST', ['api', 'login']) when body.contains('password') => (
        200,
        {
          'token': 'eyJhbGciOiJIUzI1NiJ9.demo-token.c2lnbmF0dXJl',
          'user': {'id': 41, 'name': 'QA Tester'},
        },
      ),
      ('GET', ['api', 'ads']) => (200, {'items': _ads, 'page': 1}),
      ('GET', ['api', 'ads', final id]) => (
        200,
        {
          ..._ads.firstWhere((ad) => '${ad['id']}' == id, orElse: () => _ads.first),
          'description': 'Well kept, one owner. Price is negotiable and includes delivery to any city.',
          'seller': {'name': 'Abdullah', 'phone': '+966 5• ••• ••12'},
          // Another bug to find: a 200 whose body says the backend failed.
          'type': id == '8812' ? 3 : 1,
          if (id == '8812') 'messages': ['Seller service timed out'],
        },
      ),
      // The bug to find: the view counter is down.
      ('POST', ['api', 'ads', _, 'view']) => (500, {'error': 'view counter unavailable', 'traceId': 'a1f3c9'}),
      _ => (404, {'error': 'not found'}),
    };

    request.response
      ..statusCode = status
      ..headers.contentType = ContentType.json
      ..headers.set('x-request-id', 'req-${DateTime.now().microsecondsSinceEpoch}')
      ..write(jsonEncode(json));
    await request.response.close();
  }
}
