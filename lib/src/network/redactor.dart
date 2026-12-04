import 'dart:convert';

/// Counts the values a [Redactor] masked, for the "Redaction on: 2 values
/// shown as ***" line.
class MaskCounter {
  int count = 0;
}

/// Masks secrets in headers, query parameters and bodies before a call is
/// saved or shared.
///
/// Keys are matched by word, so `accessToken`, `x-refresh-token`,
/// `card_number` and `nationalId` are all caught without listing every
/// spelling. The word lists cover netlens's defaults plus the ones the
/// qa_lens design adds (otp, pin, phone, card, cvv, iban, national id).
class Redactor {
  const Redactor({
    this.headers = defaultHeaders,
    this.headerWords = defaultHeaderWords,
    this.keyWords = defaultKeyWords,
    this.keys = defaultKeys,
    this.mask = '***',
    this.enabled = true,
  });

  /// Masks nothing.
  static const none = Redactor(enabled: false);

  /// Header names masked as a whole.
  static const defaultHeaders = {
    'authorization',
    'proxy-authorization',
    'cookie',
    'set-cookie',
    'x-api-key',
    'x-csrf-token',
    'x-xsrf-token',
  };

  /// A header whose name contains one of these words is masked
  /// (`x-auth-token`, `x-client-secret`).
  static const defaultHeaderWords = {'token', 'secret', 'apikey'};

  /// A body or query key made of one of these words is masked
  /// (`password`, `new_password`, `accessToken`, `card-number`).
  static const defaultKeyWords = {
    'password',
    'passwd',
    'pwd',
    'secret',
    'token',
    'apikey',
    'otp',
    'pin',
    'phone',
    'mobile',
    'msisdn',
    'card',
    'pan',
    'cvv',
    'cvc',
    'iban',
    'signature',
    'sig',
  };

  /// Keys masked as a whole even though no word above matches.
  static const defaultKeys = {'key', 'api_key', 'nationalid', 'national_id', 'nid', 'ssn'};

  final Set<String> headers;
  final Set<String> headerWords;
  final Set<String> keyWords;
  final Set<String> keys;
  final String mask;

  /// False turns all masking off (`QaLens(redact: false)`).
  final bool enabled;

  static final _words = RegExp(r'[A-Z]?[a-z0-9]+|[A-Z]+(?![a-z])');

  /// `accessToken` → [access, token]; `X-API-KEY` → [x, api, key].
  static List<String> words(String name) => [for (final m in _words.allMatches(name)) m[0]!.toLowerCase()];

  bool isSensitiveHeader(String name) {
    if (!enabled) return false;
    final lower = name.toLowerCase();
    if (headers.contains(lower)) return true;
    final joined = words(name).join();
    return headerWords.any(joined.contains);
  }

  bool isSensitiveKey(String name) {
    if (!enabled) return false;
    final lower = name.toLowerCase();
    if (keys.contains(lower)) return true;
    final parts = words(name);
    if (parts.any(keyWords.contains)) return true;
    final joined = parts.join();
    return joined.contains('nationalid') || joined.contains('apikey') || joined.contains('accesstoken');
  }

  Map<String, String> redactHeaders(Map<String, String> values, [MaskCounter? counter]) => {
    for (final e in values.entries) e.key: isSensitiveHeader(e.key) ? _count(counter) : e.value,
  };

  Uri redactUri(Uri uri, [MaskCounter? counter]) {
    if (!enabled || !uri.hasQuery) return uri;
    final query = uri.query
        .split('&')
        .map((pair) {
          final eq = pair.indexOf('=');
          if (eq < 0) return pair;
          final name = Uri.decodeQueryComponent(pair.substring(0, eq));
          if (!isSensitiveKey(name)) return pair;
          return '${pair.substring(0, eq)}=${_count(counter)}';
        })
        .join('&');
    return uri.replace(query: query);
  }

  /// Masks sensitive keys in a JSON or form body. Bodies cut short by the size
  /// limit are no longer valid JSON, so a text pass catches those too.
  String? redactBody(String? body, [MaskCounter? counter]) {
    if (!enabled || body == null || body.isEmpty) return body;
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map || decoded is List) return jsonEncode(_redactJson(decoded, counter));
    } on FormatException {
      // Not complete JSON: fall through to the text pass.
    }
    return redactText(body, counter);
  }

  /// Masks `"key": value` and `key=value` pairs in any text, line by line
  /// safe. Used for cut-off JSON, form bodies, and to find which lines of a
  /// body hold a secret when redaction is off.
  String redactText(String text, [MaskCounter? counter]) {
    if (!enabled) return text;
    return text
        .replaceAllMapped(_jsonPair, (m) {
          if (!isSensitiveKey(m[2]!)) return m[0]!;
          return '${m[1]}"${_count(counter)}"';
        })
        .replaceAllMapped(_formPair, (m) {
          if (!isSensitiveKey(m[2]!)) return m[0]!;
          return '${m[1]}${m[2]}=${_count(counter)}';
        });
  }

  static final _jsonPair = RegExp(r'("((?:[^"\\]|\\.)*)"\s*:\s*)("(?:[^"\\]|\\.)*"?|[^,}\]\s]+)');
  static final _formPair = RegExp(r'(^|&)([^=&\s]+)=[^&\s]*');

  Object? _redactJson(Object? value, MaskCounter? counter) => switch (value) {
    Map() => {
      for (final e in value.entries)
        // A sensitive key is masked whole, even when it holds an object:
        // `"card": {"number": ...}` must not leak the number.
        '${e.key}': isSensitiveKey('${e.key}') && e.value != null ? _count(counter) : _redactJson(e.value, counter),
    },
    List() => [for (final item in value) _redactJson(item, counter)],
    _ => value,
  };

  String _count(MaskCounter? counter) {
    counter?.count++;
    return mask;
  }
}
