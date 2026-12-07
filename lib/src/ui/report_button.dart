import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../domain/report_parties.dart';
import '../qa_lens_config.dart';
import '../report/report_service.dart';
import 'l10n/qa_strings.dart';
import 'report_parties_dialog.dart';
import 'theme/qa_colors.dart';

/// One report being made: its progress and how it ended. Shared by the
/// list's button and the format sheet so both show the same state.
class ReportRun extends ChangeNotifier {
  ReportRun(this.service);

  final ReportService service;

  bool busy = false;
  int done = 0;
  int total = 0;

  /// Why the last attempt failed; null when it worked or none was made.
  ReportFailure? failure;

  /// Who the last attempt was from and to: a retry keeps them.
  ReportParties? parties;

  /// The From and To question is open, so a second tap does not open
  /// another.
  bool _asking = false;

  bool _disposed = false;

  /// The button that owns this run can go while a report builds ("Clear
  /// all", the overlay closing). The build goes on and is shared; there is
  /// just nothing left to show its progress.
  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  /// Asks who the report is from and to, then builds and shares [format].
  /// A retry after a failure does not ask again. True when the share sheet
  /// opened; false when it failed or the tester cancelled.
  Future<bool> generate(BuildContext context, ReportFormat format, {Rect? origin}) async {
    if (busy || _asking) return false;
    final strings = QaStrings.of(context);
    var given = failure == null ? null : parties;
    if (given == null) {
      _asking = true;
      try {
        final controller = service.controller;
        final initial = parties ?? await controller.lastReportParties();
        if (!context.mounted) return false;
        given = await askReportParties(context, departments: controller.config.reportDepartments, initial: initial);
        if (given == null) return false;
        unawaited(controller.rememberReportParties(given));
      } finally {
        _asking = false;
      }
    }
    return start(format, strings, origin: origin, parties: given);
  }

  /// Builds and shares [format]. True when the share sheet opened.
  Future<bool> start(ReportFormat format, QaStrings strings, {Rect? origin, ReportParties? parties}) async {
    if (busy) return false;
    busy = true;
    failure = null;
    this.parties = parties;
    done = 0;
    total = service.controller.captures.length;
    notifyListeners();
    final result = await service.share(
      format,
      strings,
      origin: origin,
      parties: parties,
      onProgress: (d, t) {
        done = d;
        total = t;
        notifyListeners();
      },
    );
    busy = false;
    failure = result;
    notifyListeners();
    return result == null;
  }
}

String _label(ReportFormat format) => format == ReportFormat.pdf ? 'PDF' : 'HTML';

IconData _icon(ReportFormat format) => format == ReportFormat.pdf ? Icons.description_outlined : Icons.code;

Rect? _originOf(BuildContext context) {
  final box = context.findRenderObject();
  return box is RenderBox && box.hasSize ? box.localToGlobal(Offset.zero) & box.size : null;
}

/// The "Generate report" button under the captures list (design MASTER
/// §5.3, §5.5). With both report types on it opens the format sheet; with
/// one it names that format and builds it at once, showing progress and
/// any error in place.
class ReportButton extends StatefulWidget {
  const ReportButton({super.key, required this.service});

  final ReportService service;

  @override
  State<ReportButton> createState() => _ReportButtonState();
}

class _ReportButtonState extends State<ReportButton> {
  late final _run = ReportRun(widget.service);

  @override
  void dispose() {
    _run.dispose();
    super.dispose();
  }

  List<ReportFormat> get _formats => widget.service.controller.config.reportFormats;

  Future<void> _openSheet() => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    enableDrag: false,
    useSafeArea: true,
    builder: (_) => ReportSheet(run: _run, formats: _formats),
  );

  @override
  Widget build(BuildContext context) {
    final strings = QaStrings.of(context);
    final formats = _formats;
    if (formats.length > 1) {
      return FilledButton.icon(
        onPressed: _openSheet,
        icon: const Icon(Icons.summarize_outlined),
        label: Text(strings.generateReport),
      );
    }
    final format = formats.single;
    return ListenableBuilder(
      listenable: _run,
      // Back stays on the list while it builds, as the format sheet does.
      builder: (context, _) => PopScope(
        canPop: !_run.busy,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_run.failure != null && !_run.busy) ...[
              ReportErrorBanner(
                title: strings.reportFailedFor(_label(format)),
                failure: _run.failure!,
                otherFormat: false,
              ),
              const SizedBox(height: 12),
            ],
            _GenerateButton(
              run: _run,
              format: format,
              idleLabel: strings.generateFormatReport(_label(format)),
              idleIcon: format == ReportFormat.pdf ? Icons.summarize_outlined : Icons.code,
              onPressed: (origin) => _run.generate(context, format, origin: origin),
            ),
          ],
        ),
      ),
    );
  }
}

/// The primary button in its three looks: ready, busy with "3/5", and
/// "Try again" after a failure.
class _GenerateButton extends StatelessWidget {
  const _GenerateButton({
    required this.run,
    required this.format,
    required this.idleLabel,
    required this.idleIcon,
    required this.onPressed,
  });

  final ReportRun run;
  final ReportFormat format;
  final String idleLabel;
  final IconData idleIcon;
  final void Function(Rect? origin) onPressed;

