import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app/localization/app_strings.dart';
import '../../app/theme/app_theme.dart';
import '../../core/models/app_settings.dart';
import '../../core/utils/persian_text.dart';

/// Displays [ReadingSettingsSheet] without dimming or obscuring the live
/// reading area behind a dark modal barrier:
/// - On wide/tablet viewports (`>= 700`), docks on the side (`width: 344`) so
///   the reading page stays visible alongside it.
/// - On compact portrait viewports (`< 700`), anchors cleanly at the bottom at
///   compact height so the top half of the page stays uncovered and bright.
Future<void> showReadingSettingsPanel({
  required BuildContext context,
  required AppSettings settings,
  required AppStrings strings,
  required bool fa,
  bool fixedLayout = false,
  bool reflowOnPdfTypography = false,
  ValueChanged<bool>? onReflowOnPdfTypographyChanged,
  ReaderThemeId? effectiveTheme,
  ValueChanged<double>? onFontScale,
  ValueChanged<double>? onLineHeight,
  ValueChanged<double>? onMargin,
  ValueChanged<double>? onWidthFactor,
  ValueChanged<String>? onFontFamily,
  ValueChanged<ReaderThemeId>? onTheme,
  ValueChanged<double>? onBrightness,
  ValueChanged<double>? onContrast,
  ValueChanged<bool>? onPreserveOriginalImages,
  ValueChanged<double>? onRulerHeight,
  ValueChanged<double>? onSpeechRate,
  VoidCallback? onOpenPresets,
  VoidCallback? onResetPdfView,
  VoidCallback? onResetSettings,
}) {
  final reduceMotion = MediaQuery.disableAnimationsOf(context);
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: strings['close'],
    barrierColor: Colors.transparent,
    transitionDuration: reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 180),
    pageBuilder: (dialogContext, animation, secondaryAnimation) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 700;
          final sheet = ReadingSettingsSheet(
            fixedLayout: fixedLayout,
            dockedSide: isWide,
            reflowOnPdfTypography: reflowOnPdfTypography,
            onReflowOnPdfTypographyChanged: onReflowOnPdfTypographyChanged,
            effectiveTheme: effectiveTheme,
            settings: settings,
            strings: strings,
            fa: fa,
            onFontScale: onFontScale,
            onLineHeight: onLineHeight,
            onMargin: onMargin,
            onWidthFactor: onWidthFactor,
            onFontFamily: onFontFamily,
            onTheme: onTheme,
            onBrightness: onBrightness,
            onContrast: onContrast,
            onPreserveOriginalImages: onPreserveOriginalImages,
            onRulerHeight: onRulerHeight,
            onSpeechRate: onSpeechRate,
            onOpenPresets: onOpenPresets,
            onResetPdfView: onResetPdfView,
            onResetSettings: onResetSettings,
          );
          if (isWide) {
            return SafeArea(
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(
                    end: 14,
                    top: 12,
                    bottom: 12,
                  ),
                  child: SizedBox(
                    width: 344,
                    child: Material(
                      type: MaterialType.transparency,
                      child: sheet,
                    ),
                  ),
                ),
              ),
            );
          }
          return Align(
            alignment: Alignment.bottomCenter,
            child: Material(
              type: MaterialType.transparency,
              child: sheet,
            ),
          );
        },
      );
    },
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      if (reduceMotion) return child;
      final isWide = MediaQuery.sizeOf(context).width >= 700;
      final isRtl = Directionality.of(context) == TextDirection.rtl;
      final beginOffset = isWide
          ? Offset(isRtl ? -0.08 : 0.08, 0)
          : const Offset(0, 0.08);
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: beginOffset,
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      );
    },
  );
}

