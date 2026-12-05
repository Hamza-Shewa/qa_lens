import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:material_ui/material_ui.dart';
import 'package:tidy_log/tidy_log.dart';

import '../l10n/qa_strings.dart';
import '../theme/qa_colors.dart';
import 'markup.dart';

/// The full-screen mark-up editor for [png]. Pops with a [MarkupResult] on
/// Done and with null on Cancel, back or an edge swipe.
///
/// A full-screen dialog, so the iOS edge swipe never pops it while a stroke
/// starts near the edge.
MaterialPageRoute<MarkupResult> markupRoute(Uint8List png, {List<Mark> marks = const []}) =>
    MaterialPageRoute<MarkupResult>(
      fullscreenDialog: true,
      settings: const RouteSettings(name: MarkupPage.routeName),
      builder: (_) => MarkupPage(png: png, marks: marks),
    );

class MarkupPage extends StatefulWidget {
  const MarkupPage({super.key, required this.png, this.marks = const []});

  static const routeName = 'qa_lens/markup';

  /// The screenshot on screen, as large as it fits.
  static const imageKey = ValueKey('qa_lens/markup/image');

  /// The screenshot as it was captured; the marks are drawn over it.
  final Uint8List png;

  /// Marks from an earlier visit, which can still be undone.
  final List<Mark> marks;

  /// Whether [png] can be marked up: the editor needs a PNG's size.
  static bool canEdit(Uint8List? png) => png != null && pngSize(png) != null;

  @override
  State<MarkupPage> createState() => _MarkupPageState();
}

class _MarkupPageState extends State<MarkupPage> {
  late final _controller = MarkupController(imageSize: pngSize(widget.png)!, marks: widget.marks);
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onChange);
  }

  @override
  void dispose() {
    _controller
      ..removeListener(_onChange)
      ..dispose();
    super.dispose();
  }

  void _onChange() => setState(() {});

  /// Cancel and close: ask first when there are marks to lose.
  void _cancel() {
    if (_busy) return;
    if (_controller.hasMarks) {
      _confirmCancel();
    } else {
      Navigator.of(context).pop();
    }
  }

  Future<void> _confirmCancel() async {
    final strings = QaStrings.of(context);
    final colors = QaColors.of(context);
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(strings.discardMarkupTitle),
        content: Text(strings.discardMarkupBody),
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

  Future<void> _done() async {
    if (_busy) return;
    setState(() => _busy = true);
    final marks = _controller.marks;
    try {
      final png = await renderMarkup(widget.png, marks);
      if (mounted) Navigator.of(context).pop(MarkupResult(png: png, marks: marks));
    } on Object catch (error, stack) {
      TidyLog.e('Could not apply the mark-up', tag: 'qa_lens', error: error, stackTrace: stack);
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(QaStrings.of(context).markupFailed)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = QaStrings.of(context);
    final colors = QaColors.of(context);
    final c = _controller;
    final gestureInsets = MediaQuery.systemGestureInsetsOf(context);

    return PopScope<MarkupResult>(
      canPop: !c.hasMarks && !_busy,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy) _confirmCancel();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: strings.cancel,
            onPressed: _busy ? null : _cancel,
            icon: const Icon(Icons.close),
          ),
          title: Semantics(header: true, child: Text(strings.markUpScreenshot)),
          actions: [
            IconButton(
              tooltip: strings.undo,
              onPressed: c.canUndo && !_busy ? c.undo : null,
              icon: const Icon(Icons.undo_outlined),
            ),
            IconButton(
              tooltip: strings.clearMarks,
              onPressed: c.hasMarks && !_busy ? c.clear : null,
              icon: const Icon(Icons.layers_clear_outlined),
            ),
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 4, end: 12),
              child: FilledButton(
                onPressed: _busy ? null : _done,
                child: _busy
                    ? SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2.5, color: colors.onAccent),
                      )
                    : Text(strings.done),
              ),
            ),
          ],
        ),
        body: Column(
          children: [
            Expanded(
              child: ColoredBox(
                color: colors.sunken,
                child: Padding(
                  // Clear of the system back gesture at the screen's edges.
                  padding: EdgeInsets.fromLTRB(
                    math.max(16, gestureInsets.left),
                    16,
                    math.max(16, gestureInsets.right),
                    16,
                  ),
                  child: IgnorePointer(
                    ignoring: _busy,
                    child: _Canvas(png: widget.png, controller: c, label: strings.markupCanvas),
                  ),
                ),
              ),
            ),
            _Toolbar(controller: c, enabled: !_busy),
          ],
        ),
      ),
    );
  }
}

/// The screenshot, letterboxed, with the marks over it. Never mirrored: in
/// Arabic the screenshot and the drawing stay as they are.
class _Canvas extends StatelessWidget {
  const _Canvas({required this.png, required this.controller, required this.label});

