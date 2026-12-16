import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show FlutterExceptionHandler, kDebugMode;
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qa_lens/qa_lens.dart';
import 'package:qa_lens/src/data/memory_capture_repository.dart';
import 'package:qa_lens/src/network/qa_http_overrides.dart';
import 'package:qa_lens/src/platform/platform.dart' show uninstallNetworkCapture;
import 'package:qa_lens/src/ui/floating_button.dart';

const red = Color(0xFFFF0000);
final camera = find.byIcon(Icons.photo_camera_outlined);

class _Ads extends StatelessWidget {
  const _Ads();

  @override
  Widget build(BuildContext context) => const Scaffold(body: Center(child: Text('Ads page')));
}

void main() {
  late MemoryCaptureRepository repository;
  late GlobalKey<NavigatorState> appNavigator;

  setUp(() {
    repository = MemoryCaptureRepository();
    appNavigator = GlobalKey<NavigatorState>();
    FabDock.session = const FabDock();
  });

  Widget app({bool enabled = true, Locale locale = const Locale('en'), Widget? home, bool redact = true}) => QaLens(
    enabled: enabled,
    locale: locale,
    repository: repository,
    redact: redact,
    child: MaterialApp(
      navigatorKey: appNavigator,
      home: home ?? const Scaffold(body: Center(child: Text('Home page'))),
      routes: {'/ads': (_) => const _Ads()},
    ),
  );

  /// Taps the button and lets the real screenshot finish.
  Future<void> capture(WidgetTester tester) async {
    await tester.tap(camera);
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pumpAndSettle();
  }

  Future<void> unmount(WidgetTester tester) => tester.pumpWidget(const SizedBox());

  testWidgets('disabled: the app is built as it is and nothing is installed', (tester) async {
    final onError = FlutterError.onError;
    late QaLensController controller;
    await tester.pumpWidget(
      app(
        enabled: false,
        home: Builder(
          builder: (context) {
            controller = QaLens.of(context);
            return const Text('Home page');
          },
        ),
      ),
    );

    expect(find.text('Home page'), findsOneWidget);
    expect(find.byType(QaFloatingButton), findsNothing);
    expect(FlutterError.onError, same(onError));
    expect(HttpOverrides.current, isNot(isA<QaHttpOverrides>()));
    expect(controller.enabled, isFalse);
  });

  testWidgets('enabled: the button shows, capture is installed, and all is undone on unmount', (tester) async {
    final onError = FlutterError.onError;
    await tester.pumpWidget(app());

    expect(camera, findsOneWidget);
    expect(HttpOverrides.current, isA<QaHttpOverrides>());
    expect(FlutterError.onError, isNot(same(onError)));

    await unmount(tester);
    expect(FlutterError.onError, same(onError));
    expect(HttpOverrides.current, isNot(isA<QaHttpOverrides>()));
  });

  group('QaLens.install', () {
    tearDown(uninstallNetworkCapture);

    test('enabled: wraps HTTP clients made before runApp', () {
      QaLens.install(enabled: true);
      expect(HttpOverrides.current, isA<QaHttpOverrides>());
    });

    test('enabled: false, as in a production build, installs nothing', () {
      final before = HttpOverrides.current;
      QaLens.install(enabled: false);
      expect(HttpOverrides.current, same(before));
      expect(HttpOverrides.current, isNot(isA<QaHttpOverrides>()));
    });

    test('defaults to debug builds, like QaLens', () {
      QaLens.install();
      expect(HttpOverrides.current is QaHttpOverrides, kDebugMode);
    });
  });

  testWidgets('taps away from the button reach the app', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      app(
        home: Scaffold(
          body: Center(
            child: TextButton(onPressed: () => taps++, child: const Text('Buy')),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Buy'));
    expect(taps, 1);
    await unmount(tester);
  });

  testWidgets('the screenshot holds the app but never the button', (tester) async {
    await tester.pumpWidget(app(home: const ColoredBox(color: red)));
    final fabCenter = tester.getCenter(camera);

    await capture(tester);
    await tester.tap(find.text('Save capture'));
    await tester.pumpAndSettle();

    final saved = (await repository.loadAll()).single;
    final png = (await repository.screenshot(saved.id))!;
    final pixel = await tester.runAsync(() async {
      final frame = await (await ui.instantiateImageCodec(png)).getNextFrame();
      final image = frame.image;
      final ratio = image.width / tester.view.physicalSize.width * tester.view.devicePixelRatio;
      final bytes = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      final x = (fabCenter.dx * ratio).round();
      final y = (fabCenter.dy * ratio).round();
      final i = (y * image.width + x) * 4;
      return [bytes.getUint8(i), bytes.getUint8(i + 1), bytes.getUint8(i + 2)];
    });
    expect(pixel, [255, 0, 0], reason: 'the pixel under the button is the app, not the button');
    await unmount(tester);
  });

  testWidgets('capture: the sheet shows the route, blocker is off, and save keeps the note', (tester) async {
    await tester.pumpWidget(app());
    appNavigator.currentState!.pushNamed('/ads');
    await tester.pumpAndSettle();

    await capture(tester);

    expect(find.text('New capture'), findsOneWidget);
    expect(find.text('/ads'), findsOneWidget);
    expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);

    await tester.enterText(find.byType(TextField).first, 'Price shows 0');
    await tester.tap(find.text('Save capture'));
    await tester.pumpAndSettle();

    final saved = (await repository.loadAll()).single;
    expect(saved.note, 'Price shows 0');
    expect(saved.blocker, isFalse);
    expect(saved.route.path, '/ads');
    expect(find.text('New capture'), findsNothing);
    expect(find.text('Capture saved'), findsOneWidget);
    expect(find.bySemanticsLabel('Open captures. 1 capture.'), findsOneWidget, reason: 'the list button counts them');
    await unmount(tester);
  });

  testWidgets('the whole blocker row turns the blocker on', (tester) async {
    await tester.pumpWidget(app());
    await capture(tester);

    await tester.ensureVisible(find.text('Must be fixed before release'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Must be fixed before release'));
    await tester.pump();
    expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);

    await tester.tap(find.text('Save capture'));
    await tester.pumpAndSettle();
    expect((await repository.loadAll()).single.blocker, isTrue);
    await unmount(tester);
  });

  testWidgets('leaving with a typed note asks first; without one it does not', (tester) async {
    await tester.pumpWidget(app());
    await capture(tester);
    await tester.enterText(find.byType(TextField).first, 'half a note');

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Discard this capture?'), findsOneWidget);
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(find.text('New capture'), findsOneWidget);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Discard'));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Discard')));
    await tester.pumpAndSettle();
    expect(find.text('New capture'), findsNothing);
    expect(await repository.loadAll(), isEmpty);

    await capture(tester);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Discard this capture?'), findsNothing);
    expect(find.text('New capture'), findsNothing);
    await unmount(tester);
  });

  testWidgets("the back button closes qa_lens's sheet first, then the app's page", (tester) async {
    await tester.pumpWidget(app());
    appNavigator.currentState!.pushNamed('/ads');
    await tester.pumpAndSettle();
    await capture(tester);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('New capture'), findsNothing);
    expect(find.text('Ads page'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Home page'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('with a qa_lens page open, Android sends back to Flutter even when the app is at its root', (
    tester,
  ) async {
    // With predictive back (Android 16+), Android only sends back to Flutter
    // after Flutter says it handles it. The app's MaterialApp says "no" on
    // its root screen, which closed the whole app instead of the list.
    final handlesBack = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemNavigator.setFrameworkHandlesBack') handlesBack.add(call.arguments);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(handlesBack.lastOrNull, isNot(isTrue), reason: 'the app alone, on its root screen');

    await tester.longPress(camera);
    await tester.pumpAndSettle();

    expect(handlesBack.last, isTrue);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('No captures yet'), findsNothing);
    expect(find.text('Home page'), findsOneWidget);
    await unmount(tester);
  });

  /// An Android predictive back swipe, sent the way the engine sends it.
  Future<void> swipeBack(WidgetTester tester, {bool commit = true, void Function()? during}) async {
    Future<void> send(MethodCall call) => tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      SystemChannels.backGesture.name,
      const StandardMethodCodec().encodeMethodCall(call),
      (_) {},
    );
    await send(
      const MethodCall('startBackGesture', {
        'touchOffset': [5.0, 300.0],
        'progress': 0.0,
        'swipeEdge': 0,
      }),
    );
    await tester.pump();
    await send(
      const MethodCall('updateBackGestureProgress', {
        'touchOffset': [120.0, 300.0],
        'progress': 0.4,
        'swipeEdge': 0,
      }),
    );
    await tester.pump();
    during?.call();
    await send(MethodCall(commit ? 'commitBackGesture' : 'cancelBackGesture'));
    await tester.pumpAndSettle();
  }

  testWidgets("a back swipe closes qa_lens's sheet and leaves the app's page alone", (tester) async {
    await tester.pumpWidget(app());
    appNavigator.currentState!.pushNamed('/ads');
    await tester.pumpAndSettle();
    await capture(tester);

    await swipeBack(tester);
    expect(find.text('New capture'), findsNothing);
    expect(find.text('Ads page'), findsOneWidget);
    expect(appNavigator.currentState!.canPop(), isTrue, reason: "the app's page was not popped");

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Home page'), findsOneWidget, reason: 'with qa_lens closed, the back button is the app’s again');
    await unmount(tester);
  });

  testWidgets("a back swipe closes qa_lens's captures list and leaves the app's page alone", (tester) async {
    await tester.pumpWidget(app());
    appNavigator.currentState!.pushNamed('/ads');
    await tester.pumpAndSettle();
    await tester.longPress(camera);
    await tester.pumpAndSettle();
    expect(find.text('No captures yet'), findsOneWidget);

    await swipeBack(
      tester,
      during: () => expect(
        Navigator.of(tester.element(find.text('No captures yet'))).userGestureInProgress,
        isFalse,
        reason: 'only QaLens handles the swipe; the page transition does not pop the list a second time',
      ),
    );
    expect(find.text('No captures yet'), findsNothing);
    expect(find.text('Ads page'), findsOneWidget);
    expect(appNavigator.currentState!.canPop(), isTrue, reason: "the app's page was not popped");

    await swipeBack(tester);
    expect(find.text('Home page'), findsOneWidget, reason: 'with qa_lens closed, the swipe is the app’s again');
    await unmount(tester);
  });

  testWidgets('a back swipe on a sheet with a typed note asks first, and a cancelled swipe changes nothing', (
    tester,
  ) async {
    await tester.pumpWidget(app());
    appNavigator.currentState!.pushNamed('/ads');
    await tester.pumpAndSettle();
    await capture(tester);
    await tester.enterText(find.byType(TextField).first, 'half a note');

    await swipeBack(tester, commit: false);
    expect(find.text('New capture'), findsOneWidget);
    expect(find.text('Discard this capture?'), findsNothing);
    expect(find.text('Ads page'), findsOneWidget);

    await swipeBack(tester);
    expect(find.text('Discard this capture?'), findsOneWidget, reason: 'the note is not dropped silently');
    expect(find.text('Ads page'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets("after a cancelled back swipe, the app's page can pop again once qa_lens is closed", (tester) async {
    await tester.pumpWidget(app());
    appNavigator.currentState!.pushNamed('/ads');
    await tester.pumpAndSettle();
    await capture(tester);

    await swipeBack(tester, commit: false);
    await tester.tap(find.text('Save capture'));
    await tester.pumpAndSettle();
    expect(find.text('New capture'), findsNothing);

    expect(await appNavigator.currentState!.maybePop(), isTrue, reason: "the app's page is no longer held");
    await tester.pumpAndSettle();
    expect(find.text('Home page'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets("a back swipe over qa_lens leaves the app's first route alone", (tester) async {
    await tester.pumpWidget(app());
    await capture(tester);
    final home = ModalRoute.of(tester.element(find.text('Home page')))!;
    expect(home.popDisposition, RoutePopDisposition.bubble);

    await swipeBack(
      tester,
      commit: false,
      during: () => expect(
        home.popDisposition,
        RoutePopDisposition.bubble,
        reason: 'a first route has no swipe of its own to hold back',
      ),
    );
    await unmount(tester);
  });

  testWidgets('a long press opens the captures list', (tester) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    await tester.longPress(camera);
    await tester.pumpAndSettle();

    expect(find.text('No captures yet'), findsOneWidget);
    await tester.tap(find.text('Back to the app'));
    await tester.pumpAndSettle();
    expect(find.text('No captures yet'), findsNothing);
    await unmount(tester);
  });

  testWidgets('once there are captures, a list button under the capture button opens them', (tester) async {
    final listButton = find.byKey(QaFloatingButton.listButtonKey);
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(listButton, findsNothing, reason: 'nothing to list yet');

    await capture(tester);
    await tester.tap(find.text('Save capture'));
    await tester.pumpAndSettle();

    expect(listButton, findsOneWidget);
    expect(find.descendant(of: listButton, matching: find.text('1')), findsOneWidget);
    expect(tester.getSize(listButton), const Size(56, 48), reason: 'a full touch target');
    expect(tester.getCenter(listButton).dx, tester.getCenter(camera).dx);
    expect(tester.getTopLeft(listButton).dy, greaterThan(tester.getBottomLeft(camera).dy));

    await tester.tap(listButton);
    await tester.pumpAndSettle();
    expect(find.text('Captures'), findsOneWidget);
    expect(find.text('New capture'), findsNothing, reason: 'it opens the list, it does not capture');
    await unmount(tester);
  });

  testWidgets('dragging moves the button to the other side and does not capture', (tester) async {
    await tester.pumpWidget(app());
    final width = tester.view.physicalSize.width / tester.view.devicePixelRatio;
    expect(tester.getCenter(camera).dx, greaterThan(width / 2));

    await tester.drag(camera, Offset(-width * 0.7, -80));
    await tester.pumpAndSettle();

    expect(tester.getCenter(camera).dx, lessThan(width / 2));
    expect(find.text('New capture'), findsNothing);
    expect(FabDock.session.atEnd, isFalse);
    await unmount(tester);
  });

  testWidgets('a move under 8 dp is still a tap', (tester) async {
    await tester.pumpWidget(app());
    await tester.drag(camera, const Offset(6, 0));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pumpAndSettle();

    expect(find.text('New capture'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('screen readers get a label with the count and the drag alternatives', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(app());

    expect(
      tester.getSemantics(find.bySemanticsLabel('Capture this screen. 0 captures.')),
      isSemantics(
        isButton: true,
        hasTapAction: true,
        hasLongPressAction: true,
        customActions: const [
          CustomSemanticsAction(label: 'Move to other side'),
          CustomSemanticsAction(label: 'Open captures'),
        ],
      ),
    );
    semantics.dispose();
    await unmount(tester);
  });

  testWidgets('in Arabic the sheet reads right to left', (tester) async {
    await tester.pumpWidget(app(locale: const Locale('ar')));
    await capture(tester);

    final title = find.text('لقطة جديدة');
    expect(title, findsOneWidget);
    expect(Directionality.of(tester.element(title)), TextDirection.rtl);
    expect(find.text('حفظ اللقطة'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('HTTP calls made on the screen are in the capture with no wiring', (tester) async {
    await tester.pumpWidget(app());
    await tester.runAsync(() async {
      final client = HttpClient();
      final request = await client.getUrl(Uri.parse('https://qa.test/ads?page=2'));
      final response = await request.close();
      await response.drain<void>();
      client.close();
    });

    await capture(tester);
    expect(find.text('1 HTTP call'), findsOneWidget);
    await tester.tap(find.text('Save capture'));
    await tester.pumpAndSettle();

    final call = (await repository.loadAll()).single.calls.single;
    expect(call.uri.toString(), 'https://qa.test/ads?page=2');
    expect(call.statusCode, isNotNull);
    await unmount(tester);
  });

  group('an error handler the app sets after QaLens started', () {
    FlutterErrorDetails overflow() => FlutterErrorDetails(
      exception: FlutterError('A RenderFlex overflowed by 42 pixels on the right.'),
      library: 'rendering library',
    );

    /// Captures and saves the screen, then puts the test's own error
    /// handlers back before anything is checked: flutter_test hangs when a
    /// test fails while they are still replaced.
    Future<Capture?> saveThenRestore(WidgetTester tester) async {
      final dispatcher = ui.PlatformDispatcher.instance;
      try {
        await capture(tester);
        await tester.tap(find.text('Save capture'));
        await tester.pumpAndSettle();
        final saved = await repository.loadAll();
        return saved.length == 1 ? saved.single : null;
      } finally {
        await unmount(tester);
        FlutterError.onError = _testOnError;
        dispatcher.onError = _testPlatformOnError;
      }
    }

    testWidgets('one that does not chain: layout errors are still collected, and the app still gets them', (
      tester,
    ) async {
      // testWidgets has set its own handlers by now; put these back.
      _testOnError = FlutterError.onError;
      _testPlatformOnError = ui.PlatformDispatcher.instance.onError;
      await tester.pumpWidget(app());
      var appSaw = 0;
      FlutterError.onError = (_) => appSaw++;
      await tester.pump();
      FlutterError.reportError(overflow());

      final saved = await saveThenRestore(tester);

      expect(saved?.layoutIssues.map((i) => i.message), ['A RenderFlex overflowed by 42 pixels on the right.']);
      expect(appSaw, 1);
    });

    testWidgets('one that chains to the handler before it: each error is recorded once', (tester) async {
      // testWidgets has set its own handlers by now; put these back.
      _testOnError = FlutterError.onError;
      _testPlatformOnError = ui.PlatformDispatcher.instance.onError;
      await tester.pumpWidget(app());
      var appSaw = 0;
      final before = FlutterError.onError!;
      FlutterError.onError = (details) {
        appSaw++;
        before(details);
      };
      await tester.pump();
      FlutterError.reportError(overflow());
      tester.takeException();

      final saved = await saveThenRestore(tester);

      expect(saved?.layoutIssues.single.count, 1);
      expect(appSaw, 1);
    });

    testWidgets('uncaught errors: the same for PlatformDispatcher.onError', (tester) async {
      // The real dispatcher: TestPlatformDispatcher ignores a new onError.
      // testWidgets has set its own handlers by now; put these back.
      _testOnError = FlutterError.onError;
      _testPlatformOnError = ui.PlatformDispatcher.instance.onError;
      final dispatcher = ui.PlatformDispatcher.instance;
      await tester.pumpWidget(app());
      var appSaw = 0;
      dispatcher.onError = (error, stack) {
        appSaw++;
        return true;
      };
      await tester.pump();
      final handled = dispatcher.onError!(StateError('cart is empty'), StackTrace.current);

      final saved = await saveThenRestore(tester);

      expect(saved?.errors.map((e) => e.message), ['Bad state: cart is empty']);
      expect(appSaw, 1);
      expect(handled, isTrue);
    });
  });

  testWidgets('options changed after start take effect: turning redact off stops masking', (tester) async {
    late QaLensController controller;
    Widget build({required bool redact}) => app(
      redact: redact,
      home: Builder(
        builder: (context) {
          controller = QaLens.of(context);
          return const Text('Home page');
        },
      ),
    );
    await tester.pumpWidget(build(redact: true));
    expect(controller.config.redact, isTrue);

    await tester.pumpWidget(build(redact: false));
    expect(controller.config.redact, isFalse);
    await capture(tester);
    await tester.tap(find.text('Save capture'));
    await tester.pumpAndSettle();
    expect((await repository.loadAll()).single.environment.redacted, isFalse);
    await unmount(tester);
  });

  testWidgets('options changed after start take effect: projectPackages reach the error collector', (tester) async {
    late QaLensController controller;
    Widget build(List<String> packages) => QaLens(
      repository: repository,
      projectPackages: packages,
      child: MaterialApp(
        home: Builder(
          builder: (context) {
            controller = QaLens.of(context);
            return const Text('Home page');
          },
        ),
      ),
    );
    await tester.pumpWidget(build(['shop']));
    expect(controller.debugErrors!.projectPackages, ['shop']);

    await tester.pumpWidget(build(['shop', 'shop_ui']));
    expect(controller.debugErrors!.projectPackages, ['shop', 'shop_ui']);
    await unmount(tester);
  });

  testWidgets('turning QaLens on or off keeps the app and its state', (tester) async {
    Widget plain({bool enabled = true}) => QaLens(
      enabled: enabled,
      repository: repository,
      child: const MaterialApp(home: _Counter()),
    );
    await tester.pumpWidget(plain());
    final state = tester.state<_CounterState>(find.byType(_Counter));
    state.count = 7;

    await tester.pumpWidget(plain(enabled: false));
    expect(tester.state<_CounterState>(find.byType(_Counter)), same(state));
    expect(camera, findsNothing);

    await tester.pumpWidget(plain());
    expect(tester.state<_CounterState>(find.byType(_Counter)), same(state));
    expect(state.count, 7);
    expect(camera, findsOneWidget);
    await unmount(tester);
  });

  testWidgets("a call started in a new screen's initState belongs to that screen", (tester) async {
    await tester.pumpWidget(app());
    appNavigator.currentState!.push(MaterialPageRoute<void>(builder: (_) => const _LoadsOnOpen()));
    await tester.pumpAndSettle();

    await capture(tester);

    expect(find.text('1 HTTP call'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets("an error in a new screen's first build belongs to that screen", (tester) async {
    await tester.pumpWidget(app());
    appNavigator.currentState!.push(MaterialPageRoute<void>(builder: (_) => const _BreaksOnOpen()));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNotNull);

    try {
      await capture(tester);
      await tester.tap(find.text('Save capture'));
      await tester.pumpAndSettle();
      final saved = (await repository.loadAll()).single;
      expect(saved.layoutIssues.map((i) => i.message), ['A RenderFlex overflowed by 7 pixels on the bottom.']);
    } finally {
      await unmount(tester);
    }
  });
}

/// Reports an overflow while its first frame is built, as a screen does
/// when its layout breaks the moment it opens.
class _BreaksOnOpen extends StatefulWidget {
  const _BreaksOnOpen();

  @override
  State<_BreaksOnOpen> createState() => _BreaksOnOpenState();
}

class _BreaksOnOpenState extends State<_BreaksOnOpen> {
  bool _reported = false;

  @override
  Widget build(BuildContext context) {
    if (!_reported) {
      _reported = true;
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: FlutterError('A RenderFlex overflowed by 7 pixels on the bottom.'),
          library: 'rendering library',
        ),
      );
    }
    return const Scaffold(body: Text('Broken page'));
  }
}

/// Starts a call as it opens, like most screens that load their data.
class _LoadsOnOpen extends StatefulWidget {
  const _LoadsOnOpen();

  @override
  State<_LoadsOnOpen> createState() => _LoadsOnOpenState();
}

class _LoadsOnOpenState extends State<_LoadsOnOpen> {
  @override
  void initState() {
    super.initState();
    // Never answered in a widget test; only its start matters here.
    HttpClient().getUrl(Uri.parse('http://qa.test/api/ads/8812')).ignore();
  }

  @override
  Widget build(BuildContext context) => const Scaffold(body: Text('Ad page'));
}

class _Counter extends StatefulWidget {
  const _Counter();

  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  int count = 0;

  @override
  Widget build(BuildContext context) => Text('Count $count');
}

FlutterExceptionHandler? _testOnError;
ui.ErrorCallback? _testPlatformOnError;
