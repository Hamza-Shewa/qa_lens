import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:qa_lens/qa_lens.dart';

import 'demo_api.dart';
import 'screens.dart';

/// Run with `--dart-define=FLAVOR=prod` to see the app without qa_lens.
const flavor = String.fromEnvironment('FLAVOR', defaultValue: 'qa');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Many QA builds accept the QA server's self-signed certificate like this.
  // qa_lens wraps whatever HttpOverrides are already set, so this keeps
  // working.
  HttpOverrides.global = QaServerCertificates();

  // A tiny server on the device, so the demo works offline.
  final api = await DemoApi.start();

  // The whole setup: one wrapper. Calls made with Dio, package:http or any
  // other dart:io client are recorded without an interceptor.
  runApp(
    QaLens(
      enabled: flavor == 'qa',
      // The demo API answers 200 and puts the real result in `type`.
      responseRules: const [
        QaResponseRule(
          name: 'Result',
          field: 'type',
          values: {1: QaOutcome.success, 2: QaOutcome.error, 3: QaOutcome.serverError},
          message: 'messages',
          causes: {2: QaIssueOrigin.app},
          causeWhen: [QaCauseMatch(messageContains: 'No data', cause: QaIssueOrigin.backend)],
        ),
      ],
      child: DemoApp(api: api),
    ),
  );
}

class QaServerCertificates extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)..badCertificateCallback = (cert, host, port) => host.endsWith('.qa.internal');
}
