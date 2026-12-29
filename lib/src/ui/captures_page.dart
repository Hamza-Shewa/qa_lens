import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:material_ui/material_ui.dart';
import 'package:qa_lens/src/semantic_id.dart';
import 'package:tidy_log/tidy_log.dart';

import '../domain/capture.dart';
import '../qa_lens_controller.dart';
import 'capture_detail_page.dart';
import 'l10n/qa_strings.dart';
import 'text_direction_of.dart';
import 'theme/qa_colors.dart';
import 'widgets/qa_chip.dart';

/// The saved captures, newest first (design MASTER §5.3).
class CapturesPage extends StatefulWidget {
  const CapturesPage({
    super.key,
    required this.controller,
    this.reportButton,
    this.onEdit,
  });

  static const routeName = 'qa_lens/captures';

  final QaLensController controller;

  /// The "Generate report" bar; hidden while there are no captures.
  final Widget? reportButton;

  /// Edits a saved capture; the detail page offers it when set.
  final Future<void> Function(Capture capture)? onEdit;

  @override
  State<CapturesPage> createState() => _CapturesPageState();
}

class _CapturesPageState extends State<CapturesPage> {
  /// Keyed by the capture itself, not its id: an edit makes a new [Capture],
  /// so a replaced screenshot is read again.
  final _thumbnails = <Capture, Future<Uint8List?>>{};

  /// How many screenshots are kept, for tests.
  @visibleForTesting
  int get debugThumbnailCount => _thumbnails.length;

  QaLensController get _controller => widget.controller;

  Future<Uint8List?> _thumbnail(Capture capture) =>
      _thumbnails[capture] ??= capture.hasScreenshot
      ? _controller.screenshotOf(capture.id)
      : Future.value();

