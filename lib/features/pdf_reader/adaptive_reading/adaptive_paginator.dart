import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../core/utils/persian_text.dart';
import 'adaptive_document.dart';

/// Maps a point in the fixed PDF viewport to the nearest source line.
/// Coordinates use the same normalized, top-left origin as source boxes.
AdaptiveAnchor? adaptiveAnchorForSourcePosition(
  AdaptivePageData page,
  Offset point,
) {
  AdaptiveBlock? nearest;
  var offset = 0;
  var bestDistance = double.infinity;
  double distance(Rect rect) {
    final dx = math.max(0.0, math.max(rect.left - point.dx, point.dx - rect.right));
    final dy = math.max(0.0, math.max(rect.top - point.dy, point.dy - rect.bottom));
    return dx * dx * page.width * page.width +
        dy * dy * page.height * page.height;
  }

  for (final block in page.blocks) {
    if (block.text.isEmpty) continue;
    if (block.lines.isNotEmpty) {
      for (final line in block.lines) {
        final d = distance(line.rect);
        if (d < bestDistance) {
          bestDistance = d;
          nearest = block;
          offset = line.start.clamp(0, block.text.length);
        }
      }
    } else if (block.rect != null) {
      final d = distance(block.rect!);
      if (d < bestDistance) {
        bestDistance = d;
        nearest = block;
        offset = 0;
      }
    }
  }
  return nearest == null ? null : anchorForBlock(nearest, blockOffset: offset);
}

/// Thrown when pagination is superseded by a newer layout or settings change.
class AdaptivePaginationCancelled implements Exception {
  const AdaptivePaginationCancelled();
}

/// All inputs that affect where lines break. Two layouts with equal fields
/// produce identical pagination, which is what keeps reading anchors stable
/// across settings changes.
class AdaptiveLayout {
  const AdaptiveLayout({
    required this.fontSize,
    required this.lineHeight,
    required this.paragraphSpacing,
    required this.fontFamily,
    required this.contentWidth,
    required this.contentHeight,
    required this.verticalPadding,
  });

  /// Base body font size in logical pixels.
  final double fontSize;
  final double lineHeight;
  final double paragraphSpacing;

  /// Font family name; `System` means the platform default family.
  final String fontFamily;
  final double contentWidth;
  final double contentHeight;
  final double verticalPadding;

  AdaptiveLayout copyWith({
    double? fontSize,
    double? lineHeight,
    double? paragraphSpacing,
    String? fontFamily,
    double? contentWidth,
    double? contentHeight,
    double? verticalPadding,
  }) =>
      AdaptiveLayout(
        fontSize: fontSize ?? this.fontSize,
        lineHeight: lineHeight ?? this.lineHeight,
        paragraphSpacing: paragraphSpacing ?? this.paragraphSpacing,
        fontFamily: fontFamily ?? this.fontFamily,
        contentWidth: contentWidth ?? this.contentWidth,
        contentHeight: contentHeight ?? this.contentHeight,
        verticalPadding: verticalPadding ?? this.verticalPadding,
      );

  @override
  bool operator ==(Object other) =>
      other is AdaptiveLayout &&
      other.fontSize == fontSize &&
      other.lineHeight == lineHeight &&
      other.paragraphSpacing == paragraphSpacing &&
      other.fontFamily == fontFamily &&
      other.contentWidth == contentWidth &&
      other.contentHeight == contentHeight &&
      other.verticalPadding == verticalPadding;

  @override
  int get hashCode => Object.hash(
        fontSize,
        lineHeight,
        paragraphSpacing,
        fontFamily,
        contentWidth,
        contentHeight,
        verticalPadding,
      );
}

/// Typography for an adaptive block. Headings scale with their structure
/// level; the base style never changes the extracted text itself.
TextStyle adaptiveTextStyle(AdaptiveLayout layout, {int? headingLevel}) {
  var size = layout.fontSize;
  var weight = FontWeight.w400;
  if (headingLevel != null) {
    weight = FontWeight.w700;
    if (headingLevel <= 1) {
      size *= 1.5;
    } else if (headingLevel == 2) {
      size *= 1.26;
    } else {
      size *= 1.12;
    }
  }
  return TextStyle(
    fontFamily: layout.fontFamily == 'System' ? null : layout.fontFamily,
    fontSize: size,
    height: layout.lineHeight,
    fontWeight: weight,
    color: const Color(0xFF000000),
  );
}

