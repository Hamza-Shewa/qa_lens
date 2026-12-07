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
/// The parts and the matching are those of `http_rules` in `tidy_log.yaml`:
/// `2` matches `'2'`, strings match without case, and a response without
/// [field] is left to its HTTP status. A rule can mark a call as failed,
/// but never clears an HTTP 4xx, 5xx or network error.
///
/// Every rule that finds its field gives a verdict, shown as a chip on the
/// call; the most severe one decides the call. A rule that says
/// [QaOutcome.serverError] always flags the call as a backend issue.
@immutable
class QaResponseRule {
  const QaResponseRule({required this.field, this.values = const {}, this.otherwise, this.message, this.name});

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

  /// What this rule says about the decoded JSON [body], or null when it has
  /// no opinion.
  QaOutcome? judge(Object? body) {
    final (found, value) = _lookup(body, field);
    if (!found) return null;
    final exact = values[value];
    if (exact != null) return exact;
    final wanted = '$value'.toLowerCase();
    for (final MapEntry(:key, value: outcome) in values.entries) {
      if ('$key'.toLowerCase() == wanted) return outcome;
    }
    return otherwise;
  }

  @override
  bool operator ==(Object other) =>
      other is QaResponseRule &&
      other.field == field &&
      mapEquals(other.values, values) &&
      other.otherwise == otherwise &&
      other.message == message &&
      other.name == name;

  @override
  int get hashCode => Object.hash(field, otherwise, message, name, values.length);
}

/// The verdict of each of [rules] that has one about a response, in order.
///
/// [body] is the response as received and decides. The texts are read from
/// [shown], the body as it will be saved, so a verdict never shows what
/// redaction masked.
List<CallVerdict> judgeResponse(List<QaResponseRule> rules, {required String? body, required String? shown}) {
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

String? _textAt(Object? body, String path) {
  final (_, value) = _lookup(body, path);
  final first = value is List ? value.nonNulls.firstOrNull : value;
  final text = first?.toString().trim() ?? '';
  return text.isEmpty ? null : _short(text, 300);
}

String _short(String text, int max) =>
    text.runes.length <= max ? text : '${String.fromCharCodes(text.runes.take(max))}…';
