import '../../../../core/models/app_settings.dart';

/// Per-document nullable reading setting overrides layered on top of global
/// defaults and beneath mandatory platform accessibility constraints:
///
/// `Effective = globalDefaults + explicitBookOverrides + platformConstraints`
class BookReadingProfile {
  const BookReadingProfile({
    required this.documentId,
    this.fontScale,
    this.lineHeight,
    this.paragraphSpacing,
    this.readerMargin,
    this.readerWidthFactor,
    this.readerFontFamily,
    this.themeId,
    this.invertPdf,
    this.highContrastPdf,
    this.pdfBrightness,
    this.pdfContrast,
    this.showReadingRuler,
    this.paperMode,
    this.pdfZoomFactor,
    required this.updatedAtUtc,
  });

  final String documentId;
  final double? fontScale;
  final double? lineHeight;
  final double? paragraphSpacing;
  final double? readerMargin;
  final double? readerWidthFactor;
  final String? readerFontFamily;
  final ReaderThemeId? themeId;
  final bool? invertPdf;
  final bool? highContrastPdf;
  final double? pdfBrightness;
  final double? pdfContrast;
  final bool? showReadingRuler;
  final bool? paperMode;
  final double? pdfZoomFactor;
  final DateTime updatedAtUtc;

  bool get hasOverrides =>
      fontScale != null ||
      lineHeight != null ||
      paragraphSpacing != null ||
      readerMargin != null ||
      readerWidthFactor != null ||
      readerFontFamily != null ||
      themeId != null ||
      invertPdf != null ||
      highContrastPdf != null ||
      pdfBrightness != null ||
      pdfContrast != null ||
      showReadingRuler != null ||
      paperMode != null ||
      pdfZoomFactor != null;

  /// Builds a sparse profile containing ONLY fields customized beyond
  /// [baseline] (the user's normal global settings and neutral `1.0` zoom).
  ///
  /// When nothing differs from [baseline], returns a profile with
  /// [hasOverrides] == `false` so redundant per-book profiles are never saved.
  factory BookReadingProfile.fromDiff({
    required String documentId,
    required AppSettings baseline,
    required AppSettings effective,
    required double pdfZoomFactor,
    double baselineZoomFactor = 1.0,
    required DateTime updatedAtUtc,
  }) {
    bool differsDouble(double a, double b, [double eps = 0.01]) =>
        (a - b).abs() > eps;

    return BookReadingProfile(
      documentId: documentId,
      fontScale: differsDouble(effective.fontScale, baseline.fontScale)
          ? effective.fontScale
          : null,
      lineHeight: differsDouble(effective.lineHeight, baseline.lineHeight)
          ? effective.lineHeight
          : null,
      paragraphSpacing:
          differsDouble(
            effective.paragraphSpacing,
            baseline.paragraphSpacing,
            0.5,
          )
          ? effective.paragraphSpacing
          : null,
      readerMargin:
          differsDouble(effective.readerMargin, baseline.readerMargin, 0.5)
          ? effective.readerMargin
          : null,
      readerWidthFactor:
          differsDouble(effective.readerWidthFactor, baseline.readerWidthFactor)
          ? effective.readerWidthFactor
          : null,
      readerFontFamily: effective.readerFontFamily != baseline.readerFontFamily
          ? effective.readerFontFamily
          : null,
      themeId: effective.themeId != baseline.themeId ? effective.themeId : null,
      invertPdf: effective.invertPdf != baseline.invertPdf
          ? effective.invertPdf
          : null,
      highContrastPdf: effective.highContrastPdf != baseline.highContrastPdf
          ? effective.highContrastPdf
          : null,
      pdfBrightness:
          differsDouble(effective.pdfBrightness, baseline.pdfBrightness)
          ? effective.pdfBrightness
          : null,
      pdfContrast: differsDouble(effective.pdfContrast, baseline.pdfContrast)
          ? effective.pdfContrast
          : null,
      showReadingRuler: effective.showReadingRuler != baseline.showReadingRuler
          ? effective.showReadingRuler
          : null,
      paperMode: effective.paperMode != baseline.paperMode
          ? effective.paperMode
          : null,
      pdfZoomFactor: differsDouble(pdfZoomFactor, baselineZoomFactor, 0.02)
          ? pdfZoomFactor
          : null,
      updatedAtUtc: updatedAtUtc,
    );
  }