/// Table blocks reserve room below their text for a "view in original page"
/// action.
const double kAdaptiveTableFooterHeight = 30;

/// A piece of an adaptive block laid out on one reflowed page.
///
/// [blockStart] and [blockEnd] are offsets inside the original block text.
/// [sourceStart] and [sourceEnd] are offsets inside the original page's
/// canonical source text, so highlights, bookmarks and notes stay attached to
/// the source text even when pagination changes.
class AdaptiveReflowItem {
  const AdaptiveReflowItem({
    required this.blockId,
    required this.sourcePage,
    required this.type,
    required this.text,
    required this.blockStart,
    required this.blockEnd,
    required this.sourceStart,
    required this.sourceEnd,
    required this.rtl,
    required this.pageSource,
    required this.isContinuation,
    required this.isBlockEnd,
    required this.topGap,
    required this.height,
    required this.rect,
    required this.fallback,
    this.headingLevel,
    this.description,
    this.sourceLines = const [],
  });

  final String blockId;
  final int sourcePage;
  final AdaptiveBlockType type;
  final int? headingLevel;

  /// Display text for this chunk (verbatim block text, trimmed only at the
  /// chunk edges where a line break already existed).
  final String text;
  final int blockStart;
  final int blockEnd;
  final int sourceStart;
  final int sourceEnd;
  final bool rtl;
  final AdaptivePageSource pageSource;
  final bool isContinuation;
  final bool isBlockEnd;

  /// Vertical gap before this item on its reflow page.
  final double topGap;

  /// Height reserved for this item (excluding [topGap]).
  final double height;

  /// Union of the original page rectangles covered by this chunk.
  final Rect rect;
  final AdaptiveFallbackKind fallback;
  final String? description;

  /// Source lines of the block intersecting this chunk. Offsets inside each
  /// line remain relative to the whole block.
  final List<AdaptiveSourceLine> sourceLines;

  bool get hasText => text.isNotEmpty;

  bool get isVisualFallback => text.isEmpty && fallback != AdaptiveFallbackKind.none;

  AdaptiveAnchor anchorAt(int localOffset) {
    final offset = localOffset.clamp(0, text.length);
    return AdaptiveAnchor(
      blockId: blockId,
      blockOffset: blockStart + offset,
      sourcePage: sourcePage,
      sourceStart: sourceStart + offset,
      sourceEnd: sourceEnd,
      quote: excerptForText(offset == 0 ? text : text.substring(offset)),
    );
  }

  /// One rectangle per source line intersecting the selected display range,
  /// projected back onto the original PDF page. Partial line selections are
  /// narrowed proportionally to the selected characters so a highlight created
  /// here also lands close to the selected words in the original PDF view.
  List<Rect> rectsForRange(int localStart, int localEnd) {
    final start = localStart.clamp(0, text.length);
    final end = localEnd.clamp(start, text.length);
    final blockRangeStart = blockStart + start;
    final blockRangeEnd = blockStart + end;
    final rects = <Rect>[];
    for (final line in sourceLines) {
      if (line.end <= blockRangeStart || line.start >= blockRangeEnd) continue;
      final lineLength = line.text.length;
      if (lineLength == 0 || line.text.trim().isEmpty) continue;
      final lineRect = line.rect;
      if (lineRect.width <= 0 || lineRect.height <= 0) {
        rects.add(lineRect);
        continue;
      }
      final from = math.max(line.start, blockRangeStart) - line.start;
      final to = math.min(line.end, blockRangeEnd) - line.start;
      if (from <= 0 && to >= lineLength) {
        rects.add(lineRect);
        continue;
      }
      final startFraction = (from / lineLength).clamp(0.0, 1.0);
      final endFraction = (to / lineLength).clamp(0.0, 1.0);
      if (isMostlyRtl(line.text)) {
        // The logical start of a right-to-left line sits on the visual right.
        rects.add(Rect.fromLTRB(
          lineRect.left + lineRect.width * (1 - endFraction),
          lineRect.top,
          lineRect.left + lineRect.width * (1 - startFraction),
          lineRect.bottom,
        ));
      } else {
        rects.add(Rect.fromLTRB(
          lineRect.left + lineRect.width * startFraction,
          lineRect.top,
          lineRect.left + lineRect.width * endFraction,
          lineRect.bottom,
        ));
      }
    }
    if (rects.isNotEmpty) return rects;
    if (rect.width > 0 && rect.height > 0) return [rect];
    return const [];
  }
}

