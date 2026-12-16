import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart' show SynchronousFuture;

import '../../domain/capture.dart' show CapturedCall, QaIssueOrigin, QaOutcome;

/// Every word qa_lens shows, in English and Arabic (design MASTER §5).
///
/// The language follows the device locale: Arabic for `ar`, English for
/// everything else. Arabic counts use "label: n" where a dual or plural form
/// would otherwise be needed, as the design does ("تكرارات محتملة: 2").
abstract class QaStrings {
  const QaStrings();

  static const LocalizationsDelegate<QaStrings> delegate = _Delegate();

  static QaStrings of(BuildContext context) => Localizations.of<QaStrings>(context, QaStrings) ?? const QaStringsEn();

  static QaStrings forLocale(Locale locale) => locale.languageCode == 'ar' ? const QaStringsAr() : const QaStringsEn();

  TextDirection get direction;

  /// Month names for dates such as "4 Dec 2026".
  List<String> get months;

  static String _two(int v) => v.toString().padLeft(2, '0');

  /// `14:38`
  String time(DateTime t) => '${_two(t.hour)}:${_two(t.minute)}';

  /// `14:38:12`
  String timeWithSeconds(DateTime t) => '${time(t)}:${_two(t.second)}';

  /// `14:38:11.402`, for when calls started.
  String preciseTime(DateTime t) => '${timeWithSeconds(t)}.${t.millisecond.toString().padLeft(3, '0')}';

  /// `4 Dec 2026 · 14:38:12`
  String dateTime(DateTime t) => '${t.day} ${months[t.month - 1]} ${t.year} · ${timeWithSeconds(t)}';

  /// `312 ms`, `1.4 s` or `2 s`.
  String durationText(Duration d) {
    final ms = d.inMilliseconds;
    if (ms < 1000) return '$ms ms';
    return ms % 1000 == 0 ? '${ms ~/ 1000} s' : '${(ms / 1000).toStringAsFixed(1)} s';
  }

  // Floating button
  String captureThisScreen(int captures);
  String get moveToOtherSide;
  String get openCaptures;

  /// The list button under the capture button, for screen readers.
  String openCapturesWithCount(int captures) => '$openCaptures. ${captureCount(captures)}.';
  String get capturing;
  String get captureSaved;

  /// The screen could not be captured (no capture sheet appears).
  String get captureFailed;

  /// The capture could not be written, for example on a full device.
  String get saveFailed;

  /// The saved captures could not be read, so the list may look empty.
  String get loadFailed;

  /// Under [loadFailed] in the list: opening the list reads them again.
  String get loadFailedHint;

  // Capture sheet
  String get newCapture;
  String get close;
  String get route;
  String httpCalls(int n);
  String failed(int n);
  String layoutOverflows(int n);
  String overflows(int n);
  String uncaughtErrors(int n);
  String get noteLabel;
  String get noteHint;
  String get noteHelper;

  /// The departments that should fix what a capture shows, and the help over
  /// their checkboxes.
  String get responsible;
  String get responsibleHelper;

  /// Responsible until the tester names a department.
  String get unknownDepartment;

  /// The field that adds a department to the checkboxes, and its button.
  String get otherDepartment;
  String get otherDepartmentHint;
  String get addDepartment;

  /// What to show for a capture's responsible [departments]: none is unknown.
  List<String> responsibleNames(List<String> departments) => departments.isEmpty ? [unknownDepartment] : departments;

  /// The department [typed], without spaces around it: null when it is blank
  /// or "Unknown", in either language, so that a report says that in its own
  /// and it is never offered as a department.
  static String? namedDepartment(String typed) {
    final name = typed.trim();
    final unknown = [const QaStringsEn(), const QaStringsAr()].map((s) => s.unknownDepartment.toLowerCase());
    return name.isEmpty || unknown.contains(name.toLowerCase()) ? null : name;
  }

  String get blocker;
  String get blockerHint;
  String get discard;
  String get saveCapture;
  String get discardTitle;
  String get discardBody;
  String get keepEditing;

  /// The capture sheet's discard question when only the screenshot was
  /// marked up, and when both the note and the screenshot were.
  String get discardMarkupOnlyBody;
  String get discardNoteAndMarkupBody;

  /// The same question when a department was typed, with or without the rest.
  String get discardEntriesBody;

  // Editing a saved capture: the sheet's title and the detail page's button.
  String get editCapture;
  String get saveChanges;
  String get changesSaved;
  String get discardChangesTitle;
  String get discardChangesBody;

  // Mark-up editor
  /// The button under the thumbnail.
  String get markUp;

  /// The editor's title, and the button's name for screen readers.
  String get markUpScreenshot;
  String get markupCanvas;
  String get toolPen;
  String get toolBox;
  String get toolArrow;
  String get toolHide;

  /// Shown instead of the colours while Hide is picked.
  String get hideHint;
  String get colourRed;
  String get colourYellow;
  String get colourBlue;
  String get colourBlack;
  String get clearMarks;
  String get done;
  String get discardMarkupTitle;
  String get discardMarkupBody;
  String get markupFailed;

  // Captures list
  String get captures;
  String get clearAll;
  String clearAllTitle(int n);
  String get cannotBeUndone;
  String get cancel;
  String captureCount(int n);
  String blockerCount(int n);
  String failedCalls(int n);
  String get noCaptures;
  String get noCapturesHint;
  String get backToApp;
  String get noNote;
  String callsMeta(String time, int calls);
  String possibleDuplicates(int n);
  String possibleDuplicateRun(int n);
  String get captureDeleted;
  String get deleteFailed;
  String get undoFailed;
  String get undo;
  String get delete;

