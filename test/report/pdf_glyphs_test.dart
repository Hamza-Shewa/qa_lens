import 'dart:math';

import 'package:bidi/bidi.dart' as bidi;
import 'package:flutter_test/flutter_test.dart';
import 'package:qa_lens/src/domain/capture.dart';
import 'package:qa_lens/src/report/pdf_report.dart';
import 'package:qa_lens/src/report/report_data.dart';
import 'package:qa_lens/src/ui/l10n/qa_strings.dart';
import 'package:tidy_log/tidy_log.dart';

import 'pdf_report_test.dart' show call, env, fonts, info;
import 'pdf_text.dart';

/// Text that no bundled font draws (emoji, CJK, symbols), Arabic, and the
/// characters that the bidi package fails on when a piece of a line starts
/// with them: the PDF must still be made, whatever the tester typed or the
/// server sent.
void main() {
  PdfReport report(QaStrings strings) =>
      PdfReport(strings: strings, fonts: fonts, shrink: (png, _) async => png, compress: false);

  /// How a line with Arabic in it is drawn: its letters joined, in visual
  /// order, with what the bidi package spells out ("…" as "...", "ﷺ" as
  /// four words).
  String drawn(String line) => String.fromCharCodes(bidi.BidiString.fromLogical(line).paragraphs.single.bidiText);

  /// Each word of [line] as it is drawn.
  List<String> wordsOf(String line) => drawn(line).split(' ');

  Capture captureWith(String place, String text) => Capture(
    id: place,
    createdAt: DateTime(2026, 12, 4),
    route: RouteInfo(path: place == 'route' ? text : '/ads'),
    environment: env,
    note: place == 'note' ? text : null,
    calls: [if (place == 'body') call(1, status: 500, body: '{"a":1}', response: text)],
    errors: [if (place == 'message') CapturedError(message: text, time: DateTime(2026))],
  );

  Future<List<String>> runsOf(QaStrings strings, List<Capture> captures) async =>
      pdfRuns(await report(strings).document(info, [for (final c in captures) ReportEntry(c)]));

  const places = ['note', 'body', 'message', 'route'];
  const languages = [QaStringsEn(), QaStringsAr()];

  group('a character no font has, before one the bidi package fails on', () {
    // The input, and the same text with "?" for what no font draws.
    const inputs = [
      ('خطأ 😀…', 'خطأ ?…'),
      ('تم ✅…', 'تم ?…'),
      ('ا ★…', 'ا ?…'),
      ('ا中…', 'ا?…'),
      ('ا😀½', 'ا?½'),
      ('ا 😀ﬁ', 'ا ?ﬁ'),
      ('ت😀ﷺ', 'ت?ﷺ'),
    ];
    for (final strings in languages) {
      for (final place in places) {
        for (final (input, shown) in inputs) {
          test('"$input" in a $place, ${strings.direction.name} report', () async {
            final runs = await runsOf(strings, [captureWith(place, input)]);

            for (final word in wordsOf(shown)) {
              expect(runs, contains(word), reason: 'drawn as "$shown": "?" for the emoji, the rest shaped');
            }
          });
        }
      }
    }
  });

  group('the report shortens text by characters, and the cut never fails it', () {
    for (final strings in languages) {
      final lang = strings.direction.name;

      test('an Arabic note of more than 14 lines cut right after an emoji, $lang report', () async {
        final note = [for (var i = 100; i < 120; i++) 'سطر رقم $i 😀'].join('\n');
        final runs = await runsOf(strings, [captureWith('note', note)]);

        for (final word in wordsOf('سطر رقم 113 ?…')) {
          expect(runs, contains(word), reason: 'line 14 ends in "?…"');
        }
        expect(runs, isNot(contains('114')), reason: 'the lines after the 14th are left out');
      });

      test('an Arabic error message of more than 400 characters with an emoji at the cut, $lang report', () async {
        // 398 UTF-16 units, then the emoji on units 398 and 399.
        final message = '${'خطأ ' * 99}اب😀${'ج' * 20}';
        final runs = await runsOf(strings, [captureWith('message', message)]);

        expect(runs, contains(drawn('خطأ')));
        expect(runs, contains(drawn('اب?…')), reason: 'cut after the whole emoji, shown as "?"');
      });

      test('an Arabic route of more than 200 characters with an emoji at the cut, $lang report', () async {
        // 198 characters, then the emoji as the 199th.
        final route = '${'مسار/' * 39}ابج😀${'د' * 20}';
        final runs = await runsOf(strings, [captureWith('route', route)]);

        expect(runs.where((r) => r.contains(drawn('ابج?'))), isNotEmpty, reason: 'cut after the whole emoji');
        expect(runs.join(), isNot(contains(drawn('دد'))), reason: 'the end of the route is cut off');
      });

      test('a route is cut by characters, so a pair of UTF-16 units is never split, $lang report', () async {
        // 151 characters, 301 UTF-16 units: under the 200-character limit.
        final route = '/${'𝔸' * 150}';
        final runs = await runsOf(strings, [captureWith('route', route)]);
        final all = runs.join();

        expect(all, contains(route), reason: 'the whole route fits in the page header');
        expect(all, isNot(contains('?')), reason: 'no half of a character is left to be drawn as "?"');
      });
    }
  });

  group('when pdf cannot set a line right to left, it is drawn left to right instead', () {
    final printed = <String>[];
    setUp(() {
      printed.clear();
      TidyLog.configure(printer: printed.add, color: false, enabled: true);
    });
    tearDown(TidyLog.reset);

    // "‼" is only in the Latin face, so in an Arabic line it is a piece of
    // its own, and the bidi package fails on it alone; the mono face has no
    // "ﷺ", so the same happens in an error's stack line.
    for (final strings in languages) {
      for (final place in places) {
        test('"خطأ‼" in a $place, ${strings.direction.name} report', () async {
          final runs = await runsOf(strings, [captureWith(place, 'خطأ‼')]);

          expect(runs, contains(drawn('خطأ‼')), reason: 'still shaped, in visual order');
          expect(printed.join('\n'), contains('qa_lens'));
        });
      }

      test('"ﷺ" in the stack line of an Arabic error, ${strings.direction.name} report', () async {
        final error = CapturedError(message: 'خطأ', stack: 'ﷺ', time: DateTime(2026));
        final runs = await runsOf(strings, [
          Capture(
            id: 'stack',
            createdAt: DateTime(2026, 12, 4),
            route: const RouteInfo(path: '/ads'),
            environment: env,
            errors: [error],
          ),
        ]);

        expect(runs, contains(drawn('خطأ')));
        expect(runs.join(), contains('ﷺ'));
      });
    }
  });

  test('random text in every place, in both reports, always makes a PDF', () async {
    final random = Random(20261205);
    const pool = [
      '\u062E\u0637\u0623',
      '\u0627\u0644\u0633\u0639\u0631',
      '\uFEFB',
      '\u0645\u0631\u062D\u0628\u0627',
      '\u0627',
      '\u062A', // Arabic
      'Error', 'abc', '42', '/api/x', '{"a":"b"}', // Latin
      '\u{1F600}', '\u2705', '\u2605', '\u{1F44D}\u{1F3FD}', '\u{1F468}\u200D\u{1F469}\u200D\u{1F467}', // emoji
      '\u{1F1F1}\u{1F1FE}', '\u2764\uFE0F', '1\uFE0F\u20E3', //
      '\u4E2D', '\u6587\u5B57', '\uD55C', // CJK
      '\u2026', '\u00BD', '\uFB01', '\uFDFA', '\uFDF2', '\u203C', '\u2049', '\u2122', '\u013F', // bidi trouble
      '\u0301', '\u064B', '\u0651', '\u20E3', // combining marks
      '\n', '\r\n', '\u2028', '\u0085', '\t', // line breaks
      ' ', ' ', ' ', '\u3000', '\u00A0', // spaces
      '\u200F', '\u202B', '\u2066', '\u200D', '\uFEFF', // invisible
      '\uD83D', '\uDE00', // lone surrogates
    ];
    String randomText() => [for (var n = 1 + random.nextInt(12); n > 0; n--) pool[random.nextInt(pool.length)]].join();
    final texts = [for (var i = 0; i < 400; i++) randomText()];

    Capture captureOf(int i, String text) => Capture(
      id: 'fuzz$i',
      createdAt: DateTime(2026, 12, 4),
      route: RouteInfo(path: text),
      environment: env,
      note: text,
      calls: [call(1, status: 500, body: text, response: text)],
      errors: [CapturedError(message: text, stack: text, time: DateTime(2026))],
    );

    for (final strings in languages) {
      // Ten captures to a PDF; a PDF that fails is made again one by one,
      // to name the text that broke it.
      for (var start = 0; start < texts.length; start += 10) {
        final batch = [for (var i = start; i < start + 10; i++) captureOf(i, texts[i])];
        try {
          await report(strings).document(info, [for (final c in batch) ReportEntry(c)]);
        } on Object {
          for (var i = start; i < start + 10; i++) {
            try {
              await report(strings).document(info, [ReportEntry(captureOf(i, texts[i]))]);
            } on Object catch (error) {
              fail(
                '${strings.direction.name} report failed on '
                '${texts[i].runes.map((r) => 'U+${r.toRadixString(16)}').join(' ')}: $error',
              );
            }
          }
          rethrow;
        }
      }
    }
  }, timeout: const Timeout(Duration(seconds: 60)));
}