/// Shared reading-settings sheet used by both the adaptive text reader and the
/// fixed-layout original PDF viewer.
///
/// In [fixedLayout] mode the page geometry cannot be reflowed: font size is
/// forwarded so the viewer can map it to zoom, margin is forwarded to the page
/// layout, and line spacing / font family are shown disabled with an
/// explanation that they only apply to Adaptive text.
class ReadingSettingsSheet extends StatefulWidget {
  const ReadingSettingsSheet({
    super.key,
    required this.settings,
    required this.strings,
    required this.fa,
    this.fixedLayout = false,
    this.dockedSide = false,
    this.reflowOnPdfTypography = false,
    this.onReflowOnPdfTypographyChanged,
    this.effectiveTheme,
    this.onFontScale,
    this.onLineHeight,
    this.onMargin,
    this.onWidthFactor,
    this.onFontFamily,
    this.onTheme,
    this.onBrightness,
    this.onContrast,
    this.onPreserveOriginalImages,
    this.onRulerHeight,
    this.onSpeechRate,
    this.onOpenPresets,
    this.onResetPdfView,
    this.onResetSettings,
  });

  final AppSettings settings;
  final AppStrings strings;
  final bool fa;

  /// Whether the sheet edits the fixed-layout original PDF view.
  final bool fixedLayout;

  /// Whether the panel is docked at the side of a wide/tablet viewport.
  final bool dockedSide;

  /// When true inside [fixedLayout] mode, changing typography unlocks line
  /// spacing/font family and triggers reflowed repagination instead of zoom.
  final bool reflowOnPdfTypography;
  final ValueChanged<bool>? onReflowOnPdfTypographyChanged;

  /// Theme currently reflected by the fixed-layout PDF page. Defaults to
  /// [AppSettings.themeId].
  final ReaderThemeId? effectiveTheme;

  final ValueChanged<double>? onFontScale;
  final ValueChanged<double>? onLineHeight;
  final ValueChanged<double>? onMargin;
  final ValueChanged<double>? onWidthFactor;
  final ValueChanged<String>? onFontFamily;
  final ValueChanged<ReaderThemeId>? onTheme;
  final ValueChanged<double>? onBrightness;
  final ValueChanged<double>? onContrast;
  final ValueChanged<bool>? onPreserveOriginalImages;
  final ValueChanged<double>? onRulerHeight;
  final ValueChanged<double>? onSpeechRate;
  final VoidCallback? onOpenPresets;
  final VoidCallback? onResetPdfView;
  final VoidCallback? onResetSettings;

  @override
  State<ReadingSettingsSheet> createState() => _ReadingSettingsSheetState();
}

class _ReadingSettingsSheetState extends State<ReadingSettingsSheet> {
  late double _fontScale;
  late double _lineHeight;
  late double _margin;
  late double _widthFactor;
  late String _fontFamily;
  late ReaderThemeId _theme;
  late bool _reflowOnPdf;
  late double _brightness;
  late double _contrast;
  late bool _preserveImages;
  late double _rulerHeight;
  late double _speechRate;

  @override
  void initState() {
    super.initState();
    _fontScale = widget.settings.fontScale;
    _lineHeight = widget.settings.lineHeight.clamp(1.4, 2.8);
    _margin = widget.settings.readerMargin.clamp(12.0, 48.0);
    _widthFactor = widget.settings.readerWidthFactor.clamp(0.55, 1.0);
    _fontFamily = widget.settings.readerFontFamily;
    _theme = widget.effectiveTheme ?? widget.settings.themeId;
    _reflowOnPdf = widget.onReflowOnPdfTypographyChanged != null &&
        widget.reflowOnPdfTypography;
    _brightness = widget.settings.pdfBrightness.clamp(-0.35, 0.35);
    _contrast = widget.settings.pdfContrast.clamp(0.75, 1.85);
    _preserveImages = widget.settings.preserveOriginalImagesInPdf;
    _rulerHeight = widget.settings.rulerHeightFraction.clamp(0.06, 0.32);
    _speechRate = widget.settings.speechRate.clamp(0.75, 1.50);
  }

