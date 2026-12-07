import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:tidy_log/tidy_log.dart';

import '../domain/capture.dart';
import '../domain/capture_repository.dart';
import '../domain/report_parties.dart';

/// Saves each capture as `<id>.json` plus `<id>.png` in one folder, so a
/// crash right after a capture loses nothing.
class FileCaptureRepository implements CaptureRepository {
  /// [directory] is resolved on first use. The default is a `qa_lens` folder
  /// in the app's support directory.
  FileCaptureRepository({Future<Directory> Function()? directory}) : _resolveDirectory = directory ?? _defaultDirectory;

  final Future<Directory> Function() _resolveDirectory;
  Future<Directory>? _directory;

  static Future<Directory> _defaultDirectory() async =>
      Directory('${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}qa_lens');

  /// The folder, opened once. A failure (no support folder yet, disk full)
  /// is not kept: the next call tries again.
  Future<Directory> get _dir => _directory ??= _open().catchError((Object error, StackTrace stack) {
    // Runs after the future is stored, even when the lookup throws at once.
    _directory = null;
    Error.throwWithStackTrace(error, stack);
  });

  Future<Directory> _open() async {
    final dir = await _resolveDirectory();
    await dir.create(recursive: true);
    return dir;
  }

  File _json(Directory dir, String id) => File('${dir.path}${Platform.pathSeparator}$id.json');
  File _png(Directory dir, String id) => File('${dir.path}${Platform.pathSeparator}$id.png');

  @override
  Future<List<Capture>> loadAll() async {
    final dir = await _dir;
    final captures = <Capture>[];
    await for (final entity in dir.list()) {
      if (entity is! File || !entity.path.endsWith('.json')) continue;
      try {
        final json = jsonDecode(await entity.readAsString());
        if (json is Map) captures.add(Capture.fromJson(json.cast<String, Object?>()));
      } on Object catch (error) {
        // One damaged file must not hide every other capture.
        TidyLog.w('Skipped unreadable capture ${entity.uri.pathSegments.last}', tag: 'qa_lens', error: error);
      }
    }
    captures.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return captures;
  }

  @override
  Future<void> save(Capture capture, {Uint8List? screenshotPng}) async {
    final dir = await _dir;
    final png = _png(dir, capture.id);
    final json = _json(dir, capture.id);
    final pngTemp = screenshotPng == null ? null : _temp(png);
    final jsonTemp = _temp(json);
    // Both are written in full before either replaces what was saved, so a
    // save that fails (disk full) changes nothing.
    try {
      if (screenshotPng != null) await pngTemp!.writeAsBytes(screenshotPng, flush: true);
      await jsonTemp.writeAsBytes(utf8.encode(jsonEncode(capture.toJson())), flush: true);
    } on Object {
      for (final temp in [?pngTemp, jsonTemp]) {
        await _discard(temp);
      }
      rethrow;
    }
    // The JSON goes last: a capture is only listed once its screenshot is in
    // place.
    await pngTemp?.rename(png.path);
    await jsonTemp.rename(json.path);
  }

  @override
  Future<Uint8List?> screenshot(String captureId) async {
    final file = _png(await _dir, captureId);
    return await file.exists() ? file.readAsBytes() : null;
  }

  @override
  Future<void> delete(String captureId) async {
    final dir = await _dir;
    for (final file in [_json(dir, captureId), _png(dir, captureId)]) {
      if (await file.exists()) await file.delete();
    }
  }

  @override
  Future<void> clear() async {
    final dir = await _dir;
    await for (final entity in dir.list()) {
      if (entity is File && (entity.path.endsWith('.json') || entity.path.endsWith('.png'))) {
        await entity.delete();
      }
    }
  }

  /// Not `.json`: [loadAll] would try to read it as a capture, and [clear]
  /// would remove it.
  File _parties(Directory dir) => File('${dir.path}${Platform.pathSeparator}report-parties.settings');

  @override
  Future<ReportParties?> loadReportParties() async {
    final file = _parties(await _dir);
    if (!await file.exists()) return null;
    try {
      return ReportParties.fromJson(jsonDecode(await file.readAsString()));
    } on FormatException catch (error) {
      TidyLog.w('Ignored the damaged report From and To', tag: 'qa_lens', error: error);
      return null;
    }
  }

  @override
  Future<void> saveReportParties(ReportParties parties) async {
    final file = _parties(await _dir);
    final temp = _temp(file);
    try {
      await temp.writeAsString(jsonEncode(parties.toJson()), flush: true);
      await temp.rename(file.path);
    } on Object {
      await _discard(temp);
      rethrow;
    }
  }

  static File _temp(File target) => File('${target.path}.tmp');

  static Future<void> _discard(File temp) async {
    try {
      if (await temp.exists()) await temp.delete();
    } on FileSystemException catch (error) {
      // The save has already failed; that is the error worth reporting.
      TidyLog.w('Could not remove ${temp.uri.pathSegments.last}', tag: 'qa_lens', error: error);
    }
  }
}
