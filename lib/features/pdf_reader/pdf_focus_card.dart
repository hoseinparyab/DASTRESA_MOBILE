import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app/localization/app_strings.dart';
import '../../app/theme/app_theme.dart';
import '../../core/models/app_settings.dart' show ReaderThemeId;
import '../../core/utils/persian_text.dart';

/// Floating, position-aware readable magnification card rendered inside the main
/// fixed-layout PDF viewer.
///
/// The card anchors in the opposite vertical half from [normalizedSelectionY] so
/// the original highlighted lines on the PDF stay visible instead of being
/// covered. Users can independently increase/decrease font size (`18..44`) or
/// boost contrast without leaving the original PDF page.
class PdfFocusCard extends StatefulWidget {
  const PdfFocusCard({
    super.key,
    required this.text,
    required this.pageNumber,
    required this.palette,
    required this.strings,
    required this.fa,
    required this.fontFamily,
    required this.initialFontSize,
    this.normalizedSelectionY = 0.5,
    this.onClose,
    this.onReadAloud,
    this.onAddNote,
    this.onHighlight,
    this.onLookupMeaning,
  });

  final String text;
  final int pageNumber;
  final ReaderPalette palette;
  final AppStrings strings;
  final bool fa;
  final String fontFamily;
  final double initialFontSize;

  /// Normalized vertical position (`0..1`) of the selection on screen, used to
  /// anchor the card in the opposite half when possible.
  final double normalizedSelectionY;

  final VoidCallback? onClose;
  final VoidCallback? onReadAloud;
  final VoidCallback? onAddNote;
  final VoidCallback? onHighlight;
  final VoidCallback? onLookupMeaning;

  @override
  State<PdfFocusCard> createState() => _PdfFocusCardState();
}

class _PdfFocusCardState extends State<PdfFocusCard> {
  late double _fontSize = widget.initialFontSize.clamp(18.0, 44.0).toDouble();
  bool _highContrastSurface = false;

  void _stepSize(double delta) {
    setState(() {
      _fontSize = (_fontSize + delta).clamp(18.0, 44.0).toDouble();
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = _highContrastSurface
        ? ReaderPalette.of(ReaderThemeId.highContrast)
        : widget.palette;
    final strings = widget.strings;
    final fa = widget.fa;
    final textRtl = isMostlyRtl(widget.text);
    final sizeLabel = fa
        ? toPersianDigits('${_fontSize.round()}')
        : '${_fontSize.round()}';
    final pageLabel = fa
        ? '${strings['page']} ${toPersianDigits('${widget.pageNumber}')}'
        : '${strings['page']} ${widget.pageNumber}';
    final dockTop = widget.normalizedSelectionY >= 0.48;
    final screenHeight = MediaQuery.sizeOf(context).height;
    final maxCardHeight = math.max(190.0, math.min(340.0, screenHeight * 0.42));

    return SafeArea(
      child: Align(
        alignment: dockTop ? Alignment.topCenter : Alignment.bottomCenter,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            12,
            dockTop ? 12 : 0,
            12,
            dockTop ? 0 : 12,
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 620,
              maxHeight: maxCardHeight,
            ),
            child: Semantics(
              container: true,
              label: strings['pdf_focus_card_title'],
              child: Material(
                key: const ValueKey('pdf_focus_card'),
                elevation: 12,
                shadowColor: Colors.black54,
                color: palette.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                  side: BorderSide(color: palette.accent, width: 1.5),
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      color: palette.background.withValues(alpha: 0.72),
                      padding: const EdgeInsetsDirectional.fromSTEB(
                        12,
                        6,
                        6,
                        6,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.zoom_in_rounded,
                            size: 20,
                            color: palette.accent,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${strings['pdf_focus_card_title']} • $pageLabel',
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
                          IconButton(
                            key: const ValueKey('pdf_focus_font_decrease'),
                            visualDensity: VisualDensity.compact,
                            tooltip: strings['reader_font_smaller'],
                            onPressed: _fontSize > 18.0
                                ? () => _stepSize(-2.0)
                                : null,
                            icon: const Icon(Icons.text_decrease_rounded),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Text(
                              sizeLabel,
                              key: const ValueKey('pdf_focus_font_value'),
                              style: TextStyle(
                                fontFamily: 'Vazirmatn',
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: palette.accent,
                              ),
                            ),
                          ),
                          IconButton(
                            key: const ValueKey('pdf_focus_font_increase'),
                            visualDensity: VisualDensity.compact,
                            tooltip: strings['reader_font_larger'],
                            onPressed: _fontSize < 44.0
                                ? () => _stepSize(2.0)
                                : null,
                            icon: const Icon(Icons.text_increase_rounded),
                          ),
                          IconButton(
                            key: const ValueKey('pdf_focus_contrast_toggle'),
                            visualDensity: VisualDensity.compact,
                            tooltip: strings['reader_high_contrast'],
                            onPressed: () => setState(
                              () =>
                                  _highContrastSurface = !_highContrastSurface,
                            ),
                            icon: Icon(
                              _highContrastSurface
                                  ? Icons.contrast_rounded
                                  : Icons.tonality_rounded,
                              color: _highContrastSurface
                                  ? palette.accent
                                  : palette.mutedText,
                            ),
                          ),
                          IconButton(
                            key: const ValueKey('pdf_focus_close'),
                            visualDensity: VisualDensity.compact,
                            tooltip: strings['close'],
                            onPressed: widget.onClose,
                            icon: Icon(
                              Icons.close_rounded,
                              color: palette.mutedText,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
                        child: Directionality(
                          textDirection:
                              textRtl ? TextDirection.rtl : TextDirection.ltr,
                          child: SelectableText(
                            widget.text,
                            key: const ValueKey('pdf_focus_text'),
                            style: TextStyle(
                              fontFamily: widget.fontFamily == 'System'
                                  ? null
                                  : widget.fontFamily,
                              fontSize: _fontSize,
                              height: 1.85,
                              color: palette.text,
                            ),
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
                      child: Text(
                        strings['pdf_focus_card_hint'],
                        style: TextStyle(
                          fontFamily: 'Vazirmatn',
                          fontSize: 11.5,
                          color: palette.mutedText,
                        ),
                      ),
                    ),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
                      child: Row(
                        children: [
                          if (widget.onReadAloud != null)
                            FilledButton.tonalIcon(
                              onPressed: widget.onReadAloud,
                              icon: const Icon(
                                Icons.record_voice_over_rounded,
                                size: 18,
                              ),
                              label: Text(strings['pdf_focus_read']),
                            ),
                          if (widget.onAddNote != null) ...[
                            const SizedBox(width: 8),
                            OutlinedButton.icon(
                              onPressed: widget.onAddNote,
                              icon: const Icon(
                                Icons.note_add_outlined,
                                size: 18,
                              ),
                              label: Text(strings['adaptive_note_add']),
                            ),
                          ],
                          if (widget.onHighlight != null) ...[
                            const SizedBox(width: 8),
                            OutlinedButton.icon(
                              onPressed: widget.onHighlight,
                              icon: const Icon(
                                Icons.border_color_rounded,
                                size: 18,
                              ),
                              label: Text(strings['pdf_highlight_short']),
                            ),
                          ],
                          if (widget.onLookupMeaning != null) ...[
                            const SizedBox(width: 8),
                            OutlinedButton.icon(
                              onPressed: widget.onLookupMeaning,
                              icon: const Icon(
                                Icons.auto_awesome_rounded,
                                size: 18,
                              ),
                              label: Text(strings['word_meaning_action']),
                            ),
                          ],
                        ],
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
