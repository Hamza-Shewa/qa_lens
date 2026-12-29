import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui show TextDirection;

import 'package:image/image.dart' as img;

import '../domain/capture.dart';
import '../domain/report_parties.dart';
import '../network/safe_query.dart';
import '../ui/l10n/qa_strings.dart';
import 'html_assets.dart';
import 'report_data.dart';
import 'report_fonts.dart';

/// A screenshot ready to inline: its bytes, MIME type and size in pixels.
typedef EncodedImage = ({Uint8List bytes, String mime, int width, int height});

/// Turns a PNG screenshot into what the HTML report inlines.
typedef ScreenshotEncoder = Future<EncodedImage?> Function(Uint8List png);

/// Builds the HTML report (design MASTER §7): one offline file with every
/// call in full, filters, expandable requests, light and dark themes and
/// print styles. Nothing is loaded from the network.
///
/// Fonts are named, not embedded: the page uses IBM Plex Sans and JetBrains
/// Mono when the reader has them and the system fonts otherwise. Embedding
/// them whole would add about 1.9 MB, and a subset without their shaping
/// tables would break Arabic.
class HtmlReport {
  HtmlReport({
    required this.strings,
    ScreenshotEncoder? encode,
    this.clampLines = 20,
  }) : _encode = encode ?? jpegScreenshot;

  final QaStrings strings;
  final ScreenshotEncoder _encode;

  /// Bodies longer than this are shown shortened, with "Show all n lines".
  final int clampLines;

  bool get _rtl => strings.direction == ui.TextDirection.rtl;

  Future<Uint8List> build(
    ReportInfo info,
    Iterable<ReportEntry> entries,
  ) async => utf8.encode(await html(info, entries));

  Future<String> html(ReportInfo info, Iterable<ReportEntry> entries) async {
    final ordered = reportOrder(entries);
    final shots = <EncodedImage?>[
      for (final e in ordered)
        e.image ??
            (e.screenshotPng == null ? null : await _encode(e.screenshotPng!)),
    ];
    final stats = ReportStats.of(ordered.map((e) => e.capture));
    final s = strings;
    final out = StringBuffer()
      ..write(
        '<!DOCTYPE html>\n<html lang="${_rtl ? 'ar' : 'en'}" dir="${_rtl ? 'rtl' : 'ltr'}">\n<head>\n',
      )
      ..write('<meta charset="utf-8">\n')
      ..write(
        '<meta name="viewport" content="width=device-width, initial-scale=1">\n',
      )
      ..write('<meta name="color-scheme" content="light dark">\n')
      ..write(
        '<meta name="generator" content="qa_lens ${_e(info.qaLensVersion)}">\n',
      )
      ..write(
        '<title>${_e('${s.qaReport} · ${info.appName} ${info.version} · ${_date(info.generatedAt)}')}</title>\n',
      )
      ..write('<style>\n$htmlCss</style>\n</head>\n<body>\n')
      ..write(htmlSprite)
      ..write('<a class="skip" href="#contents">${_e(s.skipToContents)}</a>\n')
      ..write(
        '<div id="live" class="sr" role="status" aria-live="polite"></div>\n',
      );
    _header(out, info, stats);
    _toolbar(out, stats, ordered.length);
    out.write('<main class="wrap">\n');
    _contents(out, ordered);
    for (var i = 0; i < ordered.length; i++) {
      _capture(out, ordered[i].capture, shots[i], i, ordered.length);
    }
    out
      ..write('</main>\n')
      ..write(
        '<dialog id="shotDlg" aria-label="${_e(s.screenshot)}"><button type="button" class="btn" id="closeDlg">'
        '${_icon('close')}${_e(s.close)}</button><img alt=""></dialog>\n',
      )
      ..write(
        '<script type="application/json" id="i18n">${_json(_i18n())}</script>\n',
      )
      ..write('<script>\n$htmlScript</script>\n</body>\n</html>\n');
    return out.toString();
  }

  // --------------------------------------------------------------- header

