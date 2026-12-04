import 'dart:typed_data';
import 'dart:ui' as ui show Color, TextDirection;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:bidi/bidi.dart' as bidi;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../domain/capture.dart';
import '../ui/l10n/qa_strings.dart';
import '../ui/theme/qa_colors.dart';
import 'report_data.dart';
import 'report_fonts.dart';

/// Builds the PDF report (design MASTER §6): a cover with totals and the
/// contents, then one capture per page, blockers first, then newest.
///
/// The PDF is a summary to share: bodies of failed calls are cut at
/// [maxBodyLines] lines. Everything else is in the HTML report.
class PdfReport {
  PdfReport({
    required this.strings,
    required this.fonts,
    ImageShrinker? shrink,
    this.maxBodyLines = 40,
    @visibleForTesting this.compress = true,
  }) : _shrink = shrink ?? shrinkPng;

  final QaStrings strings;
  final ReportFonts fonts;
  final ImageShrinker _shrink;
  final int maxBodyLines;

  /// Deflates the page streams. Tests turn it off to read the text back.
  final bool compress;

  /// Screenshot width on the page, in points.
  static const screenshotWidth = 130.0;

  /// About 2.8 pixels per point: sharp in print, small in size.
  static const screenshotPixels = 360;

  static const _margin = 48.0;
  static const _colors = QaColors.light;
  static final _arabic = RegExp('[؀-ۿݐ-ݿࢠ-ࣿﭐ-﷿ﹰ-﻿]');

  late final _Fonts _f = _Fonts(fonts, rtl: _rtl);

  bool get _rtl => strings.direction == ui.TextDirection.rtl;

  Future<Uint8List> build(ReportInfo info, Iterable<ReportEntry> entries) async =>
      (await document(info, entries)).save();

  /// The laid-out document, before it is written out.
  Future<pw.Document> document(ReportInfo info, Iterable<ReportEntry> entries) async {
    final ordered = reportOrder(entries);
    final images = <pw.ImageProvider?>[
      for (final e in ordered)
        e.screenshotPng == null ? null : pw.MemoryImage(await _shrink(e.screenshotPng!, screenshotPixels)),
    ];

    // Pass 1 finds the page each capture starts on; the cover's contents
    // table needs those numbers, and its own length does not depend on them.
    final probe = _document(info);
    probe.addPage(_cover(info, ordered, List.filled(ordered.length, 999)));
    final starts = <int>[];
    for (var i = 0; i < ordered.length; i++) {
      starts.add(probe.document.pdfPageList.pages.length + 1);
      probe.addPage(_capturePage(info, ordered[i].capture, images[i], i, ordered.length));
    }

    final doc = _document(info);
    doc.addPage(_cover(info, ordered, starts));
    for (var i = 0; i < ordered.length; i++) {
      doc.addPage(_capturePage(info, ordered[i].capture, images[i], i, ordered.length));
    }
    return doc;
  }

  pw.Document _document(ReportInfo info) => pw.Document(
    compress: compress,
    title: '${strings.qaReport} · ${info.appName}',
    author: info.tester,
    creator: 'qa_lens ${info.qaLensVersion}',
    producer: 'qa_lens',
  );

  pw.MultiPage _page(ReportInfo info, List<pw.Widget> Function() build) => pw.MultiPage(
    pageTheme: pw.PageTheme(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(_margin),
      textDirection: _rtl ? pw.TextDirection.rtl : pw.TextDirection.ltr,
      theme: pw.ThemeData.withFont(
        base: _f.sans,
        bold: _f.sansBold,
        fontFallback: _f.sansFallback,
      ).copyWith(defaultTextStyle: _style(10)),
    ),
    maxPages: 200,
    footer: (context) => _footer(info, context),
    build: (_) => build(),
  );

  // ---------------------------------------------------------------- cover

