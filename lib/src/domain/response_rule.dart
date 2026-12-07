import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'capture.dart';

/// Reads the real result of a call from its response body, for backends that
/// answer 200 to everything:
///
/// ```dart
/// QaLens(
///   responseRules: const [
///     QaResponseRule(
///       field: 'type',
///       values: {1: QaOutcome.success, 3: QaOutcome.info},
///       otherwise: QaOutcome.error,
///       message: 'messages',
///     ),
///     QaResponseRule(
///       name: 'Backend',
///       field: 'type',
///       values: {3: QaOutcome.serverError},
///     ),
///   ],
///   child: const MyApp(),
/// )
/// ```
///
/// An error can be either side's fault, so a rule can say whose: by value
/// with [causes], or by the message or URL with [causeWhen], checked first:
///
/// ```dart
/// QaResponseRule(
///   name: 'Result',
///   field: 'type',
///   values: {1: QaOutcome.success, 2: QaOutcome.error, 3: QaOutcome.serverError},
///   message: 'messages',
///   causes: {2: QaIssueOrigin.app},
///   causeWhen: [
///     QaCauseMatch(messageContains: 'No data', cause: QaIssueOrigin.backend),
///   ],
/// )
/// ```
///
/// The parts and the matching are those of `http_rules` in `tidy_log.yaml`:
/// `2` matches `'2'`, strings match without case, and a response without
/// [field] is left to its HTTP status. A rule can mark a call as failed,
/// but never clears an HTTP 4xx, 5xx or network error.
///
/// Every rule that finds its field gives a verdict, shown as a chip on the
/// call; the most severe one decides the call. Without a cause from the rule
/// or the tester, [QaOutcome.serverError] is a backend issue and
/// [QaOutcome.error] has an unknown cause.
@immutable
class QaResponseRule {
  const QaResponseRule({
    required this.field,
    this.values = const {},
    this.otherwise,
    this.message,
    this.name,
    this.causes = const {},
    this.causeWhen = const [],
  });

  /// What the rule's chip says, `Backend` say. Without one the chip shows
  /// the field and its value: `type = 3`.
  final String? name;

  /// The path in the JSON body, dotted for nested fields: `meta.status`,
  /// `errors.0.code`.
  final String field;

  /// What each value of [field] means.
  final Map<Object?, QaOutcome> values;

  /// What any other value means; null leaves the call to its HTTP status.
  final QaOutcome? otherwise;

  /// The path of a text to show as the reason: a string, or the first item
  /// of a list.
  final String? message;

  /// Who is at fault when [field] has each value, matched as [values] are.
  /// Only used when the rule says the call failed.
  final Map<Object?, QaIssueOrigin> causes;

  /// Causes picked by the message or the URL, checked before [causes]; the
  /// first that matches wins. Only used when the rule says the call failed.
  final List<QaCauseMatch> causeWhen;

  /// What this rule says about the decoded JSON [body], or null when it has
  /// no opinion.
  QaOutcome? judge(Object? body) {
    final (found, value) = _lookup(body, field);
    if (!found) return null;
    return _pick(values, value) ?? otherwise;
  }

  /// Who is at fault for a failed call with the decoded JSON [body] from
  /// [url]; null when the rule does not say.
  QaIssueOrigin? causeOf(Object? body, {Uri? url}) {
    final texts = message == null ? const <String>[] : _textsAt(body, message!);
    for (final match in causeWhen) {
      if (match._matches(texts, url)) return match.cause;
    }
    final (found, value) = _lookup(body, field);
    return found ? _pick(causes, value) : null;
  }

  @override
  bool operator ==(Object other) =>
      other is QaResponseRule &&
      other.field == field &&
      mapEquals(other.values, values) &&
      other.otherwise == otherwise &&
      other.message == message &&
      other.name == name &&
      mapEquals(other.causes, causes) &&
      listEquals(other.causeWhen, causeWhen);

  @override
  int get hashCode => Object.hash(field, otherwise, message, name, values.length, causes.length, causeWhen.length);
}

