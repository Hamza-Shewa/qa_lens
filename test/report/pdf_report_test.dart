import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Color;

import 'package:bidi/bidi.dart' as bidi;
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart' show PdfInfo, PdfTtfFont;
import 'package:qa_lens/src/domain/capture.dart';
import 'package:qa_lens/src/domain/report_parties.dart';
import 'package:qa_lens/src/report/pdf_report.dart';
import 'package:qa_lens/src/report/report_data.dart';
import 'package:qa_lens/src/report/report_fonts.dart';
import 'package:qa_lens/src/ui/l10n/qa_strings.dart';
import 'package:qa_lens/src/ui/theme/qa_colors.dart';

import 'pdf_text.dart';

final png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

final fonts = ReportFonts({
  for (final file in ReportFonts.all)
    file: ByteData.sublistView(File('assets/fonts/$file').readAsBytesSync()),
});

final info = ReportInfo(
  appName: 'Masrfi Plus',
  version: '2.4.1 (118)',
  buildMode: 'profile',
  platform: 'Android 14 · Pixel 7',
  deviceModel: 'Pixel 7',
  osVersion: 'Android 14',
  generatedAt: DateTime(2026, 12, 4, 14, 40),
  qaLensVersion: '0.1.0',
  redacted: true,
  duplicateWindow: const Duration(seconds: 1),
);

const env = CaptureEnvironment(
  buildMode: 'profile',
  layoutChecks: true,
  networkCapture: true,
  screen: '1080×2400 @2.6x',
  locale: 'en-LY',
  darkMode: false,
);

CapturedCall call(
  int id, {
  String path = '/api/ads/8812',
  int status = 200,
  String? body,
  String? response,
}) => CapturedCall(
  id: id,
  method: body == null ? 'GET' : 'POST',
  uri: Uri.parse('https://qa.example.com$path'),
  startedAt: DateTime(2026, 12, 4, 14, 38),
  duration: const Duration(milliseconds: 142),
  statusCode: status,
  requestBody: body,
  responseBody: response,
);

/// An older blocker whose 60 calls fill more than one page, and a newer
/// capture that is not a blocker.
List<ReportEntry> entries() => [
  ReportEntry(
    Capture(
      id: 'newer',
      createdAt: DateTime(2026, 12, 4, 14, 38, 12),
      route: const RouteInfo(path: '/login/home/profile'),
      environment: env,
      note: 'Avatar is cut off',
    ),
  ),
  ReportEntry(
    Capture(
      id: 'blocker',
      createdAt: DateTime(2026, 12, 4, 14, 20),
      route: const RouteInfo(path: '/login/home/ads/ad'),
      environment: env,
      note: 'Price shows 0 LYD',
      blocker: true,
      calls: [
        for (var i = 0; i < 60; i++) call(i, path: '/api/list/$i'),
        call(
          99,
          path: '/api/ads/8812/view',
          status: 500,
          body: '{"adId":8812,"token":"***"}',
          response: jsonEncode([for (var i = 0; i < 60; i++) i]),
        ),
      ],
    ),
    png,
  ),
];

Future<String> textOf(PdfReport report, [List<ReportEntry>? list]) async =>
    (await pdfRuns(await report.document(info, list ?? entries()))).join(' ');

PdfReport english() => PdfReport(
  strings: const QaStringsEn(),
  fonts: fonts,
  shrink: (png, _) async => png,
  compress: false,
);

final rejected = CapturedCall(
  id: 20,
  method: 'POST',
  uri: Uri.parse('https://qa.example.com/api/transfer'),
  startedAt: DateTime(2026, 12, 4, 14, 38),
  duration: const Duration(milliseconds: 90),
  statusCode: 200,
  verdicts: [
    const CallVerdict(
      outcome: QaOutcome.error,
      reason: 'type = 2',
      message: 'Limit <b>reached</b>',
    ),
  ],
);

final rejectedEntry = ReportEntry(
  Capture(
    id: 'rejected',
    createdAt: DateTime(2026, 12, 4, 14, 38),
    route: const RouteInfo(path: '/transfer'),
    environment: env,
    calls: [rejected],
  ),
);

/// A call that failed by its status, and what a rule said about it.
CapturedCall judged(int id, int status, QaOutcome outcome, String reason) =>
    CapturedCall(
      id: id,
      method: 'POST',
      uri: Uri.parse('https://qa.example.com/api/transfer/$id'),
      startedAt: DateTime(2026, 12, 4, 14, 38),
      duration: const Duration(milliseconds: 90),
      statusCode: status,
      verdicts: [CallVerdict(outcome: outcome, reason: reason)],
    );

