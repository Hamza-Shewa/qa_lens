import 'package:flutter_test/flutter_test.dart';
import 'package:qa_lens/qa_lens.dart';
import 'package:qa_lens_example/demo_api.dart';
import 'package:qa_lens_example/screens.dart';

void main() {
  testWidgets('the demo opens on sign in, with the qa_lens button over it', (tester) async {
    final api = (await tester.runAsync(DemoApi.start))!;

    await tester.pumpWidget(QaLens(enabled: true, child: DemoApp(api: api)));
    await tester.pump();

    expect(find.text('Sign in'), findsWidgets);
    expect(find.bySemanticsLabel(RegExp('Capture this screen')), findsOneWidget);
  });

  testWidgets('with qa_lens off the app is left as it is', (tester) async {
    final api = (await tester.runAsync(DemoApi.start))!;

    await tester.pumpWidget(QaLens(enabled: false, child: DemoApp(api: api)));
    await tester.pump();

    expect(find.text('Sign in'), findsWidgets);
    expect(find.bySemanticsLabel(RegExp('Capture this screen')), findsNothing);
  });
}