  pw.Page _cover(ReportInfo info, List<ReportEntry> entries, List<int> pages) {
    final stats = ReportStats.of(entries.map((e) => e.capture));
    return _page(
      info,
      () => [
        pw.Container(width: 40, height: 3, color: _pdf(_colors.accent)),
        pw.SizedBox(height: 12),
        _mono('qa_lens', 10, color: _colors.muted),
        pw.SizedBox(height: 6),
        pw.Text(strings.qaReport, style: _style(30, bold: true)),
        pw.SizedBox(height: 4),
        _text(info.appName, 16, bold: true, color: _colors.muted),
        pw.SizedBox(height: 20),
        _divider(),
        pw.SizedBox(height: 12),
        ..._metaGrid([
          (strings.app, info.appName),
          (strings.version, info.version),
          (strings.buildMode, info.buildMode),
          (strings.platform, info.platform),
          (strings.generated, strings.generatedAt(info.generatedAt)),
          if (info.tester != null) (strings.tester, info.tester!),
          (strings.redaction, info.redacted ? strings.redactionOnValue : strings.redactionOffValue),
          (strings.duplicateWindow, strings.duplicateWindowValue(info.duplicateWindow)),
        ]),
        pw.SizedBox(height: 4),
        _divider(),
        pw.SizedBox(height: 16),
        _statTiles(stats),
        pw.SizedBox(height: 28),
        pw.Text(strings.contentsTitle, style: _style(13, bold: true)),
        pw.SizedBox(height: 8),
        _contentsHeader(),
        for (var i = 0; i < entries.length; i++) _contentsRow(i + 1, entries[i].capture, pages[i]),
        pw.SizedBox(height: 24),
        pw.Text(
          info.redacted ? strings.redactionNoteOn : strings.redactionNoteOff,
          style: _style(9, color: info.redacted ? _colors.muted : _colors.status4xx),
        ),
      ],
    );
  }

