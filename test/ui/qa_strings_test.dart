import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qa_lens/src/ui/l10n/qa_strings.dart';

void main() {
  const en = QaStringsEn();
  const ar = QaStringsAr();

  test('Arabic for ar locales, English for everything else', () {
    expect(QaStrings.forLocale(const Locale('ar', 'LY')), isA<QaStringsAr>());
    expect(QaStrings.forLocale(const Locale('fr')), isA<QaStringsEn>());
    expect(ar.direction, TextDirection.rtl);
    expect(en.direction, TextDirection.ltr);
  });

  test('English counts use singular and plural', () {
    expect(en.httpCalls(1), '1 HTTP call');
    expect(en.httpCalls(6), '6 HTTP calls');
    expect(en.possibleDuplicates(2), '2 possible duplicates');
    expect(en.redactionOn(1), 'Redaction on: 1 value shown as ***');
  });

  test('Arabic counts use the plural only for 3 to 10, "label: n" otherwise', () {
    expect(ar.httpCalls(6), '6 طلبات HTTP');
    expect(ar.httpCalls(1), 'طلبات HTTP: 1');
    expect(ar.httpCalls(2), 'طلبات HTTP: 2');
    expect(ar.httpCalls(11), 'طلبات HTTP: 11');
    expect(ar.httpCalls(103), '103 طلبات HTTP');
    expect(ar.captureCount(5), '5 لقطات');
    expect(ar.captureCount(1), 'اللقطات: 1');
    expect(ar.possibleDuplicates(2), 'تكرارات محتملة: 2');
  });

  test('durations read as ms under a second, then whole or one-decimal seconds', () {
    expect(en.durationText(const Duration(milliseconds: 142)), '142 ms');
    expect(en.durationText(const Duration(seconds: 1)), '1 s');
    expect(en.durationText(const Duration(milliseconds: 1200)), '1.2 s');
  });

  test('the report date gives the UTC offset', () {
    final t = DateTime(2026, 12, 4, 14, 40);
    final offset = t.timeZoneOffset;
    final hours = offset.inMinutes / 60;
    final value = hours == hours.roundToDouble() ? hours.abs().round().toString() : hours.abs().toString();
    final sign = offset.isNegative ? '-' : '+';
    expect(en.generatedAt(t), '4 Dec 2026, 14:40 (UTC$sign$value)');
    expect(ar.generatedAt(t), startsWith('4 '));
    expect(ar.generatedAt(t), contains('2026، 14:40'));
  });

  test('the design wording is used as approved', () {
    expect(ar.reportSubtitle(5), '5 لقطات · العوائق أولًا');
    expect(en.reportSubtitle(5), '5 captures · blockers first');
    expect(ar.possibleDuplicateRun(3), 'تكرار محتمل · 3 مرات');
    expect(en.possibleDuplicateRun(3), 'Possible duplicate ×3');
    expect(en.generating('PDF', 3, 5), 'Generating PDF… 3/5');
    expect(ar.generating('HTML', 3, 5), 'جارٍ إنشاء HTML… 3/5');
    expect(en.callsMeta('14:38', 6), '14:38 · 6 calls');
  });

  test('every status code gets a word, known codes their own', () {
    expect(en.statusWord(404), 'Not found');
    expect(ar.statusWord(500), 'خطأ خادم');
    expect(en.statusWord(418), 'Client error');
    expect(en.statusWord(599), 'Server error');
    expect(ar.statusWord(226), 'نجاح');
  });

  testWidgets('QaStrings.of reads the strings for the Localizations locale', (tester) async {
    late QaStrings strings;
    await tester.pumpWidget(
      Localizations(
        locale: const Locale('ar'),
        delegates: const [QaStrings.delegate, DefaultWidgetsLocalizations.delegate],
        child: Builder(
          builder: (context) {
            strings = QaStrings.of(context);
            return const SizedBox();
          },
        ),
      ),
    );
    expect(strings.newCapture, 'لقطة جديدة');
  });
}