  void _header(StringBuffer out, ReportInfo info, ReportStats stats) {
    final s = strings;
    final redaction = info.redacted
        ? '<span class="redact">${_icon('lock', sm: true)}${_e(s.redactionOnValue)}</span>'
        : '<span class="redact off">${_icon('visibility', sm: true)}${_e(s.redactionOffValue)}</span>';
    final meta = <(String, String)>[
      (s.app, _e(info.appName)),
      (s.version, '<bdi>${_e(info.version)}</bdi>'),
      (s.buildMode, _e(info.buildMode)),
      (s.platform, _e(info.platform)),
      (s.generated, _e(s.generatedAt(info.generatedAt))),
      if (info.from case final from?) (s.reportFrom, _party(from)),
      if (info.to case final to?) (s.reportTo, _party(to)),
      (s.redaction, redaction),
      (s.duplicateWindow, _e(s.duplicateWindowValue(info.duplicateWindow))),
    ];
    String tile(int n, String label, String color, {bool blocker = false}) =>
        '<li class="${blocker ? 'blk' : ''}"><b style="color:var($color)">$n</b><span>${_e(label)}</span></li>';
    out
      ..write('<header class="top"><div class="wrap">\n')
      ..write('<div class="brand">qa_lens</div>\n')
      ..write('<h1>${_e(s.qaReport)}</h1>\n')
      ..write('<p class="sub">${_e(info.appName)}</p>\n')
      ..write('<dl class="meta">')
      ..writeAll([
        for (final (k, v) in meta) '<div><dt>${_e(k)}</dt><dd>$v</dd></div>',
      ])
      ..write('</dl>\n<ul class="stats">')
      ..write(tile(stats.captures, s.captures, '--text'))
      ..write(
        tile(stats.blockers, s.blockersTitle, '--blocker-text', blocker: true),
      )
      ..write(tile(stats.failedCalls, s.failedCallsTitle, '--s5'))
      ..write(tile(stats.layoutIssues, s.layoutIssues, '--s4'))
      ..write(tile(stats.errors, s.errors, '--s5'))
      ..write(tile(stats.possibleDuplicates, s.possibleDuplicatesTitle, '--s4'))
      ..write('</ul>\n</div></header>\n');
  }

  /// The name isolated in its own direction, so an Arabic name keeps its
  /// place before the department in an English report.
  String _party(ReportParty party) =>
      '<bdi>${_e(party.name)}</bdi> · <bdi>${_e(party.department)}</bdi>';

  void _toolbar(StringBuffer out, ReportStats stats, int total) {
    final s = strings;
    String filter(String key, String icon, String label, int n) =>
        '<button type="button" class="btn" data-filter="$key" aria-pressed="false">${_icon(icon)}${_e(label)} '
        '<span class="n">$n</span></button>';
    out
      ..write(
        '<nav class="toolbar" aria-label="${_e(s.filters)}"><div class="wrap">\n',
      )
      ..write('<span class="label">${_e(s.filters)}</span>')
      ..write(filter('blockers', 'flag', s.blockersOnly, stats.blockers))
      ..write(filter('failed', 'error', s.failedOnly, stats.failedCalls))
      ..write(
        filter('dups', 'repeat', s.duplicatesOnly, stats.possibleDuplicates),
      )
      ..write(
        '\n<span id="count">${_e(s.showing(total, total))}</span>\n<span class="spacer"></span>\n',
      )
      ..write(
        '<button type="button" class="btn ghost" id="expandAll">${_icon('unfold')}'
        '<span class="lbl">${_e(s.expandAll)}</span></button>\n',
      )
      ..write(
        '<button type="button" class="btn ghost" id="print">${_icon('print')}'
        '<span class="lbl">${_e(s.print)}</span></button>\n',
      )
      ..write(
        '<label id="themeWrap"><span class="label">${_e(s.theme)}</span>\n<select id="theme">',
      )
      ..write(
        '<option value="auto">${_e(s.themeAuto)}</option><option value="light">${_e(s.themeLight)}</option>\n',
      )
      ..write(
        '<option value="dark">${_e(s.themeDark)}</option></select></label>\n',
      )
      ..write('</div></nav>\n');
  }

