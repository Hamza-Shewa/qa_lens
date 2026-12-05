// ignore_for_file: deprecated_member_use
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qa_lens/src/domain/capture.dart';
import 'package:qa_lens/src/services/error_collector.dart';
import 'package:qa_lens/src/services/route_resolver.dart';

FlutterErrorDetails layoutError(String message) =>
    FlutterErrorDetails(exception: FlutterError(message), library: 'rendering library');

class TooWide extends StatelessWidget {
  const TooWide({super.key});
  @override
  Widget build(BuildContext context) =>
      // Zero-height children leave nothing to paint, and Flutter only reports
      // an overflow it can paint.
      const SizedBox(
        width: 100,
        height: 20,
        child: Row(children: [SizedBox(width: 80, height: 10), SizedBox(width: 80, height: 10)]),
      );
}

void main() {
  group('with a fixed route', () {
    final route = Object();
    late ErrorCollector collector;
    late List<FlutterErrorDetails> seenByPrevious;
    void Function(FlutterErrorDetails)? original;
    late void Function(FlutterErrorDetails) previous;

    setUp(() {
      original = FlutterError.onError;
      seenByPrevious = [];
      FlutterError.onError = previous = seenByPrevious.add;
      collector = ErrorCollector(currentRoute: () => route, locate: (d, {projectPackages}) => null)..install();
    });

    tearDown(() {
      collector.uninstall();
      FlutterError.onError = original;
    });

    test('a layout error is recorded and still reaches the previous handler', () {
      final details = layoutError('A RenderFlex#1a2b3 overflowed by 42 pixels on the right.');
      FlutterError.onError!(details);

      expect(seenByPrevious, [details]);
      final issue = collector.layoutIssuesOn(route).single;
      expect(issue.kind, LayoutIssueKind.overflow);
      expect(issue.message, 'A RenderFlex overflowed by 42 pixels on the right.');
    });

    test('the same error again counts up instead of adding a row', () {
      FlutterError.onError!(layoutError('A RenderFlex#aaaaa overflowed by 4 pixels on the bottom.'));
      FlutterError.onError!(layoutError('A RenderFlex#bbbbb overflowed by 4 pixels on the bottom.'));

      expect(collector.layoutIssuesOn(route).single.count, 2);
    });

    test('errors from other libraries are uncaught errors, not layout issues', () {
      FlutterError.onError!(FlutterErrorDetails(exception: StateError('no ad'), library: 'image resource service'));

      expect(collector.layoutIssuesOn(route), isEmpty);
      expect(collector.errorsOn(route).single.message, 'Bad state: no ad');
    });

    test('errors are kept per screen', () {
      FlutterError.onError!(layoutError('A RenderFlex overflowed by 1 pixels on the right.'));
      expect(collector.layoutIssuesOn(Object()), isEmpty);
    });

    test('a locator that throws does not stop the error reaching the previous handler', () {
      collector.uninstall();
      collector = ErrorCollector(currentRoute: () => route, locate: (d, {projectPackages}) => throw StateError('x'))
        ..install();
      final details = layoutError('A RenderFlex overflowed by 1 pixels on the right.');

      FlutterError.onError!(details);

      expect(seenByPrevious, [details]);
    });

    test('uninstall puts the previous handler back, but not over a newer one', () {
      collector.uninstall();
      expect(FlutterError.onError, same(previous), reason: 'the previous handler is installed again');
      FlutterError.onError!(layoutError('x'));
      expect(seenByPrevious, hasLength(1));
      expect(collector.layoutIssuesOn(route), isEmpty, reason: 'qa_lens no longer collects');

      collector.install();
      void newer(FlutterErrorDetails d) {}
      FlutterError.onError = newer;
      collector.uninstall();
      expect(FlutterError.onError, same(newer));
    });
  });

  group('uncaught async errors', () {
    ErrorCallback? original;
    setUp(() => original = PlatformDispatcher.instance.onError);
    tearDown(() => PlatformDispatcher.instance.onError = original);

    test('are recorded and the earlier handler still decides if they are handled', () {
      final route = Object();
      var earlierCalls = 0;
      PlatformDispatcher.instance.onError = (e, s) {
        earlierCalls++;
        return true;
      };
      final earlier = PlatformDispatcher.instance.onError;
      final collector = ErrorCollector(currentRoute: () => route)..install();
      expect(PlatformDispatcher.instance.onError, isNot(same(earlier)));

      final handled = PlatformDispatcher.instance.onError!(StateError('boom'), StackTrace.current);

      expect(handled, isTrue);
      expect(earlierCalls, 1);
      expect(collector.errorsOn(route).single.message, 'Bad state: boom');
      expect(collector.errorsOn(route).single.stack, isNotEmpty);
      collector.uninstall();
      expect(PlatformDispatcher.instance.onError, same(earlier), reason: "uninstall puts the app's handler back");
    });

    test('with no earlier handler they stay unhandled', () {
      PlatformDispatcher.instance.onError = null;
      final collector = ErrorCollector(currentRoute: () => null)..install();
      expect(PlatformDispatcher.instance.onError!(StateError('x'), StackTrace.current), isFalse);
      collector.uninstall();
    });
  });

  test('messages are sorted into kinds', () {
    expect(ErrorCollector.classify('A RenderFlex overflowed by 3 pixels'), LayoutIssueKind.overflow);
    expect(ErrorCollector.classify('Vertical viewport was given unbounded height.'), LayoutIssueKind.unbounded);
    expect(ErrorCollector.classify('BoxConstraints forces an infinite width.'), LayoutIssueKind.unbounded);
    expect(ErrorCollector.classify('RenderBox was not laid out: RenderFlex'), LayoutIssueKind.notLaidOut);
    expect(ErrorCollector.classify('Null check operator used on a null value'), LayoutIssueKind.other);
  });

  testWidgets('a real overflow is recorded on its screen with the line in this file', (tester) async {
    final rootKey = GlobalKey();
    final navKey = GlobalKey<NavigatorState>();
    final resolver = RouteResolver(() => rootKey.currentContext as Element?);
    final collector = ErrorCollector(currentRoute: () => resolver.resolve().current)..install();
    addTearDown(collector.uninstall);

    await tester.pumpWidget(
      KeyedSubtree(
        key: rootKey,
        child: MaterialApp(
          navigatorKey: navKey,
          onGenerateRoute: (s) => MaterialPageRoute<void>(
            settings: s,
            builder: (_) => s.name == 'ad' ? const Scaffold(body: TooWide()) : const SizedBox(),
          ),
        ),
      ),
    );
    navKey.currentState!.pushNamed('ad');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isA<FlutterError>(), reason: 'the overflow still reaches Flutter');

    final screen = resolver.resolveNow();
    expect(screen.info.path, '/ad');
    final issue = collector.layoutIssuesOn(screen.current!).single;
    expect(issue.kind, LayoutIssueKind.overflow);
    expect(issue.message, contains('overflowed by 60 pixels on the right'));
    expect(issue.location, contains('error_collector_test.dart:'));
    expect(issue.widget, 'Row');
  });
}