  @override
  Widget build(BuildContext context) {
    final strings = QaStrings.of(context);
    final colors = QaColors.of(context);
    final label = run.busy
        ? strings.generating(_label(format), run.done, run.total)
        : run.failure != null
        ? strings.tryAgain
        : idleLabel;
    return Semantics(
      liveRegion: run.busy,
      child: FilledButton.icon(
        // While busy the button stays its colour but does nothing.
        onPressed: run.busy ? () {} : () => onPressed(_originOf(context)),
        icon: run.busy
            ? SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.5, color: colors.onAccent))
            : Icon(run.failure != null ? Icons.refresh : idleIcon),
        label: Text(label),
      ),
    );
  }
}

/// "Couldn't create the report" with the cause and the fix.
class ReportErrorBanner extends StatelessWidget {
  const ReportErrorBanner({super.key, required this.title, required this.failure, this.otherFormat = true});

  final String title;
  final ReportFailure failure;

  /// Whether another report type is on offer, to suggest it.
  final bool otherFormat;

  @override
  Widget build(BuildContext context) {
    final strings = QaStrings.of(context);
    final colors = QaColors.of(context);
    final text = Theme.of(context).textTheme;
    return Semantics(
      liveRegion: true,
      container: true,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: colors.blockerTint,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: colors.status5xx),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(child: Icon(Icons.error_outline, color: colors.status5xx)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: text.titleSmall!.copyWith(color: colors.text)),
                  const SizedBox(height: 4),
                  Text(switch (failure) {
                    ReportFailure.storage => strings.reportFailedHint,
                    ReportFailure.other when otherFormat => strings.reportFailedOtherHint,
                    ReportFailure.other => strings.reportFailedRetryHint,
                  }, style: text.bodyMedium!.copyWith(color: colors.text)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Picks PDF or HTML and makes the report (design MASTER §5.5). The sheet
/// cannot be closed while the report is being made.
class ReportSheet extends StatefulWidget {
  const ReportSheet({super.key, required this.run, required this.formats});

  final ReportRun run;
  final List<ReportFormat> formats;

  @override
  State<ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<ReportSheet> {
  late ReportFormat _format = ReportService.lastFormat != null && widget.formats.contains(ReportService.lastFormat)
      ? ReportService.lastFormat!
      : widget.formats.first;

  ReportRun get _run => widget.run;

  Future<void> _generate(Rect? origin) async {
    final navigator = Navigator.of(context);
    final shared = await _run.generate(context, _format, origin: origin);
    if (shared && mounted) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final strings = QaStrings.of(context);
    final colors = QaColors.of(context);
    final text = Theme.of(context).textTheme;
    final count = _run.service.controller.captures.length;
    return ListenableBuilder(
      listenable: _run,
      builder: (context, _) {
        final busy = _run.busy;
        return PopScope(
          canPop: !busy,
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(16, 8, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 32,
                      height: 4,
                      decoration: BoxDecoration(color: colors.control, borderRadius: BorderRadius.circular(2)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Semantics(header: true, child: Text(strings.generateReport, style: text.headlineSmall)),
                      ),
                      IconButton(
                        tooltip: strings.close,
                        onPressed: busy ? null : () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  Text(strings.reportSubtitle(count), style: text.bodyMedium!.copyWith(color: colors.muted)),
                  const SizedBox(height: 16),
                  Semantics(
                    label: strings.reportFormat,
                    container: true,
                    child: RadioGroup<ReportFormat>(
                      groupValue: _format,
                      onChanged: (value) {
                        if (!busy && value != null) setState(() => _format = value);
                      },
                      child: Column(
                        children: [
                          for (final format in widget.formats) ...[
                            _FormatOption(
                              format: format,
                              subtitle: format == ReportFormat.pdf ? strings.pdfSubtitle : strings.htmlSubtitle,
                              selected: format == _format,
                              enabled: !busy,
                              onTap: () => setState(() => _format = format),
                            ),
                            const SizedBox(height: 12),
                          ],
                        ],
                      ),
                    ),
                  ),
                  if (_run.failure != null && !busy) ...[
                    ReportErrorBanner(
                      title: strings.reportFailed,
                      failure: _run.failure!,
                      otherFormat: widget.formats.length > 1,
                    ),
                    const SizedBox(height: 12),
                  ],
                  _GenerateButton(
                    run: _run,
                    format: _format,
                    idleLabel: strings.generateFormat(_label(_format)),
                    idleIcon: _icon(_format),
                    onPressed: _generate,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _FormatOption extends StatelessWidget {
  const _FormatOption({
    required this.format,
    required this.subtitle,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final ReportFormat format;
  final String subtitle;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = QaColors.of(context);
    final text = Theme.of(context).textTheme;
    return Opacity(
      opacity: enabled ? 1 : 0.38,
      child: MergeSemantics(
        child: Material(
          color: selected ? colors.accentTint : colors.card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: selected ? colors.accent : colors.control, width: selected ? 2 : 1),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: enabled ? onTap : null,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 84),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: selected ? colors.card : colors.sunken,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(_icon(format), color: selected ? colors.accent : colors.text),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(_label(format), style: text.titleMedium),
                          const SizedBox(height: 2),
                          Text(subtitle, style: text.bodyMedium!.copyWith(color: colors.muted)),
                        ],
                      ),
                    ),
                    Radio<ReportFormat>(value: format, enabled: enabled),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
