import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Rect, TextDirection;

import 'package:flutter_test/flutter_test.dart';
import 'package:qa_lens/src/data/memory_capture_repository.dart';
import 'package:qa_lens/src/domain/capture.dart';
import 'package:qa_lens/src/qa_lens_config.dart';
import 'package:qa_lens/src/qa_lens_controller.dart';
import 'package:qa_lens/src/report/report_data.dart';
import 'package:qa_lens/src/report/report_fonts.dart';
import 'package:qa_lens/src/report/report_service.dart';
import 'package:qa_lens/src/services/route_resolver.dart';
import 'package:qa_lens/src/ui/l10n/qa_strings.dart';

ReportInfo info({String app = 'Masrfi Plus'}) => ReportInfo(
  appName: app,
  version: '2.4.1 (118)',
  buildMode: 'profile',
  platform: 'Android 14 · Pixel 7',
  generatedAt: DateTime(2026, 12, 4, 14, 40),
  qaLensVersion: '0.1.0',
  redacted: true,
  duplicateWindow: const Duration(seconds: 1),
);

CaptureDraft draft(String id, DateTime at, {Uint8List? png}) => CaptureDraft(
  id: id,
  createdAt: at,
  route: RouteInfo(path: '/$id'),
  environment: const CaptureEnvironment(buildMode: 'debug', layoutChecks: true, networkCapture: true),
  screenshotPng: png,
);

class FakeSharer implements ReportSharer {
  final shared = <({ReportFile file, String? subject, Rect? origin})>[];

  @override
  Future<void> share(ReportFile file, {String? subject, Rect? origin}) async =>
      shared.add((file: file, subject: subject, origin: origin));
}

