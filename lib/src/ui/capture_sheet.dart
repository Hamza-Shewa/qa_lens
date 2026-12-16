import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../domain/capture.dart';
import '../domain/departments.dart';
import '../qa_lens_controller.dart';
import 'calls_page.dart';
import 'l10n/qa_strings.dart';
import 'markup/markup.dart';
import 'markup/markup_page.dart';
import 'text_direction_of.dart';
import 'theme/qa_colors.dart';
import 'widgets/qa_chip.dart';
import 'widgets/responsible_field.dart';

/// What the tester chose in the capture sheet.
@immutable
class CaptureReview {
  const CaptureReview({this.note, this.responsible = const [], this.blocker = false, this.markup});

  final String? note;

  /// The departments that should fix it; empty when it is unknown.
  final List<String> responsible;
  final bool blocker;

  /// The marked-up screenshot, or null when the tester left it as it was.
  final MarkupResult? markup;
}

/// The "New capture" sheet (design MASTER §5.2), and with [saved] the sheet
/// that edits a saved capture. Pops with a [CaptureReview] on save and with
/// null when the capture or the changes are discarded.
ModalBottomSheetRoute<CaptureReview> captureSheetRoute(
  BuildContext context,
  CaptureDraft draft, {
  required List<String> departments,
  VoidCallback? onOpenCaptures,
  CaptureReview? saved,
  CaptureReview? initial,
}) {
  final theme = Theme.of(context);
  return ModalBottomSheetRoute<CaptureReview>(
    builder: (_) => CaptureSheet(
      draft: draft,
      departments: departments,
      onOpenCaptures: onOpenCaptures,
      saved: saved,
      initial: initial,
    ),
    isScrollControlled: true,
    useSafeArea: true,
    // The sheet handles its own drag so that a typed note is never lost
    // without the "Discard this capture?" question.
    enableDrag: false,
    showDragHandle: false,
    backgroundColor: theme.bottomSheetTheme.modalBackgroundColor,
    modalBarrierColor: QaColors.of(context).scrim,
    barrierLabel: MaterialLocalizations.of(context).scrimLabel,
    settings: const RouteSettings(name: 'qa_lens/capture'),
    sheetAnimationStyle: AnimationStyle(
      duration: const Duration(milliseconds: 250),
      curve: Curves.decelerate,
      reverseDuration: const Duration(milliseconds: 180),
      reverseCurve: Curves.easeIn,
    ),
  );
}

class CaptureSheet extends StatefulWidget {
  const CaptureSheet({
    super.key,
    required this.draft,
    required this.departments,
    this.onOpenCaptures,
    this.saved,
    this.initial,
  });

  final CaptureDraft draft;

  /// The departments offered as responsible; any other can be added.
  final List<String> departments;

  /// The list button in the header; null hides it.
  final VoidCallback? onOpenCaptures;

  /// What the tester entered, as saved, when editing a saved capture; null
  /// for a new one.
  final CaptureReview? saved;

  /// What the tester had entered before, when the sheet is shown again
  /// after a save failed.
  final CaptureReview? initial;

  static const noteMaxLength = 500;

  @override
  State<CaptureSheet> createState() => _CaptureSheetState();
}

class _CaptureSheetState extends State<CaptureSheet> {
  late final _note = TextEditingController(text: (widget.initial ?? widget.saved)?.note);

  /// The checkboxes: the departments offered, then those the tester adds.
  late List<String> _departments;
  late final Set<String> _ticked;
  final _otherDepartment = TextEditingController();
  final _scroll = ScrollController();
  late bool _blocker = (widget.initial ?? widget.saved)?.blocker ?? false;
  late MarkupResult? _markup = widget.initial?.markup;
  bool _scrolled = false;
  double _dragOffset = 0;

  @override
  void initState() {
    super.initState();
    final responsible = (widget.initial ?? widget.saved)?.responsible ?? const [];
    _departments = departmentNames([...widget.departments.map(QaStrings.namedDepartment).nonNulls, ...responsible]);
    _ticked = responsible.map(_listed).toSet();
    _note.addListener(() => setState(() {}));
    _otherDepartment.addListener(() => setState(() {}));
    _scroll.addListener(() {
      final scrolled = _scroll.hasClients && _scroll.offset > 0;
      if (scrolled != _scrolled) setState(() => _scrolled = scrolled);
    });
  }