  final Uint8List png;
  final MarkupController controller;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = QaColors.of(context);
    return Directionality(
      textDirection: TextDirection.ltr,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final fit = MarkupFit(controller.imageSize, constraints.biggest);
          return Semantics(
            image: true,
            label: label,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              dragStartBehavior: DragStartBehavior.down,
              onPanStart: (d) => controller.start(fit.toImage(d.localPosition)),
              onPanUpdate: (d) => controller.update(fit.toImage(d.localPosition)),
              onPanEnd: (_) => controller.end(),
              onPanCancel: controller.cancel,
              child: Stack(
                children: [
                  Positioned.fromRect(
                    rect: fit.rect,
                    child: DecoratedBox(
                      position: DecorationPosition.foreground,
                      decoration: BoxDecoration(border: Border.all(color: colors.border)),
                      child: RepaintBoundary(
                        child: CustomPaint(
                          key: MarkupPage.imageKey,
                          foregroundPainter: _MarksPainter(controller, fit.scale),
                          child: Image.memory(png, fit: BoxFit.fill, gaplessPlayback: true, excludeFromSemantics: true),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _MarksPainter extends CustomPainter {
  _MarksPainter(this.controller, this.scale) : super(repaint: controller);

  final MarkupController controller;
  final double scale;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..scale(scale);
    final current = controller.current;
    paintMarks(canvas, controller.imageSize, [...controller.marks, ?current]);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MarksPainter old) => old.controller != controller || old.scale != scale;
}

/// Tools, then colours. A plain Row, so it mirrors in Arabic.
class _Toolbar extends StatelessWidget {
  const _Toolbar({required this.controller, required this.enabled});

  final MarkupController controller;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final strings = QaStrings.of(context);
    final colors = QaColors.of(context);
    final c = controller;
    final names = {
      MarkupPalette.red: strings.colourRed,
      MarkupPalette.yellow: strings.colourYellow,
      MarkupPalette.blue: strings.colourBlue,
      MarkupPalette.black: strings.colourBlack,
    };

    Widget tool(MarkupTool tool, IconData icon, String label) => Expanded(
      child: _ToolButton(
        icon: icon,
        label: label,
        selected: c.tool == tool,
        onTap: enabled ? () => c.tool = tool : null,
      ),
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.card,
        border: Border(top: BorderSide(color: colors.border)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  tool(MarkupTool.pen, Icons.draw_outlined, strings.toolPen),
                  const SizedBox(width: 8),
                  tool(MarkupTool.box, Icons.crop_square_outlined, strings.toolBox),
                  const SizedBox(width: 8),
                  tool(MarkupTool.arrow, Icons.north_east_outlined, strings.toolArrow),
                  const SizedBox(width: 8),
                  tool(MarkupTool.hide, Icons.visibility_off_outlined, strings.toolHide),
                ],
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 48,
                child: c.tool == MarkupTool.hide
                    // Hide always fills black; say so instead of offering
                    // colours that would not apply.
                    ? Center(
                        child: Text(
                          strings.hideHint,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      )
                    : Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          for (final colour in MarkupPalette.colours) ...[
                            if (colour != MarkupPalette.colours.first) const SizedBox(width: 8),
                            _Swatch(
                              color: colour,
                              name: names[colour]!,
                              selected: c.color == colour,
                              onTap: enabled ? () => c.color = colour : null,
                            ),
                          ],
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A 56 dp tool button with its label; selected, it gets the accent tint
/// and an accent border, so the state is not shown by colour alone.
class _ToolButton extends StatelessWidget {
  const _ToolButton({required this.icon, required this.label, required this.selected, required this.onTap});

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = QaColors.of(context);
    final text = Theme.of(context).textTheme;
    final radius = BorderRadius.circular(12);
    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: Material(
        color: selected ? colors.accentTint : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: selected ? colors.accent : Colors.transparent, width: 1.5),
        ),
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  ExcludeSemantics(child: Icon(icon, color: selected ? colors.accent : colors.text)),
                  const SizedBox(height: 2),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.labelMedium!.copyWith(color: selected ? colors.text : colors.muted),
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

/// A 48 dp colour button. The selected one has a ring and a check mark.
class _Swatch extends StatelessWidget {
  const _Swatch({required this.color, required this.name, required this.selected, required this.onTap});

  final Color color;
  final String name;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = QaColors.of(context);
    final onColour = color.computeLuminance() > 0.4 ? Colors.black : Colors.white;
    // One node: the tooltip names the colour for screen readers.
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: Tooltip(
        message: name,
        child: InkResponse(
          onTap: onTap,
          radius: 24,
          child: SizedBox.square(
            dimension: 48,
            child: Center(
              child: Container(
                width: 36,
                height: 36,
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: selected ? colors.text : Colors.transparent, width: 2),
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                    border: Border.all(color: colors.control),
                  ),
                  child: selected ? Icon(Icons.check, size: 16, color: onColour) : null,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