  void _contents(StringBuffer out, List<ReportEntry> entries) {
    final s = strings;
    out
      ..write('<h2 id="contents" tabindex="-1">${_e(s.contentsTitle)}</h2>')
      ..write('<table class="toc"><thead><tr><th>#</th><th>${_e(s.route)}</th>')
      ..write(
        '<th class="t-time">${_e(s.timeColumn)}</th><th>${_e(s.flags)}</th></tr></thead><tbody>',
      );
    for (var i = 0; i < entries.length; i++) {
      final c = entries[i].capture;
      out
        ..write('<tr data-for="c${i + 1}"><td>${i + 1}</td>')
        ..write(
          '<td><a href="#c${i + 1}" dir="ltr">${_e(c.route.display)}</a></td>',
        )
        ..write('<td class="t-time mono">${_e(s.time(c.createdAt))}</td>')
        ..write('<td><div class="flags">${_flags(c)}</div></td></tr>');
    }
    out.write(
      '</tbody></table>\n<p id="nothing" hidden>${_e(s.noMatches)}</p>\n',
    );
  }

  /// Each in its own direction, as in [_party].
  String _responsible(Capture c) => strings
      .responsibleNames(c.responsible)
      .map((name) => '<bdi>${_e(name)}</bdi>')
      .join(' · ');

  String _flags(Capture c) {
    final s = strings;
    final overflows = c.layoutIssues
        .where((i) => i.kind == LayoutIssueKind.overflow)
        .length;
    return [
      if (c.blocker) _chip('c-blk', s.blocker, icon: 'flag'),
      '<span class="chip who">${_e(s.responsible)}: ${_responsible(c)}</span>',
      if (c.failedCalls > 0) _chip('c-5', s.failed(c.failedCalls)),
      if (c.possibleDuplicates > 0)
        _chip(
          'c-4',
          s.possibleDuplicates(c.possibleDuplicates),
          icon: 'repeat',
        ),
      if (overflows > 0) _chip('c-4', s.overflows(overflows)),
    ].join();
  }

  // -------------------------------------------------------------- capture

  void _capture(
    StringBuffer out,
    Capture c,
    EncodedImage? shot,
    int index,
    int total,
  ) {
    final s = strings;
    final id = 'c${index + 1}';
    final env = c.environment;
    out
      ..write(
        '<section class="capture" id="$id" data-blocker="${c.blocker ? 1 : 0}" aria-labelledby="$id-h">',
      )
      ..write(
        '<div class="cap-head"><h3 id="$id-h">${_e(s.captureOf(index + 1, total))}</h3>',
      )
      ..write(c.blocker ? _chip('c-blk', s.blocker, icon: 'flag') : '')
      ..write(
        env.redacted ? '' : _chip('c-4', s.secretsVisible, icon: 'visibility'),
      )
      ..write(
        '<time datetime="${c.createdAt.toIso8601String()}">${_e(s.dateTime(c.createdAt))}</time></div>',
      )
      ..write('<code class="route" dir="ltr">${_e(c.route.display)}</code>');
    if (c.route.location case final url? when url != c.route.path) {
      out.write('<p class="muted mono" dir="ltr">${_e(url)}</p>');
    }
    out.write('<div class="cap-body">');
    if (shot != null) {
      final src = 'data:${shot.mime};base64,${base64Encode(shot.bytes)}';
      out.write(
        '<figure class="shot"><button type="button" class="zoom" aria-label="${_e(s.openScreenshot)}">'
        '<img src="$src" alt="${_e('${s.screenshot} · ${c.route.display}')}" width="${shot.width}" '
        'height="${shot.height}" loading="lazy"></button><figcaption>${_e(s.screenshot)}</figcaption></figure>',
      );
    }
    _facts(out, c);
    out.write('</div>');
    _calls(out, c, id);
    _issues(out, c);
    _errors(out, c);
    out.write(
      '<a class="backtop" href="#contents">${_icon('up', sm: true)}${_e(s.backToContents)}</a></section>\n',
    );
  }

