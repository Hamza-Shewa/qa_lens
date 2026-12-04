import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter/physics.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'l10n/qa_strings.dart';
import 'theme/qa_colors.dart';

/// Where the button rests: the start or end edge, and how far down the
/// screen. Kept for the app session so the button stays where it was put.
@immutable
class FabDock {
  const FabDock({this.atEnd = true, this.fraction = 0.74});

  final bool atEnd;

  /// The button's top as a fraction of the room it can move in.
  final double fraction;

  static FabDock session = const FabDock();
}

/// The draggable capture button (design MASTER §5.1).
///
/// Tap captures the screen, long press opens the captures list, and a drag
/// of more than 8 dp moves it; on release it snaps to the nearest side.
/// Once there are captures, a list button with their count is docked under
/// it, so the list can be found without knowing about the long press.
class QaFloatingButton extends StatefulWidget {
  const QaFloatingButton({
    super.key,
    required this.count,
    required this.onCapture,
    required this.onOpenCaptures,
    this.busy = false,
  });

  /// Saved captures. When more than zero, the list button under the
  /// capture button shows it.
  final int count;
  final VoidCallback onCapture;
  final VoidCallback onOpenCaptures;

  /// Shows a ring while the capture is being collected.
  final bool busy;

  static const size = 56.0;
  static const liftedSize = 64.0;
  static const inset = 16.0;
  static const dragThreshold = 8.0;

  /// The list button's tap target, and its gap below the capture button.
  static const listTarget = Size(56, 48);
  static const listGap = 2.0;
  static const listButtonKey = ValueKey('qa_lens.listButton');

  @override
  State<QaFloatingButton> createState() => _QaFloatingButtonState();
}

class _QaFloatingButtonState extends State<QaFloatingButton> with SingleTickerProviderStateMixin {
  late final AnimationController _snap = AnimationController.unbounded(vsync: this)..addListener(_onSnap);
  FabDock _dock = FabDock.session;

  Offset? _down;
  Offset? _dragStart;
  Offset? _drag;
  Timer? _longPress;
  bool _longPressed = false;
  bool _pressed = false;
  bool _focused = false;
  double? _snapTop;

  bool get _dragging => _drag != null;

  @override
  void dispose() {
    _longPress?.cancel();
    _snap.dispose();
    super.dispose();
  }

  void _onSnap() => setState(() {});

  bool get _showList => widget.count > 0;

  // Room the button can move in, inside the safe area, leaving space for
  // the list button under it.
  Rect _room(Size screen, EdgeInsets padding) {
    final below = _showList ? QaFloatingButton.listGap + QaFloatingButton.listTarget.height : 0.0;
    return Rect.fromLTRB(
      padding.left + QaFloatingButton.inset,
      padding.top + QaFloatingButton.inset,
      math.max(
        padding.left + QaFloatingButton.inset,
        screen.width - padding.right - QaFloatingButton.inset - QaFloatingButton.size,
      ),
      math.max(
        padding.top + QaFloatingButton.inset,
        screen.height - padding.bottom - QaFloatingButton.inset - QaFloatingButton.size - below,
      ),
    );
  }

  Offset _restingOffset(Rect room, TextDirection direction) {
    final atRight = _dock.atEnd == (direction == TextDirection.ltr);
    final left = atRight ? room.right : room.left;
    return Offset(left, room.top + _dock.fraction * room.height);
  }

  void _onDown(PointerDownEvent event, Offset resting) {
    _snap.stop();
    _down = event.position;
    _dragStart = resting;
    _longPressed = false;
    setState(() => _pressed = true);
    _longPress = Timer(kLongPressTimeout, () {
      if (_dragging || _down == null) return;
      _longPressed = true;
      setState(() => _pressed = false);
      HapticFeedback.mediumImpact();
      widget.onOpenCaptures();
    });
  }

  void _onMove(PointerMoveEvent event, Rect room) {
    final down = _down;
    final start = _dragStart;
    if (down == null || start == null || _longPressed) return;
    final delta = event.position - down;
    if (!_dragging && delta.distance <= QaFloatingButton.dragThreshold) return;
    _longPress?.cancel();
    setState(() {
      _pressed = false;
      _drag = Offset(
        (start.dx + delta.dx).clamp(room.left, room.right),
        (start.dy + delta.dy).clamp(room.top, room.bottom),
      );
    });
  }

