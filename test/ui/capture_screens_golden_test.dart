import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_standards_ui_test/flutter_standards_ui_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qa_lens/qa_lens.dart';
import 'package:qa_lens/src/data/memory_capture_repository.dart';
import 'package:qa_lens/src/services/route_resolver.dart';
import 'package:qa_lens/src/ui/calls_page.dart';
import 'package:qa_lens/src/ui/capture_detail_page.dart';
import 'package:qa_lens/src/ui/captures_page.dart';
import 'package:qa_lens/src/ui/l10n/qa_strings.dart';
import 'package:qa_lens/src/ui/theme/qa_lens_theme.dart';

final _time = DateTime(2026, 12, 4, 14, 38, 12);

class _UnreadableRepository extends MemoryCaptureRepository {
  @override
  Future<List<Capture>> loadAll() =>
      Future.error(const FileSystemException('Permission denied'));
}

/// Storage that is still being read.
class _SlowRepository extends MemoryCaptureRepository {
  @override
  Future<List<Capture>> loadAll() => Completer<List<Capture>>().future;
}

CapturedCall _call(int id, {int? status = 200, Duration? duration}) =>
    CapturedCall(
      id: id,
      method: 'GET',
      uri: Uri.parse('https://qa.example.com/api/ads/$id'),
      startedAt: _time,
      duration: duration,
      statusCode: status,
    );

final _answered = _call(1, duration: const Duration(milliseconds: 120));
final _failed = _call(
  2,
  status: 500,
  duration: const Duration(milliseconds: 340),
);
final _waiting = _call(3, status: null);

Capture _capture({List<CapturedCall> calls = const [], String? note}) =>
    Capture(
      id: 'a',
      createdAt: _time,
      route: const RouteInfo(path: '/home/ads/ad', location: '/ads/7?tab=info'),
      environment: const CaptureEnvironment(
        buildMode: 'debug',
        layoutChecks: true,
        networkCapture: true,
      ),
      calls: calls,
      note: note,
    );

/// A plain blue picture that stands for the screenshot of an app.
Future<Uint8List> _screenshot(WidgetTester tester) async {
  final png = await tester.runAsync(() async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawColor(const Color(0xFF2F6FDE), BlendMode.src);
    final picture = recorder.endRecording();
    final image = await picture.toImage(88, 156);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    picture.dispose();
    return data!.buffer.asUint8List();
  });
  return png!;
}

Future<void> _show(WidgetTester tester, Locale locale, Widget home) =>
    tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: QaLensTheme.of(Brightness.light),
        locale: locale,
        supportedLocales: const [Locale('en'), Locale('ar')],
        localizationsDelegates: const [
          QaStrings.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: home,
      ),
    );

Future<void> _showList(
  WidgetTester tester,
  Locale locale,
  MemoryCaptureRepository repository, {
  bool waitForLoad = true,
}) async {
  final controller = QaLensController(
    repository: repository,
    config: const QaLensConfig(),
    route: () => RouteSnapshot.empty,
  );
  addTearDown(controller.dispose);
  final loading = controller.load();
  if (waitForLoad) await loading;
  await _show(tester, locale, CapturesPage(controller: controller));
}

Future<void> _showDetail(
  WidgetTester tester,
  Locale locale,
  Capture capture, {
  Future<Uint8List?>? screenshot,
}) => _show(
  tester,
  locale,
  CaptureDetailPage(
    capture: capture,
    screenshot: screenshot ?? Future.value(),
    onEdit: () {},
  ),
);

Future<void> _showCall(WidgetTester tester, Locale locale, CapturedCall call) =>
    _show(
      tester,
      locale,
      Scaffold(
        body: SafeArea(child: CallTile(index: 0, call: call, redacted: true)),
      ),
    );

void main() {
  // Only switched off. Switched on it wraps FlutterError.onError, which
  // testScreen does not allow; qa_lens_test.dart covers that.
  testScreen(
    QaLens,
    states: {
      ScreenState.data: (tester, locale) => _show(
        tester,
        locale,
        QaLens(
          enabled: false,
          child: const Scaffold(body: Center(child: Text('App'))),
        ),
      ),
    },
    impossible: {
      ScreenState.loading: 'It shows the app it wraps and loads nothing.',
      ScreenState.empty: 'It always has an app to show.',
      ScreenState.error: 'Switched off, it has no errors of its own.',
    },
  );

  testScreen(
    CapturesPage,
    states: {
      ScreenState.loading: (tester, locale) =>
          _showList(tester, locale, _SlowRepository(), waitForLoad: false),
      ScreenState.data: (tester, locale) async {
        final repository = MemoryCaptureRepository();
        await repository.save(
          _capture(calls: [_answered, _failed], note: 'Price shows 0'),
        );
        await _showList(tester, locale, repository);
      },
      ScreenState.empty: (tester, locale) =>
          _showList(tester, locale, MemoryCaptureRepository()),
      ScreenState.error: (tester, locale) =>
          _showList(tester, locale, _UnreadableRepository()),
    },
  );

  testScreen(
    CaptureDetailPage,
    states: {
      ScreenState.loading: (tester, locale) => _showDetail(
        tester,
        locale,
        _capture(calls: [_answered], note: 'Price shows 0'),
        screenshot: Completer<Uint8List?>().future,
      ),
      ScreenState.data: (tester, locale) async => _showDetail(
        tester,
        locale,
        _capture(calls: [_answered], note: 'Price shows 0'),
        screenshot: Future.value(await _screenshot(tester)),
      ),
      ScreenState.empty: (tester, locale) =>
          _showDetail(tester, locale, _capture()),
      ScreenState.error: (tester, locale) =>
          _showDetail(tester, locale, _capture(calls: [_failed])),
    },
  );

  Future<void> showCalls(
    WidgetTester tester,
    Locale locale,
    List<CapturedCall> calls,
  ) => _show(tester, locale, CallsPage(calls: calls, redacted: true));

  testScreen(
    CallsPage,
    states: {
      ScreenState.loading: (tester, locale) =>
          showCalls(tester, locale, [_waiting]),
      ScreenState.data: (tester, locale) =>
          showCalls(tester, locale, [_answered, _call(4)]),
      ScreenState.empty: (tester, locale) => showCalls(tester, locale, []),
      ScreenState.error: (tester, locale) =>
          showCalls(tester, locale, [_answered, _failed]),
    },
  );

  testScreen(
    CallTile,
    states: {
      ScreenState.loading: (tester, locale) =>
          _showCall(tester, locale, _waiting),
      ScreenState.data: (tester, locale) =>
          _showCall(tester, locale, _answered),
      ScreenState.error: (tester, locale) => _showCall(tester, locale, _failed),
    },
    impossible: {ScreenState.empty: 'A tile always has its call.'},
  );
}
