/// One wrapper widget for QA builds: capture the screen, its full route, its
/// HTTP calls and its overflow errors, and share them as a PDF or HTML report.
library;

/// The outcomes a [QaResponseRule] can give.
export 'package:tidy_log/tidy_log.dart' show HttpOutcome;

export 'src/domain/capture.dart';
export 'src/domain/response_rule.dart' show QaResponseRule;
export 'src/qa_lens.dart' show QaLens;
export 'src/qa_lens_config.dart';
export 'src/qa_lens_controller.dart' show QaLensController;