  /// Whether [capture] was deleted. On failure the tester is told, and a
  /// swiped card slides back.
  Future<bool> _delete(Capture capture) async {
    final strings = QaStrings.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await _controller.delete(capture);
    } on Object catch (error, stack) {
      TidyLog.e(
        'Could not delete the capture',
        tag: 'qa_lens',
        error: error,
        stackTrace: stack,
      );
      _tell(messenger, strings.deleteFailed);
      return false;
    }
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(strings.captureDeleted),
          duration: const Duration(seconds: 5),
          persist: false,
          action: _UndoAction(
            label: strings.undo,
            onPressed: () => _undo(messenger, strings),
          ),
        ),
      );
    return true;
  }

  /// The snack bar is gone by the time the save ends, so [messenger] and
  /// [strings] are taken when Undo is tapped.
  Future<void> _undo(
    ScaffoldMessengerState messenger,
    QaStrings strings,
  ) async {
    try {
      await _controller.undoDelete();
    } on Object catch (error, stack) {
      TidyLog.e(
        'Could not restore the capture',
        tag: 'qa_lens',
        error: error,
        stackTrace: stack,
      );
      _tell(messenger, strings.undoFailed);
    }
  }

  static void _tell(ScaffoldMessengerState messenger, String message) =>
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message), persist: false));

  Future<void> _clearAll() async {
    final strings = QaStrings.of(context);
    final colors = QaColors.of(context);
    final count = _controller.captures.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(strings.clearAllTitle(count)),
        content: Text(strings.cannotBeUndone),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(strings.cancel),
          ).withId('qa_lens.captures.clear_all_cancel'),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: colors.blockerText),
            onPressed: () => Navigator.pop(context, true),
            child: Text(strings.delete),
          ).withId('qa_lens.captures.clear_all_confirm'),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await _controller.clear();
    } on Object catch (error, stack) {
      TidyLog.e(
        'Could not delete the captures',
        tag: 'qa_lens',
        error: error,
        stackTrace: stack,
      );
      _tell(messenger, strings.deleteFailed);
    } finally {
      // Some may be gone even when it failed half way.
      _thumbnails.clear();
    }
  }

  Future<void> _setCause(
    Capture capture,
    CapturedCall call,
    QaIssueOrigin? cause,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final strings = QaStrings.of(context);
    try {
      await _controller.setCallCause(capture, call.id, cause);
    } on Object catch (error, stack) {
      TidyLog.e(
        'Could not save the cause of a call',
        tag: 'qa_lens',
        error: error,
        stackTrace: stack,
      );
      _tell(messenger, strings.causeSaveFailed);
    }
  }

  Future<void> _open(Capture capture) async {
    // The capture as the detail page last showed it, which an edit changes.
    var shown = capture;
    final onEdit = widget.onEdit;
    final delete = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ListenableBuilder(
          listenable: _controller,
          builder: (_, _) {
            shown = _controller.captures.firstWhere(
              (c) => c.id == shown.id,
              orElse: () => shown,
            );
            final current = shown;
            return CaptureDetailPage(
              capture: current,
              screenshot: _thumbnail(current),
              redactionDisabled: !_controller.config.redact,
              onEdit: onEdit == null ? null : () => onEdit(current),
              onSetCause: (call, cause) => _setCause(current, call, cause),
            );
          },
        ),
      ),
    );
    if (delete == true && mounted) await _delete(shown);
  }

  @override
  Widget build(BuildContext context) {
    final strings = QaStrings.of(context);
    final colors = QaColors.of(context);
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        final captures = _controller.captures;
        // Edited and deleted versions are not shown again: let them go.
        final live = Set<Capture>.identity()..addAll(captures);
        _thumbnails.removeWhere((capture, _) => !live.contains(capture));
        return Scaffold(
          appBar: AppBar(
            leading: ModalRoute.of(context)?.impliesAppBarDismissal ?? false
                ? const BackButton().asLeading('qa_lens.captures.back')
                : null,
            title: Text(strings.captures),
            actions: [
              if (captures.isNotEmpty)
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: colors.blockerText,
                  ),
                  onPressed: _clearAll,
                  child: Text(strings.clearAll),
                ).withId('qa_lens.captures.clear_all'),
              const SizedBox(width: 8),
            ],
          ),
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!_controller.config.redact)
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
              Expanded(
                child: captures.isEmpty
                    ? (_controller.loaded
                          ? _Empty(failed: _controller.loadError != null)
                          : const Center(child: CircularProgressIndicator()))
                    : ListView(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                        children: [
                          _SummaryChips(captures: captures),
                          const SizedBox(height: 8),
                          Text(
                            strings.deleteHint,
                            style: Theme.of(context).textTheme.bodySmall!
                                .copyWith(color: colors.muted),
                          ),
                          const SizedBox(height: 12),
                          for (final (i, capture) in captures.indexed) ...[
                            _CaptureCard(
                              key: ValueKey(capture.id),
                              index: i,
                              capture: capture,
                              thumbnail: _thumbnail(capture),
                              onTap: () => _open(capture),
                              onDelete: () => _delete(capture),
                            ),
                            const SizedBox(height: 8),
                          ],
                        ],
                      ),
              ),
              if (captures.isNotEmpty && widget.reportButton != null)
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.surface,
                    border: Border(top: BorderSide(color: colors.border)),
                  ),
                  child: SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: widget.reportButton,
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Undo with a semantic ID. It stays the `action` of the snack bar, which moves
/// it under the message when the text is large.
class _UndoAction extends SnackBarAction {
  const _UndoAction({required super.label, required super.onPressed});

  @override
  State<SnackBarAction> createState() => _UndoActionState();
}

class _UndoActionState extends State<SnackBarAction> {
  @override
  Widget build(BuildContext context) => SnackBarAction(
    label: widget.label,
    onPressed: widget.onPressed,
  ).withId('qa_lens.captures.undo');
}

class _SummaryChips extends StatelessWidget {
  const _SummaryChips({required this.captures});

  final List<Capture> captures;

