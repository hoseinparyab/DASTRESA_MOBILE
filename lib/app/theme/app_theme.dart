import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoPageTransitionsBuilder;
import 'package:material_ui/material_ui.dart';

import '../../core/models/app_settings.dart';

/// Computes WCAG 2.2 relative luminance for an sRGB color channel.
double _linearizeChannel(double channel) => channel <= 0.04045
    ? channel / 12.92
    : math.pow((channel + 0.055) / 1.055, 2.4).toDouble();

/// WCAG 2.2 relative luminance in `[0.0, 1.0]`.
double wcagRelativeLuminance(Color color) {
  final r = _linearizeChannel(color.r);
  final g = _linearizeChannel(color.g);
  final b = _linearizeChannel(color.b);
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

/// WCAG 2.2 contrast ratio between two opaque colors (`1.0 .. 21.0`).
double wcagContrastRatio(Color foreground, Color background) {
  final l1 = wcagRelativeLuminance(foreground);
  final l2 = wcagRelativeLuminance(background);
  final lighter = math.max(l1, l2);
  final darker = math.min(l1, l2);
  return (lighter + 0.05) / (darker + 0.05);
}

class ReaderPalette {
  const ReaderPalette({
    required this.background,
    required this.surface,
    required this.text,
    required this.mutedText,
    required this.accent,
    required this.divider,
    required this.isDark,
  });

  final Color background;
  final Color surface;
  final Color text;
  final Color mutedText;
  final Color accent;
  final Color divider;
  final bool isDark;

  static ReaderPalette of(ReaderThemeId id) {
    switch (id) {
      case ReaderThemeId.light:
        return const ReaderPalette(
          background: Color(0xFFF8FAFC),
          surface: Color(0xFFFFFFFF),
          text: Color(0xFF0F172A),
          mutedText: Color(0xFF475569),
          accent: Color(0xFF0369A1),
          divider: Color(0xFF7C8798),
          isDark: false,
        );
      case ReaderThemeId.paper:
        return const ReaderPalette(
          background: Color(0xFFFAFAF9),
          surface: Color(0xFFFFFFFF),
          text: Color(0xFF202124),
          mutedText: Color(0xFF4B4E54),
          accent: Color(0xFF0B57A4),
          divider: Color(0xFF767B84),
          isDark: false,
        );
      case ReaderThemeId.sepia:
        return const ReaderPalette(
          background: Color(0xFFF4E8D0),
          surface: Color(0xFFFAF2E2),
          text: Color(0xFF30271F),
          mutedText: Color(0xFF524538),
          accent: Color(0xFF6E4916),
          divider: Color(0xFF8C7A62),
          isDark: false,
        );
      case ReaderThemeId.cool:
        return const ReaderPalette(
          background: Color(0xFFEAF2F8),
          surface: Color(0xFFF7FBFE),
          text: Color(0xFF1E293B),
          mutedText: Color(0xFF3F4E63),
          accent: Color(0xFF0369A1),
          divider: Color(0xFF64748B),
          isDark: false,
        );
      case ReaderThemeId.warmGray:
        return const ReaderPalette(
          background: Color(0xFFE7E2DA),
          surface: Color(0xFFF2EEE8),
          text: Color(0xFF252422),
          mutedText: Color(0xFF494640),
          accent: Color(0xFF2D5A7B),
          divider: Color(0xFF78736A),
          isDark: false,
        );
      case ReaderThemeId.dark:
        return const ReaderPalette(
          background: Color(0xFF121212),
          surface: Color(0xFF1A1C1E),
          text: Color(0xFFF5F5F5),
          mutedText: Color(0xFFCBD5E1),
          accent: Color(0xFF38BDF8),
          divider: Color(0xFF64748B),
          isDark: true,
        );
      case ReaderThemeId.amberDark:
        return const ReaderPalette(
          background: Color(0xFF1B1811),
          surface: Color(0xFF252017),
          text: Color(0xFFF7DF90),
          mutedText: Color(0xFFDEC270),
          accent: Color(0xFFF7DF90),
          divider: Color(0xFF8A7952),
          isDark: true,
        );
      case ReaderThemeId.pureHigh:
        return const ReaderPalette(
          background: Color(0xFF000000),
          surface: Color(0xFF0A0A0A),
          text: Color(0xFFFFFFFF),
          mutedText: Color(0xFFE5E7EB),
          accent: Color(0xFF67E8F9),
          divider: Color(0xFF94A3B8),
          isDark: true,
        );
      case ReaderThemeId.highContrast:
        return const ReaderPalette(
          background: Color(0xFF000000),
          surface: Color(0xFF0A0A0A),
          text: Color(0xFFFDE047),
          mutedText: Color(0xFFFEF08A),
          accent: Color(0xFFFDE047),
          divider: Color(0xFFB47A18),
          isDark: true,
        );
    }
  }

  TextStyle bodyStyle({double fontScale = 1.35, double lineHeight = 1.9}) {
    return TextStyle(
      fontFamily: 'Vazirmatn',
      fontSize: 18 * fontScale,
      height: lineHeight,
      color: text,
      fontWeight: FontWeight.w400,
    );
  }
}

ColorScheme _schemeFor(ReaderPalette p) {
  final brightness = p.isDark ? Brightness.dark : Brightness.light;
  final primaryContainer = p.isDark
      ? p.accent.withValues(alpha: 0.22)
      : p.accent.withValues(alpha: 0.14);
  final secondary = p.isDark
      ? const Color(0xFF4ADE80)
      : const Color(0xFF15803D);
  final error = p.isDark ? const Color(0xFFFCA5A5) : const Color(0xFFB91C1C);
  return ColorScheme(
    brightness: brightness,
    primary: p.accent,
    onPrimary: p.isDark ? const Color(0xFF081018) : Colors.white,
    primaryContainer: primaryContainer,
    onPrimaryContainer: p.text,
    secondary: secondary,
    onSecondary: p.isDark ? const Color(0xFF052E16) : Colors.white,
    secondaryContainer: secondary.withValues(alpha: 0.16),
    onSecondaryContainer: p.text,
    error: error,
    onError: p.isDark ? Colors.black : Colors.white,
    surface: p.surface,
    surfaceContainerLowest: p.background,
    surfaceContainerLow: p.isDark ? const Color(0xFF0B1220) : p.background,
    surfaceContainer: p.surface,
    surfaceContainerHigh: p.isDark
        ? const Color(0xFF1E293B)
        : (Color.lerp(p.surface, p.divider, 0.28) ?? p.surface),
    surfaceContainerHighest: p.isDark
        ? const Color(0xFF263349)
        : (Color.lerp(p.surface, p.divider, 0.45) ?? p.surface),
    onSurface: p.text,
    onSurfaceVariant: p.mutedText,
    outline: p.divider,
    outlineVariant: p.divider,
    shadow: p.isDark ? Colors.black : const Color(0x33000000),
    scrim: Colors.black54,
    inverseSurface: p.text,
    onInverseSurface: p.background,
    inversePrimary: p.accent,
  );
}

ThemeData buildAppTheme(
  ReaderThemeId themeId, {
  double minTargetDp = 48.0,
  bool reduceMotion = false,
}) {
  final palette = ReaderPalette.of(themeId);
  final safeMinTarget = minTargetDp.clamp(48.0, 64.0).toDouble();
  final base = ThemeData(
    useMaterial3: true,
    brightness: palette.isDark ? Brightness.dark : Brightness.light,
    fontFamily: 'Vazirmatn',
    colorScheme: _schemeFor(palette),
    scaffoldBackgroundColor: palette.background,
  );

  final tapSize = Size(
    math.max(56.0, safeMinTarget),
    math.max(56.0, safeMinTarget),
  );
  final controlTapSize = Size(safeMinTarget, safeMinTarget);
  const rounded = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(18)),
  );

  return base.copyWith(
    canvasColor: palette.background,
    cardColor: palette.surface,
    dividerColor: palette.divider,
    focusColor: palette.accent.withValues(alpha: 0.18),
    hoverColor: palette.accent.withValues(alpha: 0.08),
    textTheme: base.textTheme.copyWith(
      displaySmall: TextStyle(
        fontFamily: 'Vazirmatn',
        fontSize: 38,
        fontWeight: FontWeight.w700,
        color: palette.text,
        height: 1.3,
      ),
      headlineMedium: TextStyle(
        fontFamily: 'Vazirmatn',
        fontSize: 30,
        fontWeight: FontWeight.w700,
        color: palette.text,
        height: 1.35,
      ),
      headlineSmall: TextStyle(
        fontFamily: 'Vazirmatn',
        fontSize: 24,
        fontWeight: FontWeight.w600,
        color: palette.text,
        height: 1.4,
      ),
      titleLarge: TextStyle(
        fontFamily: 'Vazirmatn',
        fontSize: 22,
        fontWeight: FontWeight.w700,
        color: palette.text,
        height: 1.4,
      ),
      titleMedium: TextStyle(
        fontFamily: 'Vazirmatn',
        fontSize: 19,
        fontWeight: FontWeight.w600,
        color: palette.text,
        height: 1.4,
      ),
      bodyLarge: TextStyle(
        fontFamily: 'Vazirmatn',
        fontSize: 18,
        color: palette.text,
        height: 1.6,
      ),
      bodyMedium: TextStyle(
        fontFamily: 'Vazirmatn',
        fontSize: 16,
        color: palette.text,
        height: 1.55,
      ),
      labelLarge: TextStyle(
        fontFamily: 'Vazirmatn',
        fontSize: 17,
        fontWeight: FontWeight.w600,
        color: palette.text,
      ),
      bodySmall: TextStyle(
        fontFamily: 'Vazirmatn',
        fontSize: 15,
        color: palette.mutedText,
        height: 1.55,
      ),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: palette.background,
      foregroundColor: palette.text,
      elevation: 0,
      scrolledUnderElevation: 0.5,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontFamily: 'Vazirmatn',
        fontSize: 22,
        fontWeight: FontWeight.w700,
        color: palette.text,
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: palette.accent,
        foregroundColor: palette.isDark ? Colors.black : Colors.white,
        minimumSize: tapSize,
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
        shape: rounded,
        textStyle: const TextStyle(
          fontFamily: 'Vazirmatn',
          fontSize: 18,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: tapSize,
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
        shape: rounded,
        textStyle: const TextStyle(
          fontFamily: 'Vazirmatn',
          fontSize: 17,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        minimumSize: WidgetStatePropertyAll(
          Size(safeMinTarget, math.max(50.0, safeMinTarget)),
        ),
        textStyle: const WidgetStatePropertyAll(
          TextStyle(
            fontFamily: 'Vazirmatn',
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
        side: WidgetStatePropertyAll(
          BorderSide(color: palette.divider, width: 1.4),
        ),
        shape: const WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(16)),
          ),
        ),
      ),
    ),
    listTileTheme: ListTileThemeData(
      minTileHeight: math.max(56.0, safeMinTarget),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      iconColor: palette.accent,
      titleTextStyle: TextStyle(
        fontFamily: 'Vazirmatn',
        fontSize: 17,
        fontWeight: FontWeight.w600,
        color: palette.text,
      ),
      subtitleTextStyle: TextStyle(
        fontFamily: 'Vazirmatn',
        fontSize: 14,
        color: palette.mutedText,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: palette.text,
        minimumSize: tapSize,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        side: BorderSide(color: palette.divider, width: 1.4),
        shape: rounded,
        textStyle: const TextStyle(
          fontFamily: 'Vazirmatn',
          fontSize: 17,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: palette.accent,
        minimumSize: controlTapSize,
        textStyle: const TextStyle(
          fontFamily: 'Vazirmatn',
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        minimumSize: controlTapSize,
        foregroundColor: palette.text,
      ),
    ),
    cardTheme: CardThemeData(
      color: palette.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: palette.divider, width: 1),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: palette.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: palette.divider),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: palette.divider),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: palette.accent, width: 2),
      ),
      labelStyle: TextStyle(color: palette.mutedText, fontSize: 16),
      hintStyle: TextStyle(color: palette.mutedText, fontSize: 16),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? palette.accent
            : palette.mutedText,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? palette.accent.withValues(alpha: 0.45)
            : palette.divider,
      ),
      trackOutlineColor: WidgetStateProperty.all(palette.divider),
    ),
    sliderTheme: base.sliderTheme.copyWith(
      activeTrackColor: palette.accent,
      inactiveTrackColor: palette.divider,
      thumbColor: palette.accent,
      overlayColor: palette.accent.withValues(alpha: 0.12),
      year2023: false,
    ),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: palette.surface,
      selectedColor: palette.accent.withValues(alpha: 0.2),
      side: WidgetStateBorderSide.resolveWith(
        (states) => BorderSide(
          color: states.contains(WidgetState.selected)
              ? palette.accent
              : palette.divider,
          width: states.contains(WidgetState.selected) ? 1.8 : 1.0,
        ),
      ),
      labelStyle: TextStyle(
        fontFamily: 'Vazirmatn',
        color: palette.text,
        fontSize: 16,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: palette.isDark
          ? palette.surface
          : const Color(0xFF24313D),
      contentTextStyle: const TextStyle(
        fontFamily: 'Vazirmatn',
        color: Colors.white,
        fontSize: 16,
      ),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: palette.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      titleTextStyle: TextStyle(
        fontFamily: 'Vazirmatn',
        fontSize: 22,
        fontWeight: FontWeight.w700,
        color: palette.text,
      ),
      contentTextStyle: TextStyle(
        fontFamily: 'Vazirmatn',
        fontSize: 17,
        height: 1.6,
        color: palette.text,
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: palette.surface,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: palette.surface,
      indicatorColor: palette.accent.withValues(alpha: 0.18),
      labelTextStyle: WidgetStatePropertyAll(
        TextStyle(
          fontFamily: 'Vazirmatn',
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: palette.text,
        ),
      ),
      height: 72,
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: palette.surface,
      indicatorColor: palette.accent.withValues(alpha: 0.18),
      selectedIconTheme: IconThemeData(color: palette.accent, size: 28),
      unselectedIconTheme: IconThemeData(color: palette.mutedText, size: 26),
      selectedLabelTextStyle: TextStyle(
        fontFamily: 'Vazirmatn',
        fontSize: 15,
        fontWeight: FontWeight.w700,
        color: palette.text,
      ),
      unselectedLabelTextStyle: TextStyle(
        fontFamily: 'Vazirmatn',
        fontSize: 14,
        fontWeight: FontWeight.w500,
        color: palette.mutedText,
      ),
    ),
    pageTransitionsTheme: PageTransitionsTheme(
      builders: reduceMotion
          ? const {
              TargetPlatform.android: _NoMotionPageTransitionsBuilder(),
              TargetPlatform.iOS: _NoMotionPageTransitionsBuilder(),
              TargetPlatform.windows: _NoMotionPageTransitionsBuilder(),
              TargetPlatform.macOS: _NoMotionPageTransitionsBuilder(),
              TargetPlatform.linux: _NoMotionPageTransitionsBuilder(),
            }
          : const {
              TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
              TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
              TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
              TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
              TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
            },
    ),
  );
}

