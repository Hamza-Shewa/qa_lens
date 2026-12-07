import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart';
import 'package:share_plus/share_plus.dart';
import 'package:tidy_log/tidy_log.dart';

import '../domain/capture.dart';
import '../domain/report_parties.dart';
import '../qa_lens_config.dart';
import '../qa_lens_controller.dart';
import '../ui/l10n/qa_strings.dart';
import 'html_report.dart';
import 'pdf_report.dart';
import 'report_data.dart';
import 'report_environment.dart';
import 'report_fonts.dart';

/// A finished report, ready to share.
@immutable
class ReportFile {
  const ReportFile({required this.bytes, required this.fileName, required this.mimeType});

  final Uint8List bytes;
  final String fileName;
  final String mimeType;
}

/// Hands a report to the platform share sheet.
abstract interface class ReportSharer {
  Future<void> share(ReportFile file, {String? subject, Rect? origin});
}

class SharePlusSharer implements ReportSharer {
  const SharePlusSharer();

  @override
  Future<void> share(ReportFile file, {String? subject, Rect? origin}) => SharePlus.instance.share(
    ShareParams(
      files: [XFile.fromData(file.bytes, mimeType: file.mimeType, name: file.fileName)],
      fileNameOverrides: [file.fileName],
      subject: subject,
      sharePositionOrigin: origin,
    ),
  );
}

/// Why a report could not be made, in words for the tester.
enum ReportFailure {
  /// The device ran out of space while writing the file.
  storage,

  /// Anything else.
  other,
}

/// Builds a report from the saved captures and shares it.
///
/// Screenshots are read and encoded one capture at a time, so progress is
/// reported per capture; the document itself is laid out off the UI
/// thread.
class ReportService {
  ReportService({
    required this.controller,
    this._sharer = const SharePlusSharer(),
    Future<ReportFonts> Function()? fonts,
    Future<ReportInfo> Function(List<Capture> captures)? info,
    Future<Uint8List> Function(Uint8List png)? preparePdf,
    Future<EncodedImage?> Function(Uint8List png)? prepareHtml,
    Future<Uint8List> Function(ReportJob job)? buildPdf,
    Future<Uint8List> Function(ReportJob job)? buildHtml,
  }) : _fonts = fonts ?? ReportFonts.load,
       _info = info ?? ((captures) => collectReportInfo(config: controller.config, captures: captures)),
       _preparePdf = preparePdf ?? ((png) => shrinkPng(png, PdfReport.screenshotPixels)),
       _prepareHtml = prepareHtml ?? jpegScreenshot,
       _buildPdf = buildPdf ?? ((job) => compute(_pdfJob, job)),
       _buildHtml = buildHtml ?? ((job) => compute(_htmlJob, job));

  final QaLensController controller;
  final ReportSharer _sharer;
  final Future<ReportFonts> Function() _fonts;
  final Future<ReportInfo> Function(List<Capture>) _info;
  final Future<Uint8List> Function(Uint8List) _preparePdf;
  final Future<EncodedImage?> Function(Uint8List) _prepareHtml;
  final Future<Uint8List> Function(ReportJob) _buildPdf;
  final Future<Uint8List> Function(ReportJob) _buildHtml;

  /// The format picked last, for this app session.
  static ReportFormat? lastFormat;

  /// Builds the report, from and to [parties] when given.
  Future<ReportFile> build(
    ReportFormat format,
    QaStrings strings, {
    void Function(int done, int total)? onProgress,
    ReportParties? parties,
  }) async {
    final captures = [...controller.captures];
    final total = captures.length;
    onProgress?.call(0, total);
    final entries = <ReportEntry>[];
    for (var i = 0; i < total; i++) {
      final capture = captures[i];
      final png = capture.hasScreenshot ? await controller.screenshotOf(capture.id) : null;
      try {
        entries.add(switch ((format, png)) {
          (_, null) => ReportEntry(capture),
          (ReportFormat.pdf, final png?) => ReportEntry(capture, await _preparePdf(png)),
          (ReportFormat.html, final png?) => ReportEntry(capture, null, await _prepareHtml(png)),
        });
      } on Object catch (error, stack) {
        // One damaged screenshot must not cost the whole report: that
        // capture shows the "no screenshot" placeholder.
        TidyLog.w('Left out an unreadable screenshot', tag: 'qa_lens', error: error, stackTrace: stack);
        entries.add(ReportEntry(capture));
      }
      onProgress?.call(i + 1, total);
    }
    final info = (await _info(captures)).addressed(parties);
    final job = ReportJob(
      strings: strings,
      info: info,
      entries: entries,
      fonts: format == ReportFormat.pdf ? await _fonts() : null,
    );
    final bytes = format == ReportFormat.pdf ? await _buildPdf(job) : await _buildHtml(job);
    return ReportFile(
      bytes: bytes,
      fileName: reportFileName(info, format),
      mimeType: format == ReportFormat.pdf ? 'application/pdf' : 'text/html',
    );
  }

  /// Builds the report and opens the share sheet. Returns null when it
  /// worked, or why it did not.
  Future<ReportFailure?> share(
    ReportFormat format,
    QaStrings strings, {
    void Function(int done, int total)? onProgress,
    Rect? origin,
    ReportParties? parties,
  }) async {
    lastFormat = format;
    try {
      final file = await build(format, strings, onProgress: onProgress, parties: parties);
      await _sharer.share(file, subject: '${strings.qaReport} · ${file.fileName}', origin: origin);
      return null;
    } on Object catch (error, stack) {
      TidyLog.e('Could not create the ${format.name} report', tag: 'qa_lens', error: error, stackTrace: stack);
      return failureOf(error);
    }
  }
}

/// `qa-report-masrfi-plus-20261204-1440.pdf`
String reportFileName(ReportInfo info, ReportFormat format) {
  final t = info.generatedAt;
  String two(int v) => v.toString().padLeft(2, '0');
  final app = info.appName.toLowerCase().replaceAll(RegExp('[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
  return 'qa-report${app.isEmpty ? '' : '-$app'}-${t.year}${two(t.month)}${two(t.day)}-${two(t.hour)}${two(t.minute)}'
      '.${format.name}';
}

/// Out of space reads the same on every platform: ENOSPC (28) on Android,
/// iOS and macOS, ERROR_DISK_FULL (112) on Windows.
ReportFailure failureOf(Object error) {
  final text = error.toString();
  final full = RegExp(r'ENOSPC|No space left|not enough space|errno = (28|112)\b', caseSensitive: false);
  return full.hasMatch(text) ? ReportFailure.storage : ReportFailure.other;
}

/// What a background build needs. Everything in it can be sent to another
/// isolate.
class ReportJob {
  const ReportJob({required this.strings, required this.info, required this.entries, this.fonts});

  final QaStrings strings;
  final ReportInfo info;
  final List<ReportEntry> entries;
  final ReportFonts? fonts;
}

Future<Uint8List> _keep(Uint8List png, int width) async => png;

Future<Uint8List> _pdfJob(ReportJob job) =>
    PdfReport(strings: job.strings, fonts: job.fonts!, shrink: _keep).build(job.info, job.entries);

Future<Uint8List> _htmlJob(ReportJob job) => HtmlReport(strings: job.strings).build(job.info, job.entries);