  void _onUp(Rect room, TextDirection direction, {required bool cancelled}) {
    _longPress?.cancel();
    final drag = _drag;
    final wasTap = !cancelled && drag == null && !_longPressed && _down != null;
    _down = null;
    setState(() {
      _pressed = false;
      _drag = null;
    });
    if (drag != null) {
      _settle(drag, room, direction);
    } else if (wasTap) {
      widget.onCapture();
    }
  }

  /// Snaps to the nearest side with a spring (stiffness 500, damping 30), or
  /// at once when the platform asks for reduced motion.
  void _settle(Offset at, Rect room, TextDirection direction) {
    final toRight = at.dx + QaFloatingButton.size / 2 > (room.left + room.right + QaFloatingButton.size) / 2;
    final fraction = room.height == 0 ? 0.0 : (at.dy - room.top) / room.height;
    _dock = FabDock.session = FabDock(atEnd: toRight == (direction == TextDirection.ltr), fraction: fraction);
    final target = toRight ? room.right : room.left;
    if (MediaQuery.disableAnimationsOf(context)) {
      _snap.value = target;
      _snapTop = null;
      return;
    }
    _snapTop = at.dy;
    _snap
      ..value = at.dx
      ..animateWith(SpringSimulation(const SpringDescription(mass: 1, stiffness: 500, damping: 30), at.dx, target, 0))
          .whenCompleteOrCancel(() => _snapTop = null);
  }

  void _moveToOtherSide() =>
      setState(() => _dock = FabDock.session = FabDock(atEnd: !_dock.atEnd, fraction: _dock.fraction));

