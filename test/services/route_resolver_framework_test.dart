// Most apps that wrap themselves in QaLens still build their screens with the
// framework's Material and Cupertino libraries, which Flutter is deprecating
// in favour of material_ui and cupertino_ui. Their routes are separate
// classes, so this file checks they are named the same way. qa_lens itself
// uses material_ui only.

import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qa_lens/src/services/route_resolver.dart';

class AdDetailsPage extends StatelessWidget {
  const AdDetailsPage({super.key});
  @override
  Widget build(BuildContext context) => const Scaffold(body: Text('details'));
}

void main() {
  final rootKey = GlobalKey();
  final navKey = GlobalKey<NavigatorState>();

  RouteResolver resolver() => RouteResolver(() => rootKey.currentContext as Element?);

  Future<void> pumpApp(WidgetTester tester) => tester.pumpWidget(
    KeyedSubtree(
      key: rootKey,
      child: MaterialApp(
        navigatorKey: navKey,
        initialRoute: '/login',
        onGenerateRoute: (settings) => MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => Scaffold(body: Text('${settings.name}')),
        ),
      ),
    ),
  );

  testWidgets('named and unnamed routes of the framework libraries join into one path', (tester) async {
    await pumpApp(tester);
    navKey.currentState!.pushNamed('home');
    await tester.pumpAndSettle();
    navKey.currentState!.push(MaterialPageRoute<void>(builder: (_) => const AdDetailsPage()));
    await tester.pumpAndSettle();
    navKey.currentState!.push(CupertinoPageRoute<void>(builder: (_) => const AdDetailsPage()));
    await tester.pumpAndSettle();

    expect(resolver().resolveNow().info.path, '/login/home/AdDetailsPage/AdDetailsPage');
  });

  testWidgets('a framework dialog and bottom sheet are added after the screen', (tester) async {
    await pumpApp(tester);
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
    unawaited(showModalBottomSheet<void>(context: context, builder: (_) => const Text('sheet')));
    await tester.pumpAndSettle();
    expect(resolver().resolveNow().info.path, '/login › BottomSheet');

    navKey.currentState!.pop();
    await tester.pumpAndSettle();
    unawaited(showCupertinoModalPopup<void>(context: context, builder: (_) => const Text('popup')));
    await tester.pumpAndSettle();
    expect(resolver().resolveNow().info.path, '/login › Dialog');
  });

  testWidgets('under a dialog, the page it covers still counts as on screen', (tester) async {
    await pumpApp(tester);
    navKey.currentState!.pushNamed('home');
    await tester.pumpAndSettle();
    final page = resolver().resolveNow().current;
    expect(resolver().resolveNow().shown, [page], reason: 'a page alone');

    final context = navKey.currentContext!;
    unawaited(
      showDialog<void>(
        context: context,
        builder: (_) => const AlertDialog(content: Text('hi')),
      ),
    );
    await tester.pumpAndSettle();
    unawaited(showModalBottomSheet<void>(context: context, builder: (_) => const Text('sheet')));
    await tester.pumpAndSettle();

    final snapshot = resolver().resolveNow();
    expect(snapshot.shown, hasLength(3));
    // The page, then the dialog, then the sheet on top; not "/login" below.
    expect(snapshot.shown.first, same(page));
    expect(snapshot.shown.last, same(snapshot.current));
    expect(snapshot.shown.skip(1).every((r) => r is PopupRoute), isTrue);
  });
}
