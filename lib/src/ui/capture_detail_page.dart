import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qa_lens/src/semantic_id.dart';

import '../domain/capture.dart';
import '../network/redactor.dart';
import '../network/safe_query.dart';
import 'l10n/qa_strings.dart';
import 'text_direction_of.dart';
import 'theme/qa_colors.dart';
import 'widgets/qa_chip.dart';

/// One capture in full (design MASTER §5.4). Pops with `true` when the
/// tester asks to delete it, so the list can offer Undo.
class CaptureDetailPage extends StatelessWidget {
  const CaptureDetailPage({
    super.key,
    required this.capture,
    required this.screenshot,
    this.redactionDisabled = false,
    this.onEdit,
    this.onSetCause,
  });

  final Capture capture;
  final Future<Uint8List?> screenshot;

  /// Opens the editor for this capture; null hides the button.
  final VoidCallback? onEdit;

  /// Saves the cause the tester picked for a failed call, null to hand it
  /// back to the rules; null hides the "Change cause" button.
  final void Function(CapturedCall call, QaIssueOrigin? cause)? onSetCause;

  /// QaLens(redact: false) is set now; the chip is shown for that, and for a
  /// capture that was saved unmasked.
  final bool redactionDisabled;

  @override
  Widget build(BuildContext context) {
    final strings = QaStrings.of(context);
    final colors = QaColors.of(context);
    final text = Theme.of(context).textTheme;
    final failed = capture.failedCalls;
    final dups = capture.possibleDuplicates;
    final note = capture.note;

    return Scaffold(
      appBar: AppBar(
        leading: ModalRoute.of(context)?.impliesAppBarDismissal ?? false
            ? const BackButton().asLeading('qa_lens.capture_detail.back')
            : null,
        title: Text(strings.capture),
        actions: [
          if (onEdit != null)
            IconButton(
              tooltip: strings.editCapture,
              onPressed: onEdit,
              icon: const Icon(Icons.edit_outlined),
            ).withId('qa_lens.capture_detail.edit'),
          IconButton(
            tooltip: strings.deleteCapture,
            onPressed: () => Navigator.pop(context, true),
            icon: const Icon(Icons.delete_outline),
          ).withId('qa_lens.capture_detail.delete'),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          if (redactionDisabled || !capture.environment.redacted)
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
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Screenshot(future: screenshot),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (capture.blocker) ...[
                        QaChip.blocker(context, strings.blocker),
                        const SizedBox(height: 8),
                      ],
                      Semantics(
                        label: '${strings.route}: ${capture.route.display}',
                        child: ExcludeSemantics(
                          child: CodeBox(text: capture.route.display, size: 13),
                        ),
                      ),
                      if (capture.route.location case final url?
                          when url != capture.route.path) ...[
                        const SizedBox(height: 4),
                        CodeBox(text: url, size: 12, color: colors.muted),
                      ],
                      const SizedBox(height: 8),
                      Text(
                        strings.dateTime(capture.createdAt),
                        style: text.bodySmall,
                      ),
                      const SizedBox(height: 8),
                      if (note != null)
                        SelectableText(
                          note,
                          textDirection: textDirectionOf(note),
                          style: text.bodyLarge,
                        )
                      else
                        Text(
                          strings.noNote,
                          style: text.bodyMedium!.copyWith(
                            color: colors.muted,
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                      const SizedBox(height: 8),
                      QaChip.responsible(context, capture.responsible),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (!capture.environment.layoutChecks)
            _Notice(
              icon: Icons.info_outline,
              text: strings.layoutChecksDebugOnly,
            ),
          if (!capture.environment.networkCapture)
            _Notice(
              icon: Icons.info_outline,
              text: strings.networkCaptureUnavailable,
            )
          else
            _Section(
              semanticId: 'qa_lens.capture_detail.calls',
              title: '${strings.httpCallsTitle} · ${capture.calls.length}',
              initiallyExpanded: failed > 0 || dups > 0,
              chips: [
                if (failed > 0) QaChip.failed(context, strings.failed(failed)),
                if (dups > 0)
                  QaChip.duplicate(context, strings.possibleDuplicates(dups)),
              ],
              children: [
                for (final (i, call) in capture.calls.indexed) ...[
                  if (i > 0) const Divider(indent: 16, endIndent: 16),
                  CallTile(
                    index: i,
                    call: call,
                    redacted: capture.environment.redacted,
                    onSetCause: switch (onSetCause) {
                      final set? => (cause) => set(call, cause),
                      null => null,
                    },
                  ),
                ],
                if (capture.hiddenImageCalls > 0)
                  _Notice(
                    icon: Icons.image_outlined,
                    text: strings.imageRequests(capture.hiddenImageCalls),
                  ),
              ],
            ),
          if (capture.layoutIssues.isNotEmpty)
            _Section(
              semanticId: 'qa_lens.capture_detail.layout_issues',
              title: '${strings.layoutIssues} · ${capture.layoutIssues.length}',
              initiallyExpanded: true,
              children: [
                for (final issue in capture.layoutIssues)
                  _LayoutIssueTile(issue: issue),
              ],
            ),
          if (capture.errors.isNotEmpty)
            _Section(
              semanticId: 'qa_lens.capture_detail.errors',
              title: '${strings.errors} · ${capture.errors.length}',
              initiallyExpanded: true,
              children: [
                for (final (i, error) in capture.errors.indexed)
                  _ErrorTile(index: i, error: error),
              ],
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: colors.blockerText,
                side: BorderSide(color: colors.blockerText),
              ),
              onPressed: () => Navigator.pop(context, true),
              icon: const Icon(Icons.delete_outline),
              label: Text(strings.deleteCapture),
            ).withId('qa_lens.capture_detail.delete_bottom'),
          ),
        ],
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = QaColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          ExcludeSemantics(child: Icon(icon, size: 20, color: colors.muted)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text, style: Theme.of(context).textTheme.bodySmall),
          ),
        ],
      ),
    );
  }
}

