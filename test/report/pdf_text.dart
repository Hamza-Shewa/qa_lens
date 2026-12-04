import 'dart:convert';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// The text drawn in an uncompressed [doc], one entry per drawn run (pdf
/// draws word by word), in drawing order. Joined with spaces it reads like
/// the page.
///
/// Text set in an embedded font is written as indexes into that font's own
/// table, so each run is decoded with the font selected before it.
Future<List<String>> pdfRuns(pw.Document doc) async {
  final bytes = latin1.decode(await doc.save());
  final fonts = {
    for (final font in doc.document.fonts)
      if (font is PdfTtfFont) font.name: font.unicodeCMap.cmap,
  };
  final ops = RegExp(r'(/F\d+) [\d.]+ Tf|\[<([0-9a-fA-F]*)>\]TJ');
  final runs = <String>[];
  List<int>? cmap;
  for (final m in ops.allMatches(bytes)) {
    if (m.group(1) != null) {
      cmap = fonts[m.group(1)];
      continue;
    }
    final hex = m.group(2)!;
    if (cmap == null || hex.isEmpty) continue;
    final runes = [for (var i = 0; i + 4 <= hex.length; i += 4) cmap[int.parse(hex.substring(i, i + 4), radix: 16)]];
    runs.add(String.fromCharCodes(runes));
  }
  return runs;
}

/// All the runes set in the embedded fonts whose PostScript name contains
/// [family], such as `Arabic`.
Set<int> runesIn(pw.Document doc, String family) => {
  for (final font in doc.document.fonts)
    if (font is PdfTtfFont && font.fontName.contains(family)) ...font.unicodeCMap.cmap.skip(1),
};