  /// Above the list: how to delete a capture, and that it can be undone.
  String get deleteHint;
  String get secretsVisible;
  String get secretsVisibleDescription;

  // Capture detail
  String get capture;
  String get deleteCapture;
  String get httpCallsTitle;
  String get layoutIssues;
  String get errors;
  String get showFullRequest;
  String get hideRequest;

  /// What a response rule read in the body.
  String get responseRule;
  String get url;
  String get status;

  /// What a response rule's outcome means, for a chip or a screen reader.
  String outcomeWord(QaOutcome outcome);

  /// Which side most likely caused a failed call.
  String issueOrigin(QaIssueOrigin origin);
  String get issue;

  /// After the cause of a call when the tester picked it: `App issue · set by tester`.
  String get setByTester;

  /// The cause with who set it, when the tester did.
  String causeLabel(CapturedCall call) {
    final issue = call.issue;
    if (issue == null) return '';
    final origin = issueOrigin(issue);
    return call.causeSetByTester ? '$origin · $setByTester' : origin;
  }

  /// The button, and the title of the sheet, to pick the cause of a call.
  String get changeCause;

  /// In that sheet: drop the tester's cause and use the status and the rules.
  String get causeFromRules;
  String get causeSaveFailed;
  String get started;
  String get duration;
  String get pending;
  String get networkError;
  String get requestHeadersLabel;
  String get uncaughtError;
  String get screenshot;
  String requestHeaders(int n);
  String queryParameters(int n);
  String get requestBody;
  String responseHeaders(int n);
  String get responseBody;
  String noneFor(String part);
  String get noQueryParameters;
  String copy(String part);
  String get copied;
  String showAllLines(int n);
  String redactionOn(int masked);
  String get redactionOff;
  String get copyStack;
  String get layoutChecksDebugOnly;
  String get networkCaptureUnavailable;
  String imageRequests(int n);
  String statusWord(int code);

  // Report
  String get generateReport;
  String get reportFormat;
  String reportSubtitle(int captures);
  String get pdfSubtitle;
  String get htmlSubtitle;
  String generateFormat(String format);
  String generateFormatReport(String format);
  String generating(String format, int done, int total);
  String get reportFailed;
  String reportFailedFor(String format);
  String get reportFailedHint;

  /// For any failure other than a full device.
  String get reportFailedOtherHint;

  /// The same, when only one report type is offered.
  String get reportFailedRetryHint;
  String get tryAgain;

  // Report documents (PDF and HTML)
  String get qaReport;
  String get app;
  String get version;
  String get buildMode;
  String get platform;
  String get generated;

  /// Before a report is made: who it is from and who it is for.
  String get reportPartiesTitle;
  String get reportFrom;
  String get reportTo;
  String get partyName;
  String get partyDepartment;
  String get departmentHint;
  String get chooseDepartment;
  String get continueAction;
  String get redaction;
  String get redactionOnValue;
  String get redactionOffValue;
  String get duplicateWindow;
  String duplicateWindowValue(Duration window);
  String get blockersTitle;
  String get failedCallsTitle;
  String get possibleDuplicatesTitle;
  String get contentsTitle;
  String get timeColumn;
  String get flags;
  String get page;
  String get blockerFlag;
  String duplicatesFlag(int n);
  String get redactionNoteOn;
  String get redactionNoteOff;
  String captureOf(int n, int total);
  String get note;
  String get summary;
  String get device;
  String get lightMode;
  String get darkMode;
  String countTitle(String title, int n);
  String get method;
  String get durationColumn;
  String failedCall(String method, String path, String status);
  String errorsTitle(int n, String firstTime);
  String truncatedLines(int n);
  String pageOf(int page, int total);
  String get noCalls;

  // HTML report
  String get skipToContents;
  String get filters;
  String get blockersOnly;
  String get failedOnly;
  String get duplicatesOnly;

  /// `{n}` and `{t}` are filled in by the report's script.
  String get showingTemplate;
  String showing(int n, int total) => showingTemplate.replaceFirst('{n}', '$n').replaceFirst('{t}', '$total');
  String get expandAll;
  String get collapseAll;
  String get print;
  String get theme;
  String get themeAuto;
  String get themeLight;
  String get themeDark;
  String get noMatches;
  String get openScreenshot;
  String get request;
  String get response;
  String get none;
  String get copyWord;
  String get requestHeadersTitle;
  String get queryParametersTitle;
  String get responseHeadersTitle;
  String maskedValues(int n);
  String duplicateHint(Duration after);
  String get noLayoutIssues;
  String get noErrors;
  String get backToContents;
  String get copiedToClipboard;
  String get copyFailed;
  String get showLess;

  /// `0.31 s`: two decimals, since repeats come fractions of a second apart.
  String secondsText(Duration d) => '${(d.inMilliseconds / 1000).toStringAsFixed(2)} s';

  /// `4 Dec 2026, 14:40 (UTC+2)`
  String generatedAt(DateTime t) {
    final offset = t.timeZoneOffset;
    final hours = offset.inMinutes / 60;
    final sign = offset.isNegative ? '-' : '+';
    final value = hours.abs() == hours.abs().roundToDouble() ? hours.abs().round().toString() : hours.abs().toString();
    return '${t.day} ${months[t.month - 1]} ${t.year}$listComma ${time(t)} (UTC$sign$value)';
  }

  /// The comma between a date and a time.
  String get listComma;
}

class QaStringsEn extends QaStrings {
  const QaStringsEn();

  @override
  List<String> get months => const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  static String _n(int n, String one, String many) => '$n ${n == 1 ? one : many}';