class _Screenshot extends StatelessWidget {
  const _Screenshot({required this.future});

  final Future<Uint8List?> future;

  @override
  Widget build(BuildContext context) {
    final colors = QaColors.of(context);
    return FutureBuilder(
      future: future,
      builder: (context, snapshot) {
        final png = snapshot.data;
        final box = ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Container(
            width: 88,
            height: 156,
            color: colors.sunken,
            foregroundDecoration: BoxDecoration(
              border: Border.all(color: colors.border),
              borderRadius: BorderRadius.circular(8),
            ),
            child: png == null
                ? Icon(Icons.image_outlined, color: colors.muted)
                : Image.memory(
                    png,
                    fit: BoxFit.cover,
                    cacheWidth: 264,
                    gaplessPlayback: true,
                  ),
          ),
        );
        if (png == null) return ExcludeSemantics(child: box);
        return Semantics(
          identifier: 'qa_lens.capture_detail.screenshot',
          button: true,
          label: QaStrings.of(context).screenshot,
          child: GestureDetector(
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                fullscreenDialog: true,
                builder: (_) => _FullScreenshot(png: png),
              ),
            ),
            child: box,
          ),
        );
      },
    );
  }
}

class _FullScreenshot extends StatelessWidget {
  const _FullScreenshot({required this.png});

  final Uint8List png;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF000000),
      appBar: AppBar(
        backgroundColor: const Color(0xFF000000),
        foregroundColor: const Color(0xFFFFFFFF),
        leading: IconButton(
          tooltip: QaStrings.of(context).close,
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.close),
        ).asLeading('qa_lens.screenshot.close'),
      ),
      body: InteractiveViewer(
        maxScale: 5,
        child: Center(child: Image.memory(png)),
      ),
    );
  }
}

/// A titled section that collapses. Problems open it by default.
class _Section extends StatefulWidget {
  const _Section({
    required this.semanticId,
    required this.title,
    required this.children,
    this.chips = const [],
    this.initiallyExpanded = false,
  });

  final String semanticId;
  final String title;
  final List<Widget> chips;
  final List<Widget> children;
  final bool initiallyExpanded;

  @override
  State<_Section> createState() => _SectionState();
}

class _SectionState extends State<_Section> {
  late bool _open = widget.initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final colors = QaColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(),
        Semantics(
          identifier: widget.semanticId,
          button: true,
          expanded: _open,
          child: InkWell(
            onTap: () => setState(() => _open = !_open),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: Padding(
                padding: const EdgeInsetsDirectional.only(
                  start: 16,
                  end: 12,
                  top: 8,
                  bottom: 8,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Semantics(
                            header: true,
                            child: Text(widget.title, style: text.titleMedium),
                          ),
                          if (widget.chips.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              children: widget.chips,
                            ),
                          ],
                        ],
                      ),
                    ),
                    ExcludeSemantics(
                      child: Icon(
                        _open ? Icons.expand_less : Icons.expand_more,
                        color: colors.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        // Nodes of their own, so that a screen reader reads the title first.
        if (_open)
          for (final child in widget.children)
            Semantics(container: true, child: child),
      ],
    );
  }
}

