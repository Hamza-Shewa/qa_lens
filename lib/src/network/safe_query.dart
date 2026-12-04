/// Query decoding that never throws.
///
/// `Uri.decodeQueryComponent` and `Uri.queryParametersAll` throw on a
/// percent-escape that is not UTF-8, such as Latin-1 `?q=%E9`. A capture or
/// a report must not fail because of one odd parameter, so these fall back
/// to the raw text for the part that cannot be decoded.
library;

/// [text] decoded as a query component (`+` is a space), or [text] itself
/// when it holds a bad percent-escape.
String decodeQueryComponentSafely(String text) {
  try {
    return Uri.decodeQueryComponent(text);
  } on FormatException {
    return text;
  } on ArgumentError {
    // `%ZZ`: not a hex escape at all.
    return text;
  }
}

/// The query of [uri] as `name: [values]`, like [Uri.queryParametersAll],
/// but a name or value that cannot be decoded is kept as written.
Map<String, List<String>> queryParametersAllSafely(Uri uri) {
  if (!uri.hasQuery || uri.query.isEmpty) return const {};
  final result = <String, List<String>>{};
  for (final pair in uri.query.split('&')) {
    if (pair.isEmpty) continue;
    final eq = pair.indexOf('=');
    final name = decodeQueryComponentSafely(eq < 0 ? pair : pair.substring(0, eq));
    final value = eq < 0 ? '' : decodeQueryComponentSafely(pair.substring(eq + 1));
    (result[name] ??= []).add(value);
  }
  return result;
}
