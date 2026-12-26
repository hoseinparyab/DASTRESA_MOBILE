import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/localization/app_strings.dart';
import '../../core/utils/persian_text.dart';
import '../../core/widgets/dastresa_logo.dart';

enum HighlightTemplate { dark, paper, light, highContrast }

enum HighlightRatio { square, story }

class _TemplatePalette {
  const _TemplatePalette({
    required this.outerBg,
    required this.cardBg,
    required this.border,
    required this.accent,
    required this.text,
    required this.muted,
  });

  final Color outerBg;
  final Color cardBg;
  final Color border;
  final Color accent;
  final Color text;
  final Color muted;

  static _TemplatePalette of(HighlightTemplate template) {
    switch (template) {
      case HighlightTemplate.dark:
        return const _TemplatePalette(
          outerBg: Color(0xFF020617),
          cardBg: Color(0xFF0F172A),
          border: Color(0xFF334155),
          accent: Color(0xFF38BDF8),
          text: Color(0xFFF8FAFC),
          muted: Color(0xFFCBD5E1),
        );
      case HighlightTemplate.paper:
        return const _TemplatePalette(
          outerBg: Color(0xFFEDE2CC),
          cardBg: Color(0xFFFAF4E8),
          border: Color(0xFFD8C7A8),
          accent: Color(0xFF7B5A2B),
          text: Color(0xFF2E2A22),
          muted: Color(0xFF5D5445),
        );
      case HighlightTemplate.light:
        return const _TemplatePalette(
          outerBg: Color(0xFFEEF2F6),
          cardBg: Color(0xFFFFFFFF),
          border: Color(0xFFCBD5E1),
          accent: Color(0xFF0284C7),
          text: Color(0xFF0F172A),
          muted: Color(0xFF475569),
        );
      case HighlightTemplate.highContrast:
        return const _TemplatePalette(
          outerBg: Color(0xFF000000),
          cardBg: Color(0xFF0A0A0A),
          border: Color(0xFFFDE047),
          accent: Color(0xFFFDE047),
          text: Color(0xFFFDE047),
          muted: Color(0xFFFEF08A),
        );
    }
  }
}

Future<void> showHighlightCardSheet({
  required BuildContext context,
  required String initialText,
  required String documentTitle,
  required int pageNumber,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => HighlightCardSheet(
      initialText: initialText,
      documentTitle: documentTitle,
      pageNumber: pageNumber,
    ),
  );
}

class HighlightCardSheet extends StatefulWidget {
  const HighlightCardSheet({
    super.key,
    required this.initialText,
    required this.documentTitle,
    required this.pageNumber,
  });

  final String initialText;
  final String documentTitle;
  final int pageNumber;

  @override
  State<HighlightCardSheet> createState() => _HighlightCardSheetState();
}

class _HighlightCardSheetState extends State<HighlightCardSheet> {
  final GlobalKey _cardKey = GlobalKey();
  late final TextEditingController _textController;

  HighlightTemplate _template = HighlightTemplate.dark;
  HighlightRatio _ratio = HighlightRatio.square;
  bool _exporting = false;
  bool _flipBrackets = false;

  String _fixBidiParens(String input) {
    // Strip prior isolates so repeated calls never double-wrap.
    var out = input.replaceAll('\u2066', '').replaceAll('\u2069', '');
    // 1. Fix visually reversed parentheses around Latin phrases emitted by PDFium
    //    e.g. `)Force(` or `) Force (` -> `(Force)`.
    out = out.replaceAllMapped(
      RegExp(r'\)\s*([A-Za-z][A-Za-z0-9\s.,:\-\/\x27"&]*[A-Za-z0-9.])\s*\('),
      (m) => '(${m.group(1)!.trim()})',
    );
    // 2. Wrap parenthesized Latin phrases in Unicode Left-to-Right Isolate
    //    (LRI \u2066 ... PDI \u2069) so parentheses and word order stay intact
    //    inside RTL Persian paragraphs.
    out = out.replaceAllMapped(
      RegExp(r'\(([A-Za-z][A-Za-z0-9\s.,:\-\/\x27"&]*[A-Za-z0-9.])\)'),
      (m) => '\u2066(${m.group(1)!.trim()})\u2069',
    );
    // 3. Also protect standalone Latin bracketed phrases `[Force]`.
    out = out.replaceAllMapped(
      RegExp(r'\[([A-Za-z][A-Za-z0-9\s.,:\-\/\x27"&]*[A-Za-z0-9.])\]'),
      (m) => '\u2066[${m.group(1)!.trim()}]\u2069',
    );
    return out;
  }

  String _cleanExtractedText(String input) {
    final normalized = input.replaceAll('\r\n', '\n').trim();
    if (normalized.isEmpty) return '';
    // Keep intentional paragraph breaks while collapsing PDF line-wrap breaks.
    final paragraphs = normalized
        .split(RegExp(r'\n{2,}'))
        .map(
          (p) => p
              .replaceAll(RegExp(r'\s*\n\s*'), ' ')
              .replaceAll(RegExp(r' {2,}'), ' ')
              .trim(),
        )
        .where((p) => p.isNotEmpty)
        .map(_fixBidiParens);
    return paragraphs.join('\n\n');
  }