  @override
  Widget build(BuildContext context) {
    final strings = QaStrings.of(context);
    final colors = QaColors.of(context);
    final direction = Directionality.of(context);
    final media = MediaQuery.of(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final room = _room(constraints.biggest, media.padding);
        final resting = _restingOffset(room, direction);
        final snapping = _snap.isAnimating && _snapTop != null;
        final at = _drag ?? (snapping ? Offset(_snap.value, _snapTop!) : resting);
        final lifted = _dragging;
        final size = lifted ? QaFloatingButton.liftedSize : QaFloatingButton.size;
        final grow = (size - QaFloatingButton.size) / 2;
        final nearRight = at.dx + QaFloatingButton.size / 2 > constraints.maxWidth / 2;

        return Stack(
          clipBehavior: Clip.none,
          children: [
            if (lifted) ...[
              Positioned(
                left: resting.dx,
                top: resting.dy,
                child: IgnorePointer(
                  child: CustomPaint(
                    size: const Size.square(QaFloatingButton.size),
                    painter: _DashedRing(colors.accent.withValues(alpha: 0.7)),
                  ),
                ),
              ),
              Positioned(
                left: nearRight ? constraints.maxWidth - 4 : 0,
                top: (at.dy + QaFloatingButton.size / 2 - 90).clamp(0, math.max(0.0, constraints.maxHeight - 180)),
                child: IgnorePointer(
                  child: Container(
                    width: 4,
                    height: 180,
                    decoration: BoxDecoration(color: colors.accent, borderRadius: BorderRadius.circular(2)),
                  ),
                ),
              ),
            ],
            Positioned(
              left: at.dx - grow,
              top: at.dy - grow,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _captureButton(strings, colors, room, direction, resting, size, lifted),
                  if (_showList) ...[
                    const SizedBox(height: QaFloatingButton.listGap),
                    _ListButton(count: widget.count, onTap: widget.onOpenCaptures, colors: colors),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _captureButton(
    QaStrings strings,
    QaColors colors,
    Rect room,
    TextDirection direction,
    Offset resting,
    double size,
    bool lifted,
  ) => Semantics(
    button: true,
    label: strings.captureThisScreen(widget.count),
    onTap: widget.onCapture,
    onLongPress: widget.onOpenCaptures,
    customSemanticsActions: {
      CustomSemanticsAction(label: strings.moveToOtherSide): _moveToOtherSide,
      CustomSemanticsAction(label: strings.openCaptures): widget.onOpenCaptures,
    },
    child: ExcludeSemantics(
      child: FocusableActionDetector(
        onShowFocusHighlight: (v) => setState(() => _focused = v),
        actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => widget.onCapture())},
        mouseCursor: SystemMouseCursors.click,
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (e) => _onDown(e, resting),
          onPointerMove: (e) => _onMove(e, room),
          onPointerUp: (_) => _onUp(room, direction, cancelled: false),
          onPointerCancel: (_) => _onUp(room, direction, cancelled: true),
          child: _FabBody(
            size: size,
            lifted: lifted,
            pressed: _pressed,
            focused: _focused,
            busy: widget.busy,
            colors: colors,
          ),
        ),
      ),
    ),
  );
}

/// "≡ 3" under the capture button: opens the captures list.
class _ListButton extends StatelessWidget {
  const _ListButton({required this.count, required this.onTap, required this.colors});

  final int count;
  final VoidCallback onTap;
  final QaColors colors;

  @override
  Widget build(BuildContext context) {
    final strings = QaStrings.of(context);
    const pill = StadiumBorder();
    return Semantics(
      button: true,
      label: strings.openCapturesWithCount(count),
      onTap: onTap,
      // No tooltip: this layer sits above the app, outside any Overlay. The
      // label above names it for screen readers.
      child: ExcludeSemantics(
        // The whole 56×48 area is the tap target; the pill drawn in it is
        // smaller so it reads as part of the capture button.
        child: GestureDetector(
          key: QaFloatingButton.listButtonKey,
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: SizedBox.fromSize(
            size: QaFloatingButton.listTarget,
            child: Center(
              child: Material(
                color: colors.card,
                shape: pill.copyWith(side: BorderSide(color: colors.control, width: 1.5)),
                elevation: 3,
                shadowColor: const Color(0x4D000000),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  customBorder: pill,
                  onTap: onTap,
                  child: SizedBox(
                    width: QaFloatingButton.listTarget.width,
                    height: 36,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.format_list_bulleted, size: 18, color: colors.text),
                        const SizedBox(width: 4),
                        Text(
                          count > 99 ? '99+' : '$count',
                          style: Theme.of(context).textTheme.labelLarge!
                              .copyWith(color: colors.text, fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FabBody extends StatelessWidget {
  const _FabBody({
    required this.size,
    required this.lifted,
    required this.pressed,
    required this.focused,
    required this.busy,
    required this.colors,
  });

  final double size;
  final bool lifted;
  final bool pressed;
  final bool focused;
  final bool busy;
  final QaColors colors;

  @override
  Widget build(BuildContext context) {
    final shadow = lifted
        ? const BoxShadow(color: Color(0x59000000), offset: Offset(0, 12), blurRadius: 24)
        : const BoxShadow(color: Color(0x4D000000), offset: Offset(0, 6), blurRadius: 16);
    return SizedBox.square(
      dimension: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 100),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: pressed
                    ? Color.alphaBlend(colors.onAccent.withValues(alpha: 0.16), colors.accent)
                    : colors.accent,
                boxShadow: [shadow],
                border: focused
                    ? Border.all(color: colors.focus, width: 2, strokeAlign: BorderSide.strokeAlignOutside)
                    : null,
              ),
              child: Icon(Icons.photo_camera_outlined, color: colors.onAccent, size: 24),
            ),
          ),
          if (busy)
            Positioned(
              left: -4,
              top: -4,
              width: size + 8,
              height: size + 8,
              child: CircularProgressIndicator(strokeWidth: 3, color: colors.accent),
            ),
        ],
      ),
    );
  }
}

class _DashedRing extends CustomPainter {
  _DashedRing(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    final radius = size.width / 2 - 1;
    const dashes = 16;
    const sweep = math.pi / dashes;
    for (var i = 0; i < dashes; i++) {
      canvas.drawArc(
        Rect.fromCircle(center: size.center(Offset.zero), radius: radius),
        i * 2 * sweep,
        sweep,
        false,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_DashedRing old) => old.color != color;
}
