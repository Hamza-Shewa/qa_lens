import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qa_lens/src/data/memory_capture_repository.dart';
import 'package:qa_lens/src/domain/capture.dart';
import 'package:qa_lens/src/network/call_record.dart';
import 'package:qa_lens/src/qa_lens_config.dart';
import 'package:qa_lens/src/qa_lens_controller.dart';
import 'package:qa_lens/src/services/error_collector.dart';
import 'package:qa_lens/src/services/route_resolver.dart';

class _Route extends PageRouteBuilder<void> {
  _Route() : super(pageBuilder: (_, _, _) => const SizedBox());
}

/// What `draft()` masks besides the calls: the router URL and the error and
/// layout messages (review findings 4 and 7).
void main() {
  late _Route screen;
  late CallLog log;
  late ErrorCollector errors;
  late RouteInfo info;

  QaLensController controller({bool redact = true}) => QaLensController(
    repository: MemoryCaptureRepository(),
    config: QaLensConfig(redact: redact),
    route: () => RouteSnapshot(info, screen),
    calls: log,
    errors: errors,
    screenshot: () async => null,
    clock: () => DateTime(2026, 12, 4),
  );

  setUp(() {
    screen = _Route();
    info = const RouteInfo(path: '/home/reset', location: '/reset?token=SECRET&step=2');
    log = CallLog()..currentRoute = () => screen;
    errors = ErrorCollector(currentRoute: () => screen, locate: (_, {projectPackages}) => null);
  });

  test('the router location keeps its path and masks secrets in its query', () async {
    final masked = await controller().draft();
    final open = await controller(redact: false).draft();

    expect(masked.route.location, '/reset?token=***&step=2');
    expect(masked.route.path, '/home/reset');
    expect(open.route.location, '/reset?token=SECRET&step=2');
  });

  test('a location without secrets is saved as it is', () async {
    info = const RouteInfo(path: '/ads', location: '/ads/8812?tab=info');
    expect((await controller().draft()).route, info);
  });

  test('URLs and key/value secrets in error and layout messages are masked', () async {
    errors
      ..recordError(StateError('GET https://api.qa/me?access_token=SECRET failed'), null)
      ..recordFlutterError(
        FlutterErrorDetails(
          exception: FlutterError('Image https://cdn.qa/a.png?signature=SIG could not be laid out'),
          library: 'rendering library',
        ),
      );

    final masked = await controller().draft();
    final open = await controller(redact: false).draft();

    expect(masked.errors.single.message, 'Bad state: GET https://api.qa/me?access_token=*** failed');
    expect(masked.layoutIssues.single.message, 'Image https://cdn.qa/a.png?signature=*** could not be laid out');
    expect(open.errors.single.message, contains('access_token=SECRET'));
    expect(open.layoutIssues.single.message, contains('signature=SIG'));
  });

  test('a call with a bad percent-escape still gives a capture, other secrets masked', () async {
    log
      ..start('GET', Uri.parse('https://qa/search?q%E9=1&token=abc'))
      ..start('GET', Uri.parse('https://qa/search?q=%E9&otp=12'));

    final draft = await controller().draft();

    expect(draft.calls.map((c) => c.uri.query), ['q%E9=1&token=***', 'q=%E9&otp=***']);
    expect(draft.toCapture(note: 'search').calls, hasLength(2));
  });
}
