import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:qa_lens/src/domain/capture.dart';
import 'package:qa_lens/src/domain/report_parties.dart';
import 'package:qa_lens/src/report/html_report.dart';
import 'package:qa_lens/src/report/report_data.dart';
import 'package:qa_lens/src/ui/l10n/qa_strings.dart';

final t = DateTime(2026, 12, 4, 14, 38, 11, 402);

ReportInfo info({bool redacted = true}) => ReportInfo(
  appName: 'Masrfi Plus',
  version: '2.4.1 (118)',
  buildMode: 'profile',
  platform: 'Android 14 · Pixel 7',
  generatedAt: DateTime(2026, 12, 4, 14, 40),
  qaLensVersion: '0.1.0',
  redacted: redacted,
  duplicateWindow: const Duration(seconds: 1),
);

const env = CaptureEnvironment(
  buildMode: 'profile',
  layoutChecks: true,
  networkCapture: true,
);

CapturedCall get(int id, {int ms = 0}) => CapturedCall(
  id: id,
  method: 'GET',
  uri: Uri.parse('https://qa.example.com/api/ads/8812?lang=ar&include=seller'),
  startedAt: t.add(Duration(milliseconds: ms)),
  duration: const Duration(milliseconds: 142),
  statusCode: 200,
  requestHeaders: const {'Authorization': '***', 'Accept': 'application/json'},
  responseBody: jsonEncode([for (var i = 0; i < 30; i++) i]),
  masked: 1,
);

final failed = CapturedCall(
  id: 9,
  method: 'POST',
  uri: Uri.parse('https://qa.example.com/api/ads/8812/view'),
  startedAt: t,
  duration: const Duration(milliseconds: 1200),
  statusCode: 500,
  requestBody: '{"token":"***"}',
  responseBody: '</script><script>alert(1)</script>',
);

List<ReportEntry> entries() => [
  ReportEntry(
    Capture(
      id: 'newer',
      createdAt: DateTime(2026, 12, 4, 14, 40),
      route: const RouteInfo(path: '/login/home'),
      environment: env,
      note: 'Looks <b>off</b>\nsecond line',
    ),
  ),
  ReportEntry(
    Capture(
      id: 'blocker',
      createdAt: DateTime(2026, 12, 4, 14, 38),
      route: const RouteInfo(path: '/login/home/ads/ad'),
      environment: env,
      blocker: true,
      calls: [get(1), get(2, ms: 310).markedDuplicate(of: 1, run: 2), failed],
      layoutIssues: [
        LayoutIssue(
          kind: LayoutIssueKind.overflow,
          message: 'RenderFlex overflowed by 24 px on the right.',
          location: 'lib/features/ads/widgets/price_row.dart:42',
          firstSeen: t,
        ),
      ],
      errors: [
        CapturedError(
          message: 'Null check operator used on a null value',
          stack: '#0 main',
          time: t,
        ),
      ],
    ),
    Uint8List.fromList([1, 2, 3]),
  ),
];

Future<EncodedImage?> fakeEncode(Uint8List png) async => (
  bytes: Uint8List.fromList([9, 9, 9]),
  mime: 'image/png',
  width: 450,
  height: 975,
);

