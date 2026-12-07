import 'dart:typed_data';

import '../domain/capture.dart';
import '../domain/capture_repository.dart';
import '../domain/report_parties.dart';

/// Keeps captures in memory only. Used on the web, where there is no file
/// system, and in tests.
class MemoryCaptureRepository implements CaptureRepository {
  final _captures = <String, Capture>{};
  final _screenshots = <String, Uint8List>{};
  ReportParties? _parties;

  @override
  Future<List<Capture>> loadAll() async =>
      _captures.values.toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  @override
  Future<void> save(Capture capture, {Uint8List? screenshotPng}) async {
    _captures[capture.id] = capture;
    if (screenshotPng != null) _screenshots[capture.id] = screenshotPng;
  }

  @override
  Future<Uint8List?> screenshot(String captureId) async => _screenshots[captureId];

  @override
  Future<void> delete(String captureId) async {
    _captures.remove(captureId);
    _screenshots.remove(captureId);
  }

  @override
  Future<void> clear() async {
    _captures.clear();
    _screenshots.clear();
  }

  @override
  Future<ReportParties?> loadReportParties() async => _parties;

  @override
  Future<void> saveReportParties(ReportParties parties) async => _parties = parties;
}
