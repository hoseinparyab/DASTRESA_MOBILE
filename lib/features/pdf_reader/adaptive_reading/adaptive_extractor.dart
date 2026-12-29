import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../../core/utils/persian_text.dart';
import '../pdf_highlight_ocr.dart';
import '../pdf_highlights.dart';
import 'adaptive_document.dart';

/// Thrown when extraction is cancelled because the reader moved on, changed
/// settings, or closed the document.
class AdaptiveExtractionCancelled implements Exception {
  const AdaptiveExtractionCancelled();
}

/// Thrown when a page cannot be extracted at all.
class AdaptiveExtractionException implements Exception {
  const AdaptiveExtractionException(this.message);

  final String message;

  @override
  String toString() => 'AdaptiveExtractionException: $message';
}

// -----------------------------------------------------------------------------
// Pure geometry -> blocks pipeline (unit-testable without PDFium)
// -----------------------------------------------------------------------------

/// A physical text line positioned on the displayed page.
class AdaptiveGeometryLine {
  const AdaptiveGeometryLine({
    required this.text,
    required this.rect,
    this.fontHeight,
    this.semanticType,
    this.headingLevel,
    this.table = false,
    this.confidence,
  });

  /// Logical text of the line (Persian in reading order, Latin left-to-right).
  final String text;

  /// Normalized 0..1 rectangle on the displayed page (top-left origin).
  final Rect rect;

  /// Approximate glyph height in PDF points for heading detection.
  final double? fontHeight;

  /// Optional semantic override inferred from a tagged structure tree.
  final AdaptiveBlockType? semanticType;
  final int? headingLevel;

  /// True when the line belongs to a tagged table.
  final bool table;

  /// Mean word confidence (0..1) from Tesseract for OCR lines.
  final double? confidence;
}

/// An image placement that should get an accessible fallback card.
class AdaptiveGeometryImage {
  const AdaptiveGeometryImage({
    required this.rect,
    this.fallback = AdaptiveFallbackKind.image,
    this.description,
  });

  final Rect rect;
  final AdaptiveFallbackKind fallback;
  final String? description;
}

class _WorkLine {
  _WorkLine(this.source, this.fontHeight) {
    final r = source.rect;
    left = r.left * _pageWidth;
    top = r.top * _pageHeight;
    right = r.right * _pageWidth;
    bottom = r.bottom * _pageHeight;
  }

  static double _pageWidth = 1;
  static double _pageHeight = 1;

  final AdaptiveGeometryLine source;
  final double fontHeight;
  late double left;
  late double top;
  late double right;
  late double bottom;

  String get text => source.text;
  double get width => math.max(0, right - left);
  double get height => math.max(1, bottom - top);
  double get cx => (left + right) / 2;
  double get cy => (top + bottom) / 2;
}

class _WorkImage {
  _WorkImage(this.source) {
    final r = source.rect;
    left = r.left * _WorkLine._pageWidth;
    top = r.top * _WorkLine._pageHeight;
    right = r.right * _WorkLine._pageWidth;
    bottom = r.bottom * _WorkLine._pageHeight;
  }

  final AdaptiveGeometryImage source;
  late double left;
  late double top;
  late double right;
  late double bottom;

  double get width => math.max(0, right - left);
  double get height => math.max(0, bottom - top);
  double get cx => (left + right) / 2;
  double get cy => (top + bottom) / 2;
}

class _Flow {
  _Flow(this.top);

  final double top;
  final List<Object> items = [];

  void add(Object item) => items.add(item);

  void sortItems() {
    items.sort((a, b) {
      final at = a is _WorkLine ? a.top : (a as _WorkImage).top;
      final bt = b is _WorkLine ? b.top : (b as _WorkImage).top;
      final byTop = at.compareTo(bt);
      if (byTop != 0) return byTop;
      final al = a is _WorkLine ? a.left : (a as _WorkImage).left;
      final bl = b is _WorkLine ? b.left : (b as _WorkImage).left;
      return al.compareTo(bl);
    });
  }
}

double _median(List<double> values, double fallback) {
  if (values.isEmpty) return fallback;
  final sorted = List<double>.of(values)..sort();
  final mid = sorted.length ~/ 2;
  if (sorted.length.isOdd) return sorted[mid];
  return (sorted[mid - 1] + sorted[mid]) / 2;
}

final RegExp _listPrefix = RegExp(
  r'^\s*(?:[•▪◦‣●○■□✓✔*\-–—]|\(?[0-9\u06F0-\u06F9\u0660-\u0669]+[\.\)\-–:])+\s+',
);
final RegExp _sentenceEnd = RegExp(r'[\.!\?؟…:؛;]$');
final RegExp _meaningfulCharacter = RegExp(r'[\p{L}\p{N}]', unicode: true);
final RegExp _headerFooterDigits = RegExp(r'[0-9\u06F0-\u06F9\u0660-\u0669]+');

/// Detects corrupt/ToUnicode-broken PDF text layers (excessive replacement or
/// private-use glyphs) so extraction can safely fall back to OCR.
bool isCorruptPdfTextLayer(String rawText) {
  if (rawText.isEmpty) return false;
  var nonSpace = 0;
  var corrupt = 0;
  for (final rune in rawText.runes) {
    if (rune <= 0x20 || rune == 0xA0 || rune == 0xFEFF) continue;
    nonSpace++;
    if (rune == 0xFFFD || (rune >= 0xE000 && rune <= 0xF8FF)) {
      corrupt++;
    }
  }
  if (nonSpace == 0) return false;
  return corrupt > math.max(2, nonSpace * 0.25);
}

/// Conservatively identifies repeated running headers and footers across
/// multi-page documents (`>= 3` pages) inside the top/bottom 11% page bands.
/// Returns the matching block IDs so the UI can hide them reversibly with an
/// explicit user notice instead of silently discarding content.
Set<String> detectRunningHeaderFooterBlockIds(
  Iterable<AdaptivePageData> pages,
) {
  final list = pages.toList();
  if (list.length < 3) return const {};

  final minPages = math.max(3, (list.length * 0.4).ceil());
  final topBuckets = <String, Set<int>>{};
  final bottomBuckets = <String, Set<int>>{};
  final candidates = <({String id, int page, String key, bool isTop})>[];

  String patternKey(String raw) => raw
      .replaceAll(_headerFooterDigits, '#')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim()
      .toLowerCase();

  for (final page in list) {
    for (final block in page.blocks) {
      if (block.isVisualFallback || block.type == AdaptiveBlockType.table) {
        continue;
      }
      final trimmed = block.text.trim();
      if (trimmed.isEmpty || trimmed.length > 96 || block.lines.length > 2) {
        continue;
      }
      final rect = block.rect;
      if (rect == null || rect.height > 0.12) continue;
      final inTop = rect.bottom <= 0.115;
      final inBottom = rect.top >= 0.885;
      if (!inTop && !inBottom) continue;
      final key = patternKey(trimmed);
      if (key.isEmpty || key == '#') continue;
      candidates.add((id: block.id, page: page.pageNumber, key: key, isTop: inTop));
      if (inTop) {
        topBuckets.putIfAbsent(key, () => <int>{}).add(page.pageNumber);
      } else {
        bottomBuckets.putIfAbsent(key, () => <int>{}).add(page.pageNumber);
      }
    }
  }

  final result = <String>{};
  for (final candidate in candidates) {
    final pagesMatched = candidate.isTop
        ? topBuckets[candidate.key]
        : bottomBuckets[candidate.key];
    if (pagesMatched != null && pagesMatched.length >= minPages) {
      result.add(candidate.id);
    }
  }
  return result;
}

bool _endsSentence(String text) => _sentenceEnd.hasMatch(text.trimRight());