  @override
  TextDirection get direction => TextDirection.ltr;

  @override
  String captureThisScreen(int captures) => 'Capture this screen. ${captureCount(captures)}.';
  @override
  String get moveToOtherSide => 'Move to other side';
  @override
  String get openCaptures => 'Open captures';
  @override
  String get capturing => 'Capturing…';
  @override
  String get captureSaved => 'Capture saved';
  @override
  String get captureFailed => "Couldn't capture the screen. Try again.";
  @override
  String get saveFailed => "Couldn't save the capture. The device may be low on storage.";
  @override
  String get loadFailed => "Couldn't load your saved captures";
  @override
  String get loadFailedHint => 'Close this list and open it again to try again.';

  @override
  String get newCapture => 'New capture';
  @override
  String get close => 'Close';
  @override
  String get route => 'Route';
  @override
  String httpCalls(int n) => _n(n, 'HTTP call', 'HTTP calls');
  @override
  String failed(int n) => '$n failed';
  @override
  String layoutOverflows(int n) => _n(n, 'layout overflow', 'layout overflows');
  @override
  String overflows(int n) => _n(n, 'overflow', 'overflows');
  @override
  String uncaughtErrors(int n) => _n(n, 'uncaught error', 'uncaught errors');
  @override
  String get noteLabel => 'Note (optional)';
  @override
  String get noteHint => 'What happened? Steps to reproduce…';
  @override
  String get noteHelper => 'Shown in the report next to the screenshot.';
  @override
  String get responsibleHelper => 'Tick every department that may need to fix this. None ticked means Unknown.';
  @override
  String get responsible => 'Responsible';
  @override
  String get unknownDepartment => 'Unknown';
  @override
  String get otherDepartment => 'Another department';
  @override
  String get otherDepartmentHint => 'Not listed? Type it';
  @override
  String get addDepartment => 'Add department';
  @override
  String get blocker => 'Blocker';
  @override
  String get blockerHint => 'Must be fixed before release';
  @override
  String get discard => 'Discard';
  @override
  String get saveCapture => 'Save capture';
  @override
  String get discardTitle => 'Discard this capture?';
  @override
  String get discardBody => 'The note you typed will be lost.';
  @override
  String get keepEditing => 'Keep editing';
  @override
  String get discardMarkupOnlyBody => 'Your mark-up on the screenshot will be lost.';
  @override
  String get discardNoteAndMarkupBody => 'Your note and your mark-up on the screenshot will be lost.';
  @override
  String get discardEntriesBody => 'What you entered for this capture will be lost.';

  @override
  String get editCapture => 'Edit capture';
  @override
  String get saveChanges => 'Save changes';
  @override
  String get changesSaved => 'Changes saved';
  @override
  String get discardChangesTitle => 'Discard changes?';
  @override
  String get discardChangesBody => 'Your changes to this capture will be lost.';

  @override
  String get markUp => 'Mark up';
  @override
  String get markUpScreenshot => 'Mark up screenshot';
  @override
  String get markupCanvas => 'Screenshot. Drag on it to draw with the selected tool.';
  @override
  String get toolPen => 'Pen';
  @override
  String get toolBox => 'Box';
  @override
  String get toolArrow => 'Arrow';
  @override
  String get toolHide => 'Hide';
  @override
  String get hideHint => 'Covers the area with a solid black box. The pixels under it are not kept.';
  @override
  String get colourRed => 'Red';
  @override
  String get colourYellow => 'Yellow';
  @override
  String get colourBlue => 'Blue';
  @override
  String get colourBlack => 'Black';
  @override
  String get clearMarks => 'Clear all marks';
  @override
  String get done => 'Done';
  @override
  String get discardMarkupTitle => 'Discard your mark-up?';
  @override
  String get discardMarkupBody => 'The screenshot stays as it was.';
  @override
  String get markupFailed => "Couldn't apply the mark-up. Try again.";

  @override
  String get captures => 'Captures';
  @override
  String get clearAll => 'Clear all';
  @override
  String clearAllTitle(int n) => n == 1 ? 'Delete 1 capture?' : 'Delete all $n captures?';
  @override
  String get cannotBeUndone => "This can't be undone.";
  @override
  String get cancel => 'Cancel';
  @override
  String captureCount(int n) => _n(n, 'capture', 'captures');
  @override
  String blockerCount(int n) => _n(n, 'blocker', 'blockers');
  @override
  String failedCalls(int n) => _n(n, 'failed call', 'failed calls');
  @override
  String get noCaptures => 'No captures yet';
  @override
  String get noCapturesHint => 'Tap the floating button on any screen to capture its route, calls and errors.';
  @override
  String get backToApp => 'Back to the app';
  @override
  String get noNote => 'No note';
  @override
  String callsMeta(String time, int calls) => '$time · ${_n(calls, 'call', 'calls')}';
  @override
  String possibleDuplicates(int n) => _n(n, 'possible duplicate', 'possible duplicates');
  @override
  String possibleDuplicateRun(int n) => 'Possible duplicate ×$n';
  @override
  String get captureDeleted => 'Capture deleted';
  @override
  String get deleteFailed => 'Could not delete. Try again.';
  @override
  String get undoFailed => 'Could not restore the capture.';
  @override
  String get undo => 'Undo';
  @override
  String get delete => 'Delete';
  @override
  String get deleteHint => 'Swipe a capture or tap the bin to delete it. You can undo.';
  @override
  String get secretsVisible => 'Secrets visible';
  @override
  String get secretsVisibleDescription => 'Redaction is off. Tokens and passwords are visible in captures and reports.';

