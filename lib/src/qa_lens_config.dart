import 'package:flutter/foundation.dart';

import 'domain/response_rule.dart';

/// A report file qa_lens can build from the saved captures.
enum ReportFormat {
  /// A summary that is easy to share: failed-call bodies are shortened.
  pdf,

  /// One offline file with everything; click a request to see it in full.
  html,
}

/// The options behind `QaLens`. Every option has a default, so an app only
/// sets what it wants to change.
@immutable
class QaLensConfig {
  const QaLensConfig({
    this.redact = true,
    this.pdfReport = true,
    this.htmlReport = true,
    this.duplicateWindow = const Duration(seconds: 1),
    this.maxBodyBytes = 64 * 1024,
    this.captureImageRequests = false,
    this.projectPackages,
    this.responseRules = const [],
    this.reportDepartments = defaultReportDepartments,
  }) : assert(reportDepartments != const <String>[], 'reportDepartments needs at least one department.'),
       assert(
         pdfReport || htmlReport,
         'qa_lens needs at least one report type: set pdfReport or htmlReport (or both) to true.',
       ),
       assert(maxBodyBytes > 0, 'maxBodyBytes must be greater than 0.');

  /// Masks tokens, passwords and API keys before a capture is saved. Turn it
  /// off only for builds whose reports stay inside the team; reports then
  /// say "Secrets visible".
  final bool redact;

  /// Offer the PDF report.
  final bool pdfReport;

  /// Offer the HTML report.
  final bool htmlReport;

  /// Identical calls (same method, URL and request body) this close together
  /// are flagged "possible duplicate".
  final Duration duplicateWindow;

  /// How much of each request and response body is kept.
  final int maxBodyBytes;

  /// List image downloads with the other calls. When false they are only
  /// counted.
  final bool captureImageRequests;

  /// The app's own package names, used to tell its widgets from
  /// dependencies when locating a layout error. Usually not needed: in debug
  /// builds the app's files are told apart by their path.
  final List<String>? projectPackages;

  /// How to read the result of a call from its response body. Every rule
  /// that finds its field gives a verdict; the most severe decides. See
  /// [QaResponseRule].
  final List<QaResponseRule> responseRules;

  /// The departments offered, in this order, for who a report is from and to
  /// and who is responsible for a capture, where several can be ticked. They are suggestions: the tester
  /// can type any other.
  final List<String> reportDepartments;

  static const defaultReportDepartments = ['UAT', 'QA', 'Backend', 'FrontEnd', 'UI/UX'];

  /// The report types to offer, PDF first. With one type the report is
  /// built straight away; with two the tester picks one.
  ///
  /// Never empty: the constructor asserts it in debug builds, and a release
  /// build that turns both off still gets the PDF rather than no report.
  List<ReportFormat> get reportFormats {
    final formats = [if (pdfReport) ReportFormat.pdf, if (htmlReport) ReportFormat.html];
    return formats.isEmpty ? const [ReportFormat.pdf] : formats;
  }

  @override
  bool operator ==(Object other) =>
      other is QaLensConfig &&
      other.redact == redact &&
      other.pdfReport == pdfReport &&
      other.htmlReport == htmlReport &&
      other.duplicateWindow == duplicateWindow &&
      other.maxBodyBytes == maxBodyBytes &&
      other.captureImageRequests == captureImageRequests &&
      listEquals(other.projectPackages, projectPackages) &&
      listEquals(other.responseRules, responseRules) &&
      listEquals(other.reportDepartments, reportDepartments);

  @override
  int get hashCode => Object.hash(
    redact,
    pdfReport,
    htmlReport,
    duplicateWindow,
    maxBodyBytes,
    captureImageRequests,
    projectPackages == null ? null : Object.hashAll(projectPackages!),
    Object.hashAll(responseRules),
    Object.hashAll(reportDepartments),
  );
}
