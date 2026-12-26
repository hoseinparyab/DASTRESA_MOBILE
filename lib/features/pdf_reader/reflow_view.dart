import 'package:material_ui/material_ui.dart';

import '../../app/localization/app_strings.dart';
import '../../app/theme/app_theme.dart';
import '../../core/models/app_settings.dart';
import '../../core/utils/persian_text.dart';
import '../../core/widgets/adaptive_content.dart';

class TextParagraph {
  const TextParagraph({
    required this.text,
    required this.start,
    required this.end,
  });

  final String text;
  final int start;
  final int end;
}

/// Builds readable paragraphs from PDF text while keeping offsets so the
/// active spoken chunk can be highlighted.
List<TextParagraph> buildParagraphs(String input) {
  final text = input.replaceAll('\r\n', '\n');
  final paragraphs = <TextParagraph>[];

  var buffer = StringBuffer();
  var start = -1;
  var cursor = 0;

  void flush(int end) {
    final value = buffer.toString().trim();
    if (value.isNotEmpty && start >= 0) {
      paragraphs.add(
        TextParagraph(text: value, start: start, end: end),
      );
    }
    buffer = StringBuffer();
    start = -1;
  }

  final lines = text.split('\n');
  for (final line in lines) {
    final lineStart = cursor;
    cursor += line.length + 1;
    final trimmed = line.trim();
    if (trimmed.isEmpty) {
      flush(lineStart);
      continue;
    }
    if (start < 0) start = lineStart;
    if (buffer.isNotEmpty) buffer.write(' ');
    buffer.write(trimmed);

    final endsSentence = RegExp(r'[.!?؟…:؛]$').hasMatch(trimmed);
    if (endsSentence || buffer.length > 420) {
      flush(cursor);
    }
  }
  flush(text.length);

  if (paragraphs.isEmpty && text.trim().isNotEmpty) {
    paragraphs.add(
      TextParagraph(text: text.trim(), start: 0, end: text.length),
    );
  }
  return paragraphs;
}

class ReflowView extends StatefulWidget {
  const ReflowView({
    super.key,
    required this.text,
    required this.settings,
    required this.palette,
    this.activeChunkStart,
    this.topPadding = 20,
    this.bottomPadding = 140,
    this.onCreateHighlight,
  });

  final String text;
  final AppSettings settings;
  final ReaderPalette palette;
  final int? activeChunkStart;
  final double topPadding;
  final double bottomPadding;
  final ValueChanged<String>? onCreateHighlight;

  @override
  State<ReflowView> createState() => _ReflowViewState();
}

class _ReflowViewState extends State<ReflowView> {
  late List<TextParagraph> _paragraphs;
  late List<bool> _rtlFlags;

  @override
  void initState() {
    super.initState();
    _rebuildCache();
  }

  @override
  void didUpdateWidget(covariant ReflowView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.text != oldWidget.text) {
      _rebuildCache();
    }
  }

  void _rebuildCache() {
    _paragraphs = buildParagraphs(widget.text);
    _rtlFlags = [
      for (final paragraph in _paragraphs) isMostlyRtl(paragraph.text),
    ];
  }

  int? _activeParagraph() {
    final start = widget.activeChunkStart;
    if (start == null || _paragraphs.isEmpty) return null;

    var bestIndex = 0;
    var bestDistance = 1 << 30;
    for (var index = 0; index < _paragraphs.length; index++) {
      final paragraph = _paragraphs[index];
      if (start >= paragraph.start && start < paragraph.end) return index;
      final distance = start < paragraph.start
          ? paragraph.start - start
          : start - paragraph.end;
      if (distance < bestDistance) {
        bestDistance = distance;
        bestIndex = index;
      }
    }
    return bestDistance < 800 ? bestIndex : null;
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final settings = widget.settings;
    final palette = widget.palette;
    final paragraphs = _paragraphs;
    if (paragraphs.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.text_snippet_outlined,
                  size: 52, color: palette.mutedText),
              const SizedBox(height: 14),
              Text(
                strings['reader_no_text'],
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: palette.mutedText,
                  fontSize: 17,
                  height: 1.7,
                  fontFamily: 'Vazirmatn',
                ),
              ),
            ],
          ),
        ),
      );
    }

    final activeIndex = _activeParagraph();
    final bodyStyle = palette.bodyStyle(
      fontScale: settings.fontScale,
      lineHeight: settings.lineHeight,
    );

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: kReadingMaxWidth),
        child: ListView.builder(
          padding: EdgeInsets.fromLTRB(
            settings.readerMargin,
            widget.topPadding,
            settings.readerMargin,
            widget.bottomPadding,
          ),
          itemCount: paragraphs.length,
          itemBuilder: (context, index) {
            final paragraph = paragraphs[index];
            final isActive = index == activeIndex;
            final rtl = _rtlFlags[index];
            return Container(
              margin: EdgeInsets.only(bottom: settings.paragraphSpacing),
              padding: EdgeInsets.symmetric(
                horizontal: isActive ? 10 : 0,
                vertical: isActive ? 6 : 0,
              ),
              decoration: BoxDecoration(
                color: isActive
                    ? palette.accent.withValues(alpha: 0.16)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(12),
                border: isActive
                    ? BorderDirectional(
                        start: BorderSide(
                          color: palette.accent,
                          width: 5,
                        ),
                      )
                    : null,
              ),
              child: SelectableText(
                paragraph.text,
                textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
                textAlign: TextAlign.start,
                style: bodyStyle,
                contextMenuBuilder: (context, editableTextState) {
                  final items = List<ContextMenuButtonItem>.from(
                    editableTextState.contextMenuButtonItems,
                  );
                  final value = editableTextState.textEditingValue;
                  final selection = value.selection;
                  if (widget.onCreateHighlight != null &&
                      selection.isValid &&
                      !selection.isCollapsed) {
                    final selected = selection.textInside(value.text).trim();
                    if (selected.isNotEmpty) {
                      items.insert(
                        0,
                        ContextMenuButtonItem(
                          label: strings['highlight_create'],
                          onPressed: () {
                            ContextMenuController.removeAny();
                            widget.onCreateHighlight!(selected);
                          },
                        ),
                      );
                    }
                  }
                  return AdaptiveTextSelectionToolbar.buttonItems(
                    anchors: editableTextState.contextMenuAnchors,
                    buttonItems: items,
                  );
                },
              ),
            );
          },
        ),
      ),
    );
  }
}
