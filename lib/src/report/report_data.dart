import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../domain/capture.dart';

/// What the report says about the app and the device it was made on.
@immutable
class ReportInfo {
  const ReportInfo({
    required this.appName,
    required this.version,
    required this.buildMode,
    required this.platform,
    required this.generatedAt,
    required this.qaLensVersion,
    required this.redacted,
    required this.duplicateWindow,
    this.deviceModel,
    this.osVersion,
    this.tester,
  });

  final String appName;

  /// Version and build number, such as `2.4.1 (118)`.
  final String version;
  final String buildMode;

  /// OS and model, such as `Android 14 · Pixel 7`.
  final String platform;

  /// The model alone, such as `Pixel 7`, for each capture's device line.
  final String? deviceModel;

  /// The OS alone, such as `Android 14`.
  final String? osVersion;
  final DateTime generatedAt;
  final String qaLensVersion;

  /// Who ran the tests. Not shown when null.
  final String? tester;

  /// True when every capture in the report was masked.
  final bool redacted;
  final Duration duplicateWindow;
}

/// One capture and its screenshot, ready to print.
@immutable
class ReportEntry {
  const ReportEntry(this.capture, [this.screenshotPng, this.image]);

  final Capture capture;
  final Uint8List? screenshotPng;

  /// The screenshot already encoded for the HTML report. Used instead of
  /// [screenshotPng] when set.
  final ({Uint8List bytes, String mime, int width, int height})? image;
}

/// Totals for the cover.
@immutable
class ReportStats {
  const ReportStats({
    required this.captures,
    required this.blockers,
    required this.failedCalls,
    required this.layoutIssues,
    required this.errors,
    required this.possibleDuplicates,
  });

  factory ReportStats.of(Iterable<Capture> captures) {
    var count = 0, blockers = 0, failed = 0, layout = 0, errors = 0, duplicates = 0;
    for (final c in captures) {
      count++;
      if (c.blocker) blockers++;
      failed += c.failedCalls;
      layout += c.layoutIssues.length;
      errors += c.errors.length;
      duplicates += c.possibleDuplicates;
    }
    return ReportStats(
      captures: count,
      blockers: blockers,
      failedCalls: failed,
      layoutIssues: layout,
      errors: errors,
      possibleDuplicates: duplicates,
    );
  }

  final int captures;
  final int blockers;
  final int failedCalls;
  final int layoutIssues;
  final int errors;
  final int possibleDuplicates;
}

/// Blockers first, then newest first. The list given is not changed.
List<ReportEntry> reportOrder(Iterable<ReportEntry> entries) => [...entries]
  ..sort((a, b) {
    final blocker = (b.capture.blocker ? 1 : 0) - (a.capture.blocker ? 1 : 0);
    return blocker != 0 ? blocker : b.capture.createdAt.compareTo(a.capture.createdAt);
  });

/// Pretty-prints a JSON body when it is JSON; any other text is returned as
/// it is.
String prettyBody(String body) {
  final trimmed = body.trimLeft();
  if (!trimmed.startsWith('{') && !trimmed.startsWith('[')) return body;
  try {
    return const JsonEncoder.withIndent('  ').convert(jsonDecode(body));
  } on FormatException {
    return body;
  }
}

/// Cuts [text] to [maxLines]; returns the kept text and how many lines were
/// left out.
({String text, int cut}) firstLines(String text, int maxLines) {
  final lines = text.split('\n');
  if (lines.length <= maxLines) return (text: text, cut: 0);
  return (text: lines.take(maxLines).join('\n'), cut: lines.length - maxLines);
}