/// One HTTP call: a two-line row that expands to show everything about it.
class CallTile extends StatefulWidget {
  const CallTile({
    super.key,
    required this.index,
    required this.call,
    required this.redacted,
    this.onSetCause,
  });

  /// The place in the list, 0 for the first. It ends the semantic IDs.
  final int index;
  final CapturedCall call;

  /// Saves the cause the tester picked, null to hand it back to the rules;
  /// null hides the "Change cause" button.
  final ValueChanged<QaIssueOrigin?>? onSetCause;

  /// Whether the capture was saved with redaction on.
  final bool redacted;

  @override
  State<CallTile> createState() => _CallTileState();
}

class _CallTileState extends State<CallTile> {
  bool _open = false;

  void _toggle() => setState(() => _open = !_open);

  @override
  Widget build(BuildContext context) {
    final strings = QaStrings.of(context);
    final colors = QaColors.of(context);
    final text = Theme.of(context).textTheme;
    final call = widget.call;
    final status = _statusLabel(strings, call);
    // Text with a direction of its own still starts on the screen's side.
    final screenStart = Directionality.of(context) == TextDirection.rtl
        ? TextAlign.right
        : TextAlign.left;
    final tone = colors.status(call.toneStatus);
    final tint = tone.tint;
    final mono = TextStyle(
      fontFamily: 'JetBrainsMono',
      package: 'qa_lens',
      color: colors.text,
    );
    final path = call.uri.hasQuery
        ? '${call.uri.path}?${call.uri.query}'
        : call.uri.path;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: _open ? tint.withValues(alpha: 0.6) : const Color(0x00000000),
          child: Semantics(
            identifier: 'qa_lens.call.row_${widget.index}',
            expanded: _open,
            child: InkWell(
              onTap: _toggle,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 64),
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(
                    start: 16,
                    end: 4,
                    top: 8,
                    bottom: 8,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              children: [
                                _StatusChip(call: call, label: status),
                                const SizedBox(width: 8),
                                Text(
                                  call.method,
                                  style: mono.copyWith(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                const Spacer(),
                                if (call.duration case final d?)
                                  // Left to right, or an Arabic screen shows `ms 312`.
                                  Text(
                                    strings.durationText(d),
                                    textDirection: TextDirection.ltr,
                                    style: text.labelSmall,
                                  ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Directionality(
                              textDirection: TextDirection.ltr,
                              child: Text(
                                path.isEmpty ? '/' : path,
                                maxLines: _open ? null : 1,
                                overflow: _open ? null : TextOverflow.ellipsis,
                                textAlign: screenStart,
                                style: mono.copyWith(
                                  fontSize: 13,
                                  height: 20 / 13,
                                ),
                              ),
                            ),
                            if (call.issue != null ||
                                call.verdicts.isNotEmpty ||
                                call.possibleDuplicate) ...[
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: [
                                  if (call.issue != null) IssueChip(call: call),
                                  for (final verdict in call.verdicts)
                                    WatcherChip(verdict: verdict),
                                  if (call.possibleDuplicate)
                                    QaChip.duplicate(
                                      context,
                                      strings.possibleDuplicateRun(
                                        call.duplicateRun,
                                      ),
                                    ),
                                ],
                              ),
                            ],
                            // The backend's own words about anything but success.
                            for (final verdict in call.verdicts)
                              if (verdict.message case final message?
                                  when verdict.outcome !=
                                      QaOutcome.success) ...[
                                const SizedBox(height: 4),
                                Text(
                                  message,
                                  textDirection: textDirectionOf(message),
                                  textAlign: screenStart,
                                  maxLines: _open ? null : 2,
                                  overflow: _open
                                      ? null
                                      : TextOverflow.ellipsis,
                                  style: text.bodySmall!.copyWith(
                                    color: colors
                                        .status(
                                          WatcherChip.toneOf(verdict.outcome),
                                        )
                                        .text,
                                  ),
                                ),
                              ],
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: strings.showFullRequest,
                        onPressed: _toggle,
                        icon: ExcludeSemantics(
                          child: Icon(
                            _open ? Icons.expand_less : Icons.expand_more,
                          ),
                        ),
                      ).withId('qa_lens.call.toggle_${widget.index}'),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        if (_open)
          Semantics(
            container: true,
            child: _RequestPanel(
              index: widget.index,
              call: call,
              redacted: widget.redacted,
              onHide: _toggle,
              onSetCause: widget.onSetCause,
            ),
          ),
      ],
    );
  }
}

/// Asks the tester whose fault a failed call is. Null when they close the
/// sheet without picking; a null cause hands the call back to the rules.
Future<({QaIssueOrigin? cause})?> _pickCause(
  BuildContext context,
  CapturedCall call,
) {
  final strings = QaStrings.of(context);
  return showModalBottomSheet<({QaIssueOrigin? cause})>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Semantics(
              header: true,
              child: Text(
                strings.changeCause,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ),
          for (final (origin, icon) in const [
            (QaIssueOrigin.app, Icons.smartphone),
            (QaIssueOrigin.backend, Icons.dns_outlined),
            (QaIssueOrigin.network, Icons.wifi_off),
          ])
            ListTile(
              leading: Icon(icon),
              title: Text(strings.issueOrigin(origin)),
              selected: call.issue == origin,
              trailing: call.issue == origin ? const Icon(Icons.check) : null,
              onTap: () => Navigator.pop(context, (cause: origin)),
            ).withId('qa_lens.change_cause.${origin.name}'),
          if (call.causeSetByTester)
            ListTile(
              leading: const Icon(Icons.rule),
              title: Text(strings.causeFromRules),
              onTap: () => Navigator.pop(context, (cause: null)),
            ).withId('qa_lens.change_cause.from_rules'),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
}

String _statusLabel(QaStrings strings, CapturedCall call) {
  if (call.error != null && call.statusCode == null) {
    return strings.networkError;
  }
  final code = call.statusCode;
  if (code == null) return strings.pending;
  return call.overruled ? '$code' : '$code ${strings.statusWord(code)}';
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.call, required this.label});

  final CapturedCall call;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = QaColors.of(context);
    if (call.pending) {
      return QaChip(label: label, color: colors.muted, tint: colors.sunken);
    }
    return QaChip.status(context, call.toneStatus, label);
  }
}