  @override
  void dispose() {
    _note.dispose();
    _otherDepartment.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// [department] as its checkbox names it, when it has one.
  String _listed(String department) =>
      _departments.firstWhere((d) => sameDepartment(d, department), orElse: () => department);

  /// The ticked departments, in the order shown, and one typed but not added
  /// yet: saving must not lose it.
  List<String> get _responsible {
    final typed = QaStrings.namedDepartment(_otherDepartment.text);
    return departmentNames([..._departments.where(_ticked.contains), if (typed != null) _listed(typed)]);
  }

  /// One was typed out, not only ticked on the list that is a tap away.
  bool get _typedDepartment =>
      _responsible.any((name) => !widget.departments.any((department) => sameDepartment(department, name)));

  void _toggleDepartment(String department) => setState(() {
    if (!_ticked.remove(department)) _ticked.add(department);
  });

  /// Gives the typed department a ticked checkbox, or ticks the one it has.
  void _addDepartment() {
    final typed = QaStrings.namedDepartment(_otherDepartment.text);
    if (typed != null) {
      final department = _listed(typed);
      _departments = departmentNames([..._departments, department]);
      _ticked.add(department);
    }
    // Its listener rebuilds the sheet.
    _otherDepartment.clear();
  }

  bool get _hasText => _note.text.trim().isNotEmpty;

  /// Something the tester would lose by leaving: a note, a typed department
  /// or a mark-up, or when editing, anything that differs from what is saved.
  /// On a new capture a department from the list, like Blocker, is quick to
  /// set again and is not asked about.
  bool get _dirty {
    final saved = widget.saved;
    if (saved == null) return _hasText || _typedDepartment || _markup != null;
    return _note.text.trim() != (saved.note ?? '') ||
        !sameDepartments(_responsible, saved.responsible) ||
        _blocker != saved.blocker ||
        _markup != null;
  }

  void _save() =>
      Navigator.of(context)
          .pop(CaptureReview(note: _note.text, responsible: _responsible, blocker: _blocker, markup: _markup));

  /// Opens the editor on the screenshot as captured, with the marks made so
  /// far, so they can still be undone.
  Future<void> _markUp() async {
    final original = widget.draft.screenshotPng;
    if (original == null) return;
    final result = await Navigator.of(context).push(markupRoute(original, marks: _markup?.marks ?? const []));
    // Cancel keeps what was there; Done with no marks is the original again.
    if (result == null || !mounted) return;
    setState(() => _markup = result.marks.isEmpty ? null : result);
  }

  /// The sheet stays underneath, with what was typed.
  void _viewCalls() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: CallsPage.routeName),
      builder: (_) => CallsPage(calls: widget.draft.calls, redacted: widget.draft.environment.redacted),
    ),
  );

  /// Close, Discard and swipe down. They read the note directly rather than
  /// through PopScope, which only learns about new text on the next frame;
  /// PopScope covers back and the scrim.
  void _leave() {
    if (_dirty) {
      _confirmDiscard();
    } else {
      Navigator.of(context).pop();
    }
  }

  Future<void> _confirmDiscard() async {
    final strings = QaStrings.of(context);
    final colors = QaColors.of(context);
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(widget.saved == null ? strings.discardTitle : strings.discardChangesTitle),
        content: Text(
          widget.saved != null
              ? strings.discardChangesBody
              : _typedDepartment
              ? strings.discardEntriesBody
              : !_hasText
              ? strings.discardMarkupOnlyBody
              : _markup != null
              ? strings.discardNoteAndMarkupBody
              : strings.discardBody,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(strings.keepEditing)),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: colors.blockerText),
            onPressed: () => Navigator.pop(context, true),
            child: Text(strings.discard),
          ),
        ],
      ),
    );
    if (discard == true && mounted) Navigator.of(context).pop();
  }

  void _onDragUpdate(DragUpdateDetails details) =>
      setState(() => _dragOffset = (_dragOffset + details.delta.dy).clamp(0, double.infinity));

  void _onDragEnd(DragEndDetails details) {
    final height = context.size?.height ?? 1;
    final dismiss = details.velocity.pixelsPerSecond.dy > 700 || _dragOffset > height * 0.3;
    setState(() => _dragOffset = 0);
    if (dismiss) _leave();
  }

  @override
  Widget build(BuildContext context) {
    final strings = QaStrings.of(context);
    final colors = QaColors.of(context);
    final text = Theme.of(context).textTheme;
    final draft = widget.draft;
    final editing = widget.saved != null;

    return PopScope<CaptureReview>(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmDiscard();
      },
      child: Transform.translate(
        offset: Offset(0, _dragOffset),
        child: Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onVerticalDragUpdate: _onDragUpdate,
                onVerticalDragEnd: _onDragEnd,
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 8, bottom: 4),
                      child: Container(
                        width: 32,
                        height: 4,
                        decoration: BoxDecoration(color: colors.control, borderRadius: BorderRadius.circular(2)),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsetsDirectional.only(start: 16, end: 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Semantics(
                              header: true,
                              child: Text(editing ? strings.editCapture : strings.newCapture, style: text.titleLarge),
                            ),
                          ),
                          if (widget.onOpenCaptures != null)
                            IconButton(
                              tooltip: strings.openCaptures,
                              onPressed: widget.onOpenCaptures,
                              icon: const Icon(Icons.list),
                            ),
                          IconButton(tooltip: strings.close, onPressed: _leave, icon: const Icon(Icons.close)),
                        ],
                      ),
                    ),
                    if (_scrolled) const Divider(),
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(strings.route, style: text.labelLarge!.copyWith(color: colors.muted)),
                      const SizedBox(height: 4),
                      Semantics(
                        label: '${strings.route}: ${draft.route.display}',
                        child: ExcludeSemantics(child: CodeBox(text: draft.route.display)),
                      ),
                      const SizedBox(height: 16),
                      _Summary(
                        draft: draft,
                        png: _markup?.png ?? draft.screenshotPng,
                        onMarkUp: MarkupPage.canEdit(draft.screenshotPng) ? _markUp : null,
                        onViewCalls: draft.calls.isEmpty ? null : _viewCalls,
                      ),
                      const SizedBox(height: 24),
                      TextField(
                        controller: _note,
                        textDirection: textDirectionOf(_note.text),
                        maxLength: CaptureSheet.noteMaxLength,
                        minLines: 3,
                        maxLines: 6,
                        keyboardType: TextInputType.multiline,
                        textCapitalization: TextCapitalization.sentences,
                        style: text.bodyLarge,
                        decoration: InputDecoration(
                          labelText: strings.noteLabel,
                          hintText: strings.noteHint,
                          helperText: strings.noteHelper,
                        ),
                      ),
                      const SizedBox(height: 16),
                      // Above the checkboxes, which would push it out of sight.
                      _BlockerRow(value: _blocker, onChanged: (v) => setState(() => _blocker = v)),
                      const SizedBox(height: 16),
                      ResponsibleField(
                        departments: _departments,
                        ticked: _ticked,
                        onToggle: _toggleDepartment,
                        other: _otherDepartment,
                        onAdd: _addDepartment,
                      ),
                    ],
                  ),
                ),
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: colors.border)),
                ),
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: _leave,
                            child: Text(editing ? strings.cancel : strings.discard),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: FilledButton(
                            onPressed: _save,
                            child: Text(editing ? strings.saveChanges : strings.saveCapture),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({required this.draft, required this.png, this.onMarkUp, this.onViewCalls});

  final CaptureDraft draft;

  /// The screenshot as it will be saved: marked up, or as captured.
  final Uint8List? png;

  /// Opens the mark-up editor; null when the screenshot cannot be edited.
  final VoidCallback? onMarkUp;

  /// Opens the list of HTTP calls; null when there are none.
  final VoidCallback? onViewCalls;

  @override
  Widget build(BuildContext context) {
    final strings = QaStrings.of(context);
    final colors = QaColors.of(context);
    final text = Theme.of(context).textTheme;
    final failed = draft.calls.where((c) => c.failed).length;
    final duplicates = draft.calls.where((c) => c.possibleDuplicate).length;
    final overflows = draft.layoutIssues.where((i) => i.kind == LayoutIssueKind.overflow).length;
    final otherIssues = draft.layoutIssues.length - overflows;
    final png = this.png;
    final onMarkUp = this.onMarkUp;

    Widget line(IconData icon, Color color, String label, [List<Widget> chips = const [], Widget? trailing]) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: ExcludeSemantics(child: Icon(icon, size: 20, color: color)),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(label, style: text.bodyMedium),
                ...chips,
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );

    /// A line that opens something: 48 dp high, with a chevron.
    Widget link(VoidCallback onTap, IconData icon, String label, List<Widget> chips) => MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                line(icon, colors.accent, label, chips, Icon(Icons.chevron_right, size: 20, color: colors.accent)),
              ],
            ),
          ),
        ),
      ),
    );

    final callChips = [
      if (failed > 0) QaChip.failed(context, strings.failed(failed)),
      if (duplicates > 0) QaChip.duplicate(context, strings.possibleDuplicates(duplicates)),
    ];
    final onViewCalls = this.onViewCalls;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (png != null) ...[
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // The thumbnail opens the editor too; the button below is the
              // one screen readers get.
              ExcludeSemantics(
                child: GestureDetector(
                  onTap: onMarkUp,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: DecoratedBox(
                      position: DecorationPosition.foreground,
                      decoration: BoxDecoration(
                        border: Border.all(color: colors.border),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Image.memory(
                        png,
                        width: 56,
                        height: 100,
                        fit: BoxFit.cover,
                        cacheWidth: 168,
                        gaplessPlayback: true,
                      ),
                    ),
                  ),
                ),
              ),
              if (onMarkUp != null)
                TextButton.icon(
                  onPressed: onMarkUp,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  icon: const Icon(Icons.draw_outlined, size: 20),
                  label: Semantics(
                    label: strings.markUpScreenshot,
                    excludeSemantics: true,
                    child: Text(strings.markUp),
                  ),
                ),
            ],
          ),
          const SizedBox(width: 12),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!draft.environment.networkCapture)
                line(Icons.swap_horiz, colors.muted, strings.networkCaptureUnavailable)
              else if (onViewCalls != null)
                link(onViewCalls, Icons.swap_horiz, strings.httpCalls(draft.calls.length), callChips)
              else
                line(Icons.swap_horiz, colors.muted, strings.httpCalls(draft.calls.length)),
              if (draft.hiddenImageCalls > 0)
                line(Icons.image_outlined, colors.muted, strings.imageRequests(draft.hiddenImageCalls)),
              if (overflows > 0)
                line(Icons.warning_amber_outlined, colors.status4xx, strings.layoutOverflows(overflows)),
              if (otherIssues > 0)
                line(Icons.warning_amber_outlined, colors.status4xx, '${strings.layoutIssues} · $otherIssues'),
              if (draft.errors.isNotEmpty)
                line(Icons.error_outline, colors.status5xx, strings.uncaughtErrors(draft.errors.length)),
              if (!draft.environment.layoutChecks)
                line(Icons.info_outline, colors.muted, strings.layoutChecksDebugOnly),
            ],
          ),
        ),
      ],
    );
  }
}