String _joinLineText(String previous, String next) {
  final left = previous.trimRight();
  final right = next.trimLeft();
  if (left.isEmpty) return right;
  if (right.isEmpty) return left;
  if (left.endsWith('-') || left.endsWith('\u2010')) {
    final last = left.codeUnitAt(left.length - 1);
    final first = right.codeUnitAt(0);
    final lastIsLetter = _meaningfulCharacter.hasMatch(
      String.fromCharCode(left.codeUnitAt(left.length - 2 <= 0 ? 0 : left.length - 2)),
    );
    final nextIsLetter = RegExp(r'[\p{L}]', unicode: true).hasMatch(
      String.fromCharCode(first),
    );
    if (last == 0x2D && lastIsLetter && nextIsLetter) return left + right;
  }
  return '$left $right';
}

/// Combines geometry lines and image fallbacks into reading-order blocks.
///
/// The function is deterministic: identical input yields identical block ids,
/// source text and character ranges.
AdaptivePageData buildAdaptivePageFromGeometry({
  required int pageNumber,
  required double pageWidth,
  required double pageHeight,
  required bool pageRtl,
  required List<AdaptiveGeometryLine> lines,
  List<AdaptiveGeometryImage> images = const [],
  AdaptivePageSource source = AdaptivePageSource.text,
  AdaptiveFallbackKind? forcedFallback,
  String? fallbackDescription,
}) {
  final safeWidth = pageWidth > 0 ? pageWidth : 612.0;
  final safeHeight = pageHeight > 0 ? pageHeight : 792.0;
  _WorkLine._pageWidth = safeWidth;
  _WorkLine._pageHeight = safeHeight;

  AdaptivePageData fallbackPage(
    AdaptiveFallbackKind kind,
    String? description,
  ) {
    final block = AdaptiveBlock(
      id: 'p$pageNumber-b0',
      pageNumber: pageNumber,
      type: AdaptiveBlockType.fallback,
      text: '',
      charStart: 0,
      charEnd: 0,
      rtl: pageRtl,
      pageSource: AdaptivePageSource.fallback,
      rect: const Rect.fromLTRB(0, 0, 1, 1),
      fallback: kind,
      description: description,
    );
    return AdaptivePageData(
      pageNumber: pageNumber,
      width: safeWidth,
      height: safeHeight,
      source: AdaptivePageSource.fallback,
      blocks: [block],
      sourceText: '',
      rtl: pageRtl,
    );
  }

  if (forcedFallback != null) {
    return fallbackPage(forcedFallback, fallbackDescription);
  }

  final cleanLines = <_WorkLine>[];
  for (final line in lines) {
    final text = line.text.trim();
    if (text.isEmpty) continue;
    final rect = Rect.fromLTRB(
      line.rect.left.clamp(0.0, 1.0),
      line.rect.top.clamp(0.0, 1.0),
      line.rect.right.clamp(0.0, 1.0),
      line.rect.bottom.clamp(0.0, 1.0),
    );
    if (rect.width <= 0 || rect.height <= 0) continue;
    final trimmed = AdaptiveGeometryLine(
      text: text,
      rect: rect,
      fontHeight: line.fontHeight,
      semanticType: line.semanticType,
      headingLevel: line.headingLevel,
      table: line.table,
      confidence: line.confidence,
    );
    final work = _WorkLine(trimmed, line.fontHeight ?? rect.height * safeHeight);
    work.bottom = math.max(work.bottom, work.top + 1);
    work.right = math.max(work.right, work.left + 1);
    cleanLines.add(work);
  }

  final cleanImages = <_WorkImage>[];
  for (final image in images) {
    final rect = Rect.fromLTRB(
      image.rect.left.clamp(0.0, 1.0),
      image.rect.top.clamp(0.0, 1.0),
      image.rect.right.clamp(0.0, 1.0),
      image.rect.bottom.clamp(0.0, 1.0),
    );
    if (rect.width <= 0.005 || rect.height <= 0.005) continue;
    cleanImages.add(_WorkImage(AdaptiveGeometryImage(
      rect: rect,
      fallback: image.fallback,
      description: image.description,
    )));
  }

  if (cleanLines.isEmpty && cleanImages.isEmpty) {
    return fallbackPage(AdaptiveFallbackKind.emptyPage, null);
  }

  cleanLines.sort((a, b) {
    final byTop = a.top.compareTo(b.top);
    return byTop != 0 ? byTop : b.right.compareTo(a.right);
  });

  var contentLeft = double.infinity;
  var contentRight = double.negativeInfinity;
  for (final line in cleanLines) {
    if (line.left < contentLeft) contentLeft = line.left;
    if (line.right > contentRight) contentRight = line.right;
  }
  for (final image in cleanImages) {
    if (image.left < contentLeft) contentLeft = image.left;
    if (image.right > contentRight) contentRight = image.right;
  }
  if (!contentLeft.isFinite) {
    contentLeft = 0;
    contentRight = safeWidth;
  }
  final contentWidth = math.max(1.0, contentRight - contentLeft);

  double fontHeightOf(_WorkLine line) {
    final value = line.fontHeight;
    return value.isFinite && value > 0 ? value : line.height;
  }

  final medianFontHeight = _median(
    [for (final line in cleanLines) fontHeightOf(line)],
    10,
  );
  final medianLineHeight = _median(
    [for (final line in cleanLines) line.height],
    medianFontHeight,
  );

  final flows = <_Flow>[];

  void buildColumnFlows() {
    // Body lines cover the actual columns; wide/heading lines are ignored so a
    // full-width title cannot hide the gutter between columns.
    final body = <_WorkLine>[];
    for (final line in cleanLines) {
      if (line.width < contentWidth * 0.78) body.add(line);
    }
    if (body.length < 4) return;

    final intervals = <List<double>>[
      for (final line in body) [line.left, line.right],
    ]..sort((a, b) => a[0].compareTo(b[0]));
    final merged = <List<double>>[];
    for (final interval in intervals) {
      if (merged.isEmpty || interval[0] > merged.last[1] + 0.5) {
        merged.add([interval[0], interval[1]]);
      } else if (interval[1] > merged.last[1]) {
        merged.last[1] = interval[1];
      }
    }

    final minGutter = math.max(12.0, safeWidth * 0.018);
    final gutters = <Rect>[];
    for (var i = 0; i + 1 < merged.length; i++) {
      final gapLeft = merged[i][1];
      final gapRight = merged[i + 1][0];
      if (gapRight - gapLeft < minGutter) continue;
      final leftLines = body.where((line) => line.right <= gapLeft + 1.0).toList();
      final rightLines = body.where((line) => line.left >= gapRight - 1.0).toList();
      if (leftLines.length < 2 || rightLines.length < 2) continue;
      final leftTop = leftLines.map((line) => line.top).reduce(math.min);
      final leftBottom = leftLines.map((line) => line.bottom).reduce(math.max);
      final rightTop = rightLines.map((line) => line.top).reduce(math.min);
      final rightBottom = rightLines.map((line) => line.bottom).reduce(math.max);
      final overlap =
          math.min(leftBottom, rightBottom) - math.max(leftTop, rightTop);
      if (overlap < medianLineHeight * 1.8) continue;
      gutters.add(Rect.fromLTRB(
        gapLeft,
        0,
        gapRight,
        safeHeight,
      ));
    }
    if (gutters.isEmpty) return;
    gutters.sort((a, b) => a.left.compareTo(b.left));

    final boundaries = <double>[
      for (final gutter in gutters) (gutter.left + gutter.right) / 2,
    ];
    final columnCount = boundaries.length + 1;
    final columnBounds = <List<double>>[];
    var start = contentLeft - 4;
    for (final boundary in boundaries) {
      columnBounds.add([start, boundary]);
      start = boundary;
    }
    columnBounds.add([start, contentRight + 4]);

    int columnFor(double x) {
      for (var i = 0; i < columnBounds.length; i++) {
        if (x >= columnBounds[i][0] && x <= columnBounds[i][1]) return i;
      }
      return x < columnBounds.first[0] ? 0 : columnBounds.length - 1;
    }

    bool crossesGutter(_WorkLine line) {
      for (final boundary in boundaries) {
        if (line.left < boundary - 2 && line.right > boundary + 2) return true;
      }
      return false;
    }

    bool imageCrossesGutter(_WorkImage image) {
      for (final boundary in boundaries) {
        if (image.left < boundary - 2 && image.right > boundary + 2) return true;
      }
      return false;
    }

    // Events are either column-scoped (line/image within a column) or
    // spanning (crosses a gutter), which separates column bands.
    final events = <_ColumnEvent>[];
    for (final line in cleanLines) {
      if (crossesGutter(line)) {
        events.add(_ColumnEvent.spanning(line.top, line, null));
      } else {
        events.add(
          _ColumnEvent.column(line.top, line, null, columnFor(line.cx)),
        );
      }
    }
    for (final image in cleanImages) {
      final wideImage =
          image.width >= contentWidth * 0.58 || imageCrossesGutter(image);
      if (wideImage) {
        events.add(_ColumnEvent.spanning(image.top, null, image));
      } else {
        events.add(_ColumnEvent.column(image.top, null, image, columnFor(image.cx)));
      }
    }
    events.sort((a, b) {
      final byTop = a.top.compareTo(b.top);
      if (byTop != 0) return byTop;
      if (a.spanning != b.spanning) return a.spanning ? -1 : 1;
      return a.column.compareTo(b.column);
    });

    final columnOrder = List<int>.generate(columnCount, (i) => i);
    if (pageRtl) {
      columnOrder.sort((a, b) => b.compareTo(a));
    }

    final buffer = <_ColumnEvent>[];
    void emitBand() {
      if (buffer.isEmpty) return;
      for (final column in columnOrder) {
        final items = buffer.where((event) => event.column == column).toList();
        if (items.isEmpty) continue;
        items.sort((a, b) => a.top.compareTo(b.top));
        final flow = _Flow(items.first.top);
        for (final item in items) {
          flow.add(item.line ?? item.image!);
        }
        flow.sortItems();
        flows.add(flow);
      }
      buffer.clear();
    }

    for (final event in events) {
      if (event.spanning) {
        emitBand();
        final flow = _Flow(event.top);
        flow.add(event.line ?? event.image!);
        flows.add(flow);
      } else {
        buffer.add(event);
      }
    }
    emitBand();
  }

  buildColumnFlows();

  if (flows.isEmpty) {
    // Single-column reading order: top to bottom. Images break paragraphs but
    // stay in their vertical position.
    final flow = _Flow(cleanLines.isNotEmpty
        ? cleanLines.first.top
        : (cleanImages.isEmpty ? 0 : cleanImages.first.top));
    for (final line in cleanLines) {
      flow.add(line);
    }
    for (final image in cleanImages) {
      flow.add(image);
    }
    flow.sortItems();
    flows.add(flow);
  } else if (cleanImages.isNotEmpty) {
    // Images that the column pass did not place (for example a picture that
    // sits above the first body line and fills a single column width) are
    // inserted into the closest column flow or appended as their own flow.
    final placed = <_WorkImage>{};
    for (final flow in flows) {
      for (final item in flow.items) {
        if (item is _WorkImage) placed.add(item);
      }
    }
    for (final image in cleanImages) {
      if (placed.contains(image)) continue;
      _Flow? target;
      var bestScore = double.infinity;
      for (final flow in flows) {
        final flowImages = flow.items.whereType<_WorkImage>().length;
        final flowLines = flow.items.whereType<_WorkLine>().toList();
        if (flowLines.isEmpty && flowImages > 0) continue;
        if (flowLines.isEmpty) continue;
        final flowLeft = flowLines.map((l) => l.left).reduce(math.min);
        final flowRight = flowLines.map((l) => l.right).reduce(math.max);
        final flowTop = flowLines.map((l) => l.top).reduce(math.min);
        final flowBottom = flowLines.map((l) => l.bottom).reduce(math.max);
        final horizontal = image.cx < flowLeft
            ? flowLeft - image.cx
            : image.cx > flowRight
                ? image.cx - flowRight
                : 0.0;
        final vertical = image.cy < flowTop
            ? flowTop - image.cy
            : image.cy > flowBottom
                ? image.cy - flowBottom
                : 0.0;
        final score = horizontal * 2 + vertical;
        if (score < bestScore) {
          bestScore = score;
          target = flow;
        }
      }
      if (target != null && bestScore <= safeWidth * 0.75) {
        target.add(image);
        target.sortItems();
      } else {
        final flow = _Flow(image.top)..add(image);
        flows.add(flow);
      }
    }
    flows.sort((a, b) => a.top.compareTo(b.top));
  }

  // Page-level spacing calibration from adjacent lines in reading order.
  final advances = <double>[];
  for (final flow in flows) {
    final flowLines = flow.items.whereType<_WorkLine>().toList()
      ..sort((a, b) => a.top.compareTo(b.top));
    for (var i = 1; i < flowLines.length; i++) {
      final delta = flowLines[i].top - flowLines[i - 1].top;
      if (delta > 0 && delta < medianLineHeight * 4) advances.add(delta);
    }
  }
  final medianAdvance = _median(
    advances,
    math.max(medianLineHeight * 1.25, medianFontHeight),
  );

  int? heuristicHeadingLevel(_WorkLine line) {
    final text = line.text;
    if (text.length > 120) return null;
    final ratio = fontHeightOf(line) / math.max(medianFontHeight, 1);
    if (ratio >= 1.55) return 1;
    if (ratio >= 1.26) return 2;
    return null;
  }

  AdaptiveBlockType typeOfLine(_WorkLine line, int? headingLevel) {
    if (headingLevel != null) return AdaptiveBlockType.heading;
    if (line.source.table) return AdaptiveBlockType.table;
    final semantic = line.source.semanticType;
    if (semantic == AdaptiveBlockType.table) return AdaptiveBlockType.table;
    if (semantic == AdaptiveBlockType.heading) return AdaptiveBlockType.heading;
    if (semantic == AdaptiveBlockType.caption) return AdaptiveBlockType.caption;
    if (semantic == AdaptiveBlockType.listItem) {
      return AdaptiveBlockType.listItem;
    }
    if (_listPrefix.hasMatch(line.text)) return AdaptiveBlockType.listItem;
    return AdaptiveBlockType.paragraph;
  }

  final blocks = <AdaptiveBlock>[];
  var blockSequence = 0;

  AdaptiveBlock makeBlock({
    required AdaptiveBlockType type,
    required List<_WorkLine> blockLines,
    int? headingLevel,
    AdaptiveFallbackKind fallback = AdaptiveFallbackKind.none,
    String? description,
    Rect? rectOverride,
  }) {
    final buffer = StringBuffer();
    final sourceLines = <AdaptiveSourceLine>[];
    String? previousText;
    for (final line in blockLines) {
      if (previousText != null) {
        // Write only the separator (a single space, or nothing after a
        // hyphenated line break); the line text itself is appended once
        // below so no fragments are ever duplicated.
        final joined = _joinLineText(previousText, line.text);
        final separatorEnd = joined.length - line.text.length;
        buffer.write(joined.substring(previousText.length, separatorEnd));
      }
      final start = buffer.length;
      buffer.write(line.text);
      final end = buffer.length;
      sourceLines.add(
        AdaptiveSourceLine(
          text: line.text,
          start: start,
          end: end,
          rect: line.source.rect,
        ),
      );
      previousText = line.text;
    }
    final text = buffer.toString();
    final union = blockLines.isEmpty
        ? (rectOverride ?? const Rect.fromLTRB(0, 0, 1, 1))
        : unionRects(blockLines.map((line) => line.source.rect));
    final confidences = blockLines
        .map((line) => line.source.confidence)
        .whereType<double>()
        .toList();
    final blockConfidence = confidences.isEmpty
        ? null
        : confidences.reduce((a, b) => a + b) / confidences.length;
    return AdaptiveBlock(
      id: 'p$pageNumber-b$blockSequence',
      pageNumber: pageNumber,
      type: type,
      text: text,
      charStart: 0,
      charEnd: 0,
      rtl: isMostlyRtl(text.isEmpty ? _sourceTextGuess(cleanLines) : text),
      pageSource: source,
      headingLevel: headingLevel,
      lines: List.unmodifiable(sourceLines),
      rect: union,
      fallback: fallback,
      description: description,
      ocrConfidence: blockConfidence,
    );
  }

  for (final flow in flows) {
    flow.sortItems();
    final flowLines = flow.items.whereType<_WorkLine>().toList();
    final flowMaxWidth = flowLines.isEmpty
        ? 1.0
        : flowLines.map((line) => line.width).reduce(math.max);

    var current = <_WorkLine>[];
    AdaptiveBlockType? currentType;
    int? currentHeading;

    void flush() {
      if (current.isEmpty) {
        current = <_WorkLine>[];
        currentType = null;
        currentHeading = null;
        return;
      }
      final type = currentType ?? AdaptiveBlockType.paragraph;
      blocks.add(makeBlock(
        type: type,
        blockLines: current,
        headingLevel: type == AdaptiveBlockType.heading ? currentHeading : null,
        fallback:
            type == AdaptiveBlockType.table ? AdaptiveFallbackKind.table : AdaptiveFallbackKind.none,
      ));
      blockSequence++;
      current = <_WorkLine>[];
      currentType = null;
      currentHeading = null;
    }

    for (final item in flow.items) {
      if (item is _WorkImage) {
        flush();
        blocks.add(makeBlock(
          type: item.source.fallback == AdaptiveFallbackKind.figure
              ? AdaptiveBlockType.image
              : AdaptiveBlockType.image,
          blockLines: const [],
          fallback: item.source.fallback,
          description: item.source.description,
          rectOverride: item.source.rect,
        ));
        blockSequence++;
        continue;
      }
      final line = item as _WorkLine;
      final headingLevel =
          line.source.headingLevel ?? heuristicHeadingLevel(line);
      final type = typeOfLine(line, headingLevel);

      if (current.isNotEmpty) {
        final previous = current.last;
        final previousType = currentType!;
        final topDelta = line.top - previous.top;
        final verticalGap = line.top - previous.bottom;
        final pivot = math.max(previous.height, line.height);
        final crossingMarginBand =
            (previous.bottom <= safeHeight * 0.115 &&
                line.top > safeHeight * 0.115) ||
            (previous.bottom < safeHeight * 0.885 &&
                line.top >= safeHeight * 0.885);
        var shouldBreak = false;
        if (type == AdaptiveBlockType.heading ||
            previousType == AdaptiveBlockType.heading) {
          final sameHeading = type == AdaptiveBlockType.heading &&
              previousType == AdaptiveBlockType.heading &&
              headingLevel == currentHeading;
          if (!sameHeading || topDelta > pivot * 1.55) shouldBreak = true;
        } else if (type != previousType) {
          shouldBreak = true;
        } else if (type == AdaptiveBlockType.listItem &&
            previousType == AdaptiveBlockType.listItem &&
            flowMaxWidth > 0 &&
            previous.width < flowMaxWidth * 0.90 &&
            _listPrefix.hasMatch(line.text.trimLeft())) {
          shouldBreak = true;
        } else if (crossingMarginBand &&
            verticalGap > math.max(previous.height, medianFontHeight) * 1.5) {
          shouldBreak = true;
        } else {
          final previousRtl = isMostlyRtl(previous.text);
          final lineRtl = isMostlyRtl(line.text);
          final trimmedLine = line.text.trim();
          final firstSpace = trimmedLine.indexOf(RegExp(r'\s'));
          final firstWordLen =
              firstSpace <= 0 ? trimmedLine.length : firstSpace;
          final estCharWidth =
              line.width / math.max(1, trimmedLine.length);
          final estFirstWordWidth = firstWordLen * estCharWidth;
          final remainingRoom = flowMaxWidth - previous.width;
          final isShortIntentionalBreak = flowMaxWidth > 0 &&
              previous.width < flowMaxWidth * 0.72 &&
              remainingRoom > estFirstWordWidth * 1.3 + pivot * 0.8;

          if (topDelta > pivot * 2.8 ||
              (topDelta > medianAdvance * 1.45 && topDelta > pivot * 1.72)) {
            shouldBreak = true;
          } else if (previousRtl != lineRtl &&
              (_endsSentence(previous.text) ||
                  previous.width < flowMaxWidth * 0.72)) {
            shouldBreak = true;
          } else if (isShortIntentionalBreak) {
            shouldBreak = true;
          } else if (previous.width < flowMaxWidth * 0.82 &&
              _endsSentence(previous.text) &&
              topDelta > medianAdvance * 1.15) {
            shouldBreak = true;
          }
        }
        if (shouldBreak) flush();
      }
      if (current.isEmpty) {
        currentType = type;
        currentHeading = type == AdaptiveBlockType.heading ? headingLevel : null;
      }
      current.add(line);
    }
    flush();
  }

  if (blocks.isEmpty) {
    if (cleanImages.isNotEmpty) {
      blocks.add(makeBlock(
        type: AdaptiveBlockType.image,
        blockLines: const [],
        fallback: cleanImages.first.source.fallback,
        description: cleanImages.first.source.description,
        rectOverride: cleanImages.first.source.rect,
      ));
    } else {
      return fallbackPage(AdaptiveFallbackKind.emptyPage, null);
    }
  }

  // Assign canonical page source ranges.
  var cursor = 0;
  final texts = <String>[];
  final sized = <AdaptiveBlock>[];
  for (final block in blocks) {
    if (block.text.isEmpty) {
      sized.add(block.copyWith(charStart: cursor, charEnd: cursor));
      continue;
    }
    if (texts.isNotEmpty) cursor += 1; // newline separator
    final start = cursor;
    final end = start + block.text.length;
    sized.add(block.copyWith(charStart: start, charEnd: end));
    texts.add(block.text);
    cursor = end;
  }
  final sourceText = texts.join('\n');
  final pageIsRtl = isMostlyRtl(sourceText);

  return AdaptivePageData(
    pageNumber: pageNumber,
    width: safeWidth,
    height: safeHeight,
    source: source,
    blocks: List.unmodifiable(sized),
    sourceText: sourceText,
    rtl: pageIsRtl,
  );
}