class _NoMotionPageTransitionsBuilder extends PageTransitionsBuilder {
  const _NoMotionPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => child;
}

/// Gentle cool-paper tint applied to fixed-layout PDF pages in the cool theme.
const List<double> coolPaperColorMatrix = [
  0.86,
  0.04,
  0.02,
  0,
  10,
  0.04,
  0.89,
  0.04,
  0,
  10,
  0.03,
  0.05,
  0.90,
  0,
  14,
  0,
  0,
  0,
  1,
  0,
];

/// Gentle warm-gray tint to soften glare on white fixed-layout PDF pages.
const List<double> warmGrayColorMatrix = [
  0.84,
  0.06,
  0.02,
  0,
  4,
  0.05,
  0.83,
  0.03,
  0,
  2,
  0.03,
  0.04,
  0.80,
  0,
  0,
  0,
  0,
  0,
  1,
  0,
];

/// Warm amber-on-dark color matrix for fixed-layout PDFs in amberDark theme.
const List<double> amberDarkColorMatrix = [
  -0.96,
  0,
  0,
  0,
  247,
  0,
  -0.87,
  0,
  0,
  223,
  0,
  0,
  -0.56,
  0,
  144,
  0,
  0,
  0,
  1,
  0,
];

/// Color matrix that inverts rendered PDF pixels for night reading.
const List<double> invertColorMatrix = [
  -1,
  0,
  0,
  0,
  255,
  0,
  -1,
  0,
  0,
  255,
  0,
  0,
  -1,
  0,
  255,
  0,
  0,
  0,
  1,
  0,
];