  void _facts(StringBuffer out, Capture c) {
    final s = strings;
    final env = c.environment;
    final overflows = c.layoutIssues
        .where((i) => i.kind == LayoutIssueKind.overflow)
        .length;
    final otherIssues = c.layoutIssues.length - overflows;
    final summary = <String>[
      if (!env.networkCapture)
        _summaryLine('swap', 'i-2', _e(s.networkCaptureUnavailable))
      else
        _summaryLine(
          'swap',
          'i-2',
          [
            '<span>${_e(s.httpCalls(c.calls.length))}</span>',
            if (c.failedCalls > 0) _chip('c-5', s.failed(c.failedCalls)),
            if (c.possibleDuplicates > 0)
              _chip(
                'c-4',
                s.possibleDuplicates(c.possibleDuplicates),
                icon: 'repeat',
              ),
          ].join(' '),
        ),
      if (overflows > 0)
        _summaryLine(
          'warning',
          'i-4',
          '<span>${_e(s.layoutOverflows(overflows))}</span>',
        ),
      if (otherIssues > 0)
        _summaryLine(
          'warning',
          'i-4',
          '<span>${_e(s.countTitle(s.layoutIssues, otherIssues))}</span>',
        ),
      if (c.errors.isNotEmpty)
        _summaryLine(
          'error',
          'i-5',
          '<span>${_e('${s.uncaughtErrors(c.errors.length)} (${s.timeWithSeconds(c.errors.first.time)})')}</span>',
        ),
    ];
    final device = [
      env.screen,
      env.locale,
      if (env.darkMode != null) env.darkMode! ? s.darkMode : s.lightMode,
    ].whereType<String>().join(' · ');
    final note = c.note;
    out
      ..write('<dl class="facts"><dt>${_e(s.note)}</dt>')
      ..write(
        note == null
            ? '<dd class="muted">${_e(s.noNote)}</dd>'
            : '<dd dir="auto">${_lines(note)}</dd>',
      )
      ..write('<dt>${_e(s.responsible)}</dt><dd>${_responsible(c)}</dd>')
      ..write('<dt>${_e(s.summary)}</dt><dd><ul>${summary.join()}</ul></dd>')
      ..write(
        device.isEmpty ? '' : '<dt>${_e(s.device)}</dt><dd>${_e(device)}</dd>',
      )
      ..write('</dl>');
  }

  String _summaryLine(String icon, String tone, String html) =>
      '<li><svg class="ic sm $tone" aria-hidden="true" focusable="false"><use href="#i-$icon"/></svg>$html</li>';

  void _calls(StringBuffer out, Capture c, String id) {
    final s = strings;
    out.write(
      '<h4>${_icon('swap')}${_e(s.httpCallsTitle)} · ${c.calls.length}</h4>',
    );
    if (!c.environment.networkCapture) {
      out.write('<p class="none">${_e(s.networkCaptureUnavailable)}</p>');
      return;
    }
    if (c.calls.isEmpty) {
      out.write('<p class="none">${_e(s.noCalls)}</p>');
    } else {
      out
        ..write(
          '<ul class="calls" role="list"><li class="calls-head" aria-hidden="true">',
        )
        ..write(
          '<span>${_e(s.status)}</span><span>${_e(s.method)}</span><span>${_e(s.url)}</span>',
        )
        ..write(
          '<span>${_e(s.flags)}</span><span class="d">${_e(s.duration)}</span><span></span></li>',
        );
      for (var i = 0; i < c.calls.length; i++) {
        _call(out, c.calls[i], i == 0 ? null : c.calls[i - 1], '$id-r${i + 1}');
      }
      out.write('</ul>');
    }
    if (c.hiddenImageCalls > 0) {
      out.write(
        '<p class="none">${_e(s.imageRequests(c.hiddenImageCalls))}</p>',
      );
    }
  }