Future<String> html({
  QaStrings strings = const QaStringsEn(),
  bool redacted = true,
}) => HtmlReport(
  strings: strings,
  encode: fakeEncode,
).html(info(redacted: redacted), entries());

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
    'a 200 the body calls a failure is shown and filtered as failed',
    () async {
      final page = await HtmlReport(
        strings: const QaStringsEn(),
        encode: fakeEncode,
      ).html(info(), [rejectedEntry]);

      expect(page, contains('<li class="call failed">'));
      expect(page, contains('<span class="chip c-5">200</span>'));
      expect(
        page,
        contains(
          '<span class="chip c-5"><bdi dir="ltr">type = 2</bdi> · Error</span>',
        ),
      );
      // No rule said whose fault it is: the report does not guess.
      expect(
        page,
        contains('<span class="chip cause unknown">Cause unknown</span>'),
      );
      expect(page, isNot(contains('200 OK')));
      expect(
        page,
        contains(
          'Response says: <code dir="ltr">type = 2</code> · Error · <bdi>Limit &lt;b&gt;reached&lt;/b&gt;</bdi>',
        ),
      );
    },
  );

  test(
    'the contents and the capture name the screen on top, then the router URL',
    () async {
      final page =
          await HtmlReport(
            strings: const QaStringsEn(),
            encode: fakeEncode,
          ).html(info(), [
            ReportEntry(
              Capture(
                id: 'deep',
                createdAt: DateTime(2026, 12, 4),
                route: const RouteInfo(
                  path: '/storeMenu/orderListPage',
                  location: '/storeMenu',
                ),
                environment: env,
              ),
            ),
          ]);

      expect(
        page,
        contains('<a href="#c1" dir="ltr">/storeMenu/orderListPage</a>'),
      );
      expect(
        page,
        contains(
          '<code class="route" dir="ltr">/storeMenu/orderListPage</code>'
          '<p class="muted mono" dir="ltr">/storeMenu</p>',
        ),
      );
    },
  );

  test('a rule\'s verdict is coloured by what it says, not by the status code', () async {
    final page =
        await HtmlReport(strings: const QaStringsEn(), encode: fakeEncode).html(
          info(),
          [
            entryWith([
              judged(1, 500, QaOutcome.error, 'type = 2'),
              judged(2, 404, QaOutcome.success, 'type = 1'),
            ]),
          ],
        );

    expect(
      page,
      contains(
        '<span class="chip c-5"><bdi dir="ltr">type = 2</bdi> · Error</span>',
      ),
    );
    // Success has its chip too, so a tester sees the watcher ran.
    expect(
      page,
      contains(
        '<span class="chip c-2"><bdi dir="ltr">type = 1</bdi> · Success</span>',
      ),
    );
    expect(
      page,
      contains(
        '<p class="verdict" style="color:var(--s2)">Response says: <code dir="ltr">type = 1</code>',
      ),
    );
    // A 500 is the backend's, whatever the body says; a 404 is the app's.
    expect(page, contains('<span class="chip c-5 cause">Backend issue</span>'));
    expect(page, contains('<span class="chip c-5 cause">App issue</span>'));
  });

  test(
    'a cause from a rule is shown, and one the tester set says so',
    () async {
      CapturedCall caused(
        int id, {
        QaIssueOrigin? rule,
        QaIssueOrigin? tester,
      }) => CapturedCall(
        id: id,
        method: 'GET',
        uri: Uri.parse('https://qa.example.com/api/kyc/$id'),
        startedAt: DateTime(2026, 12, 4, 14, 38),
        statusCode: 200,
        verdicts: [
          CallVerdict(
            outcome: QaOutcome.error,
            reason: 'type = 2',
            cause: rule,
          ),
        ],
        testerCause: tester,
      );
      final page =
          await HtmlReport(
            strings: const QaStringsEn(),
            encode: fakeEncode,
          ).html(info(), [
            entryWith([
              caused(1, rule: QaIssueOrigin.backend),
              caused(
                2,
                rule: QaIssueOrigin.backend,
                tester: QaIssueOrigin.network,
              ),
            ]),
          ]);

      expect(
        page,
        contains('<span class="chip c-5 cause">Backend issue</span>'),
      );
      expect(
        page,
        contains(
          '<span class="chip c-5 cause">Network issue · set by tester</span>',
        ),
      );
    },
  );

  test('the cause chip does not take the layout issue box style', () async {
    final page = await html();

    // `.issue` styles the layout issue boxes; a chip with it looked like one.
    expect(page, isNot(contains('chip c-5 issue')));
    expect(page, contains('.chip.cause{'));
  });

  test('the header says who the report is from and to, names in their own direction', () async {
    final page =
        await HtmlReport(strings: const QaStringsEn(), encode: fakeEncode).html(
          info().addressed(
            const ReportParties(
              from: ReportParty(name: 'Ramzi', department: 'QA'),
              to: ReportParty(name: 'يونس <b>', department: 'Backend'),
            ),
          ),
          [rejectedEntry],
        );

    expect(
      page,
      contains(
        '<div><dt>From</dt><dd><bdi>Ramzi</bdi> · <bdi>QA</bdi></dd></div>',
      ),
    );
    expect(
      page,
      contains(
        '<div><dt>To</dt><dd><bdi>يونس &lt;b&gt;</bdi> · <bdi>Backend</bdi></dd></div>',
      ),
    );
  });

  test('the responsible departments are in the contents and with the capture, escaped, each in its own direction', () async {
    final entry = ReportEntry(
      rejectedEntry.capture.copyWith(responsible: ['الخلفية <b>', 'FrontEnd']),
    );
    final page = await HtmlReport(
      strings: const QaStringsEn(),
      encode: fakeEncode,
    ).html(info(), [entry]);

    expect(
      page,
      contains(
        '<span class="chip who">Responsible: <bdi>الخلفية &lt;b&gt;</bdi> · <bdi>FrontEnd</bdi></span>',
      ),
    );
    expect(
      page,
      contains(
        '<dt>Responsible</dt><dd><bdi>الخلفية &lt;b&gt;</bdi> · <bdi>FrontEnd</bdi></dd>',
      ),
    );
  });

  test(
    'a capture with nobody named says Unknown, in the language of the report',
    () async {
      expect(
        await html(),
        contains('<dt>Responsible</dt><dd><bdi>Unknown</bdi></dd>'),
      );
      expect(
        await html(strings: const QaStringsAr()),
        contains(
          '<span class="chip who">القسم المسؤول: <bdi>غير معروف</bdi></span>',
        ),
      );
    },
  );

  test('without From and To the header has neither line', () async {
    final page = await html();

    expect(page, isNot(contains('<dt>From</dt>')));
    expect(page, isNot(contains('<dt>To</dt>')));
  });

  test('one offline file: nothing is loaded from the network', () async {
    final page = await html();

    expect(page, startsWith('<!DOCTYPE html>\n<html lang="en" dir="ltr">'));
    expect(page, isNot(contains(RegExp(r'''(src|href)=["']?(https?:)?//'''))));
    expect(page, isNot(contains('<link')));
    expect(page, contains('<style>'));
    expect(
      page,
      contains('src="data:image/png;base64,CQkJ"'),
      reason: 'the screenshot is inlined',
    );
    expect(
      page,
      contains(
        '<title>QA report · Masrfi Plus 2.4.1 (118) · 4 Dec 2026</title>',
      ),
    );
  });

  test('blockers come first, in the contents and in the sections', () async {
    final page = await html();

    expect(
      page,
      contains(
        '<tr data-for="c1"><td>1</td><td><a href="#c1" dir="ltr">/login/home/ads/ad</a>',
      ),
    );
    expect(
      page,
      contains(
        '<tr data-for="c2"><td>2</td><td><a href="#c2" dir="ltr">/login/home</a>',
      ),
    );
    expect(page, contains('<section class="capture" id="c1" data-blocker="1"'));
    expect(page, contains('<section class="capture" id="c2" data-blocker="0"'));
  });

  test('call rows carry the classes the filters use, and every request is there in full', () async {
    final page = await html();

    expect('<li class="call">'.allMatches(page), hasLength(1));
    expect(page, contains('<li class="call dup">'));
    expect(page, contains('<li class="call failed">'));
    expect(page, contains('aria-controls="c1-r2-d"'));
    expect(
      page,
      contains(
        '<code id="c1-r1-url" dir="ltr">GET https://qa.example.com/api/ads/8812?lang=ar&amp;include=seller</code>',
      ),
    );
    expect(
      page,
      contains('lang: ar\ninclude: seller'),
      reason: 'query parameters',
    );
    expect(page, contains('Authorization: ***'));
    expect(page, contains('1 value masked as ***'));
    expect(page, contains('Possible duplicate ×2'));
    expect(
      page,
      contains('Same method, URL and body as the previous call, 0.31 s later.'),
    );
    expect(page, contains('<bdi dir="ltr">14:38:11.402</bdi>'));
  });

  test('bodies past 20 lines are shortened with "Show all n lines"', () async {
    final page = await html();

    // 30 numbers pretty-printed are 32 lines.
    expect(page, contains('class="clamp"'));
    expect(page, contains('data-label="Show all 32 lines"'));
  });

  test(
    'text from the app is escaped, so a body cannot break the page',
    () async {
      final page = await html();

      expect(page, contains('Looks &lt;b&gt;off&lt;/b&gt;<br>second line'));
      expect(
        page,
        contains('&lt;/script&gt;&lt;script&gt;alert(1)&lt;/script&gt;'),
      );
      expect(
        '<script'.allMatches(page),
        hasLength(2),
        reason: 'only the i18n block and the report script',
      );
    },
  );

  test(
    'a "</script>" in the script\'s own text cannot close the script',
    () async {
      const evil = '</script><script>alert(1)</script>';
      final page = await html(strings: const _ScriptStrings(evil));

      expect(
        '<script'.allMatches(page),
        hasLength(2),
        reason: 'only the i18n block and the report script',
      );
      final i18n = RegExp(
        r'<script type="application/json" id="i18n">(.*?)</script>',
      ).firstMatch(page)!.group(1)!;
      expect(i18n, isNot(contains('<')));
      expect(
        (jsonDecode(i18n) as Map)['copied'],
        evil,
        reason: 'the script still reads the text as it was',
      );
    },
  );

  test(
    'layout issues and errors are listed with where they happened',
    () async {
      final page = await html();

      expect(
        page,
        contains(
          '<code class="loc" dir="ltr">lib/features/ads/widgets/price_row.dart:42</code>',
        ),
      );
      expect(page, contains('Null check operator used on a null value'));
      expect(
        page,
        contains('No layout issues.'),
        reason: 'the capture without any',
      );
    },
  );

  test('redaction off is shown in amber with the visibility icon', () async {
    expect(await html(), contains('<span class="redact">'));
    final off = await html(redacted: false);
    expect(
      off,
      contains(
        '<span class="redact off"><svg class="ic sm" aria-hidden="true" focusable="false"><use href="#i-visibility"/>',
      ),
    );
    expect(off, contains('Off · secrets visible'));
  });

  test(
    'in Arabic the page is right to left and the script speaks Arabic',
    () async {
      final page = await html(strings: const QaStringsAr());

      expect(page, startsWith('<!DOCTYPE html>\n<html lang="ar" dir="rtl">'));
      expect(page, contains('"show_req":"عرض الطلب كاملًا"'));
      expect(page, contains('عرض 2 من 2 لقطات'));
      expect(
        page,
        contains('<code class="route" dir="ltr">/login/home/ads/ad</code>'),
      );
    },
  );

  test('the filters show the totals', () async {
    final page = await html();

    expect(page, contains('data-filter="blockers" aria-pressed="false"'));
    expect(page, contains('Blockers only <span class="n">1</span>'));
    expect(page, contains('Failed calls only <span class="n">1</span>'));
    expect(page, contains('Duplicates only <span class="n">1</span>'));
    expect(page, contains('<span id="count">Showing 2 of 2 captures</span>'));
  });

  testWidgets('screenshots are stored as 450 px JPEG', (tester) async {
    final png = img.encodePng(
      img.Image(width: 1080, height: 2340)..clear(img.ColorRgb8(200, 30, 30)),
    );
    final jpeg = await tester.runAsync(() => jpegScreenshot(png));

    expect(jpeg!.mime, 'image/jpeg');
    expect(jpeg.width, 450);
    expect(jpeg.height, 975);
    expect(jpeg.bytes.sublist(0, 2), [0xFF, 0xD8]);
  });

  test('a query with a bad percent-escape is shown raw, and the report is still built', () async {
    final odd = CapturedCall(
      id: 1,
      method: 'GET',
      uri: Uri.parse('https://qa.example.com/search?q=%E9&page=2&n%E9=1'),
      startedAt: t,
      duration: const Duration(milliseconds: 80),
      statusCode: 200,
    );
    final page =
        await HtmlReport(strings: const QaStringsEn(), encode: fakeEncode).html(
          info(),
          [
            ReportEntry(
              Capture(
                id: 'odd',
                createdAt: t,
                route: const RouteInfo(path: '/search'),
                environment: env,
                calls: [odd],
              ),
            ),
          ],
        );

    expect(page, contains('q: %E9\npage: 2\nn%E9: 1'));
  });
}

/// English, with one string of the page script's own text replaced.
class _ScriptStrings extends QaStringsEn {
  const _ScriptStrings(this._copied);

  final String _copied;

  @override
  String get copiedToClipboard => _copied;
}