void main() {
  late QaLensController controller;
  late FakeSharer sharer;
  late List<ReportJob> jobs;
  late List<Uint8List> pdfPrepared;
  late List<Uint8List> htmlPrepared;
  Object? buildError;
  Object? prepareError;

  final png = Uint8List.fromList([1, 2, 3]);
  final shrunk = Uint8List.fromList([4]);
  final jpeg = (bytes: Uint8List.fromList([5]), mime: 'image/jpeg', width: 450, height: 975);

  ReportService service() => ReportService(
    controller: controller,
    sharer: sharer,
    fonts: () async => const ReportFonts({}),
    info: (_) async => info(),
    preparePdf: (p) async {
      pdfPrepared.add(p);
      if (prepareError case final error?) throw error;
      return shrunk;
    },
    prepareHtml: (p) async {
      htmlPrepared.add(p);
      if (prepareError case final error?) throw error;
      return jpeg;
    },
    buildPdf: (job) async {
      jobs.add(job);
      if (buildError case final error?) throw error;
      return Uint8List.fromList([0x25, 0x50, 0x44, 0x46]);
    },
    buildHtml: (job) async {
      jobs.add(job);
      if (buildError case final error?) throw error;
      return Uint8List.fromList([0x3C]);
    },
  );

  setUp(() async {
    controller = QaLensController(
      repository: MemoryCaptureRepository(),
      config: const QaLensConfig(),
      route: () => RouteSnapshot.empty,
    );
    await controller.load();
    await controller.save(draft('older', DateTime(2026, 12, 4, 14), png: png));
    await controller.save(draft('newer', DateTime(2026, 12, 4, 15)));
    sharer = FakeSharer();
    jobs = [];
    pdfPrepared = [];
    htmlPrepared = [];
    buildError = null;
    prepareError = null;
    ReportService.lastFormat = null;
  });

  test('a PDF gets shrunk screenshots, the fonts, and progress per capture', () async {
    final progress = <(int, int)>[];
    final file = await service().build(
      ReportFormat.pdf,
      const QaStringsEn(),
      onProgress: (d, t) => progress.add((d, t)),
    );

    expect(progress, [(0, 2), (1, 2), (2, 2)]);
    expect(pdfPrepared, [png], reason: 'only the capture with a screenshot');
    expect(htmlPrepared, isEmpty);
    final job = jobs.single;
    expect(job.fonts, isNotNull);
    expect([for (final e in job.entries) e.capture.id], ['newer', 'older']);
    expect(job.entries[0].screenshotPng, isNull);
    expect(job.entries[1].screenshotPng, shrunk);
    expect(job.entries[1].image, isNull);
    expect(file.fileName, 'qa-report-masrfi-plus-20261204-1440.pdf');
    expect(file.mimeType, 'application/pdf');
    expect(file.bytes, [0x25, 0x50, 0x44, 0x46]);
  });

  test('an HTML report gets JPEG screenshots and no fonts', () async {
    final file = await service().build(ReportFormat.html, const QaStringsEn());

    expect(htmlPrepared, [png]);
    expect(pdfPrepared, isEmpty);
    final job = jobs.single;
    expect(job.fonts, isNull);
    expect(job.entries[1].image, jpeg);
    expect(job.entries[1].screenshotPng, isNull);
    expect(file.fileName, 'qa-report-masrfi-plus-20261204-1440.html');
    expect(file.mimeType, 'text/html');
  });

  for (final format in ReportFormat.values) {
    test('a screenshot that cannot be read leaves a ${format.name} report without it, not without a report', () async {
      prepareError = const FormatException('Invalid image data');

      await service().build(format, const QaStringsEn());

      final job = jobs.single;
      expect(job.entries, hasLength(2));
      expect(job.entries.map((e) => (e.screenshotPng, e.image)), everyElement((null, null)));
    });
  }

  test('share hands the file to the share sheet and remembers the format', () async {
    const origin = Rect.fromLTWH(10, 20, 300, 48);
    final failure = await service().share(ReportFormat.html, const QaStringsEn(), origin: origin);

    expect(failure, isNull);
    final shared = sharer.shared.single;
    expect(shared.file.mimeType, 'text/html');
    expect(shared.subject, 'QA report · qa-report-masrfi-plus-20261204-1440.html');
    expect(shared.origin, origin);
    expect(ReportService.lastFormat, ReportFormat.html);
  });

  test('a full disk is told apart from other failures, and nothing is shared', () async {
    buildError = const FileSystemException('Cannot write', '/tmp/r.pdf', OSError('No space left on device', 28));
    expect(await service().share(ReportFormat.pdf, const QaStringsEn()), ReportFailure.storage);

    buildError = StateError('layout failed');
    expect(await service().share(ReportFormat.pdf, const QaStringsEn()), ReportFailure.other);

    expect(sharer.shared, isEmpty);
    expect(ReportService.lastFormat, ReportFormat.pdf, reason: 'kept even when it failed, so a retry offers it');
  });

  group('the default builders, in a background isolate', () {
    // A real 1×1 PNG, so the default screenshot steps run too.
    final realPng = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
    );

    setUp(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      controller = QaLensController(
        repository: MemoryCaptureRepository(),
        config: const QaLensConfig(),
        route: () => RouteSnapshot.empty,
      );
      await controller.load();
      await controller.save(draft('ads', DateTime(2026, 12, 4, 14), png: realPng));
      await controller.save(draft('login', DateTime(2026, 12, 4, 15)));
    });

    // Only the platform lookups are replaced; fonts, screenshots and both
    // builders are the ones an app gets.
    ReportService real() => ReportService(controller: controller, sharer: sharer, info: (_) async => info());

    for (final strings in const [QaStringsEn(), QaStringsAr()]) {
      final lang = strings.direction == TextDirection.rtl ? 'ar' : 'en';

      test('PDF, $lang', () async {
        final file = await real().build(ReportFormat.pdf, strings);

        expect(latin1.decode(file.bytes.sublist(0, 5)), '%PDF-');
        expect(latin1.decode(file.bytes.sublist(file.bytes.length - 6)).trim(), '%%EOF');
        expect(latin1.decode(file.bytes), contains('/FontFile2'), reason: 'the fonts are embedded');
      });

      test('HTML, $lang', () async {
        final page = utf8.decode((await real().build(ReportFormat.html, strings)).bytes);

        expect(page, startsWith('<!DOCTYPE html>\n<html lang="$lang"'));
        expect(page, contains('/ads'));
        expect(page, contains('/login'));
        expect(page, contains('data:image/jpeg;base64,'), reason: 'the screenshot went through the JPEG step');
      });
    }
  });

  test('failureOf reads out-of-space errors on every platform', () {
    expect(
      failureOf('FileSystemException: Write failed (OS Error: No space left on device, errno = 28)'),
      ReportFailure.storage,
    );
    expect(failureOf('OS Error: There is not enough space on the disk., errno = 112'), ReportFailure.storage);
    expect(
      failureOf('OS Error: لا توجد مساحة كافية على القرص., errno = 112'),
      ReportFailure.storage,
      reason: 'Windows in another language',
    );
    expect(failureOf('ENOSPC'), ReportFailure.storage);
    expect(failureOf('OS Error: something, errno = 1120'), ReportFailure.other);
    expect(failureOf(StateError('x')), ReportFailure.other);
  });

  test('file names are safe and fall back without an app name', () {
    expect(reportFileName(info(app: 'Masrfi+ (QA)'), ReportFormat.pdf), 'qa-report-masrfi-qa-20261204-1440.pdf');
    expect(reportFileName(info(app: 'مصرفي'), ReportFormat.html), 'qa-report-20261204-1440.html');
  });
}