  void _call(
    StringBuffer out,
    CapturedCall call,
    CapturedCall? previous,
    String id,
  ) {
    final s = strings;
    final code = call.statusCode;
    final toneCode = call.toneStatus ?? 200;
    final (status, tone) = call.error != null
        ? (s.networkError, '5')
        : code == null
        ? (s.pending, '')
        : (
            call.overruled ? '$code' : '$code ${s.statusWord(code)}',
            toneCode >= 500
                ? '5'
                : toneCode >= 400
                ? '4'
                : toneCode >= 300
                ? '3'
                : '2',
          );
    String ruleTone(QaOutcome outcome) => switch (outcome) {
      QaOutcome.success => '2',
      QaOutcome.info => '3',
      QaOutcome.warning => '4',
      QaOutcome.error || QaOutcome.serverError => '5',
    };
    // `cause`, not `issue`: that class styles the layout issue boxes.
    final issueChip = switch (call.issue) {
      null => '',
      QaIssueOrigin.unknown =>
        '<span class="chip cause unknown">${_e(s.causeLabel(call))}</span>',
      _ => '<span class="chip c-5 cause">${_e(s.causeLabel(call))}</span>',
    };
    // One chip per response rule: its name, or `type = 3`, and what it means.
    final verdictChips = [
      for (final v in call.verdicts)
        '<span class="chip c-${ruleTone(v.outcome)}"><bdi dir="ltr">${_e(v.label)}</bdi>'
            ' · ${_e(s.outcomeWord(v.outcome))}</span>',
    ].join();
    final statusChip =
        '<span class="chip${tone.isEmpty ? '' : ' c-$tone'}">${_e(status)}</span>';
    final duration = call.duration == null
        ? '—'
        : s.durationText(call.duration!);
    final url = call.uri.toString();
    final path = call.uri.hasQuery
        ? '${call.uri.path}?${call.uri.query}'
        : call.uri.path;
    final dupChip = call.possibleDuplicate
        ? _chip(
            'c-4',
            s.possibleDuplicateRun(call.duplicateRun),
            icon: 'repeat',
          )
        : '';
    out
      ..write(
        '<li class="call${call.failed ? ' failed' : ''}${call.possibleDuplicate ? ' dup' : ''}">',
      )
      ..write(
        '<button type="button" class="call-row" aria-expanded="false" aria-controls="$id-d">',
      )
      ..write(
        '<span class="st">$statusChip</span><span class="m">${_e(call.method)}</span>',
      )
      ..write(
        '<span class="u" dir="ltr" title="${_e(url)}">${_e(path.isEmpty ? '/' : path)}</span>',
      )
      ..write(
        '<span class="fl">$issueChip$verdictChips$dupChip</span><span class="d"><bdi dir="ltr">${_e(duration)}</bdi></span>',
      )
      ..write(
        '<svg class="ic chev" aria-hidden="true" focusable="false"><use href="#i-expand"/></svg>',
      )
      ..write('<span class="sr">${_e(s.showFullRequest)}</span></button>')
      // Detail
      ..write(
        '<div class="call-detail" id="$id-d" hidden><div class="full-url">',
      )
      ..write(
        '<code id="$id-url" dir="ltr">${_e('${call.method} $url')}</code>',
      )
      ..write(_copyButton('$id-url', s.url))
      ..write('</div><dl class="timing">')
      ..write(
        '<div><dt>${_e(s.status)}</dt><dd${tone.isEmpty ? '' : ' style="color:var(--s$tone)"'}>${_e(status)}</dd></div>',
      )
      ..write(
        '<div><dt>${_e(s.started)}</dt><dd class="mono"><bdi dir="ltr">${_e(s.preciseTime(call.startedAt))}</bdi></dd></div>',
      )
      ..write(
        '<div><dt>${_e(s.duration)}</dt><dd class="mono"><bdi dir="ltr">${_e(duration)}</bdi></dd></div>',
      )
      ..write('</dl>');
    for (final v in call.verdicts) {
      final message = v.message;
      out.write(
        '<p class="verdict" style="color:var(--s${ruleTone(v.outcome)})">${_e(v.name ?? s.responseRule)}: '
        '<code dir="ltr">${_e(v.reason)}</code> · ${_e(s.outcomeWord(v.outcome))}'
        '${message == null ? '' : ' · <bdi>${_e(message)}</bdi>'}</p>',
      );
    }
    if (call.possibleDuplicate && previous != null) {
      out.write(
        '<p class="dup-hint">${_icon('repeat')}${_e(s.duplicateHint(call.startedAt.difference(previous.startedAt)))}</p>',
      );
    }
    final query = queryParametersAllSafely(call.uri);
    out
      ..write('<div class="cols"><div><h5>${_e(s.request)}</h5>')
      ..write(
        _block(
          '$id-rh',
          s.requestHeadersTitle,
          _headers(call.requestHeaders),
          count: call.requestHeaders.length,
        ),
      )
      ..write(
        query.isEmpty
            ? ''
            : _block(
                '$id-q',
                s.queryParametersTitle,
                [
                  for (final e in query.entries)
                    for (final v in e.value) '${e.key}: $v',
                ].join('\n'),
                count: query.values.fold<int>(0, (n, v) => n + v.length),
              ),
      )
      ..write(
        _block(
          '$id-rb',
          s.requestBody,
          _body(call.requestBody, call.requestBodyTruncated),
        ),
      )
      ..write('</div><div><h5>${_e(s.response)}</h5>')
      ..write(
        _block(
          '$id-sh',
          s.responseHeadersTitle,
          _headers(call.responseHeaders),
          count: call.responseHeaders.length,
        ),
      )
      ..write(
        call.error != null
            ? _block('$id-err', s.networkError, call.error)
            : _block(
                '$id-sb',
                s.responseBody,
                _body(call.responseBody, call.responseBodyTruncated),
              ),
      )
      ..write('</div></div>');
    if (call.masked > 0) {
      out.write(
        '<p class="masked">${_icon('lock', sm: true)}${_e(s.maskedValues(call.masked))}</p>',
      );
    }
    out.write('</div></li>');
  }