String _sourceTextGuess(List<_WorkLine> lines) {
  if (lines.isEmpty) return '';
  return lines.map((line) => line.text).join(' ');
}

class _ColumnEvent {
  _ColumnEvent.spanning(this.top, this.line, this.image)
      : spanning = true,
        column = -1;

  _ColumnEvent.column(this.top, this.line, this.image, this.column)
      : spanning = false;

  final double top;
  final _WorkLine? line;
  final _WorkImage? image;
  final bool spanning;
  final int column;
}

// -----------------------------------------------------------------------------
// PDF page extraction
// -----------------------------------------------------------------------------

typedef AdaptiveOcrCallback = Future<ParsedOcr?> Function(
  PdfPage page,
  bool Function()? isCancelled,
);

/// Extracts [AdaptivePageData] from real pdfrx pages. Scanned pages use the
/// app's existing bundled Tesseract OCR pipeline.
class AdaptiveExtractor {
  AdaptiveExtractor({
    AdaptiveOcrCallback? ocr,
    this.enableOcr = true,
  }) : _ocr = ocr ?? _defaultOcr;

  final AdaptiveOcrCallback _ocr;
  final bool enableOcr;

  static Future<ParsedOcr?> _defaultOcr(
    PdfPage page,
    bool Function()? isCancelled,
  ) =>
      extractPageOcr(
        page,
        shouldContinue: isCancelled == null ? null : () => !isCancelled(),
      );

