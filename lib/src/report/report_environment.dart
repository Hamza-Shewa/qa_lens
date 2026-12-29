import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:tidy_log/tidy_log.dart';

import '../domain/capture.dart';
import '../qa_lens_config.dart';
import 'report_data.dart';

/// The qa_lens version printed in report footers.
const qaLensVersion = '0.6.1';

/// The device as the report names it: OS and model, each optional.
typedef DeviceName = ({String? os, String? model});

/// Reads the app's name and version and the device's OS and model for the
/// report cover. A plugin that fails leaves its part as "unknown" rather
/// than stopping the report.
Future<ReportInfo> collectReportInfo({
  required QaLensConfig config,
  required Iterable<Capture> captures,
  DateTime? now,
}) async {
  PackageInfo? package;
  DeviceName device = (os: null, model: null);
  try {
    package = await PackageInfo.fromPlatform();
  } on Object catch (error, stack) {
    TidyLog.w(
      'Could not read the app version for the report',
      tag: 'qa_lens',
      error: error,
      stackTrace: stack,
    );
  }
  try {
    device = deviceName(await DeviceInfoPlugin().deviceInfo);
  } on Object catch (error, stack) {
    TidyLog.w(
      'Could not read the device for the report',
      tag: 'qa_lens',
      error: error,
      stackTrace: stack,
    );
  }
  return reportInfo(
    appName: package?.appName,
    version: package?.version,
    buildNumber: package?.buildNumber,
    device: device,
    config: config,
    captures: captures,
    generatedAt: now ?? DateTime.now(),
  );
}

/// Puts the plugin values together the way the cover shows them.
ReportInfo reportInfo({
  required String? appName,
  required String? version,
  required String? buildNumber,
  required DeviceName device,
  required QaLensConfig config,
  required Iterable<Capture> captures,
  required DateTime generatedAt,
}) {
  String? text(String? s) => s == null || s.trim().isEmpty ? null : s.trim();
  final v = text(version);
  final build = text(buildNumber);
  return ReportInfo(
    appName: text(appName) ?? 'App',
    version: v == null
        ? '—'
        : (build == null || build == v ? v : '$v ($build)'),
    buildMode: CaptureEnvironment.current().buildMode,
    platform: [
      device.os,
      device.model,
    ].whereType<String>().join(' · ').ifEmpty('—'),
    deviceModel: device.model,
    osVersion: device.os,
    generatedAt: generatedAt,
    qaLensVersion: qaLensVersion,
    // Captures keep whether they were masked: the cover may only say "on"
    // when every one of them was.
    redacted:
        captures.every((c) => c.environment.redacted) &&
        (captures.isNotEmpty || config.redact),
    duplicateWindow: config.duplicateWindow,
  );
}

/// The OS and the model, without names a person gave the device.
@visibleForTesting
DeviceName deviceName(BaseDeviceInfo info) => switch (info) {
  AndroidDeviceInfo i => (
    os: 'Android ${i.version.release}',
    model: _model(i.manufacturer, i.model),
  ),
  IosDeviceInfo i => (
    os: '${i.systemName} ${i.systemVersion}',
    model: i.modelName.isEmpty ? i.model : i.modelName,
  ),
  MacOsDeviceInfo i => (
    os: 'macOS ${i.osRelease}',
    model: i.modelName.isEmpty ? i.model : i.modelName,
  ),
  WindowsDeviceInfo i => (
    os: '${i.productName} ${i.displayVersion}'.trim(),
    model: null,
  ),
  LinuxDeviceInfo i => (os: i.prettyName, model: null),
  WebBrowserInfo i => (os: i.platform, model: i.browserName.name),
  _ => (os: null, model: null),
};

/// `Google Pixel 7` reads as `Pixel 7`; `samsung SM-S918B` keeps the maker.
String _model(String manufacturer, String model) {
  if (manufacturer.isEmpty) return model;
  if (model.toLowerCase().startsWith(manufacturer.toLowerCase())) return model;
  if (manufacturer.toLowerCase() == 'google') return model;
  return '${manufacturer[0].toUpperCase()}${manufacturer.substring(1)} $model';
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}