  @override
  String get capture => 'Capture';
  @override
  String get deleteCapture => 'Delete capture';
  @override
  String get httpCallsTitle => 'HTTP calls';
  @override
  String get layoutIssues => 'Layout issues';
  @override
  String get errors => 'Errors';
  @override
  String get showFullRequest => 'Show full request';
  @override
  String get hideRequest => 'Hide request';
  @override
  String get responseRule => 'Response says';
  @override
  String get url => 'URL';
  @override
  String get status => 'Status';
  @override
  String get started => 'Started';
  @override
  String outcomeWord(QaOutcome outcome) => switch (outcome) {
    QaOutcome.success => 'Success',
    QaOutcome.info => 'Info',
    QaOutcome.warning => 'Warning',
    QaOutcome.error => 'Error',
    QaOutcome.serverError => 'Server error',
  };
  @override
  String issueOrigin(QaIssueOrigin origin) => switch (origin) {
    QaIssueOrigin.app => 'App issue',
    QaIssueOrigin.backend => 'Backend issue',
    QaIssueOrigin.network => 'Network issue',
    QaIssueOrigin.unknown => 'Cause unknown',
  };
  @override
  String get issue => 'Cause';
  @override
  String get setByTester => 'set by tester';
  @override
  String get changeCause => 'Change cause';
  @override
  String get causeFromRules => 'Let the rules decide';
  @override
  String get causeSaveFailed => 'Could not save the cause.';
  @override
  String get duration => 'Duration';
  @override
  String get pending => 'Pending';
  @override
  String get networkError => 'Network error';
  @override
  String get requestHeadersLabel => 'Request headers';
  @override
  String get uncaughtError => 'Uncaught error';
  @override
  String get screenshot => 'Screenshot';
  @override
  String requestHeaders(int n) => 'Request headers · $n';
  @override
  String queryParameters(int n) => 'Query parameters · $n';
  @override
  String get requestBody => 'Request body';
  @override
  String responseHeaders(int n) => 'Response headers · $n';
  @override
  String get responseBody => 'Response body';
  @override
  String noneFor(String part) => '$part: none';
  @override
  String get noQueryParameters => 'No query parameters';
  @override
  String copy(String part) => 'Copy ${part == part.toUpperCase() ? part : part.toLowerCase()}';
  @override
  String get copied => 'Copied';
  @override
  String showAllLines(int n) => 'Show all $n lines';
  @override
  String redactionOn(int masked) => 'Redaction on: ${_n(masked, 'value', 'values')} shown as ***';
  @override
  String get redactionOff => 'Redaction off: marked values are not masked';
  @override
  String get copyStack => 'Copy stack';
  @override
  String get layoutChecksDebugOnly => 'Layout checks run in debug builds only.';
  @override
  String get networkCaptureUnavailable => "Network capture isn't available on this platform.";
  @override
  String imageRequests(int n) => '${_n(n, 'image request', 'image requests')} not listed';
  @override
  String statusWord(int code) => switch (code) {
    200 => 'OK',
    201 => 'Created',
    202 => 'Accepted',
    204 => 'No content',
    301 || 308 => 'Moved',
    302 || 303 || 307 => 'Redirect',
    304 => 'Not modified',
    400 => 'Bad request',
    401 => 'Unauthorized',
    403 => 'Forbidden',
    404 => 'Not found',
    405 => 'Method not allowed',
    408 => 'Timeout',
    409 => 'Conflict',
    413 => 'Too large',
    422 => 'Invalid data',
    429 => 'Too many requests',
    500 => 'Server error',
    502 => 'Bad gateway',
    503 => 'Unavailable',
    504 => 'Gateway timeout',
    < 200 => 'Info',
    < 300 => 'OK',
    < 400 => 'Redirect',
    < 500 => 'Client error',
    _ => 'Server error',
  };

  @override
  String get generateReport => 'Generate report';
  @override
  String get reportFormat => 'Report format';
  @override
  String reportSubtitle(int captures) => '${captureCount(captures)} · blockers first';
  @override
  String get pdfSubtitle => 'Summary, best for sharing';
  @override
  String get htmlSubtitle => 'Everything, click a request to see it in full';
  @override
  String generateFormat(String format) => 'Generate $format';
  @override
  String generateFormatReport(String format) => 'Generate $format report';
  @override
  String generating(String format, int done, int total) => 'Generating $format… $done/$total';
  @override
  String get reportFailed => "Couldn't create the report";
  @override
  String reportFailedFor(String format) => "Couldn't create the $format report";
  @override
  String get reportFailedHint => 'The device may be low on storage. Free some space and try again.';
  @override
  String get reportFailedOtherHint => 'Something went wrong while building it. Try again, or try the other format.';

  @override
  String get reportFailedRetryHint => 'Something went wrong while building it. Try again.';
  @override
  String get tryAgain => 'Try again';