  /// One titled code block with Copy, shortened past [clampLines] lines;
  /// "None" when [text] is empty.
  String _block(String id, String title, String? text, {int? count}) {
    final s = strings;
    if (text == null || text.isEmpty) {
      return '<div class="block"><div class="block-head"><b>${_e(title)}</b></div>'
          '<p class="empty">${_e(s.none)}</p></div>';
    }
    final lines = '\n'.allMatches(text).length + 1;
    final clamp = lines > clampLines;
    final n = count ?? (lines > 1 ? lines : null);
    return '<div class="block"><div class="block-head"><b>${_e(title)}${n == null ? '' : '<span class="n">$n</span>'}</b>'
        '${_copyButton(id, title)}</div>'
        '<pre id="$id" dir="ltr" class="${clamp ? 'clamp' : ''}" tabindex="0"><code>${_e(text)}</code></pre>'
        '${clamp ? '<button type="button" class="btn ghost more" aria-expanded="false" aria-controls="$id" '
                  'data-label="${_e(s.showAllLines(lines))}">${_icon('unfold')}<span class="lbl">'
                  '${_e(s.showAllLines(lines))}</span></button>' : ''}'
        '</div>';
  }

  String _copyButton(String target, String part) =>
      '<button type="button" class="btn ghost copy" data-copy="$target" aria-label="${_e(strings.copy(part))}">'
      '${_icon('copy', sm: true)}<span class="lbl">${_e(strings.copyWord)}</span></button>';

  static String _headers(Map<String, String> headers) =>
      [for (final e in headers.entries) '${e.key}: ${e.value}'].join('\n');

  static String? _body(String? body, bool truncated) {
    if (body == null || body.isEmpty) return null;
    final pretty = prettyBody(body);
    return truncated ? '$pretty\n…' : pretty;
  }

  void _issues(StringBuffer out, Capture c) {
    final s = strings;
    out.write(
      '<h4>${_icon('warning', tone: 'i-4')}${_e(s.layoutIssues)} · ${c.layoutIssues.length}</h4>',
    );
    if (c.layoutIssues.isEmpty) {
      out.write(
        '<p class="none">${_e(c.environment.layoutChecks ? s.noLayoutIssues : s.layoutChecksDebugOnly)}</p>',
      );
      return;
    }
    for (final issue in c.layoutIssues) {
      final where = [
        issue.location,
        issue.widget,
      ].whereType<String>().join(' · ');
      out
        ..write(
          '<div class="issue"><p dir="ltr">${_e(issue.message)}${issue.count > 1 ? ' ×${issue.count}' : ''}</p>',
        )
        ..write(
          where.isEmpty
              ? ''
              : '<code class="loc" dir="ltr">${_e(where)}</code>',
        )
        ..write('</div>');
    }
  }

  void _errors(StringBuffer out, Capture c) {
    final s = strings;
    out.write(
      '<h4>${_icon('error', tone: 'i-5')}${_e(s.errors)} · ${c.errors.length}</h4>',
    );
    if (c.errors.isEmpty) {
      out.write('<p class="none">${_e(s.noErrors)}</p>');
      return;
    }
    for (final error in c.errors) {
      final stack = error.stack?.trim();
      out
        ..write(
          '<div class="err"><small>${_e('${s.uncaughtError} · ${s.timeWithSeconds(error.time)}')}',
        )
        ..write(error.count > 1 ? ' ×${error.count}' : '')
        ..write('</small><p dir="ltr">${_lines(error.message)}</p>')
        ..write(
          stack == null || stack.isEmpty
              ? ''
              : '<pre dir="ltr">${_e(stack)}</pre>',
        )
        ..write('</div>');
    }
  }

  // --------------------------------------------------------------- shared

  Map<String, String> _i18n() => {
    'show_req': strings.showFullRequest,
    'hide_req': strings.hideRequest,
    'copied': strings.copiedToClipboard,
    'copy_failed': strings.copyFailed,
    'show_less': strings.showLess,
    'showing': strings.showingTemplate,
    'expand_all': strings.expandAll,
    'collapse_all': strings.collapseAll,
  };

  String _date(DateTime t) =>
      '${t.day} ${strings.months[t.month - 1]} ${t.year}';

  static String _chip(String tone, String label, {String? icon}) =>
      '<span class="chip $tone">${icon == null ? '' : _icon(icon)}${_e(label)}</span>';

  static String _icon(String name, {bool sm = false, String? tone}) =>
      '<svg class="ic${sm ? ' sm' : ''}${tone == null ? '' : ' $tone'}" aria-hidden="true" focusable="false">'
      '<use href="#i-$name"/></svg>';

  /// Text with its line breaks kept.
  static String _lines(String text) => _e(text).replaceAll('\n', '<br>');

  /// JSON inside `<script>`: `<` is written as the JSON escape `\u003c`, so
  /// no text can close the tag, and the script still reads it as `<`.
  static String _json(Object value) =>
      jsonEncode(value).replaceAll('<', r'\u003c');

  static String _e(String text) => _escape.convert(text);

  // Quotes too, for attributes; slashes stay readable in routes and URLs.
  static const _escape = HtmlEscape(
    HtmlEscapeMode(escapeLtGt: true, escapeQuot: true, escapeApos: true),
  );
}

/// Scales the screenshot to 450 px wide and stores it as JPEG (quality 74),
/// as the design asks: a fifth of the PNG's size.
Future<EncodedImage?> jpegScreenshot(Uint8List png) async {
  final small = await shrinkPng(png, 450);
  final image = img.decodePng(small);
  if (image == null) return null;
  final flat = image.hasAlpha
      ? img.compositeImage(
          img.Image(width: image.width, height: image.height)
            ..clear(img.ColorRgb8(255, 255, 255)),
          image,
        )
      : image;
  return (
    bytes: img.encodeJpg(flat, quality: 74),
    mime: 'image/jpeg',
    width: flat.width,
    height: flat.height,
  );
}

/// The width and height a PNG says it has, from its header.
({int width, int height})? pngSize(Uint8List png) {
  if (png.length < 24) return null;
  final data = ByteData.sublistView(png);
  return (width: data.getUint32(16), height: data.getUint32(20));
}