  Future<AdaptivePageData> extractPage(
    PdfDocument document,
    int pageNumber, {
    bool Function()? isCancelled,
  }) async {
    if (pageNumber < 1 || pageNumber > document.pages.length) {
      throw AdaptiveExtractionException('Page $pageNumber out of range');
    }
    void checkCancelled() {
      if (isCancelled?.call() ?? false) {
        throw const AdaptiveExtractionCancelled();
      }
    }

    checkCancelled();
    final page = await document.pages[pageNumber - 1].ensureLoaded();
    checkCancelled();

    final width = page.width;
    final height = page.height;
    PdfPageRawText? raw;
    try {
      raw = await page.loadText();
    } catch (_) {
      raw = null;
    }
    checkCancelled();
    final rawText = raw?.fullText ?? '';
    final corruptLayer = isCorruptPdfTextLayer(rawText);
    final meaningful = corruptLayer
        ? 0
        : _meaningfulCharacter.allMatches(rawText).length;

    final aligned =
        (raw == null || corruptLayer) ? null : _alignedGlyphs(raw);

    // Pages with a usable text layer.
    if (meaningful >= 3 && aligned != null) {
      final extracted = await _extractTextLayer(
        page,
        pageNumber,
        raw!,
        aligned,
        isCancelled: checkCancelled,
      );
      if (extracted != null) return extracted;
    }

    // Short text or missing character geometry but some text still exists.
    if (meaningful >= 1 && aligned == null) {
      return _extractPlainFormattedText(
        page,
        pageNumber,
        rawText,
        isCancelled: checkCancelled,
      );
    }

    final images = await _safeLoadImages(page);
    checkCancelled();
    final largeImage = images.any((image) {
      if (image.width < 100 || image.height < 100) return false;
      try {
        final rect = image.bounds.toRect(page: page);
        final pageArea = width * height;
        return pageArea > 0 && (rect.width * rect.height) / pageArea >= 0.25;
      } catch (_) {
        return false;
      }
    });

    if (meaningful > 0 && !largeImage) {
      // A page with almost no letters and no scan image is still text (for
      // example a divider or table of digits); keep it verbatim.
      return _extractPlainFormattedText(
        page,
        pageNumber,
        rawText,
        isCancelled: checkCancelled,
      );
    }

    // Scanned page: reuse the existing OCR pipeline.
    if (enableOcr) {
      ParsedOcr? parsed;
      try {
        parsed = await _ocr(page, isCancelled);
      } catch (_) {
        parsed = null;
      }
      checkCancelled();
      if (parsed != null && parsed.lines.isNotEmpty) {
        final ocrLines = <AdaptiveGeometryLine>[];
        for (final line in parsed.lines) {
          final text = line.text.trim();
          if (text.isEmpty) continue;
          final rect = Rect.fromLTRB(
            line.bounds.left.clamp(0.0, 1.0),
            line.bounds.top.clamp(0.0, 1.0),
            line.bounds.right.clamp(0.0, 1.0),
            line.bounds.bottom.clamp(0.0, 1.0),
          );
          if (rect.width <= 0 || rect.height <= 0) continue;
          final wordConfidences = line.words
              .map((word) => word.confidence)
              .whereType<double>()
              .toList();
          final lineConfidence = wordConfidences.isEmpty
              ? null
              : wordConfidences.reduce((a, b) => a + b) /
                  wordConfidences.length;
          ocrLines.add(
            AdaptiveGeometryLine(
              text: text,
              rect: rect,
              fontHeight: rect.height * height * 0.72,
              confidence: lineConfidence,
            ),
          );
        }
        if (ocrLines.isNotEmpty) {
          return buildAdaptivePageFromGeometry(
            pageNumber: pageNumber,
            pageWidth: width,
            pageHeight: height,
            pageRtl: isMostlyRtl(ocrLines.map((line) => line.text).join(' ')),
            lines: ocrLines,
            source: AdaptivePageSource.ocr,
          );
        }
      }
    }

    return buildAdaptivePageFromGeometry(
      pageNumber: pageNumber,
      pageWidth: width,
      pageHeight: height,
      pageRtl: true,
      lines: const [],
      forcedFallback: largeImage || images.isNotEmpty
          ? AdaptiveFallbackKind.scannedPage
          : AdaptiveFallbackKind.emptyPage,
    );
  }