/// A cause for a failed call, picked by what its message or URL contains.
/// Every part given has to match; case is ignored.
///
/// ```dart
/// QaCauseMatch(messageContains: 'No data', cause: QaIssueOrigin.backend)
/// QaCauseMatch(urlContains: '/CustomerInfo/', cause: QaIssueOrigin.backend)
/// ```
@immutable
class QaCauseMatch {
  const QaCauseMatch({required this.cause, this.messageContains, this.urlContains})
    : assert(messageContains != null || urlContains != null, 'Give messageContains, urlContains or both.');

  /// Who is at fault when this matches.
  final QaIssueOrigin cause;

  /// Text in the message the rule's `message` points at, any item of a
  /// list. Read from the body as received, before redaction. A rule without
  /// a `message` never matches this.
  final String? messageContains;

  /// Text in the call's full URL, as requested.
  final String? urlContains;

  bool _matches(List<String> messages, Uri? url) {
    if (messageContains case final wanted?) {
      final lower = wanted.toLowerCase();
      if (!messages.any((m) => m.toLowerCase().contains(lower))) return false;
    }
    if (urlContains case final wanted?) {
      if (url == null || !'$url'.toLowerCase().contains(wanted.toLowerCase())) return false;
    }
    return true;
  }

  @override
  bool operator ==(Object other) =>
      other is QaCauseMatch &&
      other.cause == cause &&
      other.messageContains == messageContains &&
      other.urlContains == urlContains;

  @override
  int get hashCode => Object.hash(cause, messageContains, urlContains);
}

/// What [map] says about [value]: `2` matches `'2'`, strings match without
/// case.
T? _pick<T>(Map<Object?, T> map, Object? value) {
  final exact = map[value];
  if (exact != null) return exact;
  final wanted = '$value'.toLowerCase();
  for (final MapEntry(:key, value: said) in map.entries) {
    if ('$key'.toLowerCase() == wanted) return said;
  }
  return null;
}

/// The verdict of each of [rules] that has one about a response, in order.
///
/// [body] is the response as received and decides, with [url]. The texts are
/// read from [shown], the body as it will be saved, so a verdict never shows
/// what redaction masked.
List<CallVerdict> judgeResponse(List<QaResponseRule> rules, {required String? body, required String? shown, Uri? url}) {
  if (rules.isEmpty) return const [];
  final json = _decode(body);
  if (json == null) return const [];
  final visible = _decode(shown);
  final verdicts = <CallVerdict>[];
  for (final rule in rules) {
    final outcome = rule.judge(json);
    if (outcome == null) continue;
    final (found, value) = _lookup(visible, rule.field);
    final message = rule.message;
    verdicts.add(
      CallVerdict(
        outcome: outcome,
        reason: found && value is! Map && value is! List ? '${rule.field} = ${_short('$value', 60)}' : rule.field,
        message: message == null ? null : _textAt(visible, message),
        name: rule.name,
        cause: outcome.failed ? rule.causeOf(json, url: url) : null,
      ),
    );
  }
  return verdicts;
}

Object? _decode(String? body) {
  if (body == null) return null;
  try {
    final decoded = jsonDecode(body);
    return decoded is Map || decoded is List ? decoded : null;
  } on FormatException {
    // Not JSON, or cut short by the size limit.
    return null;
  }
}

/// Whether [path] exists in [body], and the value there, which may be null.
(bool, Object?) _lookup(Object? body, String path) {
  var current = body;
  for (final segment in path.split('.')) {
    final here = current;
    final index = int.tryParse(segment);
    if (here is Map && here.containsKey(segment)) {
      current = here[segment];
    } else if (here is List && index != null && index >= 0 && index < here.length) {
      current = here[index];
    } else {
      return (false, null);
    }
  }
  return (true, current);
}

/// Every text at [path]: the string there, or each one in a list.
List<String> _textsAt(Object? body, String path) {
  final (_, value) = _lookup(body, path);
  return [
    for (final item in value is List ? value : [value])
      if (item != null && item is! Map && item is! List) '$item',
  ];
}

String? _textAt(Object? body, String path) {
  final (_, value) = _lookup(body, path);
  final first = value is List ? value.nonNulls.firstOrNull : value;
  final text = first?.toString().trim() ?? '';
  return text.isEmpty ? null : _short(text, 300);
}

String _short(String text, int max) =>
    text.runes.length <= max ? text : '${String.fromCharCodes(text.runes.take(max))}…';
