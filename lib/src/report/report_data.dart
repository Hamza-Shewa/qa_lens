import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../domain/capture.dart';
import '../domain/report_parties.dart';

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
    this.from,
    this.to,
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

  /// Who made the report, and who it is for. Not shown when null.
  final ReportParty? from;
  final ReportParty? to;

  /// True when every capture in the report was masked.
  final bool redacted;
  final Duration duplicateWindow;

  /// This info, from and to the [parties] the tester gave.
  ReportInfo addressed(ReportParties? parties) => ReportInfo(
    appName: appName,
    version: version,
    buildMode: buildMode,
    platform: platform,
    generatedAt: generatedAt,
    qaLensVersion: qaLensVersion,
    redacted: redacted,
    duplicateWindow: duplicateWindow,
    deviceModel: deviceModel,
    osVersion: osVersion,
    from: parties?.from,
    to: parties?.to,
  );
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
/// [text] made to fit a box [width] characters wide and [maxLines] lines
/// tall: longer lines are broken, and lines past [maxLines] are left out
/// and counted in `cut`. Characters past Latin-1 (Arabic, CJK, emoji) count
/// as two, as they are drawn wider than a monospace Latin letter.
({String text, int cut}) fitLines(String text, {required int width, required int maxLines}) {
  final kept = <String>[];
  var total = 0;
  for (final line in text.split('\n')) {
    for (final piece in _wrap(line, width)) {
      total++;
      if (kept.length < maxLines) kept.add(piece);
    }
  }
  return (text: kept.join('\n'), cut: total - kept.length);
}

List<String> _wrap(String line, int width) {
  final pieces = <String>[];
  final piece = StringBuffer();
  var used = 0;
  for (final rune in line.runes) {
    final w = rune > 0xFF ? 2 : 1;
    if (used + w > width && piece.isNotEmpty) {
      pieces.add(piece.toString());
      piece.clear();
      used = 0;
    }
    piece.writeCharCode(rune);
    used += w;
  }
  pieces.add(piece.toString());
  return pieces;
}
