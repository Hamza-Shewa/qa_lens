@Tags(['regression'])
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qa_lens/src/network/call_record.dart';
import 'package:qa_lens/src/services/route_resolver.dart';

class Page extends StatelessWidget {
  const Page(this.label, {super.key});
  final String label;
  @override
  Widget build(BuildContext context) => Scaffold(body: Text(label));
}

class AdDetailsPage extends StatelessWidget {
  const AdDetailsPage({super.key});
  @override
  Widget build(BuildContext context) => const Scaffold(body: Text('details'));
}

final rootKey = GlobalKey();
final navKey = GlobalKey<NavigatorState>();

RouteResolver resolver() =>
    RouteResolver(() => rootKey.currentContext as Element?);

Route<void> named(RouteSettings settings) => MaterialPageRoute(
  settings: settings,
  builder: (_) => Page(settings.name ?? '?'),
);

Future<void> pumpApp(WidgetTester tester, {String? initialRoute}) =>
    tester.pumpWidget(
      KeyedSubtree(
        key: rootKey,
        child: MaterialApp(
          navigatorKey: navKey,
          initialRoute: initialRoute,
          onGenerateRoute: named,
        ),
      ),
    );

void main() {
  testWidgets('named pushes join into one path, the root "/" adds nothing', (
    tester,
  ) async {
    await pumpApp(tester, initialRoute: '/login');
    for (final name in ['home', 'ads', '/ad/']) {
      navKey.currentState!.pushNamed(name);
      await tester.pumpAndSettle();
    }

    final snapshot = resolver().resolveNow();

    expect(snapshot.info.path, '/login/home/ads/ad');
    expect(snapshot.info.location, isNull);
    expect(snapshot.current!.settings.name, '/ad/');
  });

  testWidgets('a route without a name shows the screen widget type', (
    tester,
  ) async {
    await pumpApp(tester, initialRoute: '/login');
    navKey.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => const AdDetailsPage()),
    );
    await tester.pumpAndSettle();
    navKey.currentState!.push(
      CupertinoPageRoute<void>(builder: (_) => const Page('c')),
    );
    await tester.pumpAndSettle();

    expect(resolver().resolveNow().info.path, '/login/AdDetailsPage/Page');
  });

  testWidgets('pushReplacement drops the replaced segment', (tester) async {
    await pumpApp(tester, initialRoute: '/login');
    navKey.currentState!.pushReplacementNamed('home');
    await tester.pumpAndSettle();
    navKey.currentState!.pushNamed('ads');
    await tester.pumpAndSettle();

    expect(resolver().resolveNow().info.path, '/home/ads');
  });

  testWidgets('a popped route leaves the path, even mid-animation', (
    tester,
  ) async {
    await pumpApp(tester, initialRoute: '/login');
    navKey.currentState!.pushNamed('home');
    await tester.pumpAndSettle();
    navKey.currentState!.pop();
    await tester.pump(const Duration(milliseconds: 16));

    expect(resolver().resolveNow().info.path, '/login');
  });

  testWidgets('a dialog and a bottom sheet are added after the screen', (
    tester,
  ) async {
    await pumpApp(tester, initialRoute: '/login');
    final context = navKey.currentContext!;

    unawaited(
      showDialog<void>(
        context: context,
        builder: (_) => const AlertDialog(content: Text('hi')),
      ),
    );
    await tester.pumpAndSettle();
    expect(resolver().resolveNow().info.path, '/login › Dialog');

    navKey.currentState!.pop();
    await tester.pumpAndSettle();
    unawaited(
      showModalBottomSheet<void>(
        context: context,
        builder: (_) => const Text('sheet'),
      ),
    );
    await tester.pumpAndSettle();
    expect(resolver().resolveNow().info.path, '/login › BottomSheet');
  });

  testWidgets(
    'a nested navigator on screen adds its own segments; hidden tabs do not',
    (tester) async {
      final feedKey = GlobalKey<NavigatorState>();
      Widget tab(String first, {Key? key}) =>
          Navigator(key: key, initialRoute: first, onGenerateRoute: named);
      await tester.pumpWidget(
        KeyedSubtree(
          key: rootKey,
          child: MaterialApp(
            navigatorKey: navKey,
            onGenerateRoute: named,
            home: Scaffold(
              body: IndexedStack(
                // The visible tab is not the first one, so picking "the first
                // nested navigator" would give the wrong path.
                index: 1,
                children: [
                  tab('settings'),
                  tab('feed', key: feedKey),
                ],
              ),
            ),
          ),
        ),
      );
      feedKey.currentState!.pushNamed('post');
      await tester.pumpAndSettle();

      expect(resolver().resolveNow().info.path, '/feed/post');

      // A full screen route pushed on the outer navigator goes after the tab.
      navKey.currentState!.pushNamed('ad');
      await tester.pumpAndSettle();
      final snapshot = resolver().resolveNow();
      expect(snapshot.info.path, '/feed/post/ad');
      expect(snapshot.current!.settings.name, 'ad');
    },
  );

  testWidgets('MaterialApp.router reports the real URL, query included', (
    tester,
  ) async {
    await tester.pumpWidget(
      KeyedSubtree(
        key: rootKey,
        child: MaterialApp.router(
          routerConfig: RouterConfig(
            routeInformationProvider: PlatformRouteInformationProvider(
              initialRouteInformation: RouteInformation(
                uri: Uri.parse('/ads/7?tab=info'),
              ),
            ),
            routeInformationParser: _UriParser(),
            routerDelegate: _PagesDelegate(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final info = resolver().resolveNow().info;
    expect(info.location, '/ads/7?tab=info');
    expect(info.path, '/ads/7');

    // A pushed screen does not change the router's URL (go_router's
    // `context.push` behaves the same), so the URL alone names the wrong one.
    tester.state<NavigatorState>(find.byType(Navigator).first).pushNamed('checkout');
    await tester.pumpAndSettle();
    final pushed = resolver().resolveNow().info;
    expect(pushed.location, '/ads/7?tab=info');
    expect(pushed.display, '/ads/7/checkout');
  });

  testWidgets('the same screen pushed again is a new current route', (
    tester,
  ) async {
    await pumpApp(tester, initialRoute: '/login');
    navKey.currentState!.pushNamed('ad');
    await tester.pumpAndSettle();
    final first = resolver().resolveNow().current;
    navKey.currentState!.pop();
    await tester.pumpAndSettle();
    navKey.currentState!.pushNamed('ad');
    await tester.pumpAndSettle();
    final second = resolver().resolveNow().current;

    expect(first, isNotNull);
    expect(identical(first, second), isFalse);
  });

  testWidgets(
    'calls are tagged with the screen they started on, through the resolver',
    (tester) async {
      await pumpApp(tester, initialRoute: '/login');
      final r = resolver();
      final log = CallLog()..currentRoute = () => r.resolve().current;

      log.start('GET', Uri.parse('https://qa/login-config'));
      navKey.currentState!.pushNamed('ads');
      await tester.pumpAndSettle();
      log.start('GET', Uri.parse('https://qa/ads'));

      final current = r.resolve().current!;
      expect(log.callsOn(current).map((c) => c.uri.path), ['/ads']);
    },
  );

  testWidgets('resolve() reuses the answer until a frame passes', (
    tester,
  ) async {
    await pumpApp(tester, initialRoute: '/login');
    final r = resolver();
    expect(r.resolve().info.path, '/login');

    navKey.currentState!.pushNamed('home');
    await tester.pumpAndSettle();

    expect(r.resolve().info.path, '/login/home');
  });
}

class _UriParser extends RouteInformationParser<Uri> {
  @override
  Future<Uri> parseRouteInformation(RouteInformation routeInformation) async =>
      routeInformation.uri;
}

class _PagesDelegate extends RouterDelegate<Uri>
    with ChangeNotifier, PopNavigatorRouterDelegateMixin<Uri> {
  @override
  final navigatorKey = GlobalKey<NavigatorState>();
  Uri _uri = Uri.parse('/');

  @override
  Future<void> setNewRoutePath(Uri configuration) async => _uri = configuration;

  @override
  Widget build(BuildContext context) => Navigator(
    key: navigatorKey,
    onGenerateRoute: named,
    pages: [
      const MaterialPage<void>(name: '/', child: Page('root')),
      for (final segment in _uri.pathSegments)
        MaterialPage<void>(name: segment, child: Page(segment)),
    ],
    onDidRemovePage: (_) {},
  );
}