/// Grayscale + contrast boost used by high-contrast PDF & magnifier modes.
/// Uses Rec. 709 luminance weights centered around mid-gray (128) with 2.2x
/// contrast so faint/gray text becomes darker and sharper while light scanned
/// backgrounds snap cleanly to white without erasing mid-tone content.
const List<double> highContrastColorMatrix = [
  0.4677,
  1.5734,
  0.1588,
  0,
  -153.6,
  0.4677,
  1.5734,
  0.1588,
  0,
  -153.6,
  0.4677,
  1.5734,
  0.1588,
  0,
  -153.6,
  0,
  0,
  0,
  1,
  0,
];

/// Gentle warm matte-paper tint applied to fixed-layout PDF pages when Paper
/// Reading Mode is active without invert/contrast/theme-tint overrides.
/// Keeps dark ink crisp (> 15:1 contrast) while softening harsh pure-white glare.
const List<double> paperReadingColorMatrix = [
  0.87,
  0.00,
  0.00,
  0,
  22,
  0.00,
  0.85,
  0.00,
  0,
  22,
  0.00,
  0.00,
  0.82,
  0,
  22,
  0,
  0,
  0,
  1,
  0,
];

/// Gentle warm paper tint applied to fixed-layout PDF pages in the sepia theme.
const List<double> sepiaColorMatrix = [
  0.80,
  0.15,
  0.05,
  0,
  10,
  0.08,
  0.85,
  0.05,
  0,
  6,
  0.04,
  0.10,
  0.78,
  0,
  0,
  0,
  0,
  0,
  1,
  0,
];

/// Builds a 4x5 RGBA color matrix that adjusts page contrast around mid-gray
/// and shifts brightness in normalized `-0.35..0.35` steps.
List<double> pdfBrightnessContrastMatrix({
  required double brightness,
  required double contrast,
}) {
  final c = contrast.clamp(0.75, 1.85).toDouble();
  final b = brightness.clamp(-0.35, 0.35).toDouble();
  final offset = 128.0 * (1.0 - c) + b * 255.0;
  return [
    c,
    0,
    0,
    0,
    offset,
    0,
    c,
    0,
    0,
    offset,
    0,
    0,
    c,
    0,
    offset,
    0,
    0,
    0,
    1,
    0,
  ];
}