  String _applyBracketFix(String input) {
    if (!_flipBrackets) return input;
    final buffer = StringBuffer();
    for (final rune in input.runes) {
      switch (rune) {
        case 0x0028: // (
          buffer.writeCharCode(0x0029);
        case 0x0029: // )
          buffer.writeCharCode(0x0028);
        case 0x00AB: // «
          buffer.writeCharCode(0x00BB);
        case 0x00BB: // »
          buffer.writeCharCode(0x00AB);
        case 0x005B: // [
          buffer.writeCharCode(0x005D);
        case 0x005D: // ]
          buffer.writeCharCode(0x005B);
        default:
          buffer.writeCharCode(rune);
      }
    }
    return buffer.toString();
  }

  @override
  void initState() {
    super.initState();
    final cleaned = _cleanExtractedText(widget.initialText);
    _textController = TextEditingController(text: cleaned);
  }

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  String _templateLabel(AppStrings strings, HighlightTemplate template) {
    switch (template) {
      case HighlightTemplate.dark:
        return strings['highlight_tpl_dark'];
      case HighlightTemplate.paper:
        return strings['highlight_tpl_paper'];
      case HighlightTemplate.light:
        return strings['highlight_tpl_light'];
      case HighlightTemplate.highContrast:
        return strings['highlight_tpl_contrast'];
    }
  }