  /// Returns `true` only when at least one stored override actually differs
  /// from the user's normal [baseline] settings (or neutral `1.0` zoom).
  bool hasMeaningfulDiffFrom(
    AppSettings baseline, {
    double baselineZoomFactor = 1.0,
  }) {
    if (!hasOverrides) return false;
    final effective = applyTo(baseline);
    final zoom = pdfZoomFactor ?? baselineZoomFactor;
    return BookReadingProfile.fromDiff(
      documentId: documentId,
      baseline: baseline,
      effective: effective,
      pdfZoomFactor: zoom,
      baselineZoomFactor: baselineZoomFactor,
      updatedAtUtc: updatedAtUtc,
    ).hasOverrides;
  }

  /// Count of distinct settings customized beyond [baseline].
  int overrideCountFrom(
    AppSettings baseline, {
    double baselineZoomFactor = 1.0,
  }) {
    final diff = BookReadingProfile.fromDiff(
      documentId: documentId,
      baseline: baseline,
      effective: applyTo(baseline),
      pdfZoomFactor: pdfZoomFactor ?? baselineZoomFactor,
      baselineZoomFactor: baselineZoomFactor,
      updatedAtUtc: updatedAtUtc,
    );
    var count = 0;
    if (diff.fontScale != null) count++;
    if (diff.lineHeight != null) count++;
    if (diff.paragraphSpacing != null) count++;
    if (diff.readerMargin != null) count++;
    if (diff.readerWidthFactor != null) count++;
    if (diff.readerFontFamily != null) count++;
    if (diff.themeId != null) count++;
    if (diff.invertPdf != null) count++;
    if (diff.highContrastPdf != null) count++;
    if (diff.pdfBrightness != null) count++;
    if (diff.pdfContrast != null) count++;
    if (diff.showReadingRuler != null) count++;
    if (diff.paperMode != null) count++;
    if (diff.pdfZoomFactor != null) count++;
    return count;
  }

  /// Merges only explicit non-null book overrides onto [global], clamped safely.
  AppSettings applyTo(AppSettings global) {
    if (!hasOverrides) return global;
    return global.copyWith(
      fontScale: fontScale?.clamp(0.65, 3.0).toDouble(),
      lineHeight: lineHeight?.clamp(1.2, 3.0).toDouble(),
      paragraphSpacing: paragraphSpacing?.clamp(4.0, 48.0).toDouble(),
      readerMargin: readerMargin?.clamp(8.0, 64.0).toDouble(),
      readerWidthFactor: readerWidthFactor?.clamp(0.6, 1.0).toDouble(),
      readerFontFamily:
          readerFontFamily != null &&
              AppSettings.readerFontFamilies.contains(readerFontFamily)
          ? readerFontFamily
          : null,
      themeId: themeId,
      invertPdf: invertPdf,
      highContrastPdf: highContrastPdf,
      pdfBrightness: pdfBrightness?.clamp(-0.5, 0.5).toDouble(),
      pdfContrast: pdfContrast?.clamp(0.6, 1.8).toDouble(),
      showReadingRuler: showReadingRuler,
      paperMode: paperMode,
    );
  }

