import 'package:material_ui/material_ui.dart';

import 'qa_colors.dart';

/// The theme for every qa_lens screen (design MASTER §2–4).
///
/// It is built from qa_lens's own tokens and bundled fonts, so the host
/// app's theme and fonts never leak in.
abstract final class QaLensTheme {
  static const package = 'qa_lens';
  static const sans = 'IBMPlexSans';
  static const arabic = 'IBMPlexSansArabic';
  static const mono = 'JetBrainsMono';

  static ThemeData of(Brightness brightness) {
    final c = brightness == Brightness.dark ? QaColors.dark : QaColors.light;
    final scheme = ColorScheme(
      brightness: brightness,
      primary: c.accent,
      onPrimary: c.onAccent,
      primaryContainer: c.accentTint,
      onPrimaryContainer: c.text,
      secondary: c.accent,
      onSecondary: c.onAccent,
      error: c.blockerFill,
      onError: c.onBlocker,
      errorContainer: c.blockerTint,
      onErrorContainer: c.blockerText,
      surface: c.card,
      onSurface: c.text,
      onSurfaceVariant: c.muted,
      surfaceContainerLowest: c.card,
      surfaceContainerLow: c.card,
      surfaceContainer: c.card,
      surfaceContainerHigh: c.card,
      surfaceContainerHighest: c.sunken,
      outline: c.control,
      outlineVariant: c.border,
      inverseSurface: c.inverse,
      onInverseSurface: c.onInverse,
      inversePrimary: c.inverseAction,
      scrim: c.scrim,
      shadow: const Color(0xFF000000),
      surfaceTint: const Color(0x00000000),
    );
    final text = _textTheme(c);
    final shape12 = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
    const target = Size(48, 48);
    final label = text.labelLarge!.copyWith(fontSize: 16);

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      fontFamily: sans,
      fontFamilyFallback: const [arabic],
      package: package,
      textTheme: text,
      scaffoldBackgroundColor: c.surface,
      canvasColor: c.surface,
      dividerColor: c.border,
      focusColor: c.focus.withValues(alpha: 0.12),
      materialTapTargetSize: MaterialTapTargetSize.padded,
      visualDensity: VisualDensity.standard,
      extensions: [c],
      // Not the predictive back transition on Android: the QaLens back
      // observer alone handles a back swipe while a qa_lens page is open
      // (see _BackObserver in qa_lens.dart), so a page never pops twice.
      pageTransitionsTheme: PageTransitionsTheme(
        builders: {
          ...const PageTransitionsTheme().builders,
          TargetPlatform.android: const FadeForwardsPageTransitionsBuilder(),
        },
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: c.surface,
        foregroundColor: c.text,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: text.titleLarge,
      ),
      iconTheme: IconThemeData(color: c.text, size: 24),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(minimumSize: target, foregroundColor: c.text),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(64, 48),
          shape: shape12,
          backgroundColor: c.accent,
          foregroundColor: c.onAccent,
          textStyle: label,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(64, 48),
          shape: shape12,
          foregroundColor: c.text,
          side: BorderSide(color: c.control),
          textStyle: label,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          shape: shape12,
          foregroundColor: c.accent,
          textStyle: text.labelLarge,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.sunken,
        floatingLabelBehavior: FloatingLabelBehavior.always,
        labelStyle: text.labelLarge!.copyWith(color: c.text),
        floatingLabelStyle: text.labelLarge!.copyWith(color: c.text),
        hintStyle: text.bodyLarge!.copyWith(color: c.muted),
        helperStyle: text.bodySmall,
        counterStyle: text.bodySmall,
        contentPadding: const EdgeInsets.all(16),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: c.control),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: c.control),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: c.focus, width: 2),
        ),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: c.focus,
        selectionColor: c.focus.withValues(alpha: 0.3),
        selectionHandleColor: c.focus,
      ),
      cardTheme: CardThemeData(
        color: c.card,
        elevation: 1,
        shadowColor: const Color(0x0F000000),
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: c.border),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.card,
        modalBackgroundColor: c.card,
        modalBarrierColor: c.scrim,
        showDragHandle: true,
        dragHandleColor: c.control,
        dragHandleSize: const Size(32, 4),
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
        elevation: 8,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: c.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        titleTextStyle: text.titleLarge,
        contentTextStyle: text.bodyLarge!.copyWith(color: c.muted),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: c.inverse,
        contentTextStyle: text.bodyMedium!.copyWith(color: c.onInverse),
        actionTextColor: c.inverseAction,
        behavior: SnackBarBehavior.floating,
        shape: shape12,
        elevation: 4,
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
        labelStyle: text.labelMedium,
        side: BorderSide.none,
      ),
      dividerTheme: DividerThemeData(color: c.border, thickness: 1, space: 1),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: c.accent, linearTrackColor: c.border),
      switchTheme: SwitchThemeData(
        trackOutlineColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? null : c.control),
        thumbIcon: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? const Icon(Icons.check, size: 16) : null,
        ),
      ),
      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.accent : c.control),
      ),
    );
  }

  /// Sizes and weights from MASTER §3.
  static TextTheme _textTheme(QaColors c) {
    TextStyle style(double size, double line, FontWeight weight, Color color) => TextStyle(
      fontFamily: sans,
      fontFamilyFallback: const [arabic],
      package: package,
      fontSize: size,
      height: line / size,
      fontWeight: weight,
      color: color,
      leadingDistribution: TextLeadingDistribution.even,
    );
    return TextTheme(
      titleLarge: style(20, 28, FontWeight.w600, c.text),
      headlineSmall: style(18, 24, FontWeight.w600, c.text),
      titleMedium: style(16, 24, FontWeight.w600, c.text),
      titleSmall: style(14, 20, FontWeight.w600, c.text),
      bodyLarge: style(16, 24, FontWeight.w400, c.text),
      bodyMedium: style(14, 20, FontWeight.w400, c.text),
      bodySmall: style(12, 16, FontWeight.w400, c.muted),
      labelLarge: style(14, 20, FontWeight.w600, c.text),
      labelMedium: style(12, 16, FontWeight.w600, c.text),
      labelSmall: style(12, 16, FontWeight.w500, c.muted),
    );
  }

  /// JetBrains Mono for routes, URLs, file:line and JSON. Never for Arabic
  /// text: show it inside `Directionality(textDirection: TextDirection.ltr)`.
  static TextStyle monoStyle(
    BuildContext context, {
    double size = 13,
    double line = 20,
    FontWeight weight = FontWeight.w400,
    Color? color,
  }) => TextStyle(
    fontFamily: mono,
    package: package,
    fontSize: size,
    height: line / size,
    fontWeight: weight,
    color: color ?? QaColors.of(context).text,
    leadingDistribution: TextLeadingDistribution.even,
  );
}