  Future<AdaptivePageData?> _extractTextLayer(
    PdfPage page,
    int pageNumber,
    PdfPageRawText raw,
    ({List<int> codes, List<PdfRect> rects}) aligned, {
    required void Function() isCancelled,
  }) async {
    final width = page.width;
    final height = page.height;
    if (width <= 0 || height <= 0) return null;

    final glyphs = <_DisplayGlyph>[];
    var missingGeometry = 0;
    var visibleGlyphs = 0;
    for (var i = 0; i < aligned.codes.length; i++) {
      final code = aligned.codes[i];
      if (code == 0x0A || code == 0x0D) continue;
      final isSpace = _isWhitespaceCode(code);
      if (!isSpace) visibleGlyphs++;
      Rect? display;
      try {
        final r = aligned.rects[i].toRect(page: page);
        if (r.left.isFinite &&
            r.top.isFinite &&
            r.right.isFinite &&
            r.bottom.isFinite) {
          display = Rect.fromLTRB(
            math.min(r.left, r.right),
            math.min(r.top, r.bottom),
            math.max(r.left, r.right),
            math.max(r.top, r.bottom),
          );
        }
      } catch (_) {
        display = null;
      }
      if (display == null || (display.width <= 0 && display.height <= 0)) {
        if (!isSpace) missingGeometry++;
        // Degenerate boxes still keep their text via a zero-size box.
        display ??= Rect.fromLTWH(0, 0, 0, 0);
      }
      glyphs.add(_DisplayGlyph(index: i, code: code, rect: display));
    }
    if (visibleGlyphs == 0) return null;
    if (glyphs.isNotEmpty && missingGeometry > math.max(2, visibleGlyphs ~/ 4)) {
      return null; // Caller falls back to formatted text extraction.
    }

    final geoLines = <AdaptiveGeometryLine>[];
    final lines = _groupGlyphsIntoDisplayLines(glyphs);
    for (final line in lines) {
      isCancelled();
      final ordered = _orderGlyphsByVisualPosition(line);
      if (ordered.isEmpty) continue;
      final visualText =
          String.fromCharCodes(ordered.map((glyph) => glyph.code).toList());
      final String text;
      if (containsRtlScript(visualText) ||
          visualText.contains(RegExp(r'[\u0590-\u08FF]'))) {
        text = normalizeVisualLineGlyphs([
          for (final glyph in ordered)
            (
              code: glyph.code,
              left: glyph.rect.left,
              top: glyph.rect.top,
              right: glyph.rect.right,
              bottom: glyph.rect.bottom,
            ),
        ]).trim();
      } else {
        text = _plainLtrLineText(ordered);
      }
      if (text.isEmpty) continue;

      Rect? bounds;
      final heights = <double>[];
      for (final glyph in ordered) {
        final r = glyph.rect;
        if (r.width <= 0 && r.height <= 0) continue;
        if (_isWhitespaceCode(glyph.code)) continue;
        bounds = bounds == null ? r : bounds.expandToInclude(r);
        if (!_isCombiningLike(glyph.code) && r.height > 0) {
          heights.add(r.height);
        }
      }
      if (bounds == null && ordered.isNotEmpty) {
        for (final glyph in ordered) {
          final r = glyph.rect;
          if (r.width <= 0 && r.height <= 0) continue;
          bounds = bounds == null ? r : bounds.expandToInclude(r);
        }
      }
      if (bounds == null) continue;
      final normalized = Rect.fromLTRB(
        (bounds.left / width).clamp(0.0, 1.0),
        (bounds.top / height).clamp(0.0, 1.0),
        (bounds.right / width).clamp(0.0, 1.0),
        (bounds.bottom / height).clamp(0.0, 1.0),
      );
      if (normalized.width <= 0 || normalized.height <= 0) continue;
      geoLines.add(AdaptiveGeometryLine(
        text: text,
        rect: normalized,
        fontHeight: _median(heights, bounds.height),
      ));
    }
    if (geoLines.isEmpty) return null;
    isCancelled();

    // Tagged-PDF semantics (headings, lists, tables, figures) annotate the
    // geometric lines; untagged text is never dropped because geometry stays
    // the source of truth for content.
    final annotations = await _loadStructAnnotations(page);
    final synthetic = _applyStructAnnotations(
      page,
      geoLines,
      annotations,
    );
    isCancelled();

    final images = await _loadFallbackImages(page, annotations);
    isCancelled();

    return buildAdaptivePageFromGeometry(
      pageNumber: pageNumber,
      pageWidth: width,
      pageHeight: height,
      pageRtl: isMostlyRtl(raw.fullText) || isMostlyRtl(
        geoLines.map((line) => line.text).join(' '),
      ),
      lines: [...geoLines, ...synthetic],
      images: images,
      source: AdaptivePageSource.text,
    );
  }