ReportEntry entryWith(List<CapturedCall> calls) => ReportEntry(
  Capture(
    id: 'judged',
    createdAt: DateTime(2026, 12, 4, 14, 38),
    route: const RouteInfo(path: '/transfer'),
    environment: env,
    calls: calls,
  ),
);

void main() {
  test(
    'a 200 the body calls a failure is listed with the failed calls',
    () async {
      final text = await textOf(english(), [rejectedEntry]);

      expect(text, contains('type = 2'));
      expect(text, contains('Limit <b>reached</b>'));
      expect(text, isNot(contains('200 OK')));
      // The summary says what failed it, not just "200".
      expect(text, contains('1 failed (type = 2)'));
    },
  );

  test(
    'every rule\'s verdict is a chip in the calls table, with what it means',
    () async {
      final text = await textOf(english(), [
        entryWith([
          judged(1, 500, QaOutcome.error, 'type = 2'),
          judged(2, 200, QaOutcome.warning, 'type = 4'),
          judged(3, 200, QaOutcome.success, 'type = 1'),
        ]),
      ]);

      // In the table, and again under the failed call.
      expect(RegExp('type = 2').allMatches(text), hasLength(2));
      expect(RegExp('type = 4').allMatches(text), hasLength(1));
      expect(RegExp('type = 1').allMatches(text), hasLength(1));
      expect(text, contains('type = 2 · Error'));
      expect(text, contains('type = 4 · Warning'));
      expect(text, contains('type = 1 · Success'));
      expect(text, contains('Backend issue'));
    },
  );

  test('a rule\'s chip is filled with the colour of what it says', () async {
    // Only the rule chip fills with the 2xx and 3xx tints; 4xx is also the
    // duplicate tag's, which these reports do not have.
    Future<bool Function(Color)> fillsOf(List<CapturedCall> calls) async {
      final doc = await english().document(info, [entryWith(calls)]);
      final raw = latin1.decode(await doc.save());
      final fills = <List<double>>[
        for (final m in RegExp(
          r'(-?[\d.]+) (-?[\d.]+) (-?[\d.]+) rg',
        ).allMatches(raw))
          [for (var i = 1; i <= 3; i++) double.parse(m.group(i)!)],
      ];
      return (Color color) => fills.any(
        (f) =>
            (f[0] - color.r).abs() < 0.003 &&
            (f[1] - color.g).abs() < 0.003 &&
            (f[2] - color.b).abs() < 0.003,
      );
    }

    const colors = QaColors.light;
    final info3 = await fillsOf([judged(1, 200, QaOutcome.info, 'type = 3')]);
    expect(info3(colors.status3xxTint), isTrue);
    expect(info3(colors.status4xxTint), isFalse);

    final warning = await fillsOf([
      judged(1, 200, QaOutcome.warning, 'type = 4'),
    ]);
    expect(warning(colors.status4xxTint), isTrue);
    expect(warning(colors.status3xxTint), isFalse);

    final error = await fillsOf([judged(1, 200, QaOutcome.error, 'type = 2')]);
    expect(error(colors.status2xxTint), isFalse);
    expect(error(colors.status3xxTint), isFalse);

    // Under a 404, a rule that says success is green: it is not the cause.
    final success = await fillsOf([
      judged(1, 404, QaOutcome.success, 'type = 1'),
    ]);
    expect(success(colors.status2xxTint), isTrue);
  });

  test('under a failed call the rule\'s word is labelled, even when it says success', () async {
    final text = await textOf(english(), [
      entryWith([judged(1, 404, QaOutcome.success, 'type = 1')]),
    ]);

    expect(text, contains('Response says'));
    // In the table and under the failed call.
    expect(RegExp('type = 1 · Success').allMatches(text), hasLength(2));
    expect(text, contains('App issue'));
    expect(text, contains('1 failed (404)'));
  });

  test(
    'a call with no known cause says so, and a cause the tester set says who',
    () async {
      final text = await textOf(english(), [
        entryWith([
          judged(1, 200, QaOutcome.error, 'type = 2'),
          CapturedCall(
            id: 2,
            method: 'GET',
            uri: Uri.parse('https://qa.example.com/api/kyc'),
            startedAt: DateTime(2026, 12, 4, 14, 38),
            statusCode: 200,
            verdicts: const [
              CallVerdict(outcome: QaOutcome.error, reason: 'type = 2'),
            ],
            testerCause: QaIssueOrigin.backend,
          ),
        ]),
      ]);

      expect(text, contains('Cause unknown'));
      expect(text, contains('Backend issue · set by tester'));
      expect(text, isNot(contains('App issue')));
    },
  );

  test('the cover has the app, the totals and the redaction note', () async {
    final text = await textOf(english());

    expect(text, contains('QA report'));
    expect(text, contains('Masrfi Plus'));
    expect(text, contains('2.4.1 (118)'));
    expect(text, contains('Android 14 · Pixel 7'));
    expect(text, contains('1 s · same method, URL and body'));
    expect(text, contains('On · secrets shown as ***'));
    expect(
      text,
      contains(
        'Redaction on: tokens, passwords, card and ID numbers are shown as ***.',
      ),
    );
    expect(text, contains('Contents — blockers first'));
  });

  test('the cover says who the report is from and to, and the file names its author', () async {
    final addressed = info.addressed(
      const ReportParties(
        from: ReportParty(name: 'Ramzi', department: 'QA'),
        to: ReportParty(name: 'Younes', department: 'Backend'),
      ),
    );
    final doc = await english().document(addressed, entries());

    final text = (await pdfRuns(doc)).join(' ');
    expect(text, contains('From'));
    expect(text, contains('Ramzi · QA'));
    expect(text, contains('Younes · Backend'));
    expect(doc.document.objects.whereType<PdfInfo>().single.author, 'Ramzi');
    // Without them the cover has no From line.
    expect(await textOf(english()), isNot(contains('Ramzi')));
  });

  test(
    'the responsible departments are in the contents and on the capture page',
    () async {
      final capture = rejectedEntry.capture.copyWith(
        responsible: ['Core Banking', 'FrontEnd'],
      );
      final text = await textOf(english(), [ReportEntry(capture)]);

      expect(text, contains('Responsible: Core Banking · FrontEnd'));
      expect('Core Banking'.allMatches(text), hasLength(2));
      expect('FrontEnd'.allMatches(text), hasLength(2));
      expect(await textOf(english()), contains('Responsible: Unknown'));
    },
  );

  for (final strings in const [QaStringsEn(), QaStringsAr()]) {
    test(
      'a long Latin department reads in order in the ${strings.direction.name} contents',
      () async {
        const words = ['Core', 'Banking', 'Integrations', 'Payments', 'Desk'];
        final capture = rejectedEntry.capture.copyWith(
          responsible: [words.join(' ')],
        );
        final report = PdfReport(
          strings: strings,
          fonts: fonts,
          shrink: (png, _) async => png,
          compress: false,
        );
        final runs = await pdfRunsAt(
          await report.document(info, [ReportEntry(capture)]),
        );

        // The contents are drawn before the capture's own page.
        final drawn = [
          for (final word in words) runs.firstWhere((r) => r.text == word),
        ];
        for (var i = 1; i < drawn.length; i++) {
          final (before, after) = (drawn[i - 1], drawn[i]);
          expect(
            after.y < before.y || (after.y == before.y && after.x > before.x),
            isTrue,
            reason:
                '"${after.text}" follows "${before.text}", on its line or below',
          );
        }
      },
    );
  }

  test(
    'two departments follow the direction of the report in the contents',
    () async {
      final capture = rejectedEntry.capture.copyWith(
        responsible: ['Backend', 'FrontEnd'],
      );
      for (final strings in const [QaStringsEn(), QaStringsAr()]) {
        final report = PdfReport(
          strings: strings,
          fonts: fonts,
          shrink: (png, _) async => png,
          compress: false,
        );
        final runs = await pdfRunsAt(
          await report.document(info, [ReportEntry(capture)]),
        );
        final first = runs.firstWhere((r) => r.text == 'Backend');
        final second = runs.firstWhere((r) => r.text == 'FrontEnd');

        expect(second.y, first.y);
        expect(
          second.x,
          strings is QaStringsAr ? lessThan(first.x) : greaterThan(first.x),
        );
      }
    },
  );

  test(
    'every total on the cover has its label, the longest included',
    () async {
      final text = await textOf(english());

      for (final label in [
        'Captures',
        'Blockers',
        'Failed calls',
        'Layout issues',
        'Errors',
        'Possible duplicates',
      ]) {
        expect(text, contains(label));
      }
    },
  );

  test('blockers come first, and the contents give the page each capture starts on', () async {
    final report = english();
    final doc = await report.document(info, entries());
    final pages = doc.document.pdfPageList.pages.length;
    final text = (await pdfRuns(doc)).join(' ');

    // Each page draws its footer first, so "Page n of N" just before a
    // capture's title is the page it starts on.
    int startPage(int n) => int.parse(
      RegExp('Page (\\d+) of $pages Capture $n of 2')
          .firstMatch(text)!
          .group(1)!,
    );

    expect(
      text,
      contains(
        '1 /login/home/ads/ad 14:20 BLOCKER Responsible: Unknown 1 failed ${startPage(1)}',
      ),
    );
    expect(startPage(1), 2);
    // The blocker's 61 calls fill more than one page, so the newer capture
    // starts later than page 3: the contents must count the real pages.
    expect(startPage(2), greaterThan(3));
    expect(
      text,
      contains(
        '2 /login/home/profile 14:38 Responsible: Unknown ${startPage(2)}',
      ),
    );
    expect(text, contains('Page $pages of $pages'));
    final first = text.indexOf('Capture 1 of 2');
    expect(
      text.indexOf('/login/home/ads/ad', first),
      lessThan(text.indexOf('/login/home/profile', first)),
    );
  });

  test(
    'a failed call keeps its heading on the same page as its bodies',
    () async {
      // With 0 to 39 calls before it, the failed call lands at every height on
      // the page, so some of these layouts put its heading near a page break.
      final failed = (entries()[1].capture.calls.last);
      for (var before = 0; before < 40; before++) {
        final capture = Capture(
          id: 'c$before',
          createdAt: DateTime(2026, 12, 4),
          route: const RouteInfo(path: '/ads'),
          environment: env,
          calls: [for (var i = 0; i < before; i++) call(i), failed],
        );
        final runs = await pdfRuns(
          await english().document(info, [ReportEntry(capture)]),
        );
        final heading = [
          for (var i = 0; i < runs.length - 1; i++)
            if (runs[i] == 'Failed' && runs[i + 1] == 'call:') i,
        ].single;
        final body = runs.indexOf('Request', heading);

        expect(
          runs.sublist(heading, body),
          isNot(contains('Page')),
          reason: 'with $before calls before it',
        );
      }
    },
  );

  test(
    'a note line that starts with "…" or "½" does not break right-to-left text',
    () async {
      final report = PdfReport(
        strings: const QaStringsAr(),
        fonts: fonts,
        shrink: (png, _) async => png,
        compress: false,
      );
      final doc = await report.document(info, [
        ReportEntry(
          Capture(
            id: 'odd',
            createdAt: DateTime(2026, 12, 4),
            route: const RouteInfo(path: '/ads'),
            environment: env,
            note: '…السعر صفر\n½ كيلو',
          ),
        ),
      ]);

      expect(doc.document.pdfPageList.pages, hasLength(2));
    },
  );

  test('a capture page has the note, the device, the calls and the failed body, cut at 40 lines', () async {
    final text = await textOf(english());

    expect(text, contains('Price shows 0 LYD'));
    expect(
      text,
      contains('Pixel 7 · Android 14 · 1080×2400 @2.6x · en-LY · light mode'),
    );
    expect(text, contains('61 HTTP calls · 1 failed (500)'));
    expect(text, contains('Failed call: POST /api/ads/8812/view → 500'));
    expect(
      text,
      contains('"token": "***"'),
      reason: 'the masked value is printed as it was saved',
    );
    expect(text, contains('500 Server error'));
    // 60 numbers pretty-printed are 62 lines: 40 kept, 22 cut.
    expect(text, contains('… truncated (22 more lines)'));
    expect(text, isNot(contains('  45,')));
  });

  test('back-to-back repeats carry the "Possible duplicate ×n" tag', () async {
    final first = call(1);
    final text = await textOf(english(), [
      ReportEntry(
        Capture(
          id: 'd',
          createdAt: DateTime(2026, 12, 4),
          route: const RouteInfo(path: '/ads'),
          environment: env,
          calls: [
            first,
            first.markedDuplicate(of: 1, run: 3),
            first.markedDuplicate(of: 1, run: 3),
          ],
        ),
      ),
    ]);

    expect('Possible duplicate ×3'.allMatches(text).length, 2);
    expect(text, contains('· 2 duplicates'));
    expect(text, contains('3 HTTP calls · 2 possible duplicates'));
  });

  test('with redaction off the cover says secrets are visible', () async {
    final unmasked = ReportInfo(
      appName: 'A',
      version: '1',
      buildMode: 'debug',
      platform: 'p',
      generatedAt: DateTime(2026),
      qaLensVersion: '0.1.0',
      redacted: false,
      duplicateWindow: const Duration(seconds: 1),
    );
    final text = (await pdfRuns(await english().document(unmasked, entries())))
        .join(' ');

    expect(text, contains('Off · secrets visible'));
    expect(
      text,
      contains(
        'Redaction off: tokens and passwords in this report are visible.',
      ),
    );
  });

  test('an Arabic note in an English report is shaped right to left', () async {
    final doc = await english().document(info, [
      ReportEntry(
        Capture(
          id: 'ar',
          createdAt: DateTime(2026, 12, 4),
          route: const RouteInfo(path: '/ads'),
          environment: env,
          note: 'السعر صفر',
        ),
      ),
    ]);
    await pdfRuns(doc);

    final arabic = runesIn(doc, 'Arabic');
    expect(
      arabic.any((r) => r >= 0xFE70 && r <= 0xFEFF),
      isTrue,
      reason: 'joined letter forms, not isolated ones',
    );
  });

  test(
    'in Arabic the report is set in the Arabic face, and code stays as it is',
    () async {
      final report = PdfReport(
        strings: const QaStringsAr(),
        fonts: fonts,
        shrink: (png, _) async => png,
        compress: false,
      );
      final doc = await report.document(info, entries());
      final text = (await pdfRuns(doc)).join(' ');

      expect(doc.document.pdfPageList.pages.length, greaterThan(3));
      expect(text, contains('/login/home/ads/ad'));
      expect(text, contains('"token": "***"'));
      expect(text, isNot(contains('BLOCKER')));
      expect(
        runesIn(doc, 'Arabic').any((r) => r >= 0xFE70 && r <= 0xFEFF),
        isTrue,
      );
    },
  );

  test('right-to-left words are one space apart, even after a final ر', () async {
    // pdf placed each right-to-left word by its ink, not its advance, so a
    // word ending in ر, whose tail reaches left of its box, met the next
    // word: "تقريرضمان الجودة".
    final report = PdfReport(
      strings: const QaStringsAr(),
      fonts: fonts,
      shrink: (png, _) async => png,
      compress: false,
    );
    final capture = Capture(
      id: 'reh',
      createdAt: DateTime(2026, 12, 4),
      route: const RouteInfo(path: '/ads'),
      environment: env,
      note: 'نهر كبير يمر بجانب دار واسعة',
    );
    final runs = await pdfWordsAt(
      await report.document(info, [ReportEntry(capture)]),
    );
    String drawn(String word) => String.fromCharCodes(
      bidi.BidiString.fromLogical(word).paragraphs.single.bidiText,
    );

    /// The runs on the line of [run], right to left.
    List<({String text, double x, double y, PdfTtfFont font, double size})>
    lineOf(
      ({String text, double x, double y, PdfTtfFont font, double size}) run,
    ) => [
      for (final r in runs)
        if (r.y == run.y && r.size == run.size) r,
    ]..sort((a, b) => b.x.compareTo(a.x));

    final title = runs.reduce((a, b) => b.size > a.size ? b : a);
    final note = runs.firstWhere((r) => r.text == drawn('واسعة'));
    for (final (name, line, words) in [
      ('title', lineOf(title), 3),
      ('note', lineOf(note), 6),
    ]) {
      expect(line, hasLength(words), reason: 'the $name is one line');
      for (var i = 1; i < line.length; i++) {
        final (right, left) = (line[i - 1], line[i]);
        final advance =
            left.font.stringMetrics(left.text).advanceWidth * left.size;
        final space = left.font.stringMetrics(' ').advanceWidth * left.size;
        expect(
          right.x - left.x,
          closeTo(advance + space, 0.01),
          reason:
              'in the $name, "${right.text}" starts one space after "${left.text}" ends',
        );
      }
    }
  });

  group('Arabic in bodies, routes and error messages is shaped and in reading order', () {
    /// How one Arabic word looks drawn: its joined letter forms, last
    /// letter first, as pdf draws a word left to right.
    String drawn(String word) => String.fromCharCodes(
      bidi.BidiString.fromLogical(word).paragraphs.single.bidiText,
    );

    final capture = Capture(
      id: 'ar',
      createdAt: DateTime(2026, 12, 4),
      route: const RouteInfo(path: '/ads/سيارات'),
      environment: env,
      // Words that are nowhere else in the report.
      calls: [
        call(
          1,
          status: 500,
          body: 'نعناع برتقال',
          response: '{"message":"ليمون رمان كرز"}',
        ),
      ],
      errors: [
        CapturedError(message: 'تفاح موز عنب', time: DateTime(2026)),
        CapturedError(
          message: 'Exception: ${'تين ' * 50}',
          time: DateTime(2026),
        ),
      ],
      layoutIssues: [
        LayoutIssue(
          kind: LayoutIssueKind.overflow,
          message: 'خوخ ${'زيتون ' * 40}جزر',
          firstSeen: DateTime(2026),
        ),
      ],
    );

    for (final strings in const [QaStringsEn(), QaStringsAr()]) {
      test('in the ${strings.direction.name} report', () async {
        final report = PdfReport(
          strings: strings,
          fonts: fonts,
          shrink: (png, _) async => png,
          compress: false,
        );
        final runs = await pdfRunsAt(
          await report.document(info, [ReportEntry(capture)]),
        );
        // The run that is [word], give or take the JSON quotes around it.
        ({String text, double x, double y}) at(String word) => runs.firstWhere(
          (r) => r.text.replaceAll(RegExp(r'["{}:,]'), '') == word,
          orElse: () => throw StateError('"$word" not drawn'),
        );

        final base = [
          for (final r in runs)
            for (final rune in r.text.runes)
              if (rune >= 0x0621 && rune <= 0x064A && rune != 0x0640) rune,
        ];
        expect(
          base,
          isEmpty,
          reason: 'every Arabic letter is drawn in its joined form',
        );

        // Right to left: the first word is the rightmost.
        final body = [at(drawn('نعناع')), at(drawn('برتقال'))];
        expect(body[0].y, body[1].y);
        expect(
          body[0].x,
          greaterThan(body[1].x),
          reason: 'request body "نعناع برتقال"',
        );
        final error = [at(drawn('تفاح')), at(drawn('موز')), at(drawn('عنب'))];
        for (var i = 1; i < error.length; i++) {
          expect(
            error[i].y,
            error[0].y,
            reason: 'error message "تفاح موز عنب" is one line',
          );
          expect(
            error[i].x,
            lessThan(error[i - 1].x),
            reason: 'error message "تفاح موز عنب"',
          );
        }

        // Long messages wrap. Arabic first: the first word starts the top
        // line, on the right, and the last word is on a line below.
        final peach = at(drawn('خوخ'));
        final olives = [
          for (final r in runs)
            if (r.text == drawn('زيتون')) r,
        ];
        expect(
          {for (final r in olives) r.y},
          hasLength(greaterThan(1)),
          reason: 'the layout message wraps',
        );
        expect(
          olives.every((r) => r.y <= peach.y),
          isTrue,
          reason: '"خوخ" is on the first line',
        );
        expect(
          olives.where((r) => r.y == peach.y).every((r) => r.x < peach.x),
          isTrue,
          reason: 'at its right end',
        );
        expect(at(drawn('جزر')).y, lessThan(peach.y));
        // Latin first: "Exception:" starts the top line, on the left.
        final exception = at('Exception');
        final figs = [
          for (final r in runs)
            if (r.text == drawn('تين')) r,
        ];
        expect(
          {for (final r in figs) r.y},
          hasLength(greaterThan(1)),
          reason: 'the error message wraps',
        );
        expect(
          figs.every((r) => r.y <= exception.y),
          isTrue,
          reason: '"Exception:" is on the first line',
        );
        expect(
          figs.where((r) => r.y == exception.y).every((r) => r.x > exception.x),
          isTrue,
          reason: 'at its left',
        );

        // A line that starts in Latin stays left to right; only its Arabic
        // part reads right to left.
        final message = [
          at('message'),
          at(drawn('كرز')),
          at(drawn('رمان')),
          at(drawn('ليمون')),
        ];
        for (var i = 1; i < message.length; i++) {
          expect(
            message[i].y,
            message[0].y,
            reason: '"message": "ليمون رمان كرز" is one line',
          );
          expect(
            message[i].x,
            greaterThan(message[i - 1].x),
            reason: '"message": "ليمون رمان كرز"',
          );
        }
        expect(
          runs.firstWhere((r) => r.text.startsWith('/ads/')).text,
          '/ads/${drawn('سيارات')}',
          reason: 'the route keeps its Latin start on the left',
        );

        // Plain JSON and paths are untouched.
        expect(runs.map((r) => r.text), contains('/api/ads/8812'));
      });
    }
  });

  group('any line break in a note or a body', () {
    for (final (name, br) in const [
      ('CR', '\r'),
      ('CRLF', '\r\n'),
      ('U+2028', '\u2028'),
      ('U+2029', '\u2029'),
      ('U+0085', '\u0085'),
    ]) {
      for (final strings in const [QaStringsEn(), QaStringsAr()]) {
        test(
          '$name breaks the line in the ${strings.direction.name} report, even before "…"',
          () async {
            final report = PdfReport(
              strings: strings,
              fonts: fonts,
              shrink: (png, _) async => png,
              compress: false,
            );
            final capture = Capture(
              id: 'br',
              createdAt: DateTime(2026, 12, 4),
              route: const RouteInfo(path: '/ads'),
              environment: env,
              note: 'Kiwi is 0$br…السعر صفر$br½ Mango',
              calls: [
                call(
                  1,
                  status: 500,
                  body: 'Apricot$br…Banana',
                  response: 'خطأ$br…ثاني',
                ),
              ],
            );
            final runs = await pdfRunsAt(
              await report.document(info, [ReportEntry(capture)]),
            );

            final drawn = {for (final r in runs) ...r.text.runes};
            expect(
              drawn.intersection({0x0D, 0x85, 0x2028, 0x2029}),
              isEmpty,
              reason: 'no break is drawn as a glyph',
            );
            final apricot = runs.firstWhere((r) => r.text == 'Apricot');
            final banana = runs.firstWhere((r) => r.text == '…Banana');
            expect(
              banana.y,
              lessThan(apricot.y),
              reason: 'the body goes on on the next line',
            );
            final kiwi = runs.firstWhere((r) => r.text == 'Kiwi');
            final mango = runs.firstWhere((r) => r.text == 'Mango');
            expect(
              mango.y,
              lessThan(kiwi.y),
              reason: 'the note is three lines',
            );
          },
        );
      }
    }
  });

  test('build returns a PDF file', () async {
    final bytes = await PdfReport(
      strings: const QaStringsEn(),
      fonts: fonts,
      shrink: (png, _) async => png,
    ).build(info, entries());

    expect(latin1.decode(bytes.sublist(0, 5)), '%PDF-');
  });

  test(
    'the contents and the capture name the screen on top, then the router URL',
    () async {
      const path = '/bottom-navigation/storeMenu/orderListPage/orderDetails';
      final text = await textOf(english(), [
        ReportEntry(
          Capture(
            id: 'deep',
            createdAt: DateTime(2026, 12, 4),
            route: const RouteInfo(path: path, location: '/storeMenu'),
            environment: env,
          ),
        ),
      ]);

      // Long paths wrap, so the pieces are joined again.
      final joined = text.replaceAll(' ', '');
      expect(
        path.allMatches(joined),
        hasLength(2),
        reason: 'contents row and capture heading',
      );
      expect(
        joined,
        contains('$path/storeMenu'),
        reason: 'the URL is under the path',
      );
    },
  );

  group('long content never stops the PDF', () {
    final longJson = jsonEncode({
      'items': [for (var i = 0; i < 40; i++) 'x' * 300],
    });
    Capture failing({
      String? response,
      String? note,
      String route = '/ads',
      LayoutIssue? issue,
      CapturedError? error,
    }) => Capture(
      id: 'long',
      createdAt: DateTime(2026, 12, 4),
      route: RouteInfo(path: route),
      environment: env,
      note: note,
      calls: [call(1, status: 500, body: '{"a":1}', response: response)],
      layoutIssues: [?issue],
      errors: [?error],
    );

    final cases = <String, Capture>{
      '5 KB one-line response': failing(response: 'e' * 5000),
      '40 lines of 300 characters': failing(
        response: List.filled(40, 'y' * 300).join('\n'),
      ),
      'JSON with long strings': failing(response: longJson),
      '64 KB body': failing(response: 'z' * 64 * 1024),
      'note with 100 line breaks': failing(
        note: List.filled(100, 'n').join('\n'),
      ),
      'very long route': failing(route: '/a' * 3000),
      'long layout message': failing(
        issue: LayoutIssue(
          kind: LayoutIssueKind.overflow,
          message: 'm' * 10000,
          firstSeen: DateTime(2026),
        ),
      ),
      'long error message': failing(
        error: CapturedError(message: 'E' * 10000, time: DateTime(2026)),
      ),
      'Arabic one-line response': failing(response: 'خطأ ' * 1500),
    };

    for (final MapEntry(key: name, value: capture) in cases.entries) {
      test(name, () async {
        final doc = await english().document(info, [ReportEntry(capture)]);
        final text = (await pdfRuns(doc)).join(' ');
        expect(text, contains('Capture 1 of 1'));
      });
    }

    test('a long body is shortened, and the report says by how much', () async {
      final text = await textOf(english(), [
        ReportEntry(failing(response: 'e' * 5000)),
      ]);

      expect(
        text,
        contains(
          'Failed call: POST /api/ads/8812 → 500 Backend issue Request body',
        ),
        reason: 'the heading stays with its body',
      );
      expect(text, matches(RegExp(r'truncated \(\d+ more lines\)')));
    });
  });

  group('report data', () {
    Capture capture(String id, DateTime at, {bool blocker = false}) => Capture(
      id: id,
      createdAt: at,
      route: const RouteInfo(path: '/'),
      environment: env,
      blocker: blocker,
    );

    test('order: blockers first, then newest first', () {
      final order = reportOrder([
        ReportEntry(capture('old', DateTime(2026, 1, 1))),
        ReportEntry(
          capture('old-blocker', DateTime(2026, 1, 2), blocker: true),
        ),
        ReportEntry(capture('new', DateTime(2026, 1, 3))),
        ReportEntry(
          capture('new-blocker', DateTime(2026, 1, 4), blocker: true),
        ),
      ]);

      expect(order.map((e) => e.capture.id), [
        'new-blocker',
        'old-blocker',
        'new',
        'old',
      ]);
    });

    test('stats add up every capture', () {
      final stats = ReportStats.of(entries().map((e) => e.capture));

      expect(stats.captures, 2);
      expect(stats.blockers, 1);
      expect(stats.failedCalls, 1);
      expect(stats.possibleDuplicates, 0);
    });

    test(
      'JSON bodies are pretty-printed; other text and broken JSON are kept',
      () {
        expect(prettyBody('{"a":1}'), '{\n  "a": 1\n}');
        expect(prettyBody('plain'), 'plain');
        expect(prettyBody('{"cut": "abc'), '{"cut": "abc');
      },
    );

    test('fitLines breaks long lines, keeps n lines and counts the rest', () {
      expect(fitLines('a\nb\nc', width: 10, maxLines: 2), (
        text: 'a\nb',
        cut: 1,
      ));
      expect(fitLines('abcdef', width: 4, maxLines: 5), (
        text: 'abcd\nef',
        cut: 0,
      ));
      expect(fitLines('abcdef', width: 4, maxLines: 1), (text: 'abcd', cut: 1));
      expect(fitLines('سلام', width: 4, maxLines: 5), (
        text: 'سل\nام',
        cut: 0,
      ), reason: 'Arabic counts double');
    });
  });

  group('bold text', () {
    test(
      'headings are set in the SemiBold face, body text in Regular',
      () async {
        final doc = await english().document(info, entries());
        await pdfRuns(doc);

        Set<int> face(String name) => {
          for (final font in doc.document.fonts)
            if (font is PdfTtfFont && font.fontName == name)
              ...font.unicodeCMap.cmap.skip(1),
        };
        final bold = face('IBMPlexSans-SmBld');
        final regular = face('IBMPlexSans');
        expect(
          bold,
          containsAll('QA report'.replaceAll(' ', '').runes.toSet()),
          reason: 'the cover title is bold',
        );
        expect(
          regular,
          containsAll('Avatar is cut off'.replaceAll(' ', '').runes.toSet()),
          reason: 'a note is not bold',
        );
      },
    );

    test('in Arabic, headings are set in the Arabic SemiBold face', () async {
      final report = PdfReport(
        strings: const QaStringsAr(),
        fonts: fonts,
        shrink: (png, _) async => png,
        compress: false,
      );
      final doc = await report.document(info, entries());
      await pdfRuns(doc);

      expect(
        runesIn(doc, 'Arabic-SemiBold'),
        isNotEmpty,
        reason: 'the Arabic title and headings are bold',
      );
      expect(runesIn(doc, 'Arabic-Regular'), isNotEmpty);
    });
  });

  test('an Arabic report has a glyph for every character it draws, durations included', () async {
    final missing = <String>[];
    await runZoned(
      () async {
        final report = PdfReport(
          strings: const QaStringsAr(),
          fonts: fonts,
          shrink: (png, _) async => png,
          compress: false,
        );
        await (await report.document(info, entries())).save();
      },
      zoneSpecification: ZoneSpecification(
        print: (self, parent, zone, line) =>
            line.startsWith('Unable to find a font')
            ? missing.add(line)
            : parent.print(zone, line),
      ),
    );

    expect(
      missing,
      isEmpty,
      reason: 'pdf draws a crossed box for each of these',
    );
  });
}