  Future<void> _shareImage() async {
    final strings = context.strings;
    final quote = _fixBidiParens(_applyBracketFix(_textController.text.trim()));
    if (quote.isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(strings['highlight_empty'])));
      return;
    }

    setState(() => _exporting = true);
    try {
      await WidgetsBinding.instance.endOfFrame;
      final boundary =
          _cardKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) {
        throw StateError('Quote card boundary is not mounted');
      }
      final image = await boundary.toImage(pixelRatio: 3.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (byteData == null) {
        throw StateError('Failed to encode quote card PNG');
      }
      final bytes = byteData.buffer.asUint8List();

      XFile file;
      if (kIsWeb) {
        file = XFile.fromData(
          bytes,
          mimeType: 'image/png',
          name: 'dastresa-quote.png',
        );
      } else {
        final tempDir = await getTemporaryDirectory();
        final cutoff = DateTime.now().subtract(const Duration(minutes: 10));
        await for (final entity in tempDir.list()) {
          if (entity is File &&
              entity.path.split(Platform.pathSeparator).last.startsWith('dastresa-quote-') &&
              entity.path.endsWith('.png')) {
            try {
              final stat = await entity.stat();
              if (stat.modified.isBefore(cutoff)) {
                await entity.delete();
              }
            } catch (_) {}
          }
        }
        final path =
            '${tempDir.path}${Platform.pathSeparator}dastresa-quote-${DateTime.now().millisecondsSinceEpoch}.png';
        final outFile = File(path);
        await outFile.writeAsBytes(bytes, flush: true);
        file = XFile(outFile.path, mimeType: 'image/png');
      }

      await SharePlus.instance.share(
        ShareParams(
          files: [file],
          text: '$quote\n\n— ${widget.documentTitle} | دسترسا (dastresa.ir)',
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(strings['highlight_share_failed'])),
        );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final theme = Theme.of(context);
    final fa = Localizations.localeOf(context).languageCode != 'en';
    final quote = _fixBidiParens(_applyBracketFix(_textController.text.trim()));
    final palette = _TemplatePalette.of(_template);

    return SafeArea(
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.9,
        minChildSize: 0.55,
        maxChildSize: 0.95,
        builder: (context, scrollController) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 12, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      strings['highlight_title'],
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: strings['close'],
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView(
                controller: scrollController,
                padding: EdgeInsets.fromLTRB(
                  20,
                  16,
                  20,
                  MediaQuery.viewInsetsOf(context).bottom + 24,
                ),
                children: [
                  Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: _ratio == HighlightRatio.story ? 280 : 380,
                      ),
                      child: RepaintBoundary(
                        key: _cardKey,
                        child: _QuoteCardCanvas(
                          quote: quote.isEmpty
                              ? strings['highlight_empty']
                              : quote,
                          sourceTitle: widget.documentTitle,
                          pageLabel: fa
                              ? '${strings['page']} ${toPersianDigits('${widget.pageNumber}')}'
                              : '${strings['page']} ${widget.pageNumber}',
                          brandSub: strings['highlight_brand_sub'],
                          appName: strings.appName,
                          palette: palette,
                          ratio: _ratio,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  SegmentedButton<HighlightRatio>(
                    segments: [
                      ButtonSegment<HighlightRatio>(
                        value: HighlightRatio.square,
                        icon: const Icon(Icons.crop_square_rounded, size: 18),
                        label: Text(strings['highlight_ratio_post']),
                      ),
                      ButtonSegment<HighlightRatio>(
                        value: HighlightRatio.story,
                        icon: const Icon(
                          Icons.stay_current_portrait_rounded,
                          size: 18,
                        ),
                        label: Text(strings['highlight_ratio_story']),
                      ),
                    ],
                    selected: {_ratio},
                    onSelectionChanged: (sel) =>
                        setState(() => _ratio = sel.first),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    strings['highlight_template'],
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: 10),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        FilterChip(
                          label: Text(strings['highlight_fix_brackets']),
                          selected: _flipBrackets,
                          avatar: const Icon(
                            Icons.swap_horiz_rounded,
                            size: 18,
                          ),
                          onSelected: (value) =>
                              setState(() => _flipBrackets = value),
                        ),
                        const SizedBox(width: 8),
                        for (final tpl in HighlightTemplate.values) ...[
                          ChoiceChip(
                            label: Text(_templateLabel(strings, tpl)),
                            selected: _template == tpl,
                            avatar: Container(
                              width: 16,
                              height: 16,
                              decoration: BoxDecoration(
                                color: _TemplatePalette.of(tpl).outerBg,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: _TemplatePalette.of(tpl).accent,
                                  width: 2,
                                ),
                              ),
                            ),
                            onSelected: (_) => setState(() => _template = tpl),
                          ),
                          const SizedBox(width: 8),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _textController,
                    minLines: 2,
                    maxLines: 5,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: strings['highlight_text_label'],
                    ),
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _exporting ? null : _shareImage,
                      icon: _exporting
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.2,
                              ),
                            )
                          : const Icon(Icons.share_rounded),
                      label: Text(
                        _exporting
                            ? strings['highlight_sharing']
                            : strings['highlight_share'],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuoteCardCanvas extends StatelessWidget {
  const _QuoteCardCanvas({
    required this.quote,
    required this.sourceTitle,
    required this.pageLabel,
    required this.brandSub,
    required this.appName,
    required this.palette,
    required this.ratio,
  });

  final String quote;
  final String sourceTitle;
  final String pageLabel;
  final String brandSub;
  final String appName;
  final _TemplatePalette palette;
  final HighlightRatio ratio;

  @override
  Widget build(BuildContext context) {
    final rtl = isMostlyRtl(quote);
    final sourceRtl = isMostlyRtl(sourceTitle);
    final isStory = ratio == HighlightRatio.story;
    final quoteLength = quote.length;
    final double fontSize = isStory
        ? (quoteLength > 340 ? 14.5 : (quoteLength > 200 ? 16 : 18.5))
        : (quoteLength > 340 ? 13.5 : (quoteLength > 200 ? 15 : 17.5));
    final double minCardHeight = isStory ? 440 : 320;

    return Container(
      width: double.infinity,
      constraints: BoxConstraints(minHeight: minCardHeight),
      color: palette.outerBg,
      padding: EdgeInsets.all(isStory ? 22 : 20),
      child: Container(
        padding: EdgeInsets.all(isStory ? 22 : 20),
        decoration: BoxDecoration(
          color: palette.cardBg,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: palette.border, width: 1.5),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: palette.accent.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: palette.accent.withValues(alpha: 0.6),
                    ),
                  ),
                  child: Icon(
                    Icons.format_quote_rounded,
                    size: 20,
                    color: palette.accent,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: palette.outerBg.withValues(alpha: 0.65),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: palette.border),
                  ),
                  child: Text(
                    pageLabel,
                    style: TextStyle(
                      fontFamily: 'Vazirmatn',
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: palette.muted,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            ConstrainedBox(
              constraints: BoxConstraints(minHeight: isStory ? 220 : 120),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  quote,
                  textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
                  textAlign: TextAlign.start,
                  softWrap: true,
                  style: TextStyle(
                    fontFamily: 'Vazirmatn',
                    fontSize: fontSize,
                    height: 1.8,
                    fontWeight: FontWeight.w500,
                    color: palette.text,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 20),
            Container(
              height: 1,
              color: palette.border,
              margin: const EdgeInsets.only(bottom: 12),
            ),
            Row(
              children: [
                const DastresaLogo(size: 32),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        appName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Vazirmatn',
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: palette.text,
                        ),
                      ),
                      Text(
                        sourceTitle,
                        textDirection: sourceRtl
                            ? TextDirection.rtl
                            : TextDirection.ltr,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Vazirmatn',
                          fontSize: 10.5,
                          color: palette.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  'dastresa.ir',
                  textDirection: TextDirection.ltr,
                  style: TextStyle(
                    fontFamily: 'Vazirmatn',
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: palette.accent,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              brandSub,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'Vazirmatn',
                fontSize: 9.5,
                color: palette.muted.withValues(alpha: 0.8),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