/// Everything about one call (MASTER §5.4, "Expanded request").
class _RequestPanel extends StatelessWidget {
  const _RequestPanel({
    required this.index,
    required this.call,
    required this.redacted,
    required this.onHide,
    this.onSetCause,
  });

  final int index;
  final CapturedCall call;
  final bool redacted;
  final VoidCallback onHide;
  final ValueChanged<QaIssueOrigin?>? onSetCause;

  static const _wouldMask = Redactor();

  @override
  Widget build(BuildContext context) {
    final strings = QaStrings.of(context);
    final colors = QaColors.of(context);
    final text = Theme.of(context).textTheme;
    final query = queryParametersAllSafely(call.uri);
    final statusColor = colors.status(call.toneStatus).text;

    List<_Line> headerLines(Map<String, String> headers) => [
      for (final e in headers.entries)
        _Line(
          '${e.key}: ${e.value}',
          marked: !redacted && _wouldMask.isSensitiveHeader(e.key),
        ),
    ];
    List<_Line> bodyLines(String body) => [
      for (final line in _pretty(body).split('\n'))
        _Line(line, marked: !redacted && _wouldMask.redactText(line) != line),
    ];

    Widget none(String value) => Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Text(
        value,
        style: text.bodyMedium!.copyWith(
          color: colors.muted,
          fontStyle: FontStyle.italic,
        ),
      ),
    );
    Widget fact(String name, String value, {Color? color, bool mono = false}) =>
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 88, child: Text(name, style: text.bodySmall)),
              Expanded(
                child: Text(
                  value,
                  textDirection: textDirectionOf(value),
                  textAlign: Directionality.of(context) == TextDirection.rtl
                      ? TextAlign.right
                      : TextAlign.left,
                  style: mono
                      ? TextStyle(
                          fontFamily: 'JetBrainsMono',
                          package: 'qa_lens',
                          fontSize: 13,
                          color: color ?? colors.text,
                        )
                      : text.bodyMedium!.copyWith(color: color),
                ),
              ),
            ],
          ),
        );

    return Container(
      color: colors.card,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _CodeBlock(
            id: 'url_$index',
            label: strings.url,
            copyText: '${call.method} ${call.uri}',
            lines: [_Line('${call.method} ${call.uri}')],
            wrap: true,
          ),
          const SizedBox(height: 8),
          fact(strings.status, _statusLabel(strings, call), color: statusColor),
          if (call.error case final error?)
            fact(strings.networkError, error, color: colors.status5xx),
          if (call.issue != null)
            fact(strings.issue, strings.causeLabel(call), color: statusColor),
          if (onSetCause case final set? when call.failed)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: () async {
                  final picked = await _pickCause(context, call);
                  if (picked != null) set(picked.cause);
                },
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: Text(strings.changeCause),
              ).withId('qa_lens.call.change_cause_$index'),
            ),
          for (final verdict in call.verdicts) ...[
            fact(
              verdict.name ?? strings.responseRule,
              '${verdict.reason} · ${strings.outcomeWord(verdict.outcome)}',
              color: colors.status(WatcherChip.toneOf(verdict.outcome)).text,
              mono: true,
            ),
            if (verdict.message case final message?) fact('', message),
          ],
          fact(
            strings.started,
            strings.preciseTime(call.startedAt),
            mono: true,
          ),
          if (call.duration case final d?)
            fact(strings.duration, strings.durationText(d)),
          if (call.requestHeaders.isEmpty)
            none(strings.noneFor(strings.requestHeadersLabel))
          else
            _CodeBlock(
              id: 'request_headers_$index',
              label: strings.requestHeaders(call.requestHeaders.length),
              lines: headerLines(call.requestHeaders),
            ),
          if (query.isEmpty)
            none(strings.noQueryParameters)
          else
            _CodeBlock(
              id: 'query_$index',
              label: strings.queryParameters(query.length),
              lines: [
                for (final e in query.entries)
                  for (final v in e.value)
                    _Line(
                      '${e.key}=$v',
                      marked: !redacted && _wouldMask.isSensitiveKey(e.key),
                    ),
              ],
            ),
          if (call.requestBody case final body? when body.isNotEmpty)
            _CodeBlock(
              id: 'request_body_$index',
              label: _bodyLabel(
                strings.requestBody,
                body,
                call.requestBodyTruncated,
              ),
              lines: bodyLines(body),
            )
          else
            none(strings.noneFor(strings.requestBody)),
          if (call.responseHeaders.isNotEmpty)
            _CodeBlock(
              id: 'response_headers_$index',
              label: strings.responseHeaders(call.responseHeaders.length),
              lines: headerLines(call.responseHeaders),
            ),
          if (call.responseBody case final body? when body.isNotEmpty)
            _CodeBlock(
              id: 'response_body_$index',
              label: _bodyLabel(
                strings.responseBody,
                body,
                call.responseBodyTruncated,
              ),
              lines: bodyLines(body),
            )
          else if (!call.pending)
            none(strings.noneFor(strings.responseBody)),
          const SizedBox(height: 16),
          Row(
            children: [
              ExcludeSemantics(
                child: Icon(
                  redacted ? Icons.lock_outline : Icons.visibility_outlined,
                  size: 16,
                  color: redacted ? colors.muted : colors.status4xx,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  redacted
                      ? strings.redactionOn(call.masked)
                      : strings.redactionOff,
                  style: text.labelMedium!.copyWith(
                    color: redacted ? colors.muted : colors.status4xx,
                  ),
                ),
              ),
            ],
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: onHide,
              icon: const Icon(Icons.expand_less),
              label: Text(strings.hideRequest),
            ).withId('qa_lens.call.hide_$index'),
          ),
        ],
      ),
    );
  }

  static String _bodyLabel(String name, String body, bool truncated) {
    final json = _isJson(body) ? ' · JSON' : '';
    return '$name$json${truncated ? ' · …' : ''}';
  }

  static bool _isJson(String body) {
    try {
      final decoded = jsonDecode(body);
      return decoded is Map || decoded is List;
    } on FormatException {
      return false;
    }
  }

  static String _pretty(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map || decoded is List) {
        return const JsonEncoder.withIndent('  ').convert(decoded);
      }
    } on FormatException {
      // Not JSON: show it as it came.
    }
    return body;
  }
}