  Future<AdaptivePageData> _extractPlainFormattedText(
    PdfPage page,
    int pageNumber,
    String rawText, {
    required void Function() isCancelled,
  }) async {
    var text = rawText;
    try {
      final structured = await page.loadStructuredText(ensureLoaded: true);
      if (structured.fullText.trim().isNotEmpty) {
        text = structured.fullText;
      }
    } catch (_) {
      // Use raw text when formatted extraction is unavailable.
    }
    isCancelled();
    text = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n').trim();
    if (text.isEmpty) {
      return buildAdaptivePageFromGeometry(
        pageNumber: pageNumber,
        pageWidth: page.width,
        pageHeight: page.height,
        pageRtl: true,
        lines: const [],
        forcedFallback: AdaptiveFallbackKind.emptyPage,
      );
    }
    final rtl = containsRtlScript(text);
    if (rtl) text = repairExtractedPersianText(text).trim();
    final textLines = text
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
    if (textLines.isEmpty) {
      return buildAdaptivePageFromGeometry(
        pageNumber: pageNumber,
        pageWidth: page.width,
        pageHeight: page.height,
        pageRtl: rtl,
        lines: const [],
        forcedFallback: AdaptiveFallbackKind.emptyPage,
      );
    }
    final top = 0.06;
    final bottom = 0.94;
    final step = (bottom - top) / textLines.length;
    final geoLines = <AdaptiveGeometryLine>[];
    for (var i = 0; i < textLines.length; i++) {
      final lineTop = top + i * step;
      geoLines.add(AdaptiveGeometryLine(
        text: textLines[i],
        rect: Rect.fromLTRB(0.06, lineTop, 0.94, lineTop + step * 0.8),
        fontHeight: 11,
      ));
    }
    return buildAdaptivePageFromGeometry(
      pageNumber: pageNumber,
      pageWidth: page.width,
      pageHeight: page.height,
      pageRtl: rtl,
      lines: geoLines,
      source: AdaptivePageSource.text,
    );
  }

  static ({List<int> codes, List<PdfRect> rects})? _alignedGlyphs(
    PdfPageRawText raw,
  ) {
    final text = raw.fullText;
    final rects = raw.charRects;
    if (rects.length == text.length) {
      return (
        codes: [for (var i = 0; i < text.length; i++) text.codeUnitAt(i)],
        rects: rects,
      );
    }
    final runes = text.runes.toList(growable: false);
    if (rects.length == runes.length) {
      return (codes: runes, rects: rects);
    }
    return null;
  }

  Future<List<PdfPageImageObject>> _safeLoadImages(PdfPage page) async {
    try {
      return await page.loadImages();
    } catch (_) {
      return const [];
    }
  }

  Future<List<AdaptiveGeometryImage>> _loadFallbackImages(
    PdfPage page,
    List<_StructAnnotation> annotations,
  ) async {
    final width = page.width;
    final height = page.height;
    if (width <= 0 || height <= 0) return const [];
    final pageArea = width * height;
    final result = <AdaptiveGeometryImage>[];
    final alreadyFigure = annotations
        .where((annotation) =>
            annotation.isFigure &&
            annotation.rect.width > 0.03 &&
            annotation.rect.height > 0.02)
        .map((annotation) => annotation.rect)
        .toList();
    final raws = await _safeLoadImages(page);
    for (final image in raws) {
      if (image.width < 64 || image.height < 64) continue;
      Rect displayed;
      try {
        displayed = image.bounds.toRect(page: page);
      } catch (_) {
        continue;
      }
      final areaRatio = (displayed.width * displayed.height) / pageArea;
      // Decorative icons are skipped; full-page scans are handled by OCR and
      // text-layer pages stay text.
      if (areaRatio < 0.02 || areaRatio > 0.6) continue;
      if (displayed.width < 48 || displayed.height < 48) continue;
      final normalized = Rect.fromLTRB(
        (displayed.left / width).clamp(0.0, 1.0),
        (displayed.top / height).clamp(0.0, 1.0),
        (displayed.right / width).clamp(0.0, 1.0),
        (displayed.bottom / height).clamp(0.0, 1.0),
      );
      if (normalized.width <= 0.02 || normalized.height <= 0.02) continue;
      var duplicate = false;
      for (final figure in alreadyFigure) {
        final intersection = figure.intersect(normalized);
        if (intersection.width <= 0 || intersection.height <= 0) continue;
        final overlapArea = intersection.width * intersection.height;
        final smaller = math.min(
          figure.width * figure.height,
          normalized.width * normalized.height,
        );
        if (smaller > 0 && overlapArea / smaller > 0.55) {
          duplicate = true;
          break;
        }
      }
      if (duplicate) continue;
      result.add(AdaptiveGeometryImage(rect: normalized));
    }
    return result;
  }

