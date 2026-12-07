import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:qa_lens/src/data/file_capture_repository.dart';
import 'package:qa_lens/src/domain/capture.dart';
import 'package:qa_lens/src/domain/report_parties.dart';

Capture capture(String id, DateTime at, {String? note}) => Capture(
  id: id,
  createdAt: at,
  route: RouteInfo(path: '/$id'),
  environment: const CaptureEnvironment(buildMode: 'debug', layoutChecks: true, networkCapture: true),
  note: note,
);

void main() {
  late Directory dir;
  late FileCaptureRepository repo;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('qa_lens_repo');
    repo = FileCaptureRepository(directory: () async => dir);
  });

  tearDown(() => dir.delete(recursive: true));

  test('saved captures load back newest first', () async {
    await repo.save(capture('a-old', DateTime.utc(2026, 1, 1), note: 'first'));
    await repo.save(capture('b-new', DateTime.utc(2026, 6, 1)));

    final loaded = await repo.loadAll();

    expect(loaded.map((c) => c.id), ['b-new', 'a-old']);
    expect(loaded.last.note, 'first');
  });

  test('a new repository on the same folder sees earlier captures (survives restart)', () async {
    await repo.save(capture('a', DateTime.utc(2026)));
    final reopened = FileCaptureRepository(directory: () async => dir);
    expect((await reopened.loadAll()).single.id, 'a');
  });

  test('the screenshot is stored and read back byte for byte', () async {
    final png = Uint8List.fromList([137, 80, 78, 71, 1, 2, 3]);
    await repo.save(capture('a', DateTime.utc(2026)), screenshotPng: png);

    expect(await repo.screenshot('a'), png);
    expect(await repo.screenshot('missing'), isNull);
  });

  test('delete removes the capture and its screenshot', () async {
    await repo.save(capture('a', DateTime.utc(2026)), screenshotPng: Uint8List(3));
    await repo.save(capture('b', DateTime.utc(2026)));

    await repo.delete('a');

    expect((await repo.loadAll()).map((c) => c.id), ['b']);
    expect(await repo.screenshot('a'), isNull);
  });

  test('clear removes every capture', () async {
    await repo.save(capture('a', DateTime.utc(2026)), screenshotPng: Uint8List(3));
    await repo.save(capture('b', DateTime.utc(2026)));

    await repo.clear();

    expect(await repo.loadAll(), isEmpty);
    expect(dir.listSync().whereType<File>(), isEmpty);
  });

  test('a damaged file is skipped and the others still load', () async {
    await repo.save(capture('good', DateTime.utc(2026)));
    File('${dir.path}/broken.json').writeAsStringSync('{not json');

    expect((await repo.loadAll()).map((c) => c.id), ['good']);
  });

  test('a folder that could not be opened is tried again on the next call, not remembered', () async {
    var attempts = 0;
    final flaky = FileCaptureRepository(
      directory: () async {
        if (attempts++ == 0) throw const FileSystemException('No space left on device');
        return dir;
      },
    );

    await expectLater(flaky.loadAll(), throwsA(isA<FileSystemException>()));
    await flaky.save(capture('a', DateTime.utc(2026)));

    expect((await flaky.loadAll()).single.id, 'a');
    expect(attempts, 2, reason: 'once it opened, the folder is kept');
  });

  test('a folder lookup that throws at once is also tried again', () async {
    var attempts = 0;
    final flaky = FileCaptureRepository(
      directory: () {
        if (attempts++ == 0) throw const FileSystemException('No support folder');
        return Future.value(dir);
      },
    );

    await expectLater(flaky.loadAll(), throwsA(isA<FileSystemException>()));
    expect(await flaky.loadAll(), isEmpty);
  });

  test('a save that fails half way changes neither the capture nor its screenshot', () async {
    await repo.save(capture('a', DateTime.utc(2026), note: 'old'), screenshotPng: Uint8List.fromList([1]));
    // The JSON cannot be written: its temp file's name is taken by a folder.
    Directory('${dir.path}${Platform.pathSeparator}a.json.tmp').createSync();

    await expectLater(
      repo.save(capture('a', DateTime.utc(2026), note: 'new'), screenshotPng: Uint8List.fromList([2])),
      throwsA(isA<FileSystemException>()),
    );

    expect(await repo.screenshot('a'), [1]);
    expect((await repo.loadAll()).single.note, 'old');
    expect(dir.listSync().whereType<File>().where((f) => f.path.endsWith('.tmp')), isEmpty);
  });

  test('no temp files are left behind after a save', () async {
    await repo.save(capture('a', DateTime.utc(2026)), screenshotPng: Uint8List(3));
    expect(dir.listSync().where((f) => f.path.endsWith('.tmp')), isEmpty);
  });

  group('the last report From and To', () {
    const parties = ReportParties(
      from: ReportParty(name: 'Ramzi', department: 'QA'),
      to: ReportParty(name: 'Younes', department: 'Backend'),
    );

    test('are kept across a restart, and are not read as a capture', () async {
      await repo.save(capture('a', DateTime.utc(2026)));
      await repo.saveReportParties(parties);

      final reopened = FileCaptureRepository(directory: () async => dir);

      expect(await reopened.loadReportParties(), parties);
      expect((await reopened.loadAll()).map((c) => c.id), ['a']);
    });

    test('are still there after Clear all', () async {
      await repo.saveReportParties(parties);

      await repo.clear();

      expect(await repo.loadReportParties(), parties);
    });

    test('are null before any report, and when the file is damaged', () async {
      expect(await repo.loadReportParties(), isNull);

      await repo.saveReportParties(parties);
      for (final file in dir.listSync().whereType<File>()) {
        file.writeAsStringSync('{not json');
      }

      expect(await repo.loadReportParties(), isNull);
    });
  });
}