/// One reflowed screen-page of adaptive text.
class AdaptiveReflowPage {
  const AdaptiveReflowPage({required this.items});

  final List<AdaptiveReflowItem> items;

  bool get isEmpty => items.isEmpty;

  int get firstSourcePage => items.isEmpty ? 1 : items.first.sourcePage;

  int get lastSourcePage => items.isEmpty ? 1 : items.last.sourcePage;

  Set<int> get sourcePages => {for (final item in items) item.sourcePage};

  AdaptiveAnchor? get startAnchor {
    if (items.isEmpty) return null;
    return items.first.anchorAt(0);
  }

  AdaptiveAnchor? get endAnchor {
    if (items.isEmpty) return null;
    final last = items.last;
    return last.anchorAt(last.text.length);
  }
}

/// Result of paginating the extracted document at one layout.
class AdaptivePaginationResult {
  const AdaptivePaginationResult({
    required this.pages,
    required this.layout,
    required this.sourcePageCount,
  });

  final List<AdaptiveReflowPage> pages;
  final AdaptiveLayout layout;
  final int sourcePageCount;

  int get reflowPageCount => pages.length;
}

class _MeasuredLine {
  const _MeasuredLine({
    required this.start,
    required this.end,
    required this.height,
  });

  final int start;
  final int end;
  final double height;
}

class _MeasuredBlock {
  const _MeasuredBlock({required this.lines, required this.height});

  final List<_MeasuredLine> lines;
  final double height;
}

/// Splits the block text into measured visual lines without changing any
/// characters. Uses [TextPainter] line metrics for heights and caret
/// positions for offsets; a boundary-API fallback protects unusual scripts.
_MeasuredBlock _measureBlock({
  required String text,
  required TextStyle style,
  required bool rtl,
  required double maxWidth,
}) {
  if (text.isEmpty) return const _MeasuredBlock(lines: [], height: 0);
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: style,
      locale: rtl ? const Locale('fa') : const Locale('en'),
    ),
    textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
    textAlign: TextAlign.start,
    locale: rtl ? const Locale('fa') : const Locale('en'),
    textScaler: TextScaler.noScaling,
    maxLines: null,
  );
  painter.layout(maxWidth: math.max(1, maxWidth));
  try {
    final metrics = painter.computeLineMetrics();
    if (metrics.isEmpty) {
      final height = (style.fontSize ?? 16) * (style.height ?? 1.5);
      return _MeasuredBlock(
        lines: [_MeasuredLine(start: 0, end: text.length, height: height)],
        height: height,
      );
    }

    final starts = <int>[];
    var top = 0.0;
    var usable = true;
    for (var i = 0; i < metrics.length; i++) {
      final metric = metrics[i];
      if (i == 0) {
        starts.add(0);
      } else {
        // A visual edge can be in the middle of a logical run in BiDi text.
        // Ask the paragraph for the logical boundary of the hit line.
        final hit = painter.getPositionForOffset(Offset(
          metric.left + metric.width / 2,
          top + metric.height / 2,
        ));
        final offset = painter.getLineBoundary(hit).start.clamp(0, text.length);
        if (offset <= starts.last) {
          usable = false;
          break;
        }
        starts.add(offset);
      }
      top += metric.height;
    }

    if (!usable) {
      // Fallback: line boundary API.
      starts
        ..clear()
        ..add(0);
      var cursor = 0;
      var guard = 0;
      while (cursor < text.length && guard < metrics.length + 4) {
        final range = painter.getLineBoundary(TextPosition(offset: cursor));
        if (range.end < cursor) break;
        cursor = range.end;
        if (cursor < text.length && text.codeUnitAt(cursor) == 0x0A) {
          cursor++;
        }
        if (cursor <= starts.last) break;
        if (cursor < text.length) starts.add(cursor);
        guard++;
      }
      while (starts.length > 1 && starts.last >= text.length) {
        starts.removeLast();
      }
    }

    final lines = <_MeasuredLine>[];
    var height = 0.0;
    for (var i = 0; i < metrics.length; i++) {
      final start = i < starts.length ? starts[i] : text.length;
      final end = i + 1 < starts.length ? starts[i + 1] : text.length;
      final lineHeight = metrics[i].height;
      height += lineHeight;
      if (end <= start) continue;
      lines.add(_MeasuredLine(start: start, end: end, height: lineHeight));
    }
    if (lines.isEmpty) {
      final fallbackHeight = metrics.first.height;
      lines.add(_MeasuredLine(start: 0, end: text.length, height: fallbackHeight));
      height = fallbackHeight;
    } else if (lines.last.end < text.length) {
      final last = lines.removeLast();
      lines.add(_MeasuredLine(start: last.start, end: text.length, height: last.height));
    }
    return _MeasuredBlock(lines: List.unmodifiable(lines), height: height);
  } finally {
    painter.dispose();
  }
}

