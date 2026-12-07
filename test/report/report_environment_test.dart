import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:qa_lens/src/domain/capture.dart';
import 'package:qa_lens/src/qa_lens_config.dart';
import 'package:qa_lens/src/report/report_environment.dart';

Capture capture({bool redacted = true}) => Capture(
  id: 'c',
  createdAt: DateTime(2026, 12, 4),
  route: const RouteInfo(path: '/'),
  environment: CaptureEnvironment(buildMode: 'debug', layoutChecks: true, networkCapture: true, redacted: redacted),
);

void main() {
  final now = DateTime(2026, 12, 4, 14, 40);

  test('the cover joins version and build, and OS and model', () {
    final info = reportInfo(
      appName: 'Masrfi Plus',
      version: '2.4.1',
      buildNumber: '118',
      device: (os: 'Android 14', model: 'Pixel 7'),
      config: const QaLensConfig(),
      captures: [capture()],
      generatedAt: now,
      tester: '  qa-02 ',
    );

    expect(info.version, '2.4.1 (118)');
    expect(info.platform, 'Android 14 · Pixel 7');
    expect(info.tester, 'qa-02');
    expect(info.qaLensVersion, qaLensVersion);
    expect(info.redacted, isTrue);
  });

  test('the version in report footers is the one in pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final version = RegExp(r'^version:\s*(\S+)', multiLine: true).firstMatch(pubspec)?.group(1);

    expect(version, isNotNull);
    expect(qaLensVersion, version);
  });

  test('missing values read as a dash, and a blank tester is left out', () {
    final info = reportInfo(
      appName: null,
      version: null,
      buildNumber: null,
      device: (os: null, model: null),
      config: const QaLensConfig(),
      captures: const [],
      generatedAt: now,
      tester: ' ',
    );

    expect(info.appName, 'App');
    expect(info.version, '—');
    expect(info.platform, '—');
    expect(info.tester, isNull);
  });

  test('redaction reads "on" only when every capture was masked', () {
    bool redactedFor(List<Capture> captures, {bool redact = true}) => reportInfo(
      appName: 'A',
      version: '1',
      buildNumber: '1',
      device: (os: null, model: null),
      config: QaLensConfig(redact: redact),
      captures: captures,
      generatedAt: now,
    ).redacted;

    expect(redactedFor([capture(), capture(redacted: false)]), isFalse);
    expect(
      redactedFor([capture(), capture()], redact: false),
      isTrue,
      reason: 'what was saved counts, not the flag now',
    );
    expect(redactedFor(const [], redact: false), isFalse);
  });

  test('a plugin that is not there leaves its part unknown instead of failing', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    PackageInfo.setMockInitialValues(
      appName: 'Masrfi Plus',
      packageName: 'ly.masrfi',
      version: '2.4.1',
      buildNumber: '118',
      buildSignature: '',
    );

    // No device_info_plus platform channel exists in a unit test.
    final info = await collectReportInfo(config: const QaLensConfig(), captures: [capture()], now: now);

    expect(info.appName, 'Masrfi Plus');
    expect(info.version, '2.4.1 (118)');
    expect(info.generatedAt, now);
  });
}
