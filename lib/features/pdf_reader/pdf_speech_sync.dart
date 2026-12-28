import 'dart:ui' show Rect;

import '../../core/utils/persian_text.dart';
import '../../core/utils/text_chunker.dart';
import 'adaptive_reading/adaptive_document.dart';
import 'pdf_highlights.dart';

/// Maps a normalized character range `[start, end)` in a page's spoken text to
/// normalized `0..1` top-left display coordinates on that original PDF page.
class PdfSpokenSpan {
  const PdfSpokenSpan({
    required this.start,
    required this.end,
    required this.rect,
  });

  final int start;
  final int end;
  final Rect rect;

  bool intersects(int rangeStart, int rangeEnd) =>
      end > rangeStart && start < rangeEnd;
}

/// Spoken text for a single PDF page together with normalized coordinates for
/// synchronous highlighting while audio is playing.
class PdfSpokenPageMap {
  const PdfSpokenPageMap({
    required this.pageNumber,
    required this.text,
    required this.source,
    required this.lineSpans,
    this.wordSpans = const [],
  });

  final int pageNumber;
  final String text;
  final AdaptivePageSource source;
  final List<PdfSpokenSpan> lineSpans;
  final List<PdfSpokenSpan> wordSpans;

  bool get isEmpty => text.trim().isEmpty;

  /// Returns normalized `0..1` rects for the active spoken [chunk] (sentence /
  /// clause boundary).
  List<Rect> rectsForChunk(TtsChunk? chunk) {
    if (chunk == null) return const [];
    return _rectsForRange(lineSpans, chunk.start, chunk.end);
  }

  /// Returns normalized `0..1` rects for an active word range when the speech
  /// engine provides word offsets (falls back cleanly to enclosing line).
  List<Rect> rectsForWordRange(int? wordStart, int? wordEnd) {
    if (wordStart == null || wordEnd == null || wordEnd <= wordStart) {
      return const [];
    }
    final wordRects = _rectsForRange(wordSpans, wordStart, wordEnd);
    if (wordRects.isNotEmpty) return wordRects;
    return const [];
  }

  static List<Rect> _rectsForRange(
    List<PdfSpokenSpan> spans,
    int rangeStart,
    int rangeEnd,
  ) {
    if (spans.isEmpty || rangeEnd <= rangeStart) return const [];
    final result = <Rect>[];
    for (final span in spans) {
      if (span.start >= rangeEnd) break;
      if (span.intersects(rangeStart, rangeEnd)) {
        result.add(span.rect);
      }
    }
    return result;
  }
}

/// Builds a [PdfSpokenPageMap] from extracted [AdaptivePageData] so spoken
/// offsets match [chunkText] and [normalizeForSpeech] identically without
/// character drift.
PdfSpokenPageMap buildSpokenPageFromAdaptive(AdaptivePageData page) {
  final buffer = StringBuffer();
  final lineSpans = <PdfSpokenSpan>[];

  for (final block in page.blocks) {
    if (block.text.trim().isEmpty) continue;
    final hasLines = block.lines.isNotEmpty;

    if (!hasLines) {
      final cleanBlock = normalizeForSpeech(block.text);
      if (cleanBlock.isEmpty) continue;
      if (buffer.isNotEmpty) buffer.write('\n');
      final start = buffer.length;
      buffer.write(cleanBlock);
      final end = buffer.length;
      final rect = block.rect;
      if (rect != null && rect.width > 0 && rect.height > 0) {
        lineSpans.add(PdfSpokenSpan(start: start, end: end, rect: rect));
      }
      continue;
    }

    var blockStarted = false;
    for (final line in block.lines) {
      final cleanLine = normalizeForSpeech(line.text);
      if (cleanLine.isEmpty) continue;
      if (!blockStarted) {
        if (buffer.isNotEmpty) buffer.write('\n');
        blockStarted = true;
      } else {
        buffer.write(' ');
      }
      final start = buffer.length;
      buffer.write(cleanLine);
      final end = buffer.length;
      if (line.rect.width > 0 && line.rect.height > 0) {
        lineSpans.add(PdfSpokenSpan(start: start, end: end, rect: line.rect));
      }
    }
  }

  return PdfSpokenPageMap(
    pageNumber: page.pageNumber,
    text: buffer.toString(),
    source: page.source,
    lineSpans: List.unmodifiable(lineSpans),
  );
}

/// Builds a [PdfSpokenPageMap] directly from [ParsedOcr] on a scanned PDF page,
/// preserving both line-level and exact word-level coordinates.
PdfSpokenPageMap buildSpokenPageFromOcr(int pageNumber, ParsedOcr parsed) {
  final buffer = StringBuffer();
  final lineSpans = <PdfSpokenSpan>[];
  final wordSpans = <PdfSpokenSpan>[];

  for (final line in parsed.lines) {
    var lineStart = -1;

    for (final word in line.words) {
      final cleanWord = normalizeForSpeech(word.text);
      if (cleanWord.isEmpty) continue;
      if (lineStart < 0) {
        if (buffer.isNotEmpty) buffer.write('\n');
        lineStart = buffer.length;
      } else {
        buffer.write(' ');
      }
      final wStart = buffer.length;
      buffer.write(cleanWord);
      final wEnd = buffer.length;
      if (word.bounds.width > 0 && word.bounds.height > 0) {
        wordSpans.add(
          PdfSpokenSpan(start: wStart, end: wEnd, rect: word.bounds),
        );
      }
    }

    if (lineStart >= 0 && line.bounds.width > 0 && line.bounds.height > 0) {
      lineSpans.add(
        PdfSpokenSpan(start: lineStart, end: buffer.length, rect: line.bounds),
      );
    }
  }

  return PdfSpokenPageMap(
    pageNumber: pageNumber,
    text: buffer.toString(),
    source: AdaptivePageSource.ocr,
    lineSpans: List.unmodifiable(lineSpans),
    wordSpans: List.unmodifiable(wordSpans),
  );
}