class _PageBuffer {
  final List<AdaptiveReflowItem> items = [];
}

class _PageBuilder {
  _PageBuilder(this.layout);

  final AdaptiveLayout layout;
  final List<_PageBuffer> pages = [];
  _PageBuffer current = _PageBuffer();
  double usedHeight = 0;

  void finishPage() {
    if (current.items.isEmpty) return;
    pages.add(current);
    current = _PageBuffer();
    usedHeight = 0;
  }

  void addItem(AdaptiveReflowItem item) {
    current.items.add(item);
    usedHeight += item.topGap + item.height;
  }
}

double _fallbackCardHeight(AdaptiveBlock block, AdaptiveLayout layout) {
  switch (block.fallback) {
    case AdaptiveFallbackKind.image:
    case AdaptiveFallbackKind.figure:
      final base = layout.contentHeight * 0.26;
      final withDescription = (block.description ?? '').trim().isNotEmpty;
      return math.min(
        layout.contentHeight,
        (withDescription ? base + 64 : base).clamp(96.0, 220.0),
      );
    case AdaptiveFallbackKind.table:
      return math.min(layout.contentHeight, 132);
    case AdaptiveFallbackKind.scannedPage:
    case AdaptiveFallbackKind.failedPage:
    case AdaptiveFallbackKind.emptyPage:
    case AdaptiveFallbackKind.none:
      return math.min(layout.contentHeight, 168);
  }
}

class _PaginationEngine {
  final AdaptiveLayout layout;
  final bool Function()? isCancelled;
  final _PageBuilder _builder;
  AdaptiveBlockType previousType = AdaptiveBlockType.paragraph;

  _PaginationEngine(this.layout, {this.isCancelled}) : _builder = _PageBuilder(layout);

  void checkCancelled() {
    if (isCancelled?.call() ?? false) {
      throw const AdaptivePaginationCancelled();
    }
  }

