import 'dart:convert';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// The text drawn in an uncompressed [doc], one entry per drawn run (pdf
/// draws word by word), in drawing order. Joined with spaces it reads like
/// the page.
///
/// Text set in an embedded font is written as indexes into that font's own
/// table, so each run is decoded with the font selected before it.
Future<List<String>> pdfRuns(pw.Document doc) async => [for (final run in await pdfRunsAt(doc)) run.text];

/// [pdfRuns] with where each run starts on its page: [x] and [y] in points
/// from the bottom left. Runs on one line share [y]; the one more to the
/// left has the smaller [x].
Future<List<({String text, double x, double y})>> pdfRunsAt(pw.Document doc) async {
  final bytes = latin1.decode(await doc.save());
  final fonts = {
    for (final font in doc.document.fonts)
      if (font is PdfTtfFont) font.name: font.unicodeCMap.cmap,
  };
  const n = r'(-?[\d.]+)';
  final ops = RegExp(
    r'(/F\d+) [\d.]+ Tf|'
    '$n $n Td|'
    r'\[<([0-9a-fA-F]*)>\]TJ|'
    '$n $n $n $n $n $n cm|'
    r'(?<=\s)([qQ])(?=\s)',
  );
  final runs = <({String text, double x, double y})>[];
  // Only page contents draw text; font files are skipped.
  for (final stream in RegExp('stream\n(.*?)endstream', dotAll: true).allMatches(bytes)) {
    final content = stream.group(1)!;
    if (!content.contains('BT ')) continue;
    List<int>? cmap;
    // The current transform [a b c d e f], and the ones saved by q.
    var m = [1.0, 0.0, 0.0, 1.0, 0.0, 0.0];
    final saved = <List<double>>[];
    for (final op in ops.allMatches(content)) {
      double g(int i) => double.parse(op.group(i)!);
      if (op.group(1) != null) {
        cmap = fonts[op.group(1)];
      } else if (op.group(11) == 'q') {
        saved.add(m);
      } else if (op.group(11) == 'Q') {
        m = saved.removeLast();
      } else if (op.group(5) != null) {
        final [a, b, c, d, e, f] = [for (var i = 5; i < 11; i++) g(i)];
        m = [
          a * m[0] + b * m[2],
          a * m[1] + b * m[3],
          c * m[0] + d * m[2],
          c * m[1] + d * m[3],
          e * m[0] + f * m[2] + m[4],
          e * m[1] + f * m[3] + m[5],
        ];
      } else if (op.group(2) != null) {
        // Td moves the start of the next run, in the current transform.
        final (x, y) = (g(2), g(3));
        final at = (x: m[0] * x + m[2] * y + m[4], y: m[1] * x + m[3] * y + m[5]);
        runs.add((text: '', x: at.x, y: at.y));
      } else {
        final hex = op.group(4)!;
        if (cmap == null || hex.isEmpty || runs.isEmpty) continue;
        final runes = [
          for (var i = 0; i + 4 <= hex.length; i += 4) cmap[int.parse(hex.substring(i, i + 4), radix: 16)],
        ];
        final at = runs.removeLast();
        runs.add((text: String.fromCharCodes(runes), x: at.x, y: at.y));
      }
    }
    runs.removeWhere((r) => r.text.isEmpty);
  }
  return runs;
}

/// All the runes set in the embedded fonts whose PostScript name contains
/// [family], such as `Arabic`.
Set<int> runesIn(pw.Document doc, String family) => {
  for (final font in doc.document.fonts)
    if (font is PdfTtfFont && font.fontName.contains(family)) ...font.unicodeCMap.cmap.skip(1),
};