  @override
  Widget build(BuildContext context) {
    final strings = QaStrings.of(context);
    final colors = QaColors.of(context);
    final blockers = captures.where((c) => c.blocker).length;
    final failed = captures.fold(0, (n, c) => n + c.failedCalls);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        QaChip(
          label: strings.captureCount(captures.length),
          color: colors.text,
          tint: colors.sunken,
        ),
        if (blockers > 0)
          QaChip(
            label: strings.blockerCount(blockers),
            color: colors.blockerText,
            tint: colors.blockerTint,
          ),
        if (failed > 0) QaChip.failed(context, strings.failedCalls(failed)),
      ],
    );
  }
}

class _CaptureCard extends StatelessWidget {
  const _CaptureCard({
    super.key,
    required this.index,
    required this.capture,
    required this.thumbnail,
    required this.onTap,
    required this.onDelete,
  });

  /// The place in the list, 0 for the newest.
  final int index;
  final Capture capture;
  final Future<Uint8List?> thumbnail;
  final VoidCallback onTap;

  /// Deletes the capture; false when it could not.
  final Future<bool> Function() onDelete;

  String _semantics(QaStrings strings) {
    final failed = capture.failedCalls;
    final dups = capture.possibleDuplicates;
    return [
      if (capture.blocker) strings.blocker,
      capture.route.display,
      strings.time(capture.createdAt),
      [
        strings.httpCalls(capture.calls.length),
        if (failed > 0) strings.failed(failed),
        if (dups > 0) strings.possibleDuplicates(dups),
      ].join(', '),
      '${strings.noteLabel}: ${capture.note ?? strings.noNote}',
      '${strings.responsible}: ${strings.responsibleNames(capture.responsible).join('${strings.listComma} ')}',
    ].join('. ');
  }