  void paginateBlock(AdaptivePageData page, AdaptiveBlock block) {
    final _PageBuilder builder = _builder;
    final safeHeight = math.max(40.0, layout.contentHeight);

    if (block.text.isEmpty) {
      final cardHeight = _fallbackCardHeight(block, layout);
      var gap = _blockTopGap(
        pageEmpty: builder.current.items.isEmpty,
        isContinuation: false,
        previousType: previousType,
        layout: layout,
      );
      if (builder.current.items.isNotEmpty &&
          builder.usedHeight + gap + cardHeight > safeHeight - 0.5) {
        builder.finishPage();
        gap = 0;
      }
      builder.addItem(AdaptiveReflowItem(
        blockId: block.id,
        sourcePage: page.pageNumber,
        type: block.type,
        headingLevel: block.headingLevel,
        text: '',
        blockStart: 0,
        blockEnd: 0,
        sourceStart: block.charStart,
        sourceEnd: block.charEnd,
        rtl: block.rtl,
        pageSource: page.source,
        isContinuation: false,
        isBlockEnd: true,
        topGap: gap,
        height: cardHeight,
        rect: block.rect ?? const Rect.fromLTRB(0, 0, 1, 1),
        fallback: block.fallback,
        description: block.description,
      ));
      previousType = block.type;
      return;
    }

    final style = adaptiveTextStyle(layout, headingLevel: block.headingLevel);
    final measured = _measureBlock(
      text: block.text,
      style: style,
      rtl: block.rtl,
      maxWidth: layout.contentWidth,
    );
    if (measured.lines.isEmpty) return;
    final isTable = block.type == AdaptiveBlockType.table;
    final isHeading =
        block.type == AdaptiveBlockType.heading || block.headingLevel != null;

    var lineIndex = 0;
    var isContinuation = false;
    while (lineIndex < measured.lines.length) {
      checkCancelled();
      final remainingLines = measured.lines.length - lineIndex;
      final pageEmpty = builder.current.items.isEmpty;
      final gap = _blockTopGap(
        pageEmpty: pageEmpty,
        isContinuation: isContinuation,
        previousType: previousType,
        layout: layout,
      );
      final available = safeHeight - builder.usedHeight - gap - 0.5;

      var fit = 0;
      var heightSum = 0.0;
      while (lineIndex + fit < measured.lines.length) {
        final next = measured.lines[lineIndex + fit].height;
        if (heightSum + next > available) break;
        heightSum += next;
        fit++;
      }

      // Keep the footer of a table block with its last chunk.
      if (isTable &&
          fit > 0 &&
          lineIndex + fit == measured.lines.length &&
          heightSum + kAdaptiveTableFooterHeight > available) {
        if (fit > 1) {
          fit--;
          heightSum = 0;
          for (var i = 0; i < fit; i++) {
            heightSum += measured.lines[lineIndex + i].height;
          }
        } else if (!pageEmpty) {
          builder.finishPage();
          continue;
        }
      }

      if (fit == 0) {
        if (!pageEmpty) {
          builder.finishPage();
          continue;
        }
        // A single line taller than the page: keep it so no text is dropped.
        fit = 1;
        heightSum = measured.lines[lineIndex].height;
      }

      // Headings move as a whole to the next page when possible.
      if (!pageEmpty && isHeading && fit < remainingLines) {
        builder.finishPage();
        continue;
      }
      // Avoid leaving a single orphan line at the bottom of a page.
      if (!pageEmpty && lineIndex == 0 && remainingLines >= 3 && fit == 1) {
        builder.finishPage();
        continue;
      }
      // Avoid a one-line widow of the same paragraph on the next page.
      if (!pageEmpty && remainingLines > fit && remainingLines - fit == 1 && fit >= 2) {
        fit--;
        heightSum = 0;
        for (var i = 0; i < fit; i++) {
          heightSum += measured.lines[lineIndex + i].height;
        }
      }
      // Table footer reservation may have been reduced; keep the invariant.
      if (isTable && fit == 0) fit = 1;

      final startLine = measured.lines[lineIndex];
      final endLine = measured.lines[lineIndex + fit - 1];
      final chunkStart = startLine.start;
      final chunkEnd = endLine.end;
      final rawChunk = block.text.substring(chunkStart, chunkEnd);
      final leading = rawChunk.length - rawChunk.trimLeft().length;
      final trailing = rawChunk.length - rawChunk.trimRight().length;
      final display = rawChunk.trim();
      if (display.isEmpty) {
        lineIndex += fit;
        continue;
      }
      final displayBlockStart = chunkStart + leading;
      final displayBlockEnd = chunkEnd - trailing;
      final isLastChunk = lineIndex + fit >= measured.lines.length;

      final chunkLines = <AdaptiveSourceLine>[];
      for (final line in block.lines) {
        if (line.end > displayBlockStart && line.start < displayBlockEnd) {
          chunkLines.add(line);
        }
      }
      final Rect rect;
      if (chunkLines.isNotEmpty) {
        rect = unionRects(chunkLines.map((line) => line.rect));
      } else {
        rect = block.rect ?? const Rect.fromLTRB(0, 0, 1, 1);
      }

      final itemHeight =
          heightSum + (isTable && isLastChunk ? kAdaptiveTableFooterHeight : 0);
      builder.addItem(AdaptiveReflowItem(
        blockId: block.id,
        sourcePage: page.pageNumber,
        type: block.type,
        headingLevel: block.headingLevel,
        text: display,
        blockStart: displayBlockStart,
        blockEnd: displayBlockEnd,
        sourceStart: block.charStart + displayBlockStart,
        sourceEnd: block.charStart + displayBlockEnd,
        rtl: block.rtl,
        pageSource: page.source,
        isContinuation: isContinuation,
        isBlockEnd: isLastChunk,
        topGap: gap,
        height: itemHeight,
        rect: rect,
        fallback: isTable
            ? AdaptiveFallbackKind.table
            : AdaptiveFallbackKind.none,
        description: block.description,
        sourceLines: List.unmodifiable(chunkLines),
      ));

      lineIndex += fit;
      isContinuation = true;
      if (lineIndex < measured.lines.length) {
        builder.finishPage();
      }
    }
    previousType = block.type;
  }

