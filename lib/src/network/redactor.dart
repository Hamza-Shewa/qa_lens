import 'dart:convert';

import 'safe_query.dart';

/// Counts the values a [Redactor] masked, for the "Redaction on: 2 values
/// shown as ***" line.
class MaskCounter {
  int count = 0;
}

/// Masks secrets in headers, query parameters, bodies, URLs and messages
/// before a call is saved or shared.
///
/// Keys are matched by word, so `accessToken`, `x-refresh-token`,
/// `card_number` and `nationalId` are all caught without listing every
/// spelling. Trailing digits and a plural `s` are ignored (`password2`,
/// `tokens`), and the long words in [keyParts] are found anywhere in a key
/// (`refreshtoken`, `confirmpassword`). Masking a harmless value is
/// preferred to missing a secret.
class Redactor {
  const Redactor({
    this.headers = defaultHeaders,
    this.headerWords = defaultHeaderWords,
    this.keyWords = defaultKeyWords,
    this.keyParts = defaultKeyParts,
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
  /// (`x-auth-token`, `x-client-secret`). Headers are also checked against
  /// the key words, so `X-OTP` and `X-Session-Id` are masked too.
  static const defaultHeaderWords = {'token', 'secret', 'apikey'};

  /// A body, query or header key with one of these words is masked
  /// (`password`, `new_password`, `accessToken`, `card-number`, `pins`).
  static const defaultKeyWords = {
    'password',
    'passwd',
    'pwd',
    'pass',
    'passcode',
    'passphrase',
    'secret',
    'token',
    'jwt',
    'auth',
    'authorization',
    'credential',
    'cookie',
    'session',
    'sid',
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
    'totp',
    'hotp',
    'seed',
    'mnemonic',
  };

  /// A key whose letters contain one of these anywhere is masked, so
  /// all-lowercase spellings such as `refreshtoken` or `cardnumber` are
  /// caught. Only long words are here: `pin` would also match `shipping`.
  static const defaultKeyParts = {
    'password',
    'passwd',
    'passcode',
    'passphrase',
    'secret',
    'token',
    'apikey',
    'accesskey',
    'privatekey',
    'authorization',
    'credential',
    'sessionid',
    'cardnumber',
    'phonenumber',
    'mobilenumber',
    'nationalid',
    // ID documents and bank accounts. `id`, `userId` and `accountId` are
    // kept: only the number of a document or account is masked. `idnumber`
    // also catches the rare `bidNumber`, which is preferred to missing it.
    'idnumber',
    'civilid',
    'civilnumber',
    'passport',
    'accountnumber',
    'securityanswer',
    'seedphrase',
    'recoveryphrase',
    // One-time codes. A bare `code` is decided by its value, see
    // [_isCodeKey].
    'otpcode',
    'smscode',
    'mfacode',
    '2facode',
    'twofactorcode',
    'verificationcode',
    'verifycode',
    'confirmationcode',
    'activationcode',
    'securitycode',
    'resetcode',
    'recoverycode',
    'backupcode',
    'onetimecode',
    'authcode',
  };

  /// Keys masked as a whole even though no word above matches.
  static const defaultKeys = {'key', 'api_key', 'nationalid', 'national_id', 'nid', 'ssn'};

  final Set<String> headers;
  final Set<String> headerWords;
  final Set<String> keyWords;
  final Set<String> keyParts;
  final Set<String> keys;
  final String mask;

  /// False turns all masking off (`QaLens(redact: false)`).
  final bool enabled;

  static final _words = RegExp(r'[A-Z]?[a-z0-9]+|[A-Z]+(?![a-z])');
  static final _trailingDigits = RegExp(r'\d+$');

  /// `accessToken` → [access, token]; `X-API-KEY` → [x, api, key].
  static List<String> words(String name) => [for (final m in _words.allMatches(name)) m[0]!.toLowerCase()];

  bool isSensitiveHeader(String name) {
    if (!enabled) return false;
    final lower = name.toLowerCase();
    if (headers.contains(lower)) return true;
    // CORS headers name other headers (`...-Allow-Credentials: true`), they
    // never hold a secret themselves.
    if (lower.startsWith('access-control-')) return false;
    final parts = words(name);
    // `Ocp-Apim-Subscription-Key`, `X-Functions-Key`. An idempotency key is
    // a request id the client made up, kept to tell repeated calls apart.
    if (parts.isNotEmpty && parts.last == 'key' && lower != 'idempotency-key') return true;
    final joined = parts.join();
    return headerWords.any(joined.contains) || isSensitiveKey(name);
  }

  /// Whether the value under [name] is masked. [name] may still be
  /// URL-encoded, as in a form body (`user%5Bpassword%5D`).
  bool isSensitiveKey(String name) {
    if (!enabled) return false;
    final decoded = name.contains('%') || name.contains('+') ? decodeQueryComponentSafely(name) : name;
    final lower = decoded.toLowerCase();
    if (keys.contains(lower)) return true;
    final parts = words(decoded);
    if (parts.any(_isKeyWord)) return true;
    final joined = parts.join();
    return keyParts.any(joined.contains);
  }

  /// `password2` → password, `tokens` → token.
  bool _isKeyWord(String word) {
    final base = word.replaceFirst(_trailingDigits, '');
    if (keyWords.contains(base)) return true;
    return base.length > 3 && base.endsWith('s') && keyWords.contains(base.substring(0, base.length - 1));
  }

  /// Masks secret headers whole. In other headers, URLs (`Location`,
  /// `Referer`, `Link: <url>; rel="next"`) are masked as in [redactUri],
  /// as is a relative `Location`, and JWTs are masked by their shape.
  Map<String, String> redactHeaders(Map<String, String> values, [MaskCounter? counter]) => {
    for (final e in values.entries)
      e.key: isSensitiveHeader(e.key) ? _count(counter) : _redactHeaderValue(e.key, e.value, counter),
  };

  String _redactHeaderValue(String name, String value, MaskCounter? counter) {
    if (!enabled || value.isEmpty) return value;
    final lower = name.toLowerCase();
    if (value.startsWith('/') && (lower == 'location' || lower == 'content-location')) {
      return _redactUrl(value, counter);
    }
    final urls = value.contains('://') ? _redactUrls(value, counter) : value;
    return urls.replaceAllMapped(_jwtInText, (_) => _count(counter));
  }

  /// Masks secrets in every part of [uri]: the password in `user:pw@host`,
  /// query and fragment parameters by key, and path segments that look like
  /// a token (a JWT, or a long run of mixed letters and digits). Raw text is
  /// worked on, so a bad percent-escape never throws.
  Uri redactUri(Uri uri, [MaskCounter? counter]) {
    if (!enabled) return uri;
    var result = uri;
    final userInfo = uri.userInfo;
    if (userInfo.isNotEmpty) {
      final colon = userInfo.indexOf(':');
      // Without a colon the user part is often a token itself (`ghp_x@host`).
      result = result.replace(
        userInfo: colon < 0 ? _count(counter) : '${userInfo.substring(0, colon)}:${_count(counter)}',
      );
    }
    final path = uri.path;
    if (path.length >= _tokenMinLength) {
      final segments = path.split('/');
      var changed = false;
      for (var i = 0; i < segments.length; i++) {
        if (_looksLikeToken(segments[i])) {
          segments[i] = _count(counter);
          changed = true;
        }
      }
      if (changed) result = result.replace(path: segments.join('/'));
    }
    if (uri.hasQuery) {
      final query = _redactPairs(uri.query, counter);
      if (query != uri.query) result = result.replace(query: query);
    }
    if (uri.hasFragment && uri.fragment.contains('=')) {
      final fragment = _redactPairs(uri.fragment, counter);
      if (fragment != uri.fragment) result = result.replace(fragment: fragment);
    }
    return result;
  }

  /// A router location such as `/reset?token=abc`, masked like a URL. Comes
  /// back unchanged, character for character, when nothing is masked.
  String? redactLocation(String? location) {
    if (!enabled || location == null || location.isEmpty) return location;
    return _redactUrl(location, null);
  }

  /// [url] masked as in [redactUri], or unchanged, character for character,
  /// when nothing in it is masked.
  String _redactUrl(String url, MaskCounter? counter) {
    final parsed = Uri.tryParse(url);
    if (parsed == null) return _redactLoosePairs(url, counter);
    final local = MaskCounter();
    final redacted = redactUri(parsed, local);
    counter?.count += local.count;
    return local.count == 0 ? url : '$redacted';
  }

  /// Every `scheme://...` URL in [text] masked as in [redactUri].
  String _redactUrls(String text, MaskCounter? counter) => text.replaceAllMapped(_urlInText, (m) {
    var url = m[0]!;
    final tail = _trailingPunctuation.firstMatch(url)?[0] ?? '';
    url = url.substring(0, url.length - tail.length);
    return '${_redactUrl(url, counter)}$tail';
  });

  /// Masks secrets in free text such as an error or layout message: every
  /// URL in it (as [redactUri] does), JWTs, and `"key": value`,
  /// `key=value` and `<key>value</key>` pairs (as [redactText] does).
  String redactMessage(String text) {
    if (!enabled || text.isEmpty) return text;
    return redactText(_redactUrls(text, null).replaceAll(_jwtInText, mask));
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

  /// Masks `"key": value`, `key=value` and `<key>value</key>` pairs in any
  /// text, line by line safe. Used for cut-off JSON, form and XML bodies, and
  /// to find which lines of a body hold a secret when redaction is off. A
  /// JSON array or object under a secret key is masked whole, up to its end
  /// or the end of the text.
  String redactText(String text, [MaskCounter? counter]) {
    if (!enabled) return text;
    return _maskXmlBlocks(_redactJsonText(text, counter), counter)
        .replaceAllMapped(_formPair, (m) {
          if (!isSensitiveKey(m[2]!) && !_isCodeKey(m[2]!)) return m[0]!;
          return '${m[1]}${m[2]}=${_count(counter)}';
        })
        .replaceAllMapped(_xmlElement, (m) {
          final value = m[3]!.trim();
          // Already masked whole by [_maskXmlBlocks].
          if (value == mask) return m[0]!;
          if (value.isEmpty || !(isSensitiveKey(m[1]!) || (_isCodeKey(m[1]!) && _otpShape.hasMatch(value)))) {
            return m[0]!;
          }
          return '<${m[1]}${m[2] ?? ''}>${_count(counter)}';
        });
  }

  /// An XML element with a secret's name whose value is not plain text
  /// (CDATA, or elements of its own) is masked whole, up to its closing tag.
  /// Plain values are left to [_xmlElement]. Only opening tags with a
  /// secret's name are followed to their end, so a large HTML body with many
  /// unclosed tags stays quick.
  String _maskXmlBlocks(String text, MaskCounter? counter) {
    if (!text.contains('<')) return text;
    StringBuffer? out;
    var from = 0;
    for (final open in _xmlOpenTag.allMatches(text)) {
      if (open.start < from) continue;
      final name = open[1]!;
      if (!isSensitiveKey(name)) continue;
      final close = _closingTag(text, name, open.end);
      if (close < 0) continue;
      if (!text.substring(open.end, close).contains('<')) continue;
      (out ??= StringBuffer())
        ..write(text.substring(from, open.end))
        ..write(_count(counter));
      from = close;
    }
    if (out == null) return text;
    return (out..write(text.substring(from))).toString();
  }

  /// Where `</name>` starts after [start], or -1.
  static int _closingTag(String text, String name, int start) {
    final tag = '</$name';
    for (var at = text.indexOf(tag, start); at >= 0; at = text.indexOf(tag, at + 1)) {
      final next = at + tag.length;
      if (next < text.length && (text[next] == '>' || text[next].trim().isEmpty)) return at;
    }
    return -1;
  }

  static final _otpShape = RegExp(r'^(?=[A-Za-z]*[0-9])[A-Za-z0-9]{4,10}$');
  // After the start of a line, an `&` or a space, so a pair inside an error
  // message or on a later line of a body is found too.
  static final _formPair = RegExp(r'(^|[&\s])([^=&\s]+)=[^&\s]*', multiLine: true);
  static final _xmlOpenTag = RegExp(r'<([A-Za-z_][\w.:-]*)(\s[^<>]*)?>');
  static final _loosePair = RegExp(r'([?&#;])([^=&#;\s]+)=([^&#;\s]*)');
  static final _xmlElement = RegExp(r'<([A-Za-z_][\w.:-]*)(\s[^<>]*)?>([^<]*)');
  static final _urlInText = RegExp(r'''[A-Za-z][A-Za-z0-9+.-]*://[^\s'"<>`]+''');
  static final _trailingPunctuation = RegExp(r'[.,;:!?)\]}]+$');
  static final _jwt = RegExp(r'^eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]*$');
  static final _jwtInText = RegExp(r'\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]*');
  static final _tokenChars = RegExp(r'^[A-Za-z0-9_-]+$');
  static final _digit = RegExp('[0-9]');
  static final _letter = RegExp('[A-Za-z]');
  static const _tokenMinLength = 32;

  /// A JWT, or at least 32 letters, digits, `-` and `_` with a run of 20 or
  /// more mixed letters and digits. Readable slugs and UUIDs are kept: their
  /// pieces between `-` are short.
  static bool _looksLikeToken(String segment) {
    if (_jwt.hasMatch(segment)) return true;
    if (segment.length < _tokenMinLength || !_tokenChars.hasMatch(segment)) return false;
    return segment
        .split(RegExp('[-_]'))
        .any((piece) => piece.length >= 20 && piece.contains(_digit) && piece.contains(_letter));
  }

  /// `a=1&token=x` → `a=1&token=***`. Keys are decoded safely.
  String _redactPairs(String pairs, MaskCounter? counter) => pairs
      .split('&')
      .map((pair) {
        final eq = pair.indexOf('=');
        if (eq < 0) return pair;
        final name = pair.substring(0, eq);
        final value = pair.substring(eq + 1);
        if (isSensitiveKey(name) || _isCodeKey(name) || _jwt.hasMatch(value)) return '$name=${_count(counter)}';
        return pair;
      })
      .join('&');

  /// For text that does not parse as a URI: `?token=x` and `&token=x`.
  String _redactLoosePairs(String text, MaskCounter? counter) => text.replaceAllMapped(_loosePair, (m) {
    if (!isSensitiveKey(m[2]!) && !_isCodeKey(m[2]!)) return m[0]!;
    return '${m[1]}${m[2]}=${_count(counter)}';
  });

  /// A bare `code` key holds a one-time code as often as an error code
  /// (`{"code": 404}`, `{"error": {"code": "NOT_FOUND"}}`). In a body its
  /// value is masked only when it is shaped like a one-time code: 4 to 10
  /// characters, all digits or letters and digits with at least one digit
  /// (`482913`, `A1B2C3`), as a string or a number. HTTP statuses (3 digits)
  /// and word codes (`NOT_FOUND`, `INVALID`) are kept; an app error code of
  /// 4 or more digits (`1001`, `E1001`) is masked too, as masking a harmless
  /// value is preferred to missing a code. As a query or form parameter
  /// (`/cb?code=...`, `grant_type=authorization_code&code=...`) it is always
  /// masked: there it is an OAuth authorization code.
  bool _isCodeKey(String name) {
    if (!enabled) return false;
    final decoded = name.contains('%') || name.contains('+') ? decodeQueryComponentSafely(name) : name;
    return decoded.toLowerCase() == 'code';
  }

  /// Whether [value], a whole string or one that holds a bearer token or a
  /// URL, has a JWT in it.
  static bool _hasJwt(String value) => value.contains('eyJ') && (_jwt.hasMatch(value) || _jwtInText.hasMatch(value));

  /// The JSON text pass. Walks the `"key":` pairs left to right; a secret
  /// key's value (string, number, array or object, even cut short) becomes
  /// `"***"`. Other string values are skipped whole, so text inside them is
  /// not read as keys; other arrays and objects are walked into. A string
  /// holding a JWT is masked under any key or in an array.
  ///
  /// Each string is read once (twice when a stray quote makes it look like
  /// the text between two strings), so the pass is linear in the text: a
  /// regex tried at every `"` re-read escaped JSON (`\"a\":\"b\"`) to the
  /// end of its string from each `\"`, and took seconds on 64 KB.
  String _redactJsonText(String text, MaskCounter? counter) {
    final out = StringBuffer();
    var copied = 0;
    var pos = 0;
    // A quote that closed a string not followed by `:`. The scan goes on
    // from it, as it may open the next key after a stray quote; what it
    // opens is then the text between two strings, never checked for a JWT.
    var gapAt = -1;
    // The end of a `"name": "<secret word>"` value whose `"value"` key has
    // not been seen yet, or -1.
    var secretName = -1;

    void maskValue(int from, int to) {
      out
        ..write(text.substring(copied, from))
        ..write('"${_count(counter)}"');
      copied = to;
    }

    while (true) {
      final open = text.indexOf('"', pos);
      if (open < 0) break;
      final close = _closingQuote(text, open);
      if (close < 0) break;
      final colon = _skipSpace(text, close + 1);
      if (colon >= text.length || text[colon] != ':') {
        final isGap = open == gapAt;
        if (!isGap && _hasJwt(text.substring(open + 1, close))) {
          maskValue(open, close + 1);
          pos = close + 1;
        } else {
          pos = close;
          gapAt = isGap ? -1 : close;
        }
        continue;
      }
      final start = _skipSpace(text, colon + 1);
      if (start >= text.length) break;
      final key = text.substring(open + 1, close);
      final lowerKey = key.toLowerCase();
      var secret = isSensitiveKey(key) || (_isCodeKey(key) && _otpShape.hasMatch(_scalarAt(text, start)));
      if (lowerKey == 'value' && secretName >= 0) {
        // Only when no object starts or ends between the name and the value.
        secret = secret || !_hasBrace(text, secretName, open);
        secretName = -1;
      }
      if (lowerKey == 'name' || lowerKey == 'key') {
        secretName = text[start] == '"' && isSensitiveKey(_scalarAt(text, start)) ? _stringEnd(text, start) : -1;
      }
      if (secret) {
        final end = _valueEnd(text, start);
        final value = text.substring(start, end);
        if (value.isNotEmpty && value != 'null') maskValue(start, end);
        pos = end > start ? end : start;
      } else if (text[start] == '"') {
        final end = _stringEnd(text, start);
        if (_hasJwt(_scalarAt(text, start))) maskValue(start, end);
        pos = end;
      } else {
        pos = start;
      }
    }
    if (copied == 0) return text;
    out.write(text.substring(copied));
    return out.toString();
  }

  static int _skipSpace(String text, int i) {
    while (i < text.length && _space.contains(text[i])) {
      i++;
    }
    return i;
  }

  static const _space = ' \t\n\r\f\v';

  static bool _hasBrace(String text, int from, int to) {
    for (var i = from; i < to; i++) {
      final c = text[i];
      if (c == '{' || c == '}') return true;
    }
    return false;
  }

  /// The string (without quotes) or primitive starting at [start]; empty
  /// for an object or array.
  static String _scalarAt(String text, int start) {
    final first = text[start];
    if (first == '{' || first == '[') return '';
    if (first != '"') return text.substring(start, _valueEnd(text, start));
    final close = _closingQuote(text, start);
    return text.substring(start + 1, close < 0 ? text.length : close);
  }

  /// Where the JSON value starting at [start] ends (exclusive), or the end
  /// of [text] when it was cut off.
  static int _valueEnd(String text, int start) {
    final first = text[start];
    if (first == '"') return _stringEnd(text, start);
    if (first == '{' || first == '[') {
      var depth = 0;
      var i = start;
      while (i < text.length) {
        final c = text[i];
        if (c == '"') {
          i = _stringEnd(text, i);
          continue;
        }
        if (c == '{' || c == '[') {
          depth++;
        } else if (c == '}' || c == ']') {
          depth--;
          if (depth == 0) return i + 1;
        }
        i++;
      }
      return text.length;
    }
    var i = start;
    while (i < text.length && !_primitiveEnd.contains(text[i])) {
      i++;
    }
    return i;
  }

  static const _primitiveEnd = ',}] \n\r\t';

  /// The index after the closing quote of the string opening at [start], or
  /// the end of [text] when it was cut off.
  static int _stringEnd(String text, int start) {
    final close = _closingQuote(text, start);
    return close < 0 ? text.length : close + 1;
  }

  /// The index of the quote closing the string opening at [start], or -1.
  static int _closingQuote(String text, int start) {
    var i = start + 1;
    while (i < text.length) {
      final c = text[i];
      if (c == r'\') {
        i += 2;
        continue;
      }
      if (c == '"') return i;
      i++;
    }
    return -1;
  }

  Object? _redactJson(Object? value, MaskCounter? counter) => switch (value) {
    Map() => _redactMap(value, counter),
    List() => [for (final item in value) _redactJson(item, counter)],
    String() when _hasJwt(value) => _count(counter),
    _ => value,
  };

  Map<String, Object?> _redactMap(Map<Object?, Object?> map, MaskCounter? counter) {
    // `{"name": "password", "value": "hunter2"}`: the value of a pair that
    // names a secret is masked.
    final namesSecret = map.entries.any((e) {
      final key = '${e.key}'.toLowerCase();
      final name = e.value;
      return (key == 'name' || key == 'key') && name is String && isSensitiveKey(name);
    });
    return {
      for (final e in map.entries)
        // A sensitive key is masked whole, even when it holds an object:
        // `"card": {"number": ...}` must not leak the number.
        '${e.key}':
            e.value != null &&
                (_isSecretEntry('${e.key}', e.value) || (namesSecret && '${e.key}'.toLowerCase() == 'value'))
            ? _count(counter)
            : _redactJson(e.value, counter),
    };
  }

  bool _isSecretEntry(String key, Object? value) =>
      isSensitiveKey(key) || (_isCodeKey(key) && (value is String || value is int) && _otpShape.hasMatch('$value'));

  String _count(MaskCounter? counter) {
    counter?.count++;
    return mask;
  }
}
