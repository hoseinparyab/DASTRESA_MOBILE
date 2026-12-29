import 'package:material_ui/material_ui.dart';

import '../../app/localization/app_strings.dart';
import 'pdf_highlights.dart';

enum PdfHighlightEditAction { save, delete }

class PdfHighlightEditResult {
  const PdfHighlightEditResult({required this.action, this.color});

  final PdfHighlightEditAction action;
  final Color? color;
}

/// Lets the user choose a preset or custom color for a new highlight.
/// Returns null when dismissed.
Future<Color?> showPdfHighlightColorSheet({
  required BuildContext context,
  required AppStrings strings,
  required Color initialColor,
  required String previewText,
}) async {
  final result = await showModalBottomSheet<PdfHighlightEditResult>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (_) => _HighlightColorSheet(
      strings: strings,
      initialColor: initialColor,
      previewText: previewText,
      editing: false,
    ),
  );
  if (result == null || result.action != PdfHighlightEditAction.save) {
    return null;
  }
  return result.color;
}

/// Lets the user recolor or delete an existing highlight.
Future<PdfHighlightEditResult?> showPdfHighlightEditSheet({
  required BuildContext context,
  required AppStrings strings,
  required PdfHighlight highlight,
}) {
  return showModalBottomSheet<PdfHighlightEditResult>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (_) => _HighlightColorSheet(
      strings: strings,
      initialColor: Color(highlight.color),
      previewText: highlight.text,
      editing: true,
    ),
  );
}

class _HighlightColorSheet extends StatefulWidget {
  const _HighlightColorSheet({
    required this.strings,
    required this.initialColor,
    required this.previewText,
    required this.editing,
  });

  final AppStrings strings;
  final Color initialColor;
  final String previewText;
  final bool editing;

  @override
  State<_HighlightColorSheet> createState() => _HighlightColorSheetState();
}

class _HighlightColorSheetState extends State<_HighlightColorSheet> {
  late Color _selected = widget.initialColor;

  Future<void> _pickCustom() async {
    final picked = await showCustomPdfHighlightColorDialog(
      context: context,
      initialColor: _selected,
      strings: widget.strings,
    );
    if (picked == null || !mounted) return;
    setState(() => _selected = picked);
  }