class _Line {
  const _Line(this.text, {this.marked = false});

  final String text;

  /// Holds a value redaction would have masked (shown when redaction is off).
  final bool marked;
}

/// A labelled code block: monospace, left to right in both directions, no
/// wrapping (it scrolls sideways), cut at 20 lines until "Show all".
class _CodeBlock extends StatefulWidget {
  const _CodeBlock({
    required this.id,
    required this.label,
    required this.lines,
    this.copyText,
    this.wrap = false,
  });

  /// Tells this block from the others on the screen, in semantic IDs.
  final String id;
  final String label;
  final List<_Line> lines;
  final String? copyText;
  final bool wrap;

  static const visibleLines = 20;

  @override
  State<_CodeBlock> createState() => _CodeBlockState();
}

class _CodeBlockState extends State<_CodeBlock> {
  bool _all = false;

  Future<void> _copy() async {
    final strings = QaStrings.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    await Clipboard.setData(
      ClipboardData(
        text: widget.copyText ?? widget.lines.map((l) => l.text).join('\n'),
      ),
    );
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(strings.copied),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final strings = QaStrings.of(context);
    final colors = QaColors.of(context);
    final text = Theme.of(context).textTheme;
    final cut = !_all && widget.lines.length > _CodeBlock.visibleLines;
    final shown = cut
        ? widget.lines.take(_CodeBlock.visibleLines).toList()
        : widget.lines;
    final style = TextStyle(
      fontFamily: 'JetBrainsMono',
      package: 'qa_lens',
      fontSize: 12,
      height: 18 / 12,
      color: colors.text,
    );

    Widget lineWidget(int i, _Line line) {
      final fade = cut && i >= shown.length - 2;
      return Container(
        padding: const EdgeInsets.only(left: 9),
        decoration: BoxDecoration(
          border: Border(
            left: BorderSide(
              color: line.marked ? colors.status4xx : const Color(0x00000000),
              width: 3,
            ),
          ),
        ),
        child: Opacity(
          opacity: fade ? (i == shown.length - 1 ? 0.3 : 0.6) : 1,
          child: Text(
            line.text.isEmpty ? ' ' : line.text,
            style: style,
            softWrap: widget.wrap,
          ),
        ),
      );
    }

    final body = Directionality(
      textDirection: TextDirection.ltr,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [for (final (i, line) in shown.indexed) lineWidget(i, line)],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Row(
            children: [
              Expanded(child: Text(widget.label, style: text.labelLarge)),
              IconButton(
                tooltip: strings.copy(widget.label.split(' · ').first),
                onPressed: _copy,
                icon: const Icon(Icons.content_copy_outlined, size: 20),
              ).withId('qa_lens.call.copy_${widget.id}'),
            ],
          ),
        ),
        Container(
          decoration: BoxDecoration(
            color: colors.sunken,
            borderRadius: BorderRadius.circular(8),
          ),
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: widget.wrap
              ? Padding(padding: const EdgeInsets.only(right: 12), child: body)
              : Scrollbar(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.only(right: 12, bottom: 6),
                    child: body,
                  ),
                ),
        ),
        if (cut)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: () => setState(() => _all = true),
              child: Text(strings.showAllLines(widget.lines.length)),
            ).withId('qa_lens.call.show_all_${widget.id}'),
          ),
      ],
    );
  }
}

