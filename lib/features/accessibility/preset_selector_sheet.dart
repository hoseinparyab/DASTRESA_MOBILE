import 'package:material_ui/material_ui.dart';

import '../../app/localization/app_strings.dart';
import '../../app/theme/app_theme.dart';
import '../../core/models/accessibility_profile.dart';
import '../../core/models/app_settings.dart';
import '../../core/utils/persian_text.dart';
import 'accessibility_preset_ui.dart';

/// Opens the guided accessibility preset selector with live Persian preview,
/// multi-preset combination, single-step undo, and reset.
Future<void> showPresetSelectorSheet({
  required BuildContext context,
  required AppSettings initialSettings,
  required AppStrings strings,
  required Future<void> Function(String primaryId, List<String> combinedIds, AppSettings previewSettings)
      onApply,
  Future<bool> Function()? onUndo,
  Future<void> Function()? onReset,
  bool canUndo = false,
}) {
  final reduceMotion =
      initialSettings.reduceMotion || MediaQuery.disableAnimationsOf(context);
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: strings['close'],
    barrierColor: Colors.black54,
    transitionDuration:
        reduceMotion ? Duration.zero : const Duration(milliseconds: 180),
    pageBuilder: (dialogContext, _, _) => SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680, maxHeight: 760),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Material(
              borderRadius: BorderRadius.circular(26),
              clipBehavior: Clip.antiAlias,
              color: Theme.of(dialogContext).scaffoldBackgroundColor,
              child: PresetSelectorSheet(
                initialSettings: initialSettings,
                strings: strings,
                canUndo: canUndo,
                onApply: (primary, combined, preview) async {
                  await onApply(primary, combined, preview);
                  if (dialogContext.mounted) Navigator.pop(dialogContext);
                },
                onUndo: onUndo,
                onReset: onReset,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class PresetSelectorSheet extends StatefulWidget {
  const PresetSelectorSheet({
    super.key,
    required this.initialSettings,
    required this.strings,
    required this.onApply,
    this.onUndo,
    this.onReset,
    this.canUndo = false,
  });

  final AppSettings initialSettings;
  final AppStrings strings;
  final Future<void> Function(
    String primaryId,
    List<String> combinedIds,
    AppSettings previewSettings,
  ) onApply;
  final Future<bool> Function()? onUndo;
  final Future<void> Function()? onReset;
  final bool canUndo;

  @override
  State<PresetSelectorSheet> createState() => _PresetSelectorSheetState();
}

class _PresetSelectorSheetState extends State<PresetSelectorSheet> {
  late String _primaryId;
  late List<String> _combinedIds;
  late AppSettings _preview;
  bool _showAdvanced = false;
  bool _applying = false;

  @override
  void initState() {
    super.initState();
    _primaryId = AccessibilityProfile.byId(widget.initialSettings.profileId).id;
    _combinedIds = List<String>.of(widget.initialSettings.combinedProfileIds);
    _preview = widget.initialSettings;
    if (_combinedIds.any(
          (id) =>
              AccessibilityProfile.byId(id).tier ==
              AccessibilityPresetTier.advanced,
        ) ||
        AccessibilityProfile.byId(_primaryId).tier ==
            AccessibilityPresetTier.advanced) {
      _showAdvanced = true;
    }
  }

  void _recomputePreview() {
    setState(() {
      _preview = AccessibilityProfile.applyCombinationTo(
        _preview,
        primaryId: _primaryId,
        combinedIds: _combinedIds,
      );
    });
  }

  void _selectPrimary(String id) {
    _primaryId = AccessibilityProfile.byId(id).id;
    _combinedIds.remove(_primaryId);
    _recomputePreview();
  }

  void _toggleCombine(String id) {
    final normalized = AccessibilityProfile.byId(id).id;
    if (normalized == 'custom') return;
    if (_primaryId == 'custom') {
      _selectPrimary(normalized);
      return;
    }
    if (normalized == _primaryId) return;
    if (_combinedIds.contains(normalized)) {
      _combinedIds.remove(normalized);
    } else {
      _combinedIds.add(normalized);
    }
    _recomputePreview();
  }

  String _themeLabel(ReaderThemeId id, AppStrings strings) {
    switch (id) {
      case ReaderThemeId.paper:
        return strings['a11y_theme_paper'];
      case ReaderThemeId.light:
        return strings['adaptive_theme_light'];
      case ReaderThemeId.sepia:
        return strings['adaptive_theme_sepia'];
      case ReaderThemeId.cool:
        return strings['a11y_theme_cool'];
      case ReaderThemeId.warmGray:
        return strings['a11y_theme_warm_gray'];
      case ReaderThemeId.dark:
        return strings['adaptive_theme_dark'];
      case ReaderThemeId.amberDark:
        return strings['a11y_theme_amber_dark'];
      case ReaderThemeId.pureHigh:
        return strings['a11y_theme_pure_high'];
      case ReaderThemeId.highContrast:
        return strings['adaptive_theme_high_contrast'];
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = widget.strings;
    final fa = _preview.language == AppLanguage.fa;
    final palette = ReaderPalette.of(_preview.themeId);
    final theme = buildAppTheme(
      _preview.themeId,
      minTargetDp: _preview.minTargetDp,
      reduceMotion: _preview.reduceMotion,
    );
    final activePrimary = AccessibilityProfile.byId(_primaryId);
    final core = AccessibilityProfile.coreProfiles;
    final advanced = AccessibilityProfile.advancedProfiles;

    return Theme(
      data: theme,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      strings['a11y_selector_title'],
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                ),
                IconButton(
                  key: const ValueKey('preset_selector_close'),
                  tooltip: strings['close'],
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Live Reading Sample Preview (compact & iconic)
                  Container(
                    key: const ValueKey('preset_live_preview'),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: palette.background,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: palette.divider, width: 1.2),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Icon(
                              activePrimary.icon,
                              size: 18,
                              color: palette.accent,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                activePrimary.label(fa),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: 'Vazirmatn',
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: palette.text,
                                ),
                              ),
                            ),
                            Text(
                              fa
                                  ? '${toPersianDigits('${(_preview.fontScale * 18).round()}')}px • ${_preview.minTargetDp.round()}dp'
                                  : '${(_preview.fontScale * 18).round()}px • ${_preview.minTargetDp.round()}dp',
                              style: TextStyle(
                                fontFamily: 'Vazirmatn',
                                fontSize: 12,
                                color: palette.mutedText,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Center(
                          child: FractionallySizedBox(
                            widthFactor: _preview.readerWidthFactor,
                            child: Directionality(
                              textDirection:
                                  fa ? TextDirection.rtl : TextDirection.ltr,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    fa
                                        ? 'مطالعهٔ آرام و خوانا برای کتاب‌ها و فایل‌های PDF با دسترسی کامل.'
                                        : 'Calm, readable text for PDFs with adjustable spacing and clear contrast.',
                                    style: TextStyle(
                                      fontFamily: 'Vazirmatn',
                                      fontSize: (_preview.fontScale * 18)
                                          .clamp(16.0, 32.0),
                                      height: _preview.lineHeight,
                                      color: palette.text,
                                    ),
                                  ),
                                  if (_preview.colorDistinctionMode) ...[
                                    const SizedBox(height: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: palette.surface,
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                          color: palette.accent,
                                          width: 1.6,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.star_outline_rounded,
                                            size: 16,
                                            color: palette.accent,
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            fa
                                                ? 'مهم (تفکیک رنگ + خط‌دور)'
                                                : 'Important (Label + outline)',
                                            style: TextStyle(
                                              fontFamily: 'Vazirmatn',
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w700,
                                              color: palette.text,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          activePrimary.whyChanged(fa),
                          style: TextStyle(
                            fontFamily: 'Vazirmatn',
                            fontSize: 12.5,
                            height: 1.45,
                            color: palette.mutedText,
                          ),
                        ),
                        const SizedBox(height: 10),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              OutlinedButton(
                                key: const ValueKey('preset_preview_font_dec'),
                                onPressed: () => setState(() {
                                  _preview = _preview.copyWith(
                                    fontScale: (_preview.fontScale - 0.15)
                                        .clamp(1.0, 2.6),
                                  );
                                }),
                                child: const Text('A-'),
                              ),
                              const SizedBox(width: 6),
                            OutlinedButton(
                              key: const ValueKey('preset_preview_font_inc'),
                              onPressed: () => setState(() {
                                _preview = _preview.copyWith(
                                  fontScale:
                                      (_preview.fontScale + 0.15).clamp(1.0, 2.6),
                                );
                              }),
                              child: const Text('A+'),
                            ),
                            const SizedBox(width: 8),
                            FilterChip(
                              key: const ValueKey('preset_preview_paper_mode'),
                              avatar: Icon(
                                Icons.menu_book_outlined,
                                size: 18,
                                color: _preview.paperMode
                                    ? theme.colorScheme.primary
                                    : palette.text,
                              ),
                              label: Text(strings['paper_mode']),
                              selected: _preview.paperMode,
                              onSelected: (enabled) => setState(() {
                                _preview = _preview.copyWith(paperMode: enabled);
                              }),
                            ),
                            const SizedBox(width: 8),
                              for (final themeOption in const [
                                ReaderThemeId.paper,
                                ReaderThemeId.warmGray,
                                ReaderThemeId.sepia,
                                ReaderThemeId.cool,
                                ReaderThemeId.dark,
                                ReaderThemeId.amberDark,
                                ReaderThemeId.pureHigh,
                              ]) ...[
                                _ThemeColorDotChip(
                                  key: ValueKey(
                                    'preset_preview_theme_${themeOption.name}',
                                  ),
                                  themeId: themeOption,
                                  label: _themeLabel(themeOption, strings),
                                  selected: _preview.themeId == themeOption,
                                  onTap: () => setState(() {
                                    _preview = _preview.copyWith(
                                      themeId: themeOption,
                                      invertPdf:
                                          !_preview.preserveOriginalImagesInPdf &&
                                              (themeOption == ReaderThemeId.dark ||
                                                  themeOption ==
                                                      ReaderThemeId.amberDark),
                                      highContrastPdf:
                                          !_preview.preserveOriginalImagesInPdf &&
                                              (themeOption ==
                                                      ReaderThemeId.pureHigh ||
                                                  themeOption ==
                                                      ReaderThemeId.highContrast),
                                    );
                                  }),
                                ),
                                const SizedBox(width: 6),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Core 8 Presets + Manual in an iconic minimal grid
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final textScale =
                          MediaQuery.textScalerOf(context).scale(1);
                      final cols = constraints.maxWidth >= 520 && textScale < 1.5
                          ? 4
                          : (constraints.maxWidth >= 320 && textScale < 1.75
                              ? 3
                              : 2);
                      const spacing = 10.0;
                      final itemWidth =
                          (constraints.maxWidth - spacing * (cols - 1)) / cols;
                      return Wrap(
                        spacing: spacing,
                        runSpacing: spacing,
                        children: [
                          for (final profile in core)
                            SizedBox(
                              width: itemWidth,
                              child: _PresetIconTile(
                                profile: profile,
                                fa: fa,
                                strings: strings,
                                isPrimary: _primaryId == profile.id,
                                isCombined: _combinedIds.contains(profile.id),
                                canCombine: _primaryId != 'custom' &&
                                    _primaryId != profile.id,
                                onSelectPrimary: () =>
                                    _selectPrimary(profile.id),
                                onToggleCombine: () =>
                                    _toggleCombine(profile.id),
                              ),
                            ),
                          SizedBox(
                            width: itemWidth,
                            child: _CustomManualTile(
                              label: AccessibilityProfile.custom.shortLabel(fa),
                              selected:
                                  _primaryId == 'custom' && _combinedIds.isEmpty,
                              onTap: () {
                                _primaryId = 'custom';
                                _combinedIds.clear();
                                _recomputePreview();
                              },
                            ),
                          ),
                        ],
                      );
                    },
                  ),

                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    key: const ValueKey('preset_toggle_advanced'),
                    onPressed: () =>
                        setState(() => _showAdvanced = !_showAdvanced),
                    icon: Icon(
                      _showAdvanced
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                    ),
                    label: Text(strings['a11y_advanced_presets']),
                  ),
                  if (_showAdvanced) ...[
                    const SizedBox(height: 10),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        const spacing = 10.0;
                        final itemWidth = (constraints.maxWidth - spacing) / 2;
                        return Wrap(
                          spacing: spacing,
                          runSpacing: spacing,
                          children: [
                            for (final profile in advanced)
                              SizedBox(
                                width: itemWidth,
                                child: _PresetIconTile(
                                  profile: profile,
                                  fa: fa,
                                  strings: strings,
                                  isPrimary: _primaryId == profile.id,
                                  isCombined: _combinedIds.contains(profile.id),
                                  canCombine: _primaryId != 'custom' &&
                                      _primaryId != profile.id,
                                  onSelectPrimary: () =>
                                      _selectPrimary(profile.id),
                                  onToggleCombine: () =>
                                      _toggleCombine(profile.id),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  ],
                  const SizedBox(height: 12),
                  Text(
                    strings['a11y_selector_disclaimer'],
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  FilledButton.icon(
                    key: const ValueKey('preset_apply_button'),
                    onPressed: _applying
                        ? null
                        : () async {
                            setState(() => _applying = true);
                            try {
                              await widget.onApply(
                                _primaryId,
                                _combinedIds,
                                _preview,
                              );
                            } finally {
                              if (mounted) setState(() => _applying = false);
                            }
                          },
                    icon: const Icon(Icons.check_rounded),
                    label: Text(strings['a11y_apply_preset']),
                  ),
                  if (widget.canUndo && widget.onUndo != null) ...[
                    const SizedBox(width: 8),
                    TextButton.icon(
                      key: const ValueKey('preset_undo_button'),
                      onPressed: _applying
                          ? null
                          : () async {
                              await widget.onUndo!();
                              if (context.mounted) Navigator.pop(context);
                            },
                      icon: const Icon(Icons.undo_rounded),
                      label: Text(strings['a11y_undo']),
                    ),
                  ],
                  if (widget.onReset != null) ...[
                    const SizedBox(width: 8),
                    TextButton.icon(
                      key: const ValueKey('preset_reset_button'),
                      onPressed: _applying
                          ? null
                          : () async {
                              await widget.onReset!();
                              if (context.mounted) Navigator.pop(context);
                            },
                      icon: const Icon(Icons.restart_alt_rounded),
                      label: Text(strings['pdf_reset_settings']),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PresetIconTile extends StatelessWidget {
  const _PresetIconTile({
    required this.profile,
    required this.fa,
    required this.strings,
    required this.isPrimary,
    required this.isCombined,
    required this.canCombine,
    required this.onSelectPrimary,
    required this.onToggleCombine,
  });

  final AccessibilityProfile profile;
  final bool fa;
  final AppStrings strings;
  final bool isPrimary;
  final bool isCombined;
  final bool canCombine;
  final VoidCallback onSelectPrimary;
  final VoidCallback onToggleCombine;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final selected = isPrimary || isCombined;

    return Stack(
      children: [
        Semantics(
          button: true,
          selected: selected,
          label: profile.label(fa),
          hint: profile.description(fa),
          child: Material(
            color: selected
                ? theme.colorScheme.primary.withValues(alpha: 0.13)
                : theme.colorScheme.surfaceContainerLow,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: BorderSide(
                color: selected
                    ? theme.colorScheme.primary
                    : theme.colorScheme.outlineVariant,
                width: selected ? 2.0 : 1.0,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: ValueKey('preset_card_${profile.id}'),
              onTap: onSelectPrimary,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 102),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 16, 10, 12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: selected
                              ? theme.colorScheme.primary
                              : theme.colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Icon(
                          profile.icon,
                          size: 24,
                          color: selected
                              ? theme.colorScheme.onPrimary
                              : theme.colorScheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        profile.shortLabel(fa),
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight:
                              selected ? FontWeight.w700 : FontWeight.w600,
                          color: selected
                              ? theme.colorScheme.primary
                              : theme.colorScheme.onSurface,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        if (canCombine)
          PositionedDirectional(
            top: 0,
            end: 0,
            child: IconButton(
              key: ValueKey('preset_combine_${profile.id}'),
              tooltip: isCombined
                  ? strings['a11y_combined_badge']
                  : strings['a11y_combine_action'],
              onPressed: onToggleCombine,
              icon: Icon(
                isCombined
                    ? Icons.check_circle_rounded
                    : Icons.add_circle_outline_rounded,
                size: 20,
                color: isCombined
                    ? theme.colorScheme.primary
                    : theme.colorScheme.onSurfaceVariant,
              ),
            ),
          )
        else if (isPrimary)
          PositionedDirectional(
            top: 8,
            end: 8,
            child: ExcludeSemantics(
              child: Icon(
                Icons.check_circle_rounded,
                size: 18,
                color: theme.colorScheme.primary,
              ),
            ),
          ),
      ],
    );
  }
}

class _CustomManualTile extends StatelessWidget {
  const _CustomManualTile({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: selected
            ? theme.colorScheme.primary.withValues(alpha: 0.13)
            : theme.colorScheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(
            color: selected
                ? theme.colorScheme.primary
                : theme.colorScheme.outlineVariant,
            width: selected ? 2.0 : 1.0,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const ValueKey('preset_option_custom'),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 102),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 16, 10, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: selected
                          ? theme.colorScheme.primary
                          : theme.colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(
                      Icons.tune_rounded,
                      size: 24,
                      color: selected
                          ? theme.colorScheme.onPrimary
                          : theme.colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    label,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                      color: selected
                          ? theme.colorScheme.primary
                          : theme.colorScheme.onSurface,
                    ),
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

class _ThemeColorDotChip extends StatelessWidget {
  const _ThemeColorDotChip({
    super.key,
    required this.themeId,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final ReaderThemeId themeId;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = ReaderPalette.of(themeId);
    final accentRing = Theme.of(context).colorScheme.primary;
    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        child: Material(
          color: palette.background,
          shape: CircleBorder(
            side: BorderSide(
              color: selected ? accentRing : palette.divider,
              width: selected ? 3.0 : 1.4,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(
              width: 48,
              height: 48,
              child: Center(
                child: selected
                    ? Icon(Icons.check_rounded, size: 22, color: palette.text)
                    : Text(
                        'آ',
                        style: TextStyle(
                          fontFamily: 'Vazirmatn',
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: palette.text,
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