  @override
  String get qaReport => 'QA report';
  @override
  String get app => 'App';
  @override
  String get version => 'Version';
  @override
  String get buildMode => 'Build mode';
  @override
  String get platform => 'Platform';
  @override
  String get generated => 'Generated';
  @override
  String get reportPartiesTitle => 'Who is this report from and to?';
  @override
  String get reportFrom => 'From';
  @override
  String get reportTo => 'To';
  @override
  String get partyName => 'Name';
  @override
  String get partyDepartment => 'Department';
  @override
  String get departmentHint => 'Type or choose';
  @override
  String get chooseDepartment => 'Choose a department';
  @override
  String get continueAction => 'Continue';
  @override
  String get redaction => 'Redaction';
  @override
  String get redactionOnValue => 'On · secrets shown as ***';
  @override
  String get redactionOffValue => 'Off · secrets visible';
  @override
  String get duplicateWindow => 'Duplicate window';
  @override
  String duplicateWindowValue(Duration window) => '${durationText(window)} · same method, URL and body';
  @override
  String get blockersTitle => 'Blockers';
  @override
  String get failedCallsTitle => 'Failed calls';
  @override
  String get possibleDuplicatesTitle => 'Possible duplicates';
  @override
  String get contentsTitle => 'Contents — blockers first';
  @override
  String get timeColumn => 'Time';
  @override
  String get flags => 'Flags';
  @override
  String get page => 'Page';
  @override
  String get blockerFlag => 'BLOCKER';
  @override
  String duplicatesFlag(int n) => _n(n, 'duplicate', 'duplicates');
  @override
  String get redactionNoteOn => 'Redaction on: tokens, passwords, card and ID numbers are shown as ***.';
  @override
  String get redactionNoteOff =>
      'Redaction off: tokens and passwords in this report are visible. Share it only inside the team.';
  @override
  String captureOf(int n, int total) => 'Capture $n of $total';
  @override
  String get note => 'Note';
  @override
  String get summary => 'Summary';
  @override
  String get device => 'Device';
  @override
  String get lightMode => 'light mode';
  @override
  String get darkMode => 'dark mode';
  @override
  String countTitle(String title, int n) => '$title ($n)';
  @override
  String get method => 'Method';
  @override
  String get durationColumn => 'Time';
  @override
  String failedCall(String method, String path, String status) => 'Failed call: $method $path → $status';
  @override
  String errorsTitle(int n, String firstTime) => 'Errors ($n, $firstTime)';
  @override
  String truncatedLines(int n) => '… truncated (${_n(n, 'more line', 'more lines')})';
  @override
  String pageOf(int page, int total) => 'Page $page of $total';
  @override
  String get noCalls => 'No HTTP calls on this screen.';
  @override
  String get skipToContents => 'Skip to contents';
  @override
  String get filters => 'Filters';
  @override
  String get blockersOnly => 'Blockers only';
  @override
  String get failedOnly => 'Failed calls only';
  @override
  String get duplicatesOnly => 'Duplicates only';
  @override
  String get showingTemplate => 'Showing {n} of {t} captures';
  @override
  String get expandAll => 'Expand all requests';
  @override
  String get collapseAll => 'Collapse all requests';
  @override
  String get print => 'Print';
  @override
  String get theme => 'Theme';
  @override
  String get themeAuto => 'Auto';
  @override
  String get themeLight => 'Light';
  @override
  String get themeDark => 'Dark';
  @override
  String get noMatches => 'No captures match these filters.';
  @override
  String get openScreenshot => 'Open screenshot full size';
  @override
  String get request => 'Request';
  @override
  String get response => 'Response';
  @override
  String get none => 'None';
  @override
  String get copyWord => 'Copy';
  @override
  String get requestHeadersTitle => 'Request headers';
  @override
  String get queryParametersTitle => 'Query parameters';
  @override
  String get responseHeadersTitle => 'Response headers';
  @override
  String maskedValues(int n) => '${_n(n, 'value', 'values')} masked as ***';
  @override
  String duplicateHint(Duration after) =>
      'Same method, URL and body as the previous call, ${secondsText(after)} later.';
  @override
  String get noLayoutIssues => 'No layout issues.';
  @override
  String get noErrors => 'No uncaught errors.';
  @override
  String get backToContents => 'Back to contents';
  @override
  String get copiedToClipboard => 'Copied to the clipboard';
  @override
  String get copyFailed => "Couldn't copy. Select the text and copy it by hand.";
  @override
  String get showLess => 'Show fewer lines';
  @override
  String get listComma => ',';
}

class QaStringsAr extends QaStrings {
  const QaStringsAr();

  @override
  List<String> get months => const [
    'يناير',
    'فبراير',
    'مارس',
    'أبريل',
    'مايو',
    'يونيو',
    'يوليو',
    'أغسطس',
    'سبتمبر',
    'أكتوبر',
    'نوفمبر',
    'ديسمبر',
  ];

  /// "n plural" for 3 to 10, where the Arabic plural is right; "label: n"
  /// for the other counts, which would need the singular, dual or accusative.
  static String _n(int n, String plural, {String? label}) =>
      n % 100 >= 3 && n % 100 <= 10 ? '$n $plural' : '${label ?? plural}: $n';

  @override
  TextDirection get direction => TextDirection.rtl;

  @override
  String captureThisScreen(int captures) => 'التقاط هذه الشاشة. ${captureCount(captures)}.';
  @override
  String get moveToOtherSide => 'النقل إلى الجهة الأخرى';
  @override
  String get openCaptures => 'فتح اللقطات';
  @override
  String get capturing => 'جارٍ الالتقاط…';
  @override
  String get captureSaved => 'حُفظت اللقطة';
  @override
  String get captureFailed => 'تعذّر التقاط الشاشة. أعد المحاولة.';
  @override
  String get saveFailed => 'تعذّر حفظ اللقطة. قد تكون مساحة التخزين ممتلئة.';
  @override
  String get loadFailed => 'تعذّر تحميل اللقطات المحفوظة';
  @override
  String get loadFailedHint => 'أغلق القائمة وافتحها مجددًا لإعادة المحاولة.';