  Future<List<_StructAnnotation>> _loadStructAnnotations(PdfPage page) async {
    PdfPageStructTree? tree;
    try {
      tree = await page.loadStructTree(detail: PdfStructDetail.textAndRects);
    } catch (_) {
      return const [];
    }
    if (tree == null) return const [];
    final annotations = <_StructAnnotation>[];
    final width = page.width;
    final height = page.height;
    if (width <= 0 || height <= 0) return const [];

    Rect? rectFromRuns(PdfStructElement element) {
      Rect? result;
      void collect(PdfStructNode node) {
        switch (node) {
          case PdfStructContent():
            final content = node.result;
            if (content is PdfStructResolved) {
              for (final run in content.runs) {
                final rects = run.rects;
                if (rects == null) continue;
                for (final rect in rects) {
                  if (rect.isEmpty) continue;
                  try {
                    final r = rect.toRect(page: page);
                    final normalized = Rect.fromLTRB(
                      (r.left / width).clamp(0.0, 1.0),
                      (r.top / height).clamp(0.0, 1.0),
                      (r.right / width).clamp(0.0, 1.0),
                      (r.bottom / height).clamp(0.0, 1.0),
                    );
                    if (normalized.width <= 0 || normalized.height <= 0) {
                      continue;
                    }
                    result = result == null
                        ? normalized
                        : result!.expandToInclude(normalized);
                  } catch (_) {
                    // Ignore malformed boxes.
                  }
                }
              }
            }
          case PdfStructElement():
            for (final child in node.children) {
              collect(child);
            }
        }
      }

      for (final child in element.children) {
        collect(child);
      }
      if (result != null) return result;
      try {
        final first = element.firstContentRect;
        if (first != null && first.isNotEmpty) {
          final r = first.toRect(page: page);
          final normalized = Rect.fromLTRB(
            (r.left / width).clamp(0.0, 1.0),
            (r.top / height).clamp(0.0, 1.0),
            (r.right / width).clamp(0.0, 1.0),
            (r.bottom / height).clamp(0.0, 1.0),
          );
          if (normalized.width > 0 && normalized.height > 0) {
            return normalized;
          }
        }
      } catch (_) {}
      return null;
    }

    bool hasResolvedText(PdfStructElement element) {
      var has = false;
      void walk(PdfStructNode node) {
        if (has) return;
        switch (node) {
          case PdfStructContent():
            final content = node.result;
            if (content is PdfStructResolved) {
              for (final run in content.runs) {
                if (run.text.trim().isNotEmpty) {
                  has = true;
                  return;
                }
              }
            }
          case PdfStructElement():
            for (final child in node.children) {
              walk(child);
            }
        }
      }

      for (final child in element.children) {
        walk(child);
      }
      return has;
    }

    void visit(
      PdfStructElement element, {
      AdaptiveBlockType? inheritedType,
      int? inheritedHeading,
      bool inTable = false,
    }) {
      final standard = element.standardType ?? element.type;
      var type = inheritedType;
      var heading = inheritedHeading;
      var table = inTable;
      var isFigure = false;

      final level = element.headingLevel;
      if (level != null) {
        type = AdaptiveBlockType.heading;
        heading = level;
      } else {
        switch (standard) {
          case 'Table':
          case 'TR':
          case 'TD':
          case 'TH':
          case 'THead':
          case 'TBody':
          case 'TFoot':
            type = AdaptiveBlockType.table;
            table = true;
          case 'L':
          case 'LI':
          case 'LBody':
          case 'Lbl':
            if (type != AdaptiveBlockType.heading &&
                type != AdaptiveBlockType.table) {
              type = AdaptiveBlockType.listItem;
            }
          case 'Caption':
            type = AdaptiveBlockType.caption;
          case 'Figure':
          case 'Formula':
          case 'Form':
            isFigure = true;
          case 'P':
          case 'Div':
          case 'Sect':
          case 'Document':
          case 'Part':
          case 'Art':
          case 'BlockQuote':
          case 'Span':
          case 'Quote':
          case 'Note':
          case 'Reference':
          case 'BibEntry':
          case 'Code':
          case 'Link':
          case 'Annot':
          case 'TOC':
          case 'TOCI':
          case 'Index':
          case 'NonStruct':
          case 'Private':
          case 'Ruby':
          case 'RB':
          case 'RT':
          case 'RP':
          case 'Warichu':
          case 'WT':
          case 'WP':
            // Containers inherit their semantic context.
            break;
          case 'H':
            type = AdaptiveBlockType.heading;
            heading ??= 2;
          default:
            break;
        }
      }

      final rect = rectFromRuns(element);
      final altText = (element.altText ?? '').trim();
      final actualText = (element.actualText ?? '').trim();
      if (rect != null &&
          (type != null || isFigure || table || altText.isNotEmpty)) {
        annotations.add(_StructAnnotation(
          rect: rect,
          type: type,
          headingLevel: heading,
          table: table,
          isFigure: isFigure,
          description: altText.isNotEmpty ? altText : null,
          actualText: actualText,
          hasResolvedText: hasResolvedText(element),
        ));
      } else if (isFigure && rect == null && (altText.isNotEmpty || actualText.isNotEmpty)) {
        // Figure without geometry: keep its description as a text fallback so
        // accessible text is never dropped.
        annotations.add(_StructAnnotation(
          rect: Rect.zero,
          type: AdaptiveBlockType.paragraph,
          headingLevel: null,
          table: false,
          isFigure: false,
          description: null,
          actualText: altText.isNotEmpty ? altText : actualText,
          hasResolvedText: false,
        ));
      }

      for (final child in element.children) {
        if (child is PdfStructElement) {
          visit(
            child,
            inheritedType: type,
            inheritedHeading: heading,
            inTable: table,
          );
        }
      }
    }

    for (final root in tree.roots) {
      visit(root);
    }
    return annotations;
  }

  List<AdaptiveGeometryLine> _applyStructAnnotations(
    PdfPage page,
    List<AdaptiveGeometryLine> lines,
    List<_StructAnnotation> annotations,
  ) {
    final width = page.width;
    final height = page.height;
    final usable = annotations
        .where((annotation) =>
            annotation.rect.width > 0 && annotation.rect.height > 0)
        .toList()
      ..sort((a, b) =>
          (b.rect.width * b.rect.height).compareTo(a.rect.width * a.rect.height));

    final result = List<AdaptiveGeometryLine>.of(lines);
    for (final annotation in usable) {
      final expanded = Rect.fromLTRB(
        annotation.rect.left - (3 / width),
        annotation.rect.top - (3 / height),
        annotation.rect.right + (3 / width),
        annotation.rect.bottom + (3 / height),
      );
      for (var i = 0; i < result.length; i++) {
        final line = result[i];
        final center = line.rect.center;
        if (!expanded.contains(center)) continue;
        if (annotation.isFigure) continue;
        if (annotation.headingLevel != null) {
          result[i] = AdaptiveGeometryLine(
            text: line.text,
            rect: line.rect,
            fontHeight: line.fontHeight,
            semanticType: AdaptiveBlockType.heading,
            headingLevel: annotation.headingLevel,
            table: line.table,
          );
        } else if (annotation.table) {
          result[i] = AdaptiveGeometryLine(
            text: line.text,
            rect: line.rect,
            fontHeight: line.fontHeight,
            semanticType: AdaptiveBlockType.table,
            headingLevel: line.headingLevel,
            table: true,
          );
        } else if (annotation.type != null) {
          result[i] = AdaptiveGeometryLine(
            text: line.text,
            rect: line.rect,
            fontHeight: line.fontHeight,
            semanticType: annotation.type,
            headingLevel: line.headingLevel,
            table: line.table,
          );
        }
      }
    }

    final synthetic = <AdaptiveGeometryLine>[];
    for (final annotation in annotations) {
      final actual = annotation.actualText;
      if (actual.isEmpty || annotation.hasResolvedText) continue;
      if (annotation.rect.width <= 0 || annotation.rect.height <= 0) continue;
      final text = actual.trim();
      if (text.isEmpty) continue;
      synthetic.add(AdaptiveGeometryLine(
        text: text,
        rect: annotation.rect,
        fontHeight: annotation.rect.height * height * 0.6,
        semanticType: annotation.headingLevel != null
            ? AdaptiveBlockType.heading
            : AdaptiveBlockType.paragraph,
        headingLevel: annotation.headingLevel,
      ));
    }
    return synthetic;
  }
}

// -----------------------------------------------------------------------------
// Glyph helpers
// -----------------------------------------------------------------------------

class _DisplayGlyph {
  const _DisplayGlyph({
    required this.index,
    required this.code,
    required this.rect,
  });

  final int index;
  final int code;
  final Rect rect;

  double get cy => (rect.top + rect.bottom) / 2;
  double get height => rect.height;
}

bool _isWhitespaceCode(int code) =>
    code == 0x20 ||
    code == 0x09 ||
    code == 0x0B ||
    code == 0x0C ||
    code == 0xA0 ||
    code == 0x2000 ||
    code == 0x2001 ||
    code == 0x2002 ||
    code == 0x2003 ||
    code == 0x2004 ||
    code == 0x2005 ||
    code == 0x2006 ||
    code == 0x2007 ||
    code == 0x2008 ||
    code == 0x2009 ||
    code == 0x200A ||
    code == 0x202F;

bool _isCombiningLike(int code) =>
    (code >= 0x064B && code <= 0x065F) ||
    code == 0x0670 ||
    (code >= 0x0610 && code <= 0x061A) ||
    (code >= 0x06D6 && code <= 0x06ED) ||
    code == 0x200C ||
    code == 0x200D;

