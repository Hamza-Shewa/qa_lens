import 'dart:convert';

/// Masks secrets in headers, query parameters and bodies before a call is
/// saved or shared. The default lists match netlens's `NetLensRedaction`, so
/// both tools hide the same things.
class Redactor {
  const Redactor({
    this.headers = defaultHeaders,
    this.bodyFields = defaultBodyFields,
    this.queryParameters = defaultQueryParameters,
    this.mask = '***',
  });

  /// Masks nothing.
  static const none = Redactor(headers: {}, bodyFields: {}, queryParameters: {});

  static const defaultHeaders = {
    'authorization',
    'proxy-authorization',
    'cookie',
    'set-cookie',
    'x-api-key',
    'x-auth-token',
    'x-access-token',
    'x-csrf-token',
    'x-xsrf-token',
  };

  static const defaultBodyFields = {
    'password',
    'new_password',
    'old_password',
    'passwd',
    'secret',
    'client_secret',
    'token',
    'access_token',
    'refresh_token',
    'id_token',
    'accesstoken',
    'refreshtoken',
    'api_key',
    'apikey',
  };

  static const defaultQueryParameters = {'token', 'access_token', 'api_key', 'apikey', 'key', 'signature', 'sig'};

  final Set<String> headers;
  final Set<String> bodyFields;
  final Set<String> queryParameters;
  final String mask;

  static bool _has(Set<String> names, String name) {
    final lower = name.toLowerCase();
    return names.any((n) => n.toLowerCase() == lower);
  }

  Map<String, String> redactHeaders(Map<String, String> values) => {
    for (final e in values.entries) e.key: _has(headers, e.key) ? mask : e.value,
  };

  Uri redactUri(Uri uri) {
    if (!uri.hasQuery || queryParameters.isEmpty) return uri;
    final query = uri.query
        .split('&')
        .map((pair) {
          final eq = pair.indexOf('=');
          final name = Uri.decodeQueryComponent(eq < 0 ? pair : pair.substring(0, eq));
          return eq >= 0 && _has(queryParameters, name) ? '${pair.substring(0, eq)}=$mask' : pair;
        })
        .join('&');
    return uri.replace(query: query);
  }

  /// Masks [bodyFields] in a JSON or form body. Bodies cut short by the size
  /// limit are no longer valid JSON, so a text pass catches those too.
  String? redactBody(String? body) {
    if (body == null || body.isEmpty || bodyFields.isEmpty) return body;
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map || decoded is List) return jsonEncode(_redactJson(decoded));
    } on FormatException {
      // Not complete JSON: fall through to the text pass.
    }
    var text = body;
    for (final field in bodyFields) {
      final name = RegExp.escape(field);
      text = text
          .replaceAllMapped(
            RegExp('("$name"\\s*:\\s*)("(?:[^"\\\\]|\\\\.)*"?|[^,}\\]\\s]+)', caseSensitive: false),
            (m) => '${m[1]}"$mask"',
          )
          .replaceAllMapped(RegExp('(^|&)($name)=[^&]*', caseSensitive: false), (m) => '${m[1]}${m[2]}=$mask');
    }
    return text;
  }

  Object? _redactJson(Object? value) => switch (value) {
    Map() => {for (final e in value.entries) '${e.key}': _has(bodyFields, '${e.key}') ? mask : _redactJson(e.value)},
    List() => [for (final item in value) _redactJson(item)],
    _ => value,
  };
}