  @override
  String get newCapture => 'لقطة جديدة';
  @override
  String get close => 'إغلاق';
  @override
  String get route => 'المسار';
  @override
  String httpCalls(int n) => _n(n, 'طلبات HTTP');
  @override
  String failed(int n) => '$n فشل';
  @override
  String layoutOverflows(int n) => '$n تجاوز في التخطيط';
  @override
  String overflows(int n) => '$n تجاوز';
  @override
  String uncaughtErrors(int n) => n == 1 ? '1 خطأ غير معالج' : _n(n, 'أخطاء غير معالجة');
  @override
  String get noteLabel => 'ملاحظة (اختياري)';
  @override
  String get noteHint => 'ماذا حدث؟ خطوات إعادة المشكلة…';
  @override
  String get noteHelper => 'تظهر في التقرير بجانب لقطة الشاشة.';
  @override
  String get responsibleHelper => 'حدّد كل قسم قد يكون عليه إصلاح المشكلة. بدون تحديد تظهر «غير معروف».';
  @override
  String get responsible => 'القسم المسؤول';
  @override
  String get unknownDepartment => 'غير معروف';
  @override
  String get otherDepartment => 'قسم آخر';
  @override
  String get otherDepartmentHint => 'غير موجود في القائمة؟ اكتبه';
  @override
  String get addDepartment => 'إضافة القسم';
  @override
  String get blocker => 'عائق';
  @override
  String get blockerHint => 'يجب إصلاحه قبل الإصدار';
  @override
  String get discard => 'تجاهل';
  @override
  String get saveCapture => 'حفظ اللقطة';
  @override
  String get discardTitle => 'تجاهل هذه اللقطة؟';
  @override
  String get discardBody => 'ستُفقد الملاحظة التي كتبتها.';
  @override
  String get keepEditing => 'متابعة التحرير';
  @override
  String get discardMarkupOnlyBody => 'ستُفقد تعديلاتك على لقطة الشاشة.';
  @override
  String get discardNoteAndMarkupBody => 'ستُفقد ملاحظتك وتعديلاتك على لقطة الشاشة.';
  @override
  String get discardEntriesBody => 'سيُفقد ما أدخلته لهذه اللقطة.';

  @override
  String get editCapture => 'تعديل اللقطة';
  @override
  String get saveChanges => 'حفظ التغييرات';
  @override
  String get changesSaved => 'حُفظت التغييرات';
  @override
  String get discardChangesTitle => 'تجاهل التغييرات؟';
  @override
  String get discardChangesBody => 'ستُفقد تغييراتك على هذه اللقطة.';

  @override
  String get markUp => 'تحرير';
  @override
  String get markUpScreenshot => 'تحرير لقطة الشاشة';
  @override
  String get markupCanvas => 'لقطة الشاشة. اسحب عليها للرسم بالأداة المحددة.';
  @override
  String get toolPen => 'قلم';
  @override
  String get toolBox => 'مربع';
  @override
  String get toolArrow => 'سهم';
  @override
  String get toolHide => 'إخفاء';
  @override
  String get hideHint => 'يغطي المنطقة بمربع أسود مصمت. لا تُحفظ البكسلات التي تحته.';
  @override
  String get colourRed => 'أحمر';
  @override
  String get colourYellow => 'أصفر';
  @override
  String get colourBlue => 'أزرق';
  @override
  String get colourBlack => 'أسود';
  @override
  String get clearMarks => 'مسح كل العلامات';
  @override
  String get done => 'تم';
  @override
  String get discardMarkupTitle => 'تجاهل التعديلات على الصورة؟';
  @override
  String get discardMarkupBody => 'ستبقى لقطة الشاشة كما كانت.';
  @override
  String get markupFailed => 'تعذّر تطبيق التعديلات. أعد المحاولة.';

  @override
  String get captures => 'اللقطات';
  @override
  String get clearAll => 'مسح الكل';
  @override
  String clearAllTitle(int n) => 'حذف كل اللقطات ($n)؟';
  @override
  String get cannotBeUndone => 'لا يمكن التراجع عن ذلك.';
  @override
  String get cancel => 'إلغاء';
  @override
  String captureCount(int n) => _n(n, 'لقطات', label: 'اللقطات');
  @override
  String blockerCount(int n) => _n(n, 'عوائق', label: 'العوائق');
  @override
  String failedCalls(int n) => _n(n, 'طلبات فاشلة');
  @override
  String get noCaptures => 'لا توجد لقطات بعد';
  @override
  String get noCapturesHint => 'اضغط الزر العائم في أي شاشة لالتقاط مسارها وطلباتها وأخطائها.';
  @override
  String get backToApp => 'العودة إلى التطبيق';
  @override
  String get noNote => 'بدون ملاحظة';
  @override
  String callsMeta(String time, int calls) => '$time · ${_n(calls, 'طلبات', label: 'الطلبات')}';
  @override
  String possibleDuplicates(int n) => 'تكرارات محتملة: $n';
  @override
  String possibleDuplicateRun(int n) => 'تكرار محتمل · $n مرات';
  @override
  String get captureDeleted => 'حُذفت اللقطة';
  @override
  String get deleteFailed => 'تعذّر الحذف. حاول مرة أخرى.';
  @override
  String get undoFailed => 'تعذّرت استعادة اللقطة.';
  @override
  String get undo => 'تراجع';
  @override
  String get delete => 'حذف';
  @override
  String get deleteHint => 'اسحب اللقطة أو اضغط سلة المهملات لحذفها. يمكنك التراجع.';
  @override
  String get secretsVisible => 'الأسرار ظاهرة';
  @override
  String get secretsVisibleDescription => 'إخفاء الأسرار متوقف. الرموز وكلمات المرور ظاهرة في اللقطات والتقارير.';