  List<pw.Widget> _metaGrid(List<(String, String)> items) => [
    for (var i = 0; i < items.length; i += 2)
      pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 10),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(child: _meta(items[i])),
            pw.SizedBox(width: 16),
            pw.Expanded(child: i + 1 < items.length ? _meta(items[i + 1]) : pw.SizedBox()),
          ],
        ),
      ),
  ];

  pw.Widget _meta((String, String) item) => pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.Text(item.$1, style: _style(9, color: _colors.muted)),
      pw.SizedBox(height: 2),
      _text(item.$2, 12),
    ],
  );

  pw.Widget _statTiles(ReportStats s) {
    pw.Widget tile(int value, String label, ui.Color color, {bool highlight = false}) => pw.Expanded(
      child: pw.Container(
        height: 68,
        padding: const pw.EdgeInsets.all(8),
        decoration: pw.BoxDecoration(
          color: _pdf(highlight && value > 0 ? _colors.blockerTint : _colors.surface),
          borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
          border: pw.Border.all(
            color: _pdf(highlight && value > 0 ? _colors.blockerFill : _colors.border),
            width: highlight && value > 0 ? 1 : 0.75,
          ),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text('$value', style: _style(20, bold: true, color: value > 0 ? color : _colors.muted)),
            pw.SizedBox(height: 2),
            pw.Text(label, style: _style(8.5)),
          ],
        ),
      ),
    );

    final tiles = [
      tile(s.captures, strings.captures, _colors.text),
      tile(s.blockers, strings.blockersTitle, _colors.blockerText, highlight: true),
      tile(s.failedCalls, strings.failedCallsTitle, _colors.status5xx),
      tile(s.layoutIssues, strings.layoutIssues, _colors.status4xx),
      tile(s.errors, strings.errors, _colors.status5xx),
      tile(s.possibleDuplicates, strings.possibleDuplicatesTitle, _colors.status4xx),
    ];
    return pw.Row(
      children: [
        for (var i = 0; i < tiles.length; i++) ...[if (i > 0) pw.SizedBox(width: 8), tiles[i]],
      ],
    );
  }

  pw.Widget _contentsHeader() => _tableHeader([
    pw.SizedBox(width: 22, child: _headerText('#')),
    pw.Expanded(flex: 5, child: _headerText(strings.route)),
    pw.SizedBox(width: 44, child: _headerText(strings.timeColumn)),
    pw.Expanded(flex: 6, child: _headerText(strings.flags)),
    pw.SizedBox(width: 32, child: _headerText(strings.page, end: true)),
  ]);

  pw.Widget _contentsRow(int n, Capture c, int page) {
    final failed = c.failedCalls;
    final dups = c.possibleDuplicates;
    final overflows = c.layoutIssues.where((i) => i.kind == LayoutIssueKind.overflow).length;
    return _tableRow([
      pw.SizedBox(width: 22, child: pw.Text('$n', style: _style(9.5))),
      pw.Expanded(flex: 5, child: _mono(_cut(c.route.display, 48), 9.5)),
      pw.SizedBox(width: 44, child: _mono(strings.time(c.createdAt), 9.5)),
      pw.Expanded(
        flex: 6,
        child: pw.Wrap(
          spacing: 6,
          runSpacing: 3,
          crossAxisAlignment: pw.WrapCrossAlignment.center,
          children: [
            if (c.blocker) _blockerChip(),
            if (failed > 0) pw.Text(strings.failed(failed), style: _style(9, bold: true, color: _colors.status5xx)),
            if (dups > 0)
              pw.Text('· ${strings.duplicatesFlag(dups)}', style: _style(9, bold: true, color: _colors.status4xx)),
            if (overflows > 0)
              pw.Text(strings.overflows(overflows), style: _style(9, bold: true, color: _colors.status4xx)),
          ],
        ),
      ),
      pw.SizedBox(
        width: 32,
        child: pw.Text('$page', style: _style(9.5), textAlign: pw.TextAlign.end),
      ),
    ]);
  }

  // --------------------------------------------------------- capture page

  pw.Page _capturePage(ReportInfo info, Capture c, pw.ImageProvider? image, int index, int total) => _page(
    info,
    () => [
      _captureHeader(c, index, total),
      pw.SizedBox(height: 10),
      _divider(),
      pw.SizedBox(height: 12),
      pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          _screenshot(image),
          pw.SizedBox(width: 16),
          pw.Expanded(child: _facts(info, c)),
        ],
      ),
      pw.SizedBox(height: 18),
      ..._calls(c),
      ..._failedCalls(c),
      ..._layoutIssues(c),
      ..._errors(c),
    ],
  );

  pw.Widget _captureHeader(Capture c, int index, int total) => pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.center,
        children: [
          pw.Text(strings.captureOf(index + 1, total), style: _style(16, bold: true)),
          if (c.blocker) ...[pw.SizedBox(width: 12), _blockerChip()],
          pw.Spacer(),
          pw.Text(strings.dateTime(c.createdAt), style: _style(9.5, color: _colors.muted)),
        ],
      ),
      pw.SizedBox(height: 6),
      _mono(_cut(c.route.display, _routeChars), 11),
      if (c.route.location != null && c.route.location != c.route.path) ...[
        pw.SizedBox(height: 2),
        _mono(_cut(c.route.path, _routeChars), 9, color: _colors.muted),
      ],
    ],
  );

  pw.Widget _screenshot(pw.ImageProvider? image) => pw.Container(
    width: screenshotWidth,
    height: image == null ? 80 : null,
    padding: const pw.EdgeInsets.all(1),
    decoration: pw.BoxDecoration(
      color: _pdf(_colors.sunken),
      borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
      border: pw.Border.all(color: _pdf(_colors.border), width: 0.75),
    ),
    alignment: pw.Alignment.center,
    child: image == null
        ? pw.Text(strings.screenshot, style: _style(8, color: _colors.muted))
        : pw.ClipRRect(horizontalRadius: 5, verticalRadius: 5, child: pw.Image(image, width: screenshotWidth - 2)),
  );

  pw.Widget _facts(ReportInfo info, Capture c) {
    final env = c.environment;
    final failed = [
      for (final call in c.calls)
        if (call.failed) call,
    ];
    final codes = {for (final call in failed) call.statusCode?.toString() ?? strings.networkError}.join(', ');
    final overflows = c.layoutIssues.where((i) => i.kind == LayoutIssueKind.overflow).length;
    final otherIssues = c.layoutIssues.length - overflows;
    final note = c.note;

    final summary = <(String, ui.Color)>[
      if (!env.networkCapture)
        (strings.networkCaptureUnavailable, _colors.muted)
      else
        (
          [
            strings.httpCalls(c.calls.length),
            if (failed.isNotEmpty) '${strings.failed(failed.length)} ($codes)',
            if (c.possibleDuplicates > 0) strings.possibleDuplicates(c.possibleDuplicates),
          ].join(' · '),
          _colors.text,
        ),
      if (c.hiddenImageCalls > 0) (strings.imageRequests(c.hiddenImageCalls), _colors.muted),
      if (overflows > 0) (strings.layoutOverflows(overflows), _colors.status4xx),
      if (otherIssues > 0) (strings.countTitle(strings.layoutIssues, otherIssues), _colors.status4xx),
      if (!env.layoutChecks) (strings.layoutChecksDebugOnly, _colors.muted),
      if (c.errors.isNotEmpty)
        (
          '${strings.uncaughtErrors(c.errors.length)} (${strings.timeWithSeconds(c.errors.first.time)})',
          _colors.status5xx,
        ),
    ];

    final device = [
      info.deviceModel,
      info.osVersion,
      env.screen,
      env.locale,
      if (env.darkMode != null) env.darkMode! ? strings.darkMode : strings.lightMode,
    ].whereType<String>().join(' · ');

    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        _label(strings.note),
        if (note == null)
          pw.Text(strings.noNote, style: _style(11, color: _colors.muted))
        else
          _text(_fitNote(note), 11.5),
        pw.SizedBox(height: 14),
        _label(strings.summary),
        for (final (line, color) in summary)
          pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 3),
            child: pw.Text(line, style: _style(10.5, color: color)),
          ),
        if (!env.redacted) ...[
          pw.SizedBox(height: 2),
          pw.Text(strings.secretsVisible, style: _style(9.5, bold: true, color: _colors.status4xx)),
        ],
        if (device.isNotEmpty) ...[pw.SizedBox(height: 14), _label(strings.device), _text(device, 10.5)],
      ],
    );
  }

  List<pw.Widget> _calls(Capture c) {
    if (!c.environment.networkCapture) return const [];
    return [
      _sectionTitle(strings.countTitle(strings.httpCallsTitle, c.calls.length)),
      if (c.calls.isEmpty)
        pw.Text(strings.noCalls, style: _style(10, color: _colors.muted))
      else ...[
        _tableHeader([
          pw.SizedBox(width: 46, child: _headerText(strings.method)),
          pw.SizedBox(width: 112, child: _headerText(strings.status)),
          pw.Expanded(child: _headerText(strings.url)),
          pw.SizedBox(width: 50, child: _headerText(strings.durationColumn, end: true)),
        ]),
        for (final call in c.calls) _callRow(call),
      ],
      pw.SizedBox(height: 14),
    ];
  }

  pw.Widget _callRow(CapturedCall call) {
    final code = call.statusCode;
    final status = call.error != null
        ? strings.networkError
        : code == null
        ? strings.pending
        : '$code ${strings.statusWord(code)}';
    final color = call.error != null
        ? _colors.status5xx
        : code == null
        ? _colors.muted
        : _colors.status(code).text;
    return _tableRow(compact: true, [
      pw.SizedBox(width: 46, child: _mono(call.method, 8.5, medium: true)),
      pw.SizedBox(
        width: 112,
        child: pw.Text(
          status,
          style: _style(9.5, bold: call.failed, color: color),
        ),
      ),
      pw.Expanded(
        child: pw.Wrap(
          spacing: 6,
          runSpacing: 2,
          crossAxisAlignment: pw.WrapCrossAlignment.center,
          children: [
            _mono(_cut(_pathOf(call.uri), 64), 8.5),
            if (call.possibleDuplicate) _tag(strings.possibleDuplicateRun(call.duplicateRun)),
          ],
        ),
      ),
      pw.SizedBox(
        width: 50,
        child: pw.Text(
          call.duration == null ? '—' : strings.durationText(call.duration!),
          style: _style(9.5, color: _colors.muted),
          textAlign: pw.TextAlign.end,
        ),
      ),
    ]);
  }

  /// Each failed call is one block, so its heading never ends a page while
  /// its bodies start the next one.
  List<pw.Widget> _failedCalls(Capture c) => [
    for (final call in c.calls.where((c) => c.failed))
      pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 14),
        // A Column may break across pages; a Row never does, so the block
        // moves to the next page whole. It is at most about 520 pt tall.
        child: _unbreakable(
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                strings.failedCall(
                  call.method,
                  _cut(_pathOf(call.uri), 48),
                  call.statusCode?.toString() ?? strings.networkError,
                ),
                style: _style(11.5, bold: true, color: _colors.status5xx),
              ),
              pw.SizedBox(height: 6),
              pw.Container(
                padding: const pw.EdgeInsets.all(10),
                decoration: pw.BoxDecoration(
                  color: _pdf(_colors.surface),
                  borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
                  border: pw.Border.all(color: _pdf(_colors.border), width: 0.75),
                ),
                child: pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Expanded(child: _body(strings.requestBody, call.requestBody)),
                    pw.SizedBox(width: 14),
                    pw.Expanded(child: _body(strings.responseBody, call.responseBody ?? call.error)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
  ];

  /// Monospace 7.5 pt characters that fit a body column (about 230 pt at
  /// 4.5 pt each), with room to spare.
  static const _bodyColumnChars = 46;

  /// Characters of an 11.5 pt note per line beside the screenshot, counted
  /// low, and the lines it may take there.
  static const _noteChars = 52;
  static const _noteLines = 14;

  /// Long one-line texts: error and layout messages, routes. The HTML
  /// report has them in full.
  static const _messageChars = 400;
  static const _routeChars = 200;

  static String _fitNote(String note) {
    final fit = fitLines(_plain(note), width: _noteChars, maxLines: _noteLines);
    return fit.cut == 0 ? note : '${fit.text}…';
  }

  static pw.Widget _unbreakable(pw.Widget child) => pw.Row(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [pw.Expanded(child: child)],
  );

  pw.Widget _body(String label, String? body) {
    // Broken to the column width and capped, so the failed-call block,
    // which never splits across pages, always fits on one.
    final cut = body == null || body.isEmpty
        ? null
        : fitLines(_plain(prettyBody(body)), width: _bodyColumnChars, maxLines: maxBodyLines);
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(label, style: _style(8.5, bold: true, color: _colors.muted)),
        pw.SizedBox(height: 4),
        if (cut == null)
          pw.Text(strings.noneFor(label), style: _style(8.5, color: _colors.muted))
        else ...[
          _mono(cut.text, 7.5),
          if (cut.cut > 0) ...[
            pw.SizedBox(height: 3),
            pw.Text(strings.truncatedLines(cut.cut), style: _style(8, color: _colors.muted)),
          ],
        ],
      ],
    );
  }

  List<pw.Widget> _layoutIssues(Capture c) {
    if (c.layoutIssues.isEmpty) return const [];
    return [
      _sectionTitle(strings.countTitle(strings.layoutIssues, c.layoutIssues.length)),
      for (final issue in c.layoutIssues)
        _codeLine(
          [issue.message, if (issue.count > 1) '×${issue.count}'].join('  '),
          [issue.location, issue.widget].whereType<String>().join(' · '),
          _colors.status4xx,
        ),
      pw.SizedBox(height: 10),
    ];
  }

  List<pw.Widget> _errors(Capture c) {
    if (c.errors.isEmpty) return const [];
    return [
      _sectionTitle(strings.errorsTitle(c.errors.length, strings.timeWithSeconds(c.errors.first.time))),
      for (final error in c.errors)
        _codeLine(
          [error.message.split('\n').first, if (error.count > 1) '×${error.count}'].join('  '),
          error.stack?.split('\n').first.trim() ?? '',
          _colors.status5xx,
        ),
    ];
  }

  /// An error or layout message on one line, then where it happened. A
  /// message with Arabic is set as [_lines] says; the place stays as it is.
  pw.Widget _codeLine(String message, String where, ui.Color color) {
    final text = _cut(_plain(message).replaceAll('\n', ' '), _messageChars);
    final place = _cut(_plain(where).replaceAll('\n', ' '), _routeChars);
    final arabic = _arabic.hasMatch(text);
    final rtl = arabic && _startsRightToLeft(text);
    return pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 4),
      child: pw.Directionality(
        textDirection: rtl ? pw.TextDirection.rtl : pw.TextDirection.ltr,
        child: pw.SizedBox(
          width: double.infinity,
          child: pw.RichText(
            textAlign: _rtl ? pw.TextAlign.right : pw.TextAlign.left,
            text: pw.TextSpan(
              style: _monoStyle(8.5, color: color),
              children: [
                pw.TextSpan(
                  text: !arabic
                      ? text
                      : rtl
                      ? _bidiSafe(text)
                      : _visual(text),
                  style: arabic ? _style(8.5, color: color, arabicFirst: true) : null,
                ),
                if (place.isNotEmpty)
                  pw.TextSpan(
                    text: '   ${rtl ? _bidiSafe(place) : place}',
                    style: _monoStyle(8.5, color: _colors.muted),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // --------------------------------------------------------------- shared

  pw.Widget _footer(ReportInfo info, pw.Context context) => pw.Container(
    margin: const pw.EdgeInsets.only(top: 16),
    padding: const pw.EdgeInsets.only(top: 8),
    decoration: pw.BoxDecoration(
      border: pw.Border(top: pw.BorderSide(color: _pdf(_colors.border), width: 0.75)),
    ),
    child: pw.Row(
      children: [
        _mono('qa_lens ${info.qaLensVersion} · ${info.appName} ${info.version}', 8, color: _colors.muted),
        pw.Spacer(),
        pw.Text(strings.pageOf(context.pageNumber, context.pagesCount), style: _style(8.5, color: _colors.muted)),
      ],
    ),
  );

  pw.Widget _tableHeader(List<pw.Widget> cells) => pw.Container(
    padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 6),
    decoration: pw.BoxDecoration(
      color: _pdf(_colors.sunken),
      borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
    ),
    child: pw.Row(children: cells),
  );

  pw.Widget _tableRow(List<pw.Widget> cells, {bool compact = false}) => pw.Container(
    padding: pw.EdgeInsets.symmetric(horizontal: 8, vertical: compact ? 4 : 7),
    decoration: pw.BoxDecoration(
      border: pw.Border(bottom: pw.BorderSide(color: _pdf(_colors.border), width: 0.75)),
    ),
    child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.center, children: cells),
  );

  pw.Widget _headerText(String text, {bool end = false}) => pw.Text(
    text,
    style: _style(9, bold: true, color: _colors.muted),
    textAlign: end ? pw.TextAlign.end : pw.TextAlign.start,
  );

  pw.Widget _sectionTitle(String text) => pw.Padding(
    padding: const pw.EdgeInsets.only(bottom: 6),
    child: pw.Text(text, style: _style(12.5, bold: true)),
  );

  pw.Widget _label(String text) => pw.Padding(
    padding: const pw.EdgeInsets.only(bottom: 3),
    child: pw.Text(text, style: _style(9, bold: true, color: _colors.muted)),
  );

  pw.Widget _divider() => pw.Divider(color: _pdf(_colors.border), thickness: 0.75, height: 1);

  pw.Widget _blockerChip() => pw.Container(
    padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: pw.BoxDecoration(
      color: _pdf(_colors.blockerFill),
      borderRadius: const pw.BorderRadius.all(pw.Radius.circular(3)),
    ),
    child: pw.Text(strings.blockerFlag, style: _style(8, bold: true, color: _colors.onBlocker)),
  );

  pw.Widget _tag(String text) => pw.Container(
    padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
    decoration: pw.BoxDecoration(
      color: _pdf(_colors.status4xxTint),
      borderRadius: const pw.BorderRadius.all(pw.Radius.circular(3)),
    ),
    child: pw.Text(text, style: _style(7.5, bold: true, color: _colors.status4xx)),
  );

  /// Plain text that may be in another script than the report: notes, app
  /// and device names. See [_lines].
  pw.Widget _text(String text, double size, {bool bold = false, ui.Color? color}) => _lines(
    text,
    style: _style(size, bold: bold, color: color),
    arabic: _style(size, bold: bold, color: color, arabicFirst: true),
    fill: true,
  );

  /// Routes, URLs, methods and bodies: monospace, left to right. A line
  /// with Arabic in it is set as [_lines] says.
  pw.Widget _mono(String text, double size, {ui.Color? color, bool medium = false}) => _lines(
    text,
    style: _monoStyle(size, color: color, medium: medium),
    arabic: _style(size, color: color, arabicFirst: true),
  );

  /// [text] line by line, each in the direction of its own script.
  ///
  /// Text without Arabic is drawn left to right exactly as it is: JSON,
  /// URLs and stack frames are never reordered.
  ///
  /// A line with Arabic is set in [arabic], the Arabic face, whose Latin
  /// letters keep the line in one font, so it is shaped and ordered as a
  /// whole. Its direction is that of its first strong letter, as the
  /// Unicode bidi algorithm has it (rules P2 and P3):
  /// - Arabic first: drawn right to left. pdf shapes and orders it, and a
  ///   long line wraps with its first words at the top right.
  /// - Latin first, as in `"message": "خطأ"`: shaped and put in visual
  ///   order here, then drawn left to right, so the Latin start stays on
  ///   the left and a long line wraps from the left. pdf would get a line
  ///   like this right too, but only while it fits: it wraps right-to-left
  ///   text word by word from the end.
  ///
  /// [fill] spans the full width, for text aligned to the report's side.
  pw.Widget _lines(String text, {required pw.TextStyle style, required pw.TextStyle arabic, bool fill = false}) {
    final plain = _plain(text);
    if (!_arabic.hasMatch(plain)) return _line(plain, style, rtl: false, fill: fill);
    final lines = plain.split('\n');
    final drawn = [
      for (final line in lines)
        if (!_arabic.hasMatch(line))
          _line(line.isEmpty ? ' ' : line, style, rtl: false, fill: fill)
        else if (_startsRightToLeft(line))
          _line(_bidiSafe(line), arabic, rtl: true, fill: fill)
        else
          _line(_visual(line), arabic, rtl: false, fill: fill),
    ];
    if (drawn.length == 1) return drawn.single;
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < drawn.length; i++)
          i == 0
              ? drawn[i]
              : pw.Padding(
                  padding: pw.EdgeInsets.only(top: style.lineSpacing ?? 0),
                  child: drawn[i],
                ),
      ],
    );
  }

  pw.Widget _line(String text, pw.TextStyle style, {required bool rtl, required bool fill}) {
    final line = pw.Text(text, style: style, textAlign: _rtl ? pw.TextAlign.right : pw.TextAlign.left);
    return pw.Directionality(
      textDirection: rtl ? pw.TextDirection.rtl : pw.TextDirection.ltr,
      child: fill ? pw.SizedBox(width: double.infinity, child: line) : line,
    );
  }

  /// Whether the first letter with a direction is right to left (Arabic).
  static bool _startsRightToLeft(String line) {
    for (final unit in line.codeUnits) {
      switch (bidi.getCharacterType(unit)) {
        case bidi.CharacterType.ltr:
          return false;
        case bidi.CharacterType.rtl || bidi.CharacterType.al:
          return true;
        default:
          continue;
      }
    }
    return false;
  }

  /// One line in visual order, its Arabic letters joined: ready to draw
  /// left to right.
  static String _visual(String line) {
    try {
      return String.fromCharCodes([
        for (final paragraph in bidi.BidiString.fromLogical(_bidiSafe(line)).paragraphs) ...paragraph.bidiText,
      ]);
    } on Object {
      return line;
    }
  }

  pw.TextStyle _style(double size, {bool bold = false, ui.Color? color, bool arabicFirst = false}) => pw.TextStyle(
    font: arabicFirst ? (bold ? _f.arabicBold : _f.arabic) : (bold ? _f.sansBold : _f.sans),
    fontNormal: arabicFirst ? _f.arabic : _f.sans,
    fontBold: arabicFirst ? _f.arabicBold : _f.sansBold,
    fontFallback: arabicFirst ? [_f.latin, _f.latinBold] : _f.sansFallback,
    fontSize: size,
    lineSpacing: size * 0.3,
    color: _pdf(color ?? _colors.text),
  );

  pw.TextStyle _monoStyle(double size, {ui.Color? color, bool medium = false}) => pw.TextStyle(
    font: medium ? _f.monoMedium : _f.mono,
    fontFallback: [_f.latin, _f.arabic],
    fontSize: size,
    lineSpacing: size * 0.35,
    color: _pdf(color ?? _colors.text),
  );

  /// Every kind of line break: CR LF, CR, NEL, the Unicode line and
  /// paragraph separators, and the information separators that the bidi
  /// algorithm also ends a paragraph at.
  static final _breaks = RegExp('\r\n?|[\x1C-\x1E\x85\u2028\u2029]');

  /// [text] with every line break as `\n`, the only one that pdf and
  /// [fitLines] break at. pdf draws any other as a glyph, and one before
  /// "…" fails right-to-left text, see [_bidiSafe].
  static String _plain(String text) => text.replaceAll(_breaks, '\n');

  /// The bidi package that pdf runs right-to-left text through fails on a
  /// line that starts with a character such as "…", "½" or "ﬁ". A tester's
  /// note can start that way, so such a line gets a leading space.
  static String _bidiSafe(String text) =>
      [for (final line in _plain(text).split('\n')) _bidiParses(line) ? line : ' $line'].join('\n');

  static bool _bidiParses(String line) {
    if (line.isEmpty) return true;
    try {
      bidi.BidiString.fromLogical(line);
      return true;
    } on Object {
      return false;
    }
  }

  static PdfColor _pdf(ui.Color color) => PdfColor.fromInt(color.toARGB32());

  static String _pathOf(Uri uri) => uri.hasQuery ? '${uri.path}?${uri.query}' : (uri.path.isEmpty ? '/' : uri.path);

  /// Keeps one-line cells on one line; the full text is in the HTML report.
  static String _cut(String text, int max) => text.length <= max ? text : '${text.substring(0, max - 1)}…';
}

/// The embedded fonts for one report. In an Arabic report the Arabic face
/// comes first so its Latin glyphs and shaping match the text around them.
class _Fonts {
  _Fonts(ReportFonts files, {required this._rtl})
    : latin = pw.Font.ttf(files[ReportFonts.sansRegular]),
      latinBold = pw.Font.ttf(files[ReportFonts.sansSemiBold]),
      arabic = pw.Font.ttf(files[ReportFonts.arabicRegular]),
      arabicBold = pw.Font.ttf(files[ReportFonts.arabicSemiBold]),
      mono = pw.Font.ttf(files[ReportFonts.monoRegular]),
      monoMedium = pw.Font.ttf(files[ReportFonts.monoMedium]);

  final pw.Font latin;
  final pw.Font latinBold;
  final pw.Font arabic;
  final pw.Font arabicBold;
  final pw.Font mono;
  final pw.Font monoMedium;
  final bool _rtl;

  pw.Font get sans => _rtl ? arabic : latin;
  pw.Font get sansBold => _rtl ? arabicBold : latinBold;
  List<pw.Font> get sansFallback => _rtl ? [latin, latinBold] : [arabic, arabicBold];
}
