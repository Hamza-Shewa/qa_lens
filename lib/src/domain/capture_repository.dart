import 'dart:typed_data';

import 'capture.dart';
import 'report_parties.dart';

/// Keeps captures between app runs.
abstract interface class CaptureRepository {
  /// All saved captures, newest first. Files that cannot be read are skipped.
  Future<List<Capture>> loadAll();

  /// Saves [capture] and, when given, its screenshot as PNG bytes.
  Future<void> save(Capture capture, {Uint8List? screenshotPng});

  /// The PNG saved with [captureId], or null when there is none.
  Future<Uint8List?> screenshot(String captureId);

  Future<void> delete(String captureId);

  /// Removes every capture. The last report's From and To stay.
  Future<void> clear();

  /// The From and To of the last report, to fill in next time; null before
  /// the first report, or when they cannot be read.
  Future<ReportParties?> loadReportParties();

  Future<void> saveReportParties(ReportParties parties);
}
