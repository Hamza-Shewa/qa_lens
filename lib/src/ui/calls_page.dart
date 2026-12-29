import 'package:material_ui/material_ui.dart';
import 'package:qa_lens/src/semantic_id.dart';

import '../domain/capture.dart';
import 'capture_detail_page.dart';
import 'l10n/qa_strings.dart';
import 'widgets/qa_chip.dart';

/// The HTTP calls of a capture that is still in the sheet, to read before
/// saving it.
class CallsPage extends StatelessWidget {
  const CallsPage({super.key, required this.calls, required this.redacted});

  static const routeName = 'qa_lens/calls';

  final List<CapturedCall> calls;

  /// Whether secrets in [calls] were masked.
  final bool redacted;

  @override
  Widget build(BuildContext context) {
    final strings = QaStrings.of(context);
    return Scaffold(
      appBar: AppBar(
        leading: ModalRoute.of(context)?.impliesAppBarDismissal ?? false
            ? const BackButton().asLeading('qa_lens.calls.back')
            : null,
        title: Text('${strings.httpCallsTitle} · ${calls.length}'),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          if (!redacted)
            Padding(
              padding: const EdgeInsetsDirectional.only(
                start: 16,
                end: 16,
                bottom: 8,
              ),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: SecretsVisibleChip(
                  label: strings.secretsVisible,
                  description: strings.secretsVisibleDescription,
                ),
              ),
            ),
          for (final (i, call) in calls.indexed) ...[
            if (i > 0) const Divider(indent: 16, endIndent: 16),
            CallTile(index: i, call: call, redacted: redacted),
          ],
        ],
      ),
    );
  }
}
