import '../../app/theme/app_theme.dart';
import '../../core/models/app_settings.dart';

/// Theme currently reflected by the fixed-layout PDF page in the original view.
///
/// The original PDF defaults to its normal (light) appearance unless the user
/// explicitly asked for an inverted/high-contrast PDF or selected the sepia
/// paper theme. This keeps legacy settings (dark reader chrome with untouched
/// white PDF pages) rendering exactly as before.
ReaderThemeId effectivePdfTheme(AppSettings settings) {
  if (settings.highContrastPdf) return ReaderThemeId.highContrast;
  if (settings.invertPdf) return ReaderThemeId.dark;
  if (settings.themeId == ReaderThemeId.sepia) return ReaderThemeId.sepia;
  return ReaderThemeId.light;
}

/// Color matrices applied to the fixed-layout PDF page, in application order
/// (the first entry is applied first; later entries wrap earlier ones).
///
/// Legacy invert + contrast combinations stay chained as before
/// (`invert(highContrast(page))`).
List<List<double>> pdfPageColorMatrices(AppSettings settings) {
  final matrices = <List<double>>[];
  if (settings.highContrastPdf) matrices.add(highContrastColorMatrix);
  if (settings.invertPdf) {
    matrices.add(invertColorMatrix);
  } else if (!settings.highContrastPdf &&
      settings.themeId == ReaderThemeId.sepia) {
    matrices.add(sepiaColorMatrix);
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