  @override
  Widget build(BuildContext context) {
    final strings = QaStrings.of(context);
    final colors = QaColors.of(context);
    final text = Theme.of(context).textTheme;
    final failed = capture.failedCalls;
    final overflows = capture.layoutIssues
        .where((i) => i.kind == LayoutIssueKind.overflow)
        .length;
    final dups = capture.possibleDuplicates;
    final note = capture.note;

    return Dismissible(
      key: ValueKey('dismiss-${capture.id}'),
      direction: DismissDirection.endToStart,
      // Deleted before the card leaves: a failed delete slides it back.
      confirmDismiss: (_) => onDelete(),
      background: const SizedBox.shrink(),
      secondaryBackground: Container(
        decoration: BoxDecoration(
          color: colors.blockerFill,
          borderRadius: BorderRadius.circular(12),
        ),
        padding: const EdgeInsetsDirectional.only(end: 24),
        alignment: AlignmentDirectional.centerEnd,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.delete_outline, color: colors.onBlocker),
            const SizedBox(width: 8),
            Text(
              strings.delete,
              style: text.labelLarge!.copyWith(color: colors.onBlocker),
            ),
          ],
        ),
      ),
      // The card's tap target and the bin button are siblings in a Stack: the
      // bin sits above the InkWell at the end side, so tapping it never opens
      // the capture, and it stays its own button for screen readers next to
      // the card's single labelled node.
      child: Card(
        child: Stack(
          children: [
            Semantics(
              identifier: 'qa_lens.captures.open_$index',
              container: true,
              button: true,
              label: _semantics(strings),
              // ExcludeSemantics hides the InkWell's own tap, so give it here.
              onTap: onTap,
              customSemanticsActions: {
                CustomSemanticsAction(label: strings.delete): () =>
                    unawaited(onDelete()),
              },
              child: ExcludeSemantics(
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: onTap,
                  child: Padding(
                    // The end side leaves room for the 48dp bin button.
                    padding: const EdgeInsetsDirectional.fromSTEB(
                      12,
                      12,
                      48,
                      12,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _Thumbnail(future: thumbnail, width: 52, height: 96),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Directionality(
                                textDirection: TextDirection.ltr,
                                child: Text(
                                  // Not cut: the end is the screen itself.
                                  capture.route.display,
                                  textAlign:
                                      Directionality.of(context) ==
                                          TextDirection.rtl
                                      ? TextAlign.right
                                      : TextAlign.left,
                                  style: TextStyle(
                                    fontFamily: 'JetBrainsMono',
                                    package: 'qa_lens',
                                    fontSize: 12,
                                    height: 20 / 12,
                                    fontWeight: FontWeight.w500,
                                    color: colors.text,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 4),
                              if (note != null)
                                Text(
                                  note,
                                  textDirection: textDirectionOf(note),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: text.bodyMedium,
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
                              Wrap(
                                spacing: 8,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    strings.callsMeta(
                                      strings.time(capture.createdAt),
                                      capture.calls.length,
                                    ),
                                    style: text.labelSmall,
                                  ),
                                  if (failed > 0)
                                    QaChip.failed(
                                      context,
                                      strings.failed(failed),
                                    )
                                  else if (overflows > 0)
                                    QaChip.warning(
                                      context,
                                      strings.overflows(overflows),
                                    ),
                                  if (capture.blocker)
                                    QaChip.blocker(context, strings.blocker),
                                  QaChip.responsible(
                                    context,
                                    capture.responsible,
                                  ),
                                ],
                              ),
                              if (dups > 0) ...[
                                const SizedBox(height: 6),
                                Align(
                                  alignment: AlignmentDirectional.centerStart,
                                  child: QaChip.duplicate(
                                    context,
                                    strings.possibleDuplicates(dups),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            PositionedDirectional(
              top: 0,
              end: 0,
              child: IconButton(
                tooltip: strings.deleteCapture,
                onPressed: () => unawaited(onDelete()),
                style: IconButton.styleFrom(
                  foregroundColor: colors.muted,
                  minimumSize: const Size.square(48),
                ),
                icon: const Icon(Icons.delete_outline),
              ).withId('qa_lens.captures.delete_$index'),
            ),
          ],
        ),
      ),
    ).withGroupId('qa_lens.captures.card_$index');
  }
}

class _Thumbnail extends StatelessWidget {
  const _Thumbnail({
    required this.future,
    required this.width,
    required this.height,
  });

  final Future<Uint8List?> future;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final colors = QaColors.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: Container(
        width: width,
        height: height,
        foregroundDecoration: BoxDecoration(
          border: Border.all(color: colors.border),
          borderRadius: BorderRadius.circular(6),
        ),
        color: colors.sunken,
        child: FutureBuilder(
          future: future,
          builder: (context, snapshot) {
            final png = snapshot.data;
            if (png == null) {
              return Icon(Icons.image_outlined, color: colors.muted, size: 20);
            }
            return Image.memory(
              png,
              fit: BoxFit.cover,
              cacheWidth: (width * 3).round(),
              gaplessPlayback: true,
            );
          },
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({this.failed = false});

  /// The saved captures could not be read, so the list is empty only for now.
  final bool failed;

  @override
  Widget build(BuildContext context) {
    final strings = QaStrings.of(context);
    final colors = QaColors.of(context);
    final text = Theme.of(context).textTheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ExcludeSemantics(
              child: Container(
                width: 96,
                height: 96,
                decoration: BoxDecoration(
                  color: colors.accentTint,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  failed ? Icons.error_outline : Icons.photo_camera_outlined,
                  size: 40,
                  color: colors.accent,
                ),
              ),
            ),
            const SizedBox(height: 24),
            Text(
              failed ? strings.loadFailed : strings.noCaptures,
              style: text.headlineSmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              failed ? strings.loadFailedHint : strings.noCapturesHint,
              style: text.bodyMedium!.copyWith(color: colors.muted),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            OutlinedButton(
              onPressed: () => Navigator.of(context).maybePop(),
              child: Text(strings.backToApp),
            ).withId('qa_lens.captures.back_to_app'),
          ],
        ),
      ),
    );
  }
}