  @override
  String get capture => 'اللقطة';
  @override
  String get deleteCapture => 'حذف اللقطة';
  @override
  String get httpCallsTitle => 'طلبات HTTP';
  @override
  String get layoutIssues => 'مشكلات التخطيط';
  @override
  String get errors => 'الأخطاء';
  @override
  String get showFullRequest => 'عرض الطلب كاملًا';
  @override
  String get hideRequest => 'إخفاء الطلب';
  @override
  String get responseRule => 'رد الخادم';
  @override
  String get url => 'الرابط';
  @override
  String get status => 'الحالة';
  @override
  String get started => 'البدء';
  @override
  String get duration => 'المدة';
  @override
  String get pending => 'قيد التنفيذ';
  @override
  String outcomeWord(QaOutcome outcome) => switch (outcome) {
    QaOutcome.success => 'نجاح',
    QaOutcome.info => 'معلومة',
    QaOutcome.warning => 'تحذير',
    QaOutcome.error => 'خطأ',
    QaOutcome.serverError => 'خطأ في الخادم',
  };
  @override
  String issueOrigin(QaIssueOrigin origin) => switch (origin) {
    QaIssueOrigin.app => 'مشكلة في التطبيق',
    QaIssueOrigin.backend => 'مشكلة في الخادم',
    QaIssueOrigin.network => 'مشكلة في الشبكة',
    QaIssueOrigin.unknown => 'السبب غير معروف',
  };
  @override
  String get issue => 'السبب';
  @override
  String get setByTester => 'حدده المختبِر';
  @override
  String get changeCause => 'تغيير السبب';
  @override
  String get causeFromRules => 'اترك القرار للقواعد';
  @override
  String get causeSaveFailed => 'تعذّر حفظ السبب.';
  @override
  String get networkError => 'خطأ في الشبكة';
  @override
  String get requestHeadersLabel => 'ترويسات الطلب';
  @override
  String get uncaughtError => 'خطأ غير معالج';
  @override
  String get screenshot => 'لقطة الشاشة';
  @override
  String requestHeaders(int n) => 'ترويسات الطلب · $n';
  @override
  String queryParameters(int n) => 'معاملات الاستعلام · $n';
  @override
  String get requestBody => 'نص الطلب';
  @override
  String responseHeaders(int n) => 'ترويسات الاستجابة · $n';
  @override
  String get responseBody => 'نص الاستجابة';
  @override
  String noneFor(String part) => '$part: لا يوجد';
  @override
  String get noQueryParameters => 'لا توجد معاملات استعلام';
  @override
  String copy(String part) => 'نسخ $part';
  @override
  String get copied => 'تم النسخ';
  @override
  String showAllLines(int n) => 'عرض كل الأسطر ($n)';
  @override
  String redactionOn(int masked) => 'إخفاء الأسرار مفعّل: ${_n(masked, 'قيم', label: 'القيم')} تظهر كـ ***';
  @override
  String get redactionOff => 'إخفاء الأسرار متوقف: القيم المعلّمة غير مخفية';
  @override
  String get copyStack => 'نسخ التتبع';
  @override
  String get layoutChecksDebugOnly => 'فحص التخطيط يعمل في نسخ التصحيح فقط.';
  @override
  String get networkCaptureUnavailable => 'التقاط طلبات الشبكة غير متاح على هذه المنصة.';
  @override
  String imageRequests(int n) => 'طلبات صور غير معروضة: $n';
  @override
  String statusWord(int code) => switch (code) {
    200 => 'نجاح',
    201 => 'تم الإنشاء',
    202 => 'مقبول',
    204 => 'بلا محتوى',
    301 || 308 => 'نُقل',
    302 || 303 || 307 => 'إعادة توجيه',
    304 => 'بلا تغيير',
    400 => 'طلب غير صالح',
    401 => 'غير مصرّح',
    403 => 'ممنوع',
    404 => 'غير موجود',
    405 => 'طريقة غير مسموحة',
    408 => 'انتهت المهلة',
    409 => 'تعارض',
    413 => 'حجم كبير',
    422 => 'بيانات غير صالحة',
    429 => 'طلبات كثيرة',
    500 => 'خطأ خادم',
    502 => 'خطأ في البوابة',
    503 => 'غير متاح',
    504 => 'انتهت مهلة البوابة',
    < 200 => 'معلومة',
    < 300 => 'نجاح',
    < 400 => 'إعادة توجيه',
    < 500 => 'خطأ في الطلب',
    _ => 'خطأ خادم',
  };

  @override
  String get generateReport => 'إنشاء التقرير';
  @override
  String get reportFormat => 'صيغة التقرير';
  @override
  String reportSubtitle(int captures) => '${captureCount(captures)} · العوائق أولًا';
  @override
  String get pdfSubtitle => 'ملخص، الأنسب للمشاركة';
  @override
  String get htmlSubtitle => 'كل التفاصيل، اضغط أي طلب لعرضه كاملًا';
  @override
  String generateFormat(String format) => 'إنشاء $format';
  @override
  String generateFormatReport(String format) => 'إنشاء تقرير $format';
  @override
  String generating(String format, int done, int total) => 'جارٍ إنشاء $format… $done/$total';
  @override
  String get reportFailed => 'تعذّر إنشاء التقرير';
  @override
  String reportFailedFor(String format) => 'تعذّر إنشاء تقرير $format';
  @override
  String get reportFailedHint => 'قد تكون مساحة التخزين ممتلئة. أفرغ بعض المساحة ثم أعد المحاولة.';
  @override
  String get reportFailedOtherHint => 'حدث خطأ أثناء إنشائه. أعد المحاولة أو جرّب الصيغة الأخرى.';

  @override
  String get reportFailedRetryHint => 'حدث خطأ أثناء إنشائه. أعد المحاولة.';
  @override
  String get tryAgain => 'إعادة المحاولة';

