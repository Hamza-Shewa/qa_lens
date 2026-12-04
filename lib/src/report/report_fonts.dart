import 'dart:ui' as ui;

import 'package:flutter/services.dart';

/// The three bundled families, read once and embedded in each report so it
/// looks the same on every machine.
class ReportFonts {
  const ReportFonts(this._files);

  /// File name (`IBMPlexSans-Regular.ttf`) to its bytes.
  final Map<String, ByteData> _files;

  static const sansRegular = 'IBMPlexSans-Regular.ttf';
  static const sansSemiBold = 'IBMPlexSans-SemiBold.ttf';
  static const arabicRegular = 'IBMPlexSansArabic-Regular.ttf';
  static const arabicSemiBold = 'IBMPlexSansArabic-SemiBold.ttf';
  static const monoRegular = 'JetBrainsMono-Regular.ttf';
  static const monoMedium = 'JetBrainsMono-Medium.ttf';

  static const all = [sansRegular, sansSemiBold, arabicRegular, arabicSemiBold, monoRegular, monoMedium];

  ByteData operator [](String file) => _files[file] ?? (throw ArgumentError.value(file, 'file', 'not loaded'));

  /// Reads the fonts from the asset bundle. In a host app they live under
  /// `packages/qa_lens/`; in this package's own tests they do not.
  static Future<ReportFonts> load([AssetBundle? bundle]) async {
    final assets = bundle ?? rootBundle;
    Future<ByteData> read(String file) async {
      try {
        return await assets.load('packages/qa_lens/assets/fonts/$file');
      } on Object {
        return assets.load('assets/fonts/$file');
      }
    }

    final bytes = await Future.wait(all.map(read));
    return ReportFonts({for (var i = 0; i < all.length; i++) all[i]: bytes[i]});
  }
}

/// Scales a screenshot down to [width] pixels so the report stays small.
/// Smaller images are kept as they are.
typedef ImageShrinker = Future<Uint8List> Function(Uint8List png, int width);

Future<Uint8List> shrinkPng(Uint8List png, int width) async {
  final codec = await ui.instantiateImageCodec(png, targetWidth: width, allowUpscaling: false);
  try {
    final frame = await codec.getNextFrame();
    final image = frame.image;
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return data == null ? png : data.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  } finally {
    codec.dispose();
  }
}