/// A 64 dp row; the whole row toggles. On, it turns the blocker tint with a
/// border, and the switch shows a check, so the state never rests on colour.
class _BlockerRow extends StatelessWidget {
  const _BlockerRow({required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final strings = QaStrings.of(context);
    final colors = QaColors.of(context);
    final text = Theme.of(context).textTheme;
    final radius = BorderRadius.circular(12);
    return MergeSemantics(
      child: Material(
        color: value ? colors.blockerTint : colors.card,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: value ? colors.blockerText : colors.border),
        ),
        child: InkWell(
          borderRadius: radius,
          onTap: () => onChanged(!value),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(
              padding: const EdgeInsetsDirectional.only(start: 16, end: 8, top: 8, bottom: 8),
              child: Row(
                children: [
                  ExcludeSemantics(child: Icon(Icons.flag_outlined, color: value ? colors.blockerText : colors.muted)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          strings.blocker,
                          style: text.titleSmall!.copyWith(color: value ? colors.blockerText : colors.text),
                        ),
                        Text(strings.blockerHint, style: text.bodySmall),
                      ],
                    ),
                  ),
                  Switch(
                    value: value,
                    onChanged: onChanged,
                    activeTrackColor: colors.blockerFill,
                    activeThumbColor: colors.onBlocker,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
