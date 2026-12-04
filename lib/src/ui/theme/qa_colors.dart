import 'package:material_ui/material_ui.dart';

/// qa_lens's colour tokens (design MASTER §2), checked for contrast: every
/// text pair is at least 4.5:1 and every non-text pair at least 3:1.
///
/// They come from the device brightness, never from the host app's theme.
@immutable
class QaColors extends ThemeExtension<QaColors> {
  const QaColors({
    required this.surface,
    required this.card,
    required this.sunken,
    required this.text,
    required this.muted,
    required this.border,
    required this.control,
    required this.accent,
    required this.onAccent,
    required this.accentTint,
    required this.blockerFill,
    required this.onBlocker,
    required this.blockerText,
    required this.blockerTint,
    required this.focus,
    required this.status2xx,
    required this.status2xxTint,
    required this.status3xx,
    required this.status3xxTint,
    required this.status4xx,
    required this.status4xxTint,
    required this.status5xx,
    required this.status5xxTint,
    required this.inverse,
    required this.onInverse,
    required this.inverseAction,
    required this.scrim,
    required this.flash,
  });

  static const light = QaColors(
    surface: Color(0xFFF8FAFC),
    card: Color(0xFFFFFFFF),
    sunken: Color(0xFFF1F5F9),
    text: Color(0xFF0F172A),
    muted: Color(0xFF475569),
    border: Color(0xFFE2E8F0),
    control: Color(0xFF64748B),
    accent: Color(0xFF15803D),
    onAccent: Color(0xFFFFFFFF),
    accentTint: Color(0xFFE0F7E8),
    blockerFill: Color(0xFFDC2626),
    onBlocker: Color(0xFFFFFFFF),
    blockerText: Color(0xFFB91C1C),
    blockerTint: Color(0xFFFDE5E5),
    focus: Color(0xFF2563EB),
    status2xx: Color(0xFF166534),
    status2xxTint: Color(0xFFE0F7E8),
    status3xx: Color(0xFF1D4ED8),
    status3xxTint: Color(0xFFE4EEFE),
    status4xx: Color(0xFF92400E),
    status4xxTint: Color(0xFFFEF1DD),
    status5xx: Color(0xFFB91C1C),
    status5xxTint: Color(0xFFFDE5E5),
    inverse: Color(0xFF1E293B),
    onInverse: Color(0xFFF8FAFC),
    inverseAction: Color(0xFF4ADE80),
    scrim: Color(0x730F172A),
    flash: Color(0xBFFFFFFF),
  );

  static const dark = QaColors(
    surface: Color(0xFF0F172A),
    card: Color(0xFF1E293B),
    sunken: Color(0xFF0F172A),
    text: Color(0xFFF8FAFC),
    muted: Color(0xFF94A3B8),
    border: Color(0xFF334155),
    control: Color(0xFF64748B),
    accent: Color(0xFF22C55E),
    onAccent: Color(0xFF0F172A),
    accentTint: Color(0xFF122F31),
    blockerFill: Color(0xFFDC2626),
    onBlocker: Color(0xFFFFFFFF),
    blockerText: Color(0xFFF87171),
    blockerTint: Color(0xFF3A2433),
    focus: Color(0xFF60A5FA),
    status2xx: Color(0xFF4ADE80),
    status2xxTint: Color(0xFF173A36),
    status3xx: Color(0xFF60A5FA),
    status3xxTint: Color(0xFF233759),
    status4xx: Color(0xFFFBBF24),
    status4xxTint: Color(0xFF403C33),
    status5xx: Color(0xFFF87171),
    status5xxTint: Color(0xFF3F2D3C),
    inverse: Color(0xFFF8FAFC),
    onInverse: Color(0xFF0F172A),
    inverseAction: Color(0xFF15803D),
    scrim: Color(0x99000000),
    flash: Color(0x59FFFFFF),
  );

  /// Page background.
  final Color surface;

  /// Cards and sheets.
  final Color card;

  /// Inputs, code boxes and the route box.
  final Color sunken;
  final Color text;

  /// Secondary text: helper lines, meta, captions.
  final Color muted;

  /// Decorative dividers and card outlines only; never a control's edge.
  final Color border;

  /// Edges of inputs, switch tracks and outlined buttons.
  final Color control;
  final Color accent;
  final Color onAccent;

  /// Behind an accent icon (empty state badge) or a selected option.
  final Color accentTint;
  final Color blockerFill;
  final Color onBlocker;

  /// Blocker and destructive text: Clear all, Delete capture.
  final Color blockerText;
  final Color blockerTint;

  /// The 2 dp focus ring and the caret.
  final Color focus;
  final Color status2xx;
  final Color status2xxTint;
  final Color status3xx;
  final Color status3xxTint;

  /// Also "Possible duplicate", "Secrets visible" and layout-issue file:line.
  final Color status4xx;
  final Color status4xxTint;

  /// Also failed calls and error file:line.
  final Color status5xx;
  final Color status5xxTint;

  /// Snackbars and the "Capturing…" toast.
  final Color inverse;
  final Color onInverse;
  final Color inverseAction;

  /// Behind the capture sheet.
  final Color scrim;

  /// The 150 ms capture flash.
  final Color flash;

  static QaColors of(BuildContext context) => Theme.of(context).extension<QaColors>()!;

  /// The text and tint colours for an HTTP status, or for a call that failed
  /// without one.
  ({Color text, Color tint}) status(int? code) => switch (code) {
    null => (text: status5xx, tint: status5xxTint),
    < 300 => (text: status2xx, tint: status2xxTint),
    < 400 => (text: status3xx, tint: status3xxTint),
    < 500 => (text: status4xx, tint: status4xxTint),
    _ => (text: status5xx, tint: status5xxTint),
  };

  @override
  QaColors copyWith() => this;

  /// Tokens switch with the brightness rather than animate between themes.
  @override
  QaColors lerp(QaColors? other, double t) => other == null || t < 0.5 ? this : other;
}