  BookReadingProfile copyWith({
    double? fontScale,
    double? lineHeight,
    double? paragraphSpacing,
    double? readerMargin,
    double? readerWidthFactor,
    String? readerFontFamily,
    ReaderThemeId? themeId,
    bool? invertPdf,
    bool? highContrastPdf,
    double? pdfBrightness,
    double? pdfContrast,
    bool? showReadingRuler,
    bool? paperMode,
    double? pdfZoomFactor,
    DateTime? updatedAtUtc,
  }) => BookReadingProfile(
    documentId: documentId,
    fontScale: fontScale ?? this.fontScale,
    lineHeight: lineHeight ?? this.lineHeight,
    paragraphSpacing: paragraphSpacing ?? this.paragraphSpacing,
    readerMargin: readerMargin ?? this.readerMargin,
    readerWidthFactor: readerWidthFactor ?? this.readerWidthFactor,
    readerFontFamily: readerFontFamily ?? this.readerFontFamily,
    themeId: themeId ?? this.themeId,
    invertPdf: invertPdf ?? this.invertPdf,
    highContrastPdf: highContrastPdf ?? this.highContrastPdf,
    pdfBrightness: pdfBrightness ?? this.pdfBrightness,
    pdfContrast: pdfContrast ?? this.pdfContrast,
    showReadingRuler: showReadingRuler ?? this.showReadingRuler,
    paperMode: paperMode ?? this.paperMode,
    pdfZoomFactor: pdfZoomFactor ?? this.pdfZoomFactor,
    updatedAtUtc: updatedAtUtc ?? this.updatedAtUtc,
  );

  Map<String, dynamic> toJson() => {
    'documentId': documentId,
    if (fontScale != null) 'fontScale': fontScale,
    if (lineHeight != null) 'lineHeight': lineHeight,
    if (paragraphSpacing != null) 'paragraphSpacing': paragraphSpacing,
    if (readerMargin != null) 'readerMargin': readerMargin,
    if (readerWidthFactor != null) 'readerWidthFactor': readerWidthFactor,
    if (readerFontFamily != null) 'readerFontFamily': readerFontFamily,
    if (themeId != null) 'themeId': themeId!.name,
    if (invertPdf != null) 'invertPdf': invertPdf,
    if (highContrastPdf != null) 'highContrastPdf': highContrastPdf,
    if (pdfBrightness != null) 'pdfBrightness': pdfBrightness,
    if (pdfContrast != null) 'pdfContrast': pdfContrast,
    if (showReadingRuler != null) 'showReadingRuler': showReadingRuler,
    if (paperMode != null) 'paperMode': paperMode,
    if (pdfZoomFactor != null) 'pdfZoomFactor': pdfZoomFactor,
    'updatedAtUtc': updatedAtUtc.toUtc().toIso8601String(),
  };

  static BookReadingProfile? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['documentId'];
    final updatedRaw = raw['updatedAtUtc'];
    final updated = updatedRaw is String
        ? DateTime.tryParse(updatedRaw)?.toUtc()
        : null;
    if (id is! String || id.isEmpty || updated == null) return null;

    ReaderThemeId? parsedTheme;
    final themeRaw = raw['themeId'];
    if (themeRaw is String) {
      for (final t in ReaderThemeId.values) {
        if (t.name == themeRaw) {
          parsedTheme = t;
          break;
        }
      }
    }

    double? numVal(String key, double min, double max) {
      final v = raw[key];
      return v is num ? v.toDouble().clamp(min, max).toDouble() : null;
    }

    return BookReadingProfile(
      documentId: id,
      fontScale: numVal('fontScale', 0.65, 3.0),
      lineHeight: numVal('lineHeight', 1.2, 3.0),
      paragraphSpacing: numVal('paragraphSpacing', 4.0, 48.0),
      readerMargin: numVal('readerMargin', 8.0, 64.0),
      readerWidthFactor: numVal('readerWidthFactor', 0.6, 1.0),
      readerFontFamily:
          raw['readerFontFamily'] is String &&
              AppSettings.readerFontFamilies.contains(raw['readerFontFamily'])
          ? raw['readerFontFamily'] as String
          : null,
      themeId: parsedTheme,
      invertPdf: raw['invertPdf'] is bool ? raw['invertPdf'] as bool : null,
      highContrastPdf: raw['highContrastPdf'] is bool
          ? raw['highContrastPdf'] as bool
          : null,
      pdfBrightness: numVal('pdfBrightness', -0.5, 0.5),
      pdfContrast: numVal('pdfContrast', 0.6, 1.8),
      showReadingRuler: raw['showReadingRuler'] is bool
          ? raw['showReadingRuler'] as bool
          : null,
      paperMode: raw['paperMode'] is bool ? raw['paperMode'] as bool : null,
      pdfZoomFactor: numVal('pdfZoomFactor', 0.5, 4.0),
      updatedAtUtc: updated,
    );
  }
}