  @override
  String get qaReport => 'تقرير ضمان الجودة';
  @override
  String get app => 'التطبيق';
  @override
  String get version => 'الإصدار';
  @override
  String get buildMode => 'وضع البناء';
  @override
  String get platform => 'المنصة';
  @override
  String get generated => 'تاريخ الإنشاء';
  @override
  String get reportPartiesTitle => 'من أعدّ التقرير ولمن؟';
  @override
  String get reportFrom => 'من';
  @override
  String get reportTo => 'إلى';
  @override
  String get partyName => 'الاسم';
  @override
  String get partyDepartment => 'القسم';
  @override
  String get departmentHint => 'اكتب أو اختر';
  @override
  String get chooseDepartment => 'اختيار قسم';
  @override
  String get continueAction => 'متابعة';
  @override
  String get redaction => 'إخفاء الأسرار';
  @override
  String get redactionOnValue => 'مفعّل · تظهر الأسرار كـ ***';
  @override
  String get redactionOffValue => 'متوقف · الأسرار ظاهرة';
  @override
  String get duplicateWindow => 'نافذة التكرار';
  @override
  String duplicateWindowValue(Duration window) => '${durationText(window)} · نفس الطريقة والرابط والنص';
  @override
  String get blockersTitle => 'العوائق';
  @override
  String get failedCallsTitle => 'طلبات فاشلة';
  @override
  String get possibleDuplicatesTitle => 'تكرارات محتملة';
  @override
  String get contentsTitle => 'المحتويات — العوائق أولًا';
  @override
  String get timeColumn => 'الوقت';
  @override
  String get flags => 'العلامات';
  @override
  String get page => 'صفحة';
  @override
  String get blockerFlag => 'عائق';
  @override
  String duplicatesFlag(int n) => '$n تكرار';
  @override
  String get redactionNoteOn => 'إخفاء الأسرار مفعّل: تظهر الرموز وكلمات المرور وأرقام البطاقات والهوية كـ ***.';
  @override
  String get redactionNoteOff =>
      'إخفاء الأسرار متوقف: الرموز وكلمات المرور في هذا التقرير ظاهرة. شاركه داخل الفريق فقط.';
  @override
  String captureOf(int n, int total) => 'اللقطة $n من $total';
  @override
  String get note => 'الملاحظة';
  @override
  String get summary => 'الملخص';
  @override
  String get device => 'الجهاز';
  @override
  String get lightMode => 'الوضع الفاتح';
  @override
  String get darkMode => 'الوضع الداكن';
  @override
  String countTitle(String title, int n) => '$title ($n)';
  @override
  String get method => 'الطريقة';
  @override
  String get durationColumn => 'المدة';
  @override
  String failedCall(String method, String path, String status) => 'طلب فاشل: $method $path ← $status';
  @override
  String errorsTitle(int n, String firstTime) => 'الأخطاء ($n، $firstTime)';
  @override
  String truncatedLines(int n) => 'أسطر محذوفة: $n';
  @override
  String pageOf(int page, int total) => 'صفحة $page من $total';
  @override
  String get noCalls => 'لا توجد طلبات HTTP في هذه الشاشة.';
  @override
  String get skipToContents => 'الانتقال إلى المحتويات';
  @override
  String get filters => 'التصفية';
  @override
  String get blockersOnly => 'العوائق فقط';
  @override
  String get failedOnly => 'الطلبات الفاشلة فقط';
  @override
  String get duplicatesOnly => 'التكرارات فقط';
  @override
  String get showingTemplate => 'عرض {n} من {t} لقطات';
  @override
  String get expandAll => 'توسيع كل الطلبات';
  @override
  String get collapseAll => 'طي كل الطلبات';
  @override
  String get print => 'طباعة';
  @override
  String get theme => 'المظهر';
  @override
  String get themeAuto => 'تلقائي';
  @override
  String get themeLight => 'فاتح';
  @override
  String get themeDark => 'داكن';
  @override
  String get noMatches => 'لا توجد لقطات تطابق عوامل التصفية.';
  @override
  String get openScreenshot => 'فتح لقطة الشاشة بالحجم الكامل';
  @override
  String get request => 'الطلب';
  @override
  String get response => 'الاستجابة';
  @override
  String get none => 'لا يوجد';
  @override
  String get copyWord => 'نسخ';
  @override
  String get requestHeadersTitle => 'ترويسات الطلب';
  @override
  String get queryParametersTitle => 'معاملات الاستعلام';
  @override
  String get responseHeadersTitle => 'ترويسات الاستجابة';
  @override
  String maskedValues(int n) => '$n قيم مخفية كـ ***';
  @override
  String duplicateHint(Duration after) => 'نفس الطريقة والرابط والنص للطلب السابق، بعد ${secondsText(after)}.';
  @override
  String get noLayoutIssues => 'لا توجد مشكلات في التخطيط.';
  @override
  String get noErrors => 'لا توجد أخطاء غير معالجة.';
  @override
  String get backToContents => 'العودة إلى المحتويات';
  @override
  String get copiedToClipboard => 'تم النسخ إلى الحافظة';
  @override
  String get copyFailed => 'تعذّر النسخ. حدّد النص وانسخه يدويًا.';
  @override
  String get showLess => 'عرض أسطر أقل';
  @override
  String get listComma => '،';
}

class _Delegate extends LocalizationsDelegate<QaStrings> {
  const _Delegate();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<QaStrings> load(Locale locale) => SynchronousFuture(QaStrings.forLocale(locale));

  @override
  bool shouldReload(_Delegate old) => false;
}