class _LayoutIssueTile extends StatelessWidget {
  const _LayoutIssueTile({required this.issue});

  final LayoutIssue issue;

  @override
  Widget build(BuildContext context) {
    final colors = QaColors.of(context);
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (issue.count > 1)
            Text(
              '×${issue.count}',
              style: text.labelMedium!.copyWith(color: colors.status4xx),
            ),
          CodeBox(text: issue.message, size: 12),
          if (issue.location case final location?) ...[
            const SizedBox(height: 6),
            CodeBox(
              text: issue.widget == null
                  ? location
                  : '${issue.widget} · $location',
              size: 12,
              color: colors.status4xx,
            ),
          ],
        ],
      ),
    );
  }
}

class _ErrorTile extends StatelessWidget {
  const _ErrorTile({required this.index, required this.error});

  final int index;
  final CapturedError error;

  @override
  Widget build(BuildContext context) {
    final strings = QaStrings.of(context);
    final colors = QaColors.of(context);
    final text = Theme.of(context).textTheme;
    final frames = error.stack?.split('\n').take(3).join('\n');
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${strings.uncaughtError} · ${strings.timeWithSeconds(error.time)}'
            '${error.count > 1 ? ' · ×${error.count}' : ''}',
            style: text.labelMedium!.copyWith(color: colors.status5xx),
          ),
          const SizedBox(height: 6),
          CodeBox(text: error.message, size: 12),
          if (frames != null && frames.isNotEmpty) ...[
            const SizedBox(height: 6),
            CodeBox(text: frames, size: 12, color: colors.status5xx),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: () =>
                    Clipboard.setData(ClipboardData(text: error.stack ?? '')),
                icon: const Icon(Icons.content_copy_outlined, size: 20),
                label: Text(strings.copyStack),
              ).withId('qa_lens.capture_detail.copy_stack_$index'),
            ),
          ],
        ],
      ),
    );
  }
}