  void _save() {
    Navigator.pop(
      context,
      PdfHighlightEditResult(
        action: PdfHighlightEditAction.save,
        color: _selected,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = widget.strings;
    final preview = widget.previewText.replaceAll(RegExp(r'\s+'), ' ').trim();
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              strings[widget.editing
                  ? 'pdf_highlight_edit'
                  : 'pdf_highlight_title'],
              style: theme.textTheme.titleLarge,
            ),
            if (preview.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  preview,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            ],
            const SizedBox(height: 16),
            HighlightColorChips(
              strings: strings,
              selected: _selected,
              onSelected: (color) => setState(() => _selected = color),
              onCustom: _pickCustom,
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                if (widget.editing) ...[
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => Navigator.pop(
                        context,
                        const PdfHighlightEditResult(
                          action: PdfHighlightEditAction.delete,
                        ),
                      ),
                      icon: const Icon(Icons.delete_outline_rounded),
                      label: Text(strings['pdf_highlight_delete']),
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _save,
                    icon: const Icon(Icons.check_rounded),
                    label: Text(strings['pdf_highlight_save']),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Preset color swatches plus the custom-color entry point.
class HighlightColorChips extends StatelessWidget {
  const HighlightColorChips({
    super.key,
    required this.strings,
    required this.selected,
    required this.onSelected,
    required this.onCustom,
  });

  final AppStrings strings;
  final Color selected;
  final ValueChanged<Color> onSelected;
  final VoidCallback onCustom;

  @override
  Widget build(BuildContext context) {
    final fa = strings['close'] == 'بستن';
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final preset in pdfHighlightColorPresets)
          _ColorSwatch(
            color: preset.color,
            label: '${strings[preset.labelKey]} (${preset.role(fa)})',
            shortRole: preset.role(fa),
            selected: preset.color.toARGB32() == selected.toARGB32(),
            onTap: () => onSelected(preset.color),
          ),
        _CustomColorSwatch(
          label: strings['pdf_color_custom'],
          selected: !pdfHighlightColorPresets.any(
            (preset) => preset.color.toARGB32() == selected.toARGB32(),
          ),
          onTap: onCustom,
        ),
      ],
    );
  }
}

class _ColorSwatch extends StatelessWidget {
  const _ColorSwatch({
    required this.color,
    required this.label,
    required this.shortRole,
    required this.selected,
    required this.onTap,
  });

  final Color color;
  final String label;
  final String shortRole;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final checkColor =
        ThemeData.estimateBrightnessForColor(color) == Brightness.dark
        ? Colors.white
        : Colors.black87;
    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        child: Material(
          color: color,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(
              color: selected ? scheme.onSurface : scheme.outlineVariant,
              width: selected ? 3 : 1.2,
            ),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (selected) ...[
                      Icon(Icons.check_rounded, size: 18, color: checkColor),
                      const SizedBox(width: 4),
                    ],
                    Text(
                      shortRole,
                      style: TextStyle(
                        fontFamily: 'Vazirmatn',
                        fontSize: 13,
                        fontWeight:
                            selected ? FontWeight.w700 : FontWeight.w600,
                        color: checkColor,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CustomColorSwatch extends StatelessWidget {
  const _CustomColorSwatch({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        child: Material(
          shape: CircleBorder(
            side: BorderSide(
              color: selected ? scheme.onSurface : scheme.outlineVariant,
              width: selected ? 3 : 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Ink(
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: SweepGradient(
                colors: [
                  Color(0xFFF44336),
                  Color(0xFFFFEB3B),
                  Color(0xFF4CAF50),
                  Color(0xFF00BCD4),
                  Color(0xFF3F51B5),
                  Color(0xFF9C27B0),
                  Color(0xFFF44336),
                ],
              ),
            ),
            child: InkWell(
              onTap: onTap,
              child: const SizedBox(
                width: 48,
                height: 48,
                child: Icon(Icons.colorize_rounded, size: 24, color: Colors.white),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<Color?> showCustomPdfHighlightColorDialog({
  required BuildContext context,
  required Color initialColor,
  required AppStrings strings,
}) {
  return showDialog<Color>(
    context: context,
    builder: (_) =>
        _CustomColorDialog(initialColor: initialColor, strings: strings),
  );
}

class _CustomColorDialog extends StatefulWidget {
  const _CustomColorDialog({required this.initialColor, required this.strings});

  final Color initialColor;
  final AppStrings strings;

  @override
  State<_CustomColorDialog> createState() => _CustomColorDialogState();
}

class _CustomColorDialogState extends State<_CustomColorDialog> {
  late HSVColor _hsv = HSVColor.fromColor(widget.initialColor);

  @override
  Widget build(BuildContext context) {
    final strings = widget.strings;
    final preview = _hsv.toColor();
    return AlertDialog(
      scrollable: true,
      title: Text(strings['pdf_color_custom']),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 56,
            decoration: BoxDecoration(
              color: preview,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
          ),
          const SizedBox(height: 12),
          _ColorSlider(
            label: strings['pdf_color_hue'],
            value: _hsv.hue,
            min: 0,
            max: 360,
            onChanged: (value) => setState(() => _hsv = _hsv.withHue(value)),
          ),
          _ColorSlider(
            label: strings['pdf_color_saturation'],
            value: _hsv.saturation,
            min: 0,
            max: 1,
            onChanged: (value) =>
                setState(() => _hsv = _hsv.withSaturation(value)),
          ),
          _ColorSlider(
            label: strings['pdf_color_brightness'],
            value: _hsv.value,
            min: 0.15,
            max: 1,
            onChanged: (value) => setState(() => _hsv = _hsv.withValue(value)),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(strings['cancel']),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, preview),
          child: Text(strings['save']),
        ),
      ],
    );
  }
}

class _ColorSlider extends StatelessWidget {
  const _ColorSlider({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: Theme.of(context).textTheme.labelLarge),
        Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          label: label,
          onChanged: onChanged,
        ),
      ],
    );
  }
}

/// Compact contextual panel shown while an OCR word range is selected.
class PdfOcrSelectionBar extends StatelessWidget {
  const PdfOcrSelectionBar({
    super.key,
    required this.strings,
    required this.color,
    required this.previewText,
    required this.onColorChanged,
    required this.onCustomColor,
    required this.onSave,
    required this.onCancel,
    this.onLookupMeaning,
    this.onMagnify,
    this.onAddNote,
    this.onReadAloud,
  });

  final AppStrings strings;
  final Color color;
  final String previewText;
  final ValueChanged<Color> onColorChanged;
  final VoidCallback onCustomColor;
  final VoidCallback onSave;
  final VoidCallback onCancel;
  final VoidCallback? onLookupMeaning;
  final VoidCallback? onMagnify;
  final VoidCallback? onAddNote;
  final VoidCallback? onReadAloud;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final preview = previewText.replaceAll(RegExp(r'\s+'), ' ').trim();
    return SafeArea(
      top: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Material(
            elevation: 8,
            color: theme.colorScheme.surface,
            borderRadius: BorderRadius.circular(18),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 10, 10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          preview.isEmpty
                              ? strings['pdf_highlight_action']
                              : preview,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium,
                        ),
                      ),
                      if (onMagnify != null && preview.isNotEmpty)
                        IconButton(
                          tooltip: strings['pdf_focus_card_action'],
                          onPressed: onMagnify,
                          icon: const Icon(Icons.zoom_in_rounded, size: 20),
                        ),
                      if (onReadAloud != null && preview.isNotEmpty)
                        IconButton(
                          tooltip: strings['pdf_focus_read'],
                          onPressed: onReadAloud,
                          icon: const Icon(
                            Icons.record_voice_over_rounded,
                            size: 20,
                          ),
                        ),
                      if (onAddNote != null && preview.isNotEmpty)
                        IconButton(
                          tooltip: strings['adaptive_note_add'],
                          onPressed: onAddNote,
                          icon: const Icon(Icons.note_add_outlined, size: 20),
                        ),
                      if (onLookupMeaning != null && preview.isNotEmpty)
                        IconButton(
                          tooltip: strings['word_meaning_action'],
                          onPressed: onLookupMeaning,
                          icon: const Icon(
                            Icons.auto_awesome_rounded,
                            size: 20,
                          ),
                        ),
                      IconButton(
                        tooltip: strings['cancel'],
                        onPressed: onCancel,
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: HighlightColorChips(
                            strings: strings,
                            selected: color,
                            onSelected: onColorChanged,
                            onCustom: onCustomColor,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        onPressed: preview.isEmpty ? null : onSave,
                        icon: const Icon(Icons.check_rounded, size: 18),
                        label: Text(strings['pdf_highlight_save']),
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                    ],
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