  AdaptivePaginationResult finish(int sourcePageCount) {
    _builder.finishPage();
    return AdaptivePaginationResult(
      pages: List.unmodifiable(_builder.pages.map((buffer) => AdaptiveReflowPage(
            items: List.unmodifiable(buffer.items),
          ))),
      layout: layout,
      sourcePageCount: sourcePageCount,
    );
  }
}

double _blockTopGap({
  required bool pageEmpty,
  required bool isContinuation,
  required AdaptiveBlockType previousType,
  required AdaptiveLayout layout,
}) {
  if (pageEmpty || isContinuation) return 0;
  final base = layout.paragraphSpacing;
  if (previousType == AdaptiveBlockType.heading) {
    return base + layout.paragraphSpacing * 0.25;
  }
  return base;
}

/// Paginates extracted source pages into reflowed screen-pages.
///
/// Synchronous for tests and deterministic snapshots; the reader uses
/// [paginateAdaptiveDocumentAsync] so long documents yield to the UI thread
/// and can be cancelled between blocks.
AdaptivePaginationResult paginateAdaptiveDocument({
  required List<AdaptivePageData> sourcePages,
  required AdaptiveLayout layout,
  Set<String> hiddenBlockIds = const {},
  bool Function()? isCancelled,
}) {
  final ordered = List<AdaptivePageData>.of(sourcePages)
    ..sort((a, b) => a.pageNumber.compareTo(b.pageNumber));
  final engine = _PaginationEngine(layout, isCancelled: isCancelled);
  for (final page in ordered) {
    for (final block in page.blocks) {
      if (hiddenBlockIds.contains(block.id)) continue;
      engine.checkCancelled();
      engine.paginateBlock(page, block);
    }
    engine.checkCancelled();
  }
  return engine.finish(ordered.length);
}

/// Async variant used by the reader: yields to the event loop every few blocks
/// so pagination never blocks a frame for the whole document, and returns
/// `null` when cancelled.
Future<AdaptivePaginationResult?> paginateAdaptiveDocumentAsync({
  required List<AdaptivePageData> sourcePages,
  required AdaptiveLayout layout,
  Set<String> hiddenBlockIds = const {},
  bool Function()? isCancelled,
  int yieldEvery = 12,
}) async {
  final ordered = List<AdaptivePageData>.of(sourcePages)
    ..sort((a, b) => a.pageNumber.compareTo(b.pageNumber));
  final totalBlocks =
      ordered.fold<int>(0, (sum, page) => sum + page.blocks.length);
  if (totalBlocks <= yieldEvery * 2) {
    try {
      return paginateAdaptiveDocument(
        sourcePages: ordered,
        layout: layout,
        hiddenBlockIds: hiddenBlockIds,
        isCancelled: isCancelled,
      );
    } on AdaptivePaginationCancelled {
      return null;
    }
  }

  final engine = _PaginationEngine(layout, isCancelled: isCancelled);
  var processed = 0;
  try {
    for (final page in ordered) {
      for (final block in page.blocks) {
        if (hiddenBlockIds.contains(block.id)) continue;
        engine.checkCancelled();
        engine.paginateBlock(page, block);
        processed++;
        if (processed % yieldEvery == 0) {
          await Future<void>.delayed(Duration.zero);
        }
      }
    }
    engine.checkCancelled();
    return engine.finish(ordered.length);
  } on AdaptivePaginationCancelled {
    return null;
  }
}

