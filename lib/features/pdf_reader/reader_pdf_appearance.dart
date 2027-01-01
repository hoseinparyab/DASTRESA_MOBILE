import '../../app/theme/app_theme.dart';
import '../../core/models/app_settings.dart';

/// Theme currently reflected by the fixed-layout PDF page in the original view.
///
/// The original PDF defaults to its normal (light) appearance unless the user
/// explicitly asked for an inverted/high-contrast PDF or selected a paper-tint
/// reading theme (`sepia`, `cool`, `warmGray`). This keeps legacy settings (dark
/// reader chrome with untouched white PDF pages) rendering exactly as before.
ReaderThemeId effectivePdfTheme(AppSettings settings) {
  if (settings.highContrastPdf) {
    return settings.themeId == ReaderThemeId.pureHigh
        ? ReaderThemeId.pureHigh
        : ReaderThemeId.highContrast;
  }
  if (settings.invertPdf) {
    if (settings.themeId == ReaderThemeId.amberDark) {
      return ReaderThemeId.amberDark;
    }
    if (settings.themeId == ReaderThemeId.pureHigh) {
      return ReaderThemeId.pureHigh;
    }
    return ReaderThemeId.dark;
  }
  if (settings.themeId == ReaderThemeId.sepia) return ReaderThemeId.sepia;
  if (settings.themeId == ReaderThemeId.cool) return ReaderThemeId.cool;
  if (settings.themeId == ReaderThemeId.warmGray) return ReaderThemeId.warmGray;
  if (settings.paperMode) return ReaderThemeId.paper;
  return ReaderThemeId.light;
}

/// Color matrices applied to the fixed-layout PDF page, in application order
/// (the first entry is applied first; later entries wrap earlier ones).
///
/// Legacy invert + contrast combinations stay chained as before
/// (`invert(highContrast(page))`). When [AppSettings.preserveOriginalImagesInPdf]
/// is true, full-page tint/invert matrices are omitted to preserve original
/// colors inside figures and charts.
List<List<double>> pdfPageColorMatrices(AppSettings settings) {
  if (settings.preserveOriginalImagesInPdf) {
    return const [];
  }
  final matrices = <List<double>>[];
  if (settings.highContrastPdf) matrices.add(highContrastColorMatrix);
  if (settings.invertPdf) {
    matrices.add(
      settings.themeId == ReaderThemeId.amberDark
          ? amberDarkColorMatrix
          : invertColorMatrix,
    );
  } else if (!settings.highContrastPdf) {
    switch (settings.themeId) {
      case ReaderThemeId.sepia:
        matrices.add(sepiaColorMatrix);
      case ReaderThemeId.cool:
        matrices.add(coolPaperColorMatrix);
      case ReaderThemeId.warmGray:
        matrices.add(warmGrayColorMatrix);
      case ReaderThemeId.light:
      case ReaderThemeId.paper:
      case ReaderThemeId.dark:
      case ReaderThemeId.amberDark:
      case ReaderThemeId.pureHigh:
      case ReaderThemeId.highContrast:
        if (settings.paperMode) {
          matrices.add(paperReadingColorMatrix);
        }
        break;
    }
  }
  final hasBrightness = settings.pdfBrightness.abs() > 0.01;
  final hasContrast = (settings.pdfContrast - 1.0).abs() > 0.01;
  if (hasBrightness || hasContrast) {
    matrices.add(
      pdfBrightnessContrastMatrix(
        brightness: settings.pdfBrightness,
        contrast: settings.pdfContrast,
      ),
    );
  }
  return matrices;
}

/// Zoom multiplier for the original PDF relative to fit-width for the chosen
/// reading font size: 18 -> 0.75x, 24 -> 1x, 32 -> 4/3x, 48 -> 2x.
double pdfZoomFactorForFontScale(double fontScale) =>
    (fontScale * 0.75).clamp(0.6, 3.0).toDouble();

/// Returns whether fit-width automatic zoom should run on the fixed PDF viewer.
///
/// When Paper Mode is active in single-page fit view (without free zoom and
/// without an explicit zoom override), [SequentialPagesLayout] manages whole-page
/// fitting and fit-width zoom must not override it.
bool shouldApplyFitWidthZoom({
  required bool paperMode,
  required bool paperFreeZoom,
  double? zoomFactorOverride,
}) => zoomFactorOverride != null || !paperMode || paperFreeZoom;