List<List<_DisplayGlyph>> _groupGlyphsIntoDisplayLines(
  List<_DisplayGlyph> glyphs,
) {
  final content = <_DisplayGlyph>[
    for (final glyph in glyphs)
      if (!_isWhitespaceCode(glyph.code)) glyph,
  ];
  if (content.isEmpty) return const [];

  final pageHeights = <double>[
    for (final glyph in content)
      if (!_isCombiningLike(glyph.code) && glyph.rect.height > 0)
        glyph.rect.height,
  ];
  final medianHeight = _median(pageHeights, 8.0);

  final sorted = List<_DisplayGlyph>.of(content)
    ..sort((a, b) {
      final byY = a.cy.compareTo(b.cy);
      return byY != 0 ? byY : a.rect.left.compareTo(b.rect.left);
    });
  final lines = <List<_DisplayGlyph>>[];
  var sumCy = 0.0;
  var sumHeight = 0.0;
  for (final glyph in sorted) {
    if (lines.isNotEmpty) {
      final current = lines.last;
      final lineCy = sumCy / current.length;
      final lineHeight = sumHeight / current.length;
      final tolerance =
          0.55 * math.max(math.max(glyph.height, lineHeight), 8.0);
      if ((glyph.cy - lineCy).abs() <= tolerance) {
        current.add(glyph);
        sumCy += glyph.cy;
        sumHeight += glyph.height;
        continue;
      }
    }
    lines.add([glyph]);
    sumCy = glyph.cy;
    sumHeight = glyph.height;
  }

  bool isTinyLine(List<_DisplayGlyph> line) => line.every(
    (glyph) =>
        _isCombiningLike(glyph.code) ||
        glyph.rect.height <= 0 ||
        glyph.rect.height < 0.55 * medianHeight,
  );

  final normalIndexes = <int>[
    for (var i = 0; i < lines.length; i++)
      if (!isTinyLine(lines[i])) i,
  ];
  if (normalIndexes.isNotEmpty) {
    final merged = <List<_DisplayGlyph>>[
      for (final index in normalIndexes) lines[index],
    ];
    final extras = <List<_DisplayGlyph>>[];
    final maxGap = 1.4 * medianHeight;
    for (var i = 0; i < lines.length; i++) {
      if (normalIndexes.contains(i)) continue;
      final line = lines[i];
      var top = double.infinity;
      var bottom = -double.infinity;
      for (final glyph in line) {
        top = math.min(top, glyph.rect.top);
        bottom = math.max(bottom, glyph.rect.bottom);
      }
      var best = -1;
      var bestGap = double.infinity;
      for (var n = 0; n < merged.length; n++) {
        var targetTop = double.infinity;
        var targetBottom = -double.infinity;
        for (final glyph in merged[n]) {
          targetTop = math.min(targetTop, glyph.rect.top);
          targetBottom = math.max(targetBottom, glyph.rect.bottom);
        }
        final gap = bottom < targetTop
            ? targetTop - bottom
            : (top > targetBottom ? top - targetBottom : 0.0);
        if (gap < bestGap) {
          bestGap = gap;
          best = n;
        }
      }
      if (best >= 0 && bestGap <= maxGap) {
        merged[best].addAll(line);
      } else {
        extras.add(line);
      }
    }
    lines
      ..clear()
      ..addAll(merged)
      ..addAll(extras);
  }

  double averageCy(List<_DisplayGlyph> line) {
    var sum = 0.0;
    for (final glyph in line) {
      sum += glyph.cy;
    }
    return line.isEmpty ? 0 : sum / line.length;
  }

  lines.sort((a, b) => averageCy(a).compareTo(averageCy(b)));
  return lines;
}

/// Orders a display line's glyphs left to right and restores word separators
/// from glyph geometry.
///
/// PDFium reports whitespace boxes as zero-width points at the pen position;
/// in RTL text those points fall inside neighbouring glyph ink boxes and would
/// be sorted into the middle of a word (or dropped as phantom spaces). The
/// actual word gap is still visible between the ink boxes, so spaces are
/// rebuilt from the distance between adjacent glyph clusters. Combining marks
/// are attached to their nearest base before gaps are measured so a mark
/// cannot split a word.
List<_DisplayGlyph> _orderGlyphsByVisualPosition(
  List<_DisplayGlyph> line,
) {
  final content = <_DisplayGlyph>[];
  for (final glyph in line) {
    if (_isWhitespaceCode(glyph.code)) continue;
    content.add(glyph);
  }
  if (content.isEmpty) return const [];

  double cx(_DisplayGlyph glyph) => (glyph.rect.left + glyph.rect.right) / 2;
  double cy(_DisplayGlyph glyph) => (glyph.rect.top + glyph.rect.bottom) / 2;

  final bases = <_DisplayGlyph>[];
  final marks = <_DisplayGlyph>[];
  for (final glyph in content) {
    if (_isCombiningLike(glyph.code)) {
      marks.add(glyph);
    } else {
      bases.add(glyph);
    }
  }
  if (bases.isEmpty) {
    return List<_DisplayGlyph>.of(content)
      ..sort((a, b) {
        final byX = cx(a).compareTo(cx(b));
        return byX != 0 ? byX : a.index.compareTo(b.index);
      });
  }

  final bounds = <Rect>[for (final base in bases) base.rect];
  final attached = <List<_DisplayGlyph>>[
    for (var i = 0; i < bases.length; i++) <_DisplayGlyph>[],
  ];
  for (final mark in marks) {
    var best = 0;
    var bestScore = double.infinity;
    final markCx = cx(mark);
    final markCy = cy(mark);
    for (var i = 0; i < bases.length; i++) {
      final base = bases[i];
      final dx = (markCx - cx(base)).abs();
      final dy = (markCy - cy(base)).abs();
      final score = dx + 0.25 * dy;
      if (score < bestScore) {
        bestScore = score;
        best = i;
      }
    }
    attached[best].add(mark);
    bounds[best] = bounds[best].expandToInclude(mark.rect);
  }

  final order = List<int>.generate(bases.length, (i) => i)
    ..sort((a, b) {
      final byX = cx(bases[a]).compareTo(cx(bases[b]));
      return byX != 0 ? byX : bases[a].index.compareTo(bases[b].index);
    });

  final heights = <double>[];
  for (final base in bases) {
    if (base.rect.height > 0) heights.add(base.rect.height);
  }
  final medianHeight = _median(heights, 10);
  final spaceThreshold = math.max(0.8, 0.36 * medianHeight);

  final ordered = <_DisplayGlyph>[];
  for (var i = 0; i < order.length; i++) {
    final index = order[i];
    ordered.add(bases[index]);
    final localMarks = attached[index]
      ..sort((a, b) {
        final byX = cx(a).compareTo(cx(b));
        return byX != 0 ? byX : a.index.compareTo(b.index);
      });
    ordered.addAll(localMarks);
    if (i + 1 < order.length) {
      final nextIndex = order[i + 1];
      final gap = bounds[nextIndex].left - bounds[index].right;
      if (gap > spaceThreshold) {
        final top = math.min(bounds[index].top, bounds[nextIndex].top);
        final bottom = math.max(bounds[index].bottom, bounds[nextIndex].bottom);
        ordered.add(
          _DisplayGlyph(
            index: 0x7FFFFFFF - i,
            code: 0x20,
            rect: Rect.fromLTRB(
              bounds[index].right,
              top,
              bounds[nextIndex].left,
              bottom,
            ),
          ),
        );
      }
    }
  }
  return ordered;
}

String _plainLtrLineText(List<_DisplayGlyph> ordered) {
  final buffer = StringBuffer();
  for (final glyph in ordered) {
    final code = glyph.code;
    if (code < 0x20 || code == 0x7F || code == 0xFEFF) continue;
    if (code >= 0xE000 && code <= 0xF8FF) continue;
    buffer.writeCharCode(code);
  }
  return buffer.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
}

class _StructAnnotation {
  const _StructAnnotation({
    required this.rect,
    required this.type,
    required this.headingLevel,
    required this.table,
    required this.isFigure,
    required this.description,
    required this.actualText,
    required this.hasResolvedText,
  });

  final Rect rect;
  final AdaptiveBlockType? type;
  final int? headingLevel;
  final bool table;
  final bool isFigure;
  final String? description;
  final String actualText;
  final bool hasResolvedText;
}