/// Verifies that the union of reflowed fragments in [result] covers every
/// visible text block in [sourcePages] (excluding [hiddenBlockIds]) in exact
/// reading order with zero dropped words, zero duplicated ranges, and
/// monotonically increasing block offsets.
bool verifyReflowCoverage(
  List<AdaptivePageData> sourcePages,
  AdaptivePaginationResult result, {
  Set<String> hiddenBlockIds = const {},
}) {
  final ordered = List<AdaptivePageData>.of(sourcePages)
    ..sort((a, b) => a.pageNumber.compareTo(b.pageNumber));
  final expected = <AdaptiveBlock>[
    for (final page in ordered)
      for (final block in page.blocks)
        if (!hiddenBlockIds.contains(block.id) && block.text.trim().isNotEmpty)
          block,
  ];
  final actualByBlock = <String, List<AdaptiveReflowItem>>{};
  final encounteredOrder = <String>[];
  for (final reflowPage in result.pages) {
    for (final item in reflowPage.items) {
      if (item.text.trim().isEmpty) continue;
      if (!actualByBlock.containsKey(item.blockId)) {
        encounteredOrder.add(item.blockId);
      }
      actualByBlock.putIfAbsent(item.blockId, () => []).add(item);
    }
  }
  if (encounteredOrder.length != expected.length) return false;
  for (var i = 0; i < expected.length; i++) {
    final block = expected[i];
    if (encounteredOrder[i] != block.id) return false;
    final fragments = actualByBlock[block.id]!;
    var prevEnd = 0;
    for (final fragment in fragments) {
      if (fragment.blockStart < prevEnd) return false;
      if (fragment.blockEnd <= fragment.blockStart ||
          fragment.blockEnd > block.text.length) {
        return false;
      }
      final expectedSlice =
          block.text.substring(fragment.blockStart, fragment.blockEnd).trim();
      if (fragment.text != expectedSlice) return false;
      final skippedGap = block.text.substring(prevEnd, fragment.blockStart).trim();
      if (skippedGap.isNotEmpty) return false;
      prevEnd = fragment.blockEnd;
    }
    if (block.text.substring(prevEnd).trim().isNotEmpty) return false;
  }
  return true;
}

// -----------------------------------------------------------------------------
// Anchor lookup helpers
// -----------------------------------------------------------------------------

/// Reflow page index (0-based) containing [anchor], or `null` when the block
/// no longer exists (for example after switching documents).
int? adaptivePageIndexForAnchor(
  AdaptivePaginationResult result,
  AdaptiveAnchor anchor,
) {
  int? bestIndex;
  var bestDistance = 1 << 30;
  for (var pageIndex = 0; pageIndex < result.pages.length; pageIndex++) {
    for (final item in result.pages[pageIndex].items) {
      if (item.blockId != anchor.blockId) continue;
      if (anchor.blockOffset >= item.blockStart &&
          anchor.blockOffset < item.blockEnd) {
        return pageIndex;
      }
      if (item.text.isEmpty) return pageIndex;
      final distance = anchor.blockOffset < item.blockStart
          ? item.blockStart - anchor.blockOffset
          : anchor.blockOffset - item.blockEnd;
      if (distance < bestDistance) {
        bestDistance = distance;
        bestIndex = pageIndex;
      }
    }
  }
  return bestIndex;
}

/// Reflow page index (0-based) for an anchor, falling back to the first item
/// at or after [fallbackSourcePage] and then to the last page.
int adaptivePageIndexForAnchorOrSource(
  AdaptivePaginationResult result,
  AdaptiveAnchor? anchor, {
  required int fallbackSourcePage,
}) {
  if (result.pages.isEmpty) return 0;
  if (anchor != null) {
    final exact = adaptivePageIndexForAnchor(result, anchor);
    if (exact != null) return exact.clamp(0, result.pages.length - 1);
  }
  return adaptivePageIndexForSourcePage(
    result,
    anchor?.sourcePage ?? fallbackSourcePage,
  ).clamp(0, result.pages.length - 1);
}

/// First reflow page (0-based) that contains content from [sourcePage] or the
/// next available source page. Returns the last page if none follows.
int adaptivePageIndexForSourcePage(
  AdaptivePaginationResult result,
  int sourcePage,
) {
  if (result.pages.isEmpty) return 0;
  for (var index = 0; index < result.pages.length; index++) {
    final page = result.pages[index];
    if (page.items.isEmpty) continue;
    if (page.lastSourcePage >= sourcePage) return index;
  }
  return result.pages.length - 1;
}

/// Anchor at the start of the given reflow page (0-based), if any.
AdaptiveAnchor? adaptiveAnchorForPageIndex(
  AdaptivePaginationResult result,
  int pageIndex,
) {
  if (pageIndex < 0 || pageIndex >= result.pages.length) return null;
  return result.pages[pageIndex].startAnchor;
}

/// Anchor at the first item that belongs to [sourcePage] or the next extracted
/// source page. Used when entering adaptive mode from an original PDF page so
/// reading starts at that page's content, not at the tail of the previous page.
AdaptiveAnchor? adaptiveAnchorForSourcePage(
  AdaptivePaginationResult result,
  int sourcePage,
) {
  for (final page in result.pages) {
    for (final item in page.items) {
      if (item.sourcePage >= sourcePage) return item.anchorAt(0);
    }
  }
  return result.pages.isEmpty ? null : result.pages.last.startAnchor;
}