  String _themeLabel(ReaderThemeId id) {
    switch (id) {
      case ReaderThemeId.light:
        return widget.strings['adaptive_theme_light'];
      case ReaderThemeId.paper:
        return widget.strings['a11y_theme_paper'];
      case ReaderThemeId.sepia:
        return widget.strings['adaptive_theme_sepia'];
      case ReaderThemeId.cool:
        return widget.strings['a11y_theme_cool'];
      case ReaderThemeId.warmGray:
        return widget.strings['a11y_theme_warm_gray'];
      case ReaderThemeId.dark:
        return widget.strings['adaptive_theme_dark'];
      case ReaderThemeId.amberDark:
        return widget.strings['a11y_theme_amber_dark'];
      case ReaderThemeId.pureHigh:
        return widget.strings['a11y_theme_pure_high'];
      case ReaderThemeId.highContrast:
        return widget.strings['adaptive_theme_high_contrast'];
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = widget.strings;
    final fa = widget.fa;
    final palette = ReaderPalette.of(_theme);
    final supportsReflowSwitch =
        widget.fixedLayout && widget.onReflowOnPdfTypographyChanged != null;
    final lockedToFixedZoom = widget.fixedLayout && !_reflowOnPdf;
    final lineHeightLocked = lockedToFixedZoom || widget.onLineHeight == null;
    final fontFamilyLocked = lockedToFixedZoom || widget.onFontFamily == null;
    String number(num value) {
      final text = value is int || value == value.roundToDouble()
          ? value.round().toString()
          : value.toStringAsFixed(1);
      return fa ? toPersianDigits(text) : text;
    }

    final screenHeight = MediaQuery.sizeOf(context).height;
    final maxHeight = widget.dockedSide
        ? math.max(320.0, screenHeight - 28.0)
        : math.max(340.0, math.min(460.0, screenHeight * 0.56));
    final radius = widget.dockedSide
        ? BorderRadius.circular(24)
        : const BorderRadius.vertical(top: Radius.circular(24));

    return Theme(
      data: buildAppTheme(
        _theme,
        minTargetDp: widget.settings.minTargetDp,
        reduceMotion: widget.settings.reduceMotion,
      ),
      child: Material(
        elevation: 14,
        shadowColor: Colors.black54,
        color: palette.background,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: palette.divider, width: 1.2),
        ),
        clipBehavior: Clip.antiAlias,
        child: Container(
          key: const ValueKey('reading-settings-sheet'),
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!widget.dockedSide)
                    Center(
                      child: Container(
                        width: 36,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 6),
                        decoration: BoxDecoration(
                          color: palette.divider,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          strings['adaptive_settings'],
                          style: TextStyle(
                            fontFamily: 'Vazirmatn',
                            fontSize: 17.5,
                            fontWeight: FontWeight.w700,
                            color: palette.text,
                          ),
                        ),
                      ),
                      if (widget.onOpenPresets != null)
                        IconButton(
                          key: const ValueKey('pdf_open_presets_button'),
                          tooltip: strings['pdf_profile_label'],
                          onPressed: () {
                            if (Navigator.of(context).canPop()) {
                              Navigator.of(context).pop();
                            }
                            widget.onOpenPresets!.call();
                          },
                          icon: const Icon(Icons.accessibility_new_rounded),
                        ),
                      if (Navigator.of(context).canPop())
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: strings['close'],
                          onPressed: () => Navigator.of(context).maybePop(),
                          icon: Icon(
                            Icons.close_rounded,
                            size: 20,
                            color: palette.mutedText,
                          ),
                        ),
                    ],
                  ),
                if (widget.fixedLayout) ...[
                  const SizedBox(height: 4),
                  Text(
                    strings['pdf_settings_subtitle'],
                    style: TextStyle(
                      fontFamily: 'Vazirmatn',
                      fontSize: 13,
                      color: palette.mutedText,
                    ),
                  ),
                  if (supportsReflowSwitch) ...[
                    const SizedBox(height: 12),
                    _sectionLabel(strings['pdf_settings_mode_label'], palette),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        ChoiceChip(
                          key: const ValueKey('pdf-mode-reflow'),
                          label: Text(
                            strings['pdf_settings_mode_reflow'],
                            style: const TextStyle(fontFamily: 'Vazirmatn'),
                          ),
                          selected: _reflowOnPdf,
                          onSelected: (_) {
                            setState(() => _reflowOnPdf = true);
                            widget.onReflowOnPdfTypographyChanged?.call(true);
                          },
                        ),
                        ChoiceChip(
                          key: const ValueKey('pdf-mode-zoom'),
                          label: Text(
                            strings['pdf_settings_mode_zoom'],
                            style: const TextStyle(fontFamily: 'Vazirmatn'),
                          ),
                          selected: !_reflowOnPdf,
                          onSelected: (_) {
                            setState(() => _reflowOnPdf = false);
                            widget.onReflowOnPdfTypographyChanged?.call(false);
                          },
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 10),
                  Container(
                    key: const ValueKey('pdf-settings-fixed-note'),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: palette.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: palette.divider),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.info_outline_rounded,
                          size: 18,
                          color: palette.mutedText,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _reflowOnPdf
                                ? strings['pdf_settings_reflow_note']
                                : strings['pdf_settings_fixed_note'],
                            style: TextStyle(
                              fontFamily: 'Vazirmatn',
                              fontSize: 13,
                              height: 1.6,
                              color: palette.mutedText,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                  const SizedBox(height: 8),

                  _sectionLabel(strings['adaptive_font_size'], palette),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      for (final size in const [18, 24, 32, 48])
                        ChoiceChip(
                          key: ValueKey('adaptive-font-size-$size'),
                          visualDensity: VisualDensity.compact,
                          label: Text(
                            number(size),
                            style: const TextStyle(fontFamily: 'Vazirmatn'),
                          ),
                          selected: (_fontScale * 18 - size).abs() < 0.6,
                          onSelected: widget.onFontScale == null
                              ? null
                              : (_) {
                                  final next = size / 18.0;
                                  setState(() => _fontScale = next);
                                  widget.onFontScale?.call(next);
                                },
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),

                  _sectionLabel(
                    '${strings['adaptive_line_spacing']} • ${number(_lineHeight)}',
                    palette,
                  ),
                  Opacity(
                    opacity: lineHeightLocked ? 0.5 : 1,
                    child: Semantics(
                      label: strings['adaptive_line_spacing'],
                      child: Slider(
                        key: const ValueKey('adaptive-line-height-slider'),
                        value: _lineHeight,
                        min: 1.4,
                        max: 2.8,
                        divisions: 14,
                        label: number(_lineHeight),
                        activeColor: palette.accent,
                        onChanged: lineHeightLocked
                            ? null
                            : (value) {
                                setState(() => _lineHeight = value);
                                widget.onLineHeight?.call(value);
                              },
                        onChangeEnd: lineHeightLocked
                            ? null
                            : widget.onLineHeight,
                      ),
                    ),
                  ),

                  _sectionLabel(
                    '${strings['adaptive_margin']} • ${number(_margin)}',
                    palette,
                  ),
                  Semantics(
                    label: strings['adaptive_margin'],
                    child: Slider(
                      key: const ValueKey('adaptive-margin-slider'),
                      value: _margin,
                      min: 12,
                      max: 48,
                      divisions: 18,
                      label: number(_margin),
                      activeColor: palette.accent,
                      onChanged: widget.onMargin == null
                          ? null
                          : (value) {
                              setState(() => _margin = value);
                              widget.onMargin?.call(value);
                            },
                      onChangeEnd: widget.onMargin,
                    ),
                  ),
                  const SizedBox(height: 6),

                  _sectionLabel(strings['adaptive_font_family'], palette),
                  Opacity(
                    opacity: fontFamilyLocked ? 0.5 : 1,
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        for (final family in AppSettings.readerFontFamilies)
                          ChoiceChip(
                            key: ValueKey('adaptive-font-family-$family'),
                            visualDensity: VisualDensity.compact,
                            label: Text(
                              family == AppSettings.readerFontVazirmatn
                                  ? strings['adaptive_font_vazirmatn']
                                  : strings['adaptive_font_system'],
                              style: TextStyle(
                                fontFamily:
                                    family == AppSettings.readerFontVazirmatn
                                    ? 'Vazirmatn'
                                    : null,
                              ),
                            ),
                            selected: _fontFamily == family,
                            onSelected: fontFamilyLocked
                                ? null
                                : (_) {
                                    setState(() => _fontFamily = family);
                                    widget.onFontFamily?.call(family);
                                  },
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),

                  _sectionLabel(strings['adaptive_theme'], palette),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final theme in const [
                          ReaderThemeId.light,
                          ReaderThemeId.sepia,
                          ReaderThemeId.dark,
                          ReaderThemeId.highContrast,
                          ReaderThemeId.paper,
                          ReaderThemeId.cool,
                          ReaderThemeId.warmGray,
                          ReaderThemeId.amberDark,
                          ReaderThemeId.pureHigh,
                        ]) ...[
                          ChoiceChip(
                            key: ValueKey('adaptive-theme-${theme.name}'),
                            visualDensity: VisualDensity.compact,
                            label: Text(
                              _themeLabel(theme),
                              style: const TextStyle(fontFamily: 'Vazirmatn'),
                            ),
                            selected: _theme == theme,
                            onSelected: widget.onTheme == null
                                ? null
                                : (_) {
                                    setState(() => _theme = theme);
                                    widget.onTheme?.call(theme);
                                  },
                          ),
                          const SizedBox(width: 8),
                        ],
                      ],
                    ),
                  ),
                  if (widget.onWidthFactor != null && !lineHeightLocked) ...[
                    const SizedBox(height: 8),
                    _sectionLabel(
                      '${strings['a11y_width_factor']} • ${number((_widthFactor * 100).round())}%',
                      palette,
                    ),
                    Slider(
                      key: const ValueKey('adaptive-width-factor-slider'),
                      value: _widthFactor,
                      min: 0.55,
                      max: 1.0,
                      divisions: 9,
                      activeColor: palette.accent,
                      onChanged: (value) {
                        setState(() => _widthFactor = value);
                        widget.onWidthFactor?.call(value);
                      },
                    ),
                  ],
                  if (widget.fixedLayout &&
                      widget.onPreserveOriginalImages != null) ...[
                    const SizedBox(height: 4),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        strings['a11y_preserve_images'],
                        style: TextStyle(
                          fontFamily: 'Vazirmatn',
                          fontSize: 13.5,
                          color: palette.text,
                        ),
                      ),
                      value: _preserveImages,
                      onChanged: (value) {
                        setState(() => _preserveImages = value);
                        widget.onPreserveOriginalImages?.call(value);
                      },
                    ),
                  ],
                  if (widget.fixedLayout && widget.onBrightness != null) ...[
                    const SizedBox(height: 10),
                    _sectionLabel(
                      '${strings['pdf_brightness']} • ${number((_brightness * 100).round())}%',
                      palette,
                    ),
                    Semantics(
                      label: strings['pdf_brightness'],
                      child: Slider(
                        key: const ValueKey('pdf-brightness-slider'),
                        value: _brightness,
                        min: -0.35,
                        max: 0.35,
                        divisions: 14,
                        activeColor: palette.accent,
                        onChanged: (value) {
                          setState(() => _brightness = value);
                          widget.onBrightness?.call(value);
                        },
                      ),
                    ),
                  ],
                  if (widget.fixedLayout && widget.onContrast != null) ...[
                    const SizedBox(height: 4),
                    _sectionLabel(
                      '${strings['pdf_contrast']} • ${number((_contrast * 100).round())}%',
                      palette,
                    ),
                    Semantics(
                      label: strings['pdf_contrast'],
                      child: Slider(
                        key: const ValueKey('pdf-contrast-slider'),
                        value: _contrast,
                        min: 0.75,
                        max: 1.85,
                        divisions: 11,
                        activeColor: palette.accent,
                        onChanged: (value) {
                          setState(() => _contrast = value);
                          widget.onContrast?.call(value);
                        },
                      ),
                    ),
                  ],
                  if (widget.fixedLayout &&
                      widget.settings.showReadingRuler &&
                      widget.onRulerHeight != null) ...[
                    const SizedBox(height: 4),
                    _sectionLabel(
                      '${strings['pdf_ruler_height']} • ${number((_rulerHeight * 100).round())}%',
                      palette,
                    ),
                    Semantics(
                      label: strings['pdf_ruler_height'],
                      child: Slider(
                        key: const ValueKey('pdf-ruler-height-slider'),
                        value: _rulerHeight,
                        min: 0.06,
                        max: 0.32,
                        divisions: 13,
                        activeColor: palette.accent,
                        onChanged: (value) {
                          setState(() => _rulerHeight = value);
                          widget.onRulerHeight?.call(value);
                        },
                      ),
                    ),
                  ],
                  if (widget.onSpeechRate != null) ...[
                    const SizedBox(height: 8),
                    _sectionLabel(
                      '${strings['pdf_tts_speed']} • ${number(_speechRate)}x',
                      palette,
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        for (final speed in const [0.75, 1.0, 1.25, 1.5])
                          ChoiceChip(
                            key: ValueKey('pdf-speech-rate-${speed.toString()}'),
                            visualDensity: VisualDensity.compact,
                            label: Text(
                              '${number(speed)}x',
                              style: const TextStyle(fontFamily: 'Vazirmatn'),
                            ),
                            selected: (_speechRate - speed).abs() < 0.05,
                            onSelected: (_) {
                              setState(() => _speechRate = speed);
                              widget.onSpeechRate?.call(speed);
                            },
                          ),
                      ],
                    ),
                  ],
                  if (widget.onResetPdfView != null ||
                      widget.onResetSettings != null) ...[
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        if (widget.onResetPdfView != null)
                          OutlinedButton.icon(
                            key: const ValueKey('pdf-reset-view-button'),
                            onPressed: () {
                              setState(() {
                                _brightness = 0.0;
                                _contrast = 1.0;
                                _rulerHeight = 0.12;
                                _fontScale = 1.35;
                                _theme = ReaderThemeId.light;
                              });
                              widget.onResetPdfView?.call();
                            },
                            icon: const Icon(Icons.visibility_rounded, size: 18),
                            label: Text(strings['pdf_reset_view']),
                          ),
                        if (widget.onResetSettings != null)
                          TextButton.icon(
                            key: const ValueKey('pdf-reset-settings-button'),
                            onPressed: () {
                              setState(() {
                                _fontScale = 1.35;
                                _lineHeight = 1.9;
                                _margin = 20;
                                _fontFamily = AppSettings.readerFontVazirmatn;
                                _brightness = 0.0;
                                _contrast = 1.0;
                                _rulerHeight = 0.12;
                                _speechRate = 1.0;
                                _theme = widget.fixedLayout
                                    ? ReaderThemeId.light
                                    : ReaderThemeId.dark;
                              });
                              widget.onResetSettings?.call();
                            },
                            icon: const Icon(Icons.restart_alt_rounded, size: 18),
                            label: Text(strings['pdf_reset_settings']),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _sectionLabel(String text, ReaderPalette palette) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(
      text,
      style: TextStyle(
        fontFamily: 'Vazirmatn',
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: palette.mutedText,
      ),
    ),
  );
}
