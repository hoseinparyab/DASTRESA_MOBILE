import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Semantic kind of a block in the adaptive document model.
enum AdaptiveBlockType {
  paragraph,
  heading,
  listItem,
  caption,
  table,
  image,
  fallback,
}

/// Extra accessible context for blocks that cannot be reconstructed as plain
/// flowing text. The original page stays one tap away in the reader.
enum AdaptiveFallbackKind {
  none,
  image,
  figure,
  table,
  scannedPage,
  emptyPage,
  failedPage,
}

/// Where the text of a page came from.
enum AdaptivePageSource { text, ocr, fallback }

/// A source line inside a block. Offsets are relative to the block text and
/// [rect] is in normalized 0..1 display coordinates on the original page.
class AdaptiveSourceLine {
  const AdaptiveSourceLine({
    required this.text,
    required this.start,
    required this.end,
    required this.rect,
  });

  final String text;
  final int start;
  final int end;
  final Rect rect;

  Map<String, dynamic> toJson() => {
        'text': text,
        'start': start,
        'end': end,
        'rect': [rect.left, rect.top, rect.right, rect.bottom],
      };

  static AdaptiveSourceLine? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final text = raw['text'];
    final start = raw['start'];
    final end = raw['end'];
    final box = raw['rect'];
    if (text is! String || start is! int || end is! int || box is! List) {
      return null;
    }
    if (box.length < 4 || box.take(4).any((value) => value is! num)) {
      return null;
    }
    return AdaptiveSourceLine(
      text: text,
      start: start,
      end: end,
      rect: Rect.fromLTRB(
        (box[0] as num).toDouble(),
        (box[1] as num).toDouble(),
        (box[2] as num).toDouble(),
        (box[3] as num).toDouble(),
      ),
    );
  }
}

/// An independent, reflow-friendly block extracted from an original PDF page.
///
/// [charStart] and [charEnd] address the page's [AdaptivePageData.sourceText]
/// so reading positions, highlights, notes and bookmarks never depend on the
/// paginated layout.
class AdaptiveBlock {
  const AdaptiveBlock({
    required this.id,
    required this.pageNumber,
    required this.type,
    required this.text,
    required this.charStart,
    required this.charEnd,
    required this.rtl,
    required this.pageSource,
    this.headingLevel,
    this.lines = const [],
    this.rect,
    this.fallback = AdaptiveFallbackKind.none,
    this.description,
    this.ocrConfidence,
  });

  final String id;
  final int pageNumber;
  final AdaptiveBlockType type;

  /// Verbatim extracted text. Empty only for image/page fallback blocks.
  final String text;

  /// Offsets into [AdaptivePageData.sourceText] of the page.
  final int charStart;
  final int charEnd;
  final bool rtl;
  final AdaptivePageSource pageSource;
  final int? headingLevel;
  final List<AdaptiveSourceLine> lines;

  /// Union of [lines] in normalized 0..1 display coordinates.
  final Rect? rect;
  final AdaptiveFallbackKind fallback;

  /// Accessible description for figure/image fallbacks when the PDF supplies
  /// one (alt text or a figure label).
  final String? description;

  /// Mean word confidence (0..1) reported by Tesseract when [pageSource] is
  /// [AdaptivePageSource.ocr]; null for pages with a digital text layer.
  final double? ocrConfidence;

  /// True for cards that stand in for an image or a whole unrecoverable page.
  bool get isVisualFallback =>
      text.isEmpty &&
      fallback != AdaptiveFallbackKind.none &&
      type != AdaptiveBlockType.table;

  bool get isTable =>
      type == AdaptiveBlockType.table &&
      fallback == AdaptiveFallbackKind.table &&
      text.isNotEmpty;

  bool get isEmpty => text.isEmpty;

  AdaptiveBlock copyWith({
    int? charStart,
    int? charEnd,
  }) =>
      AdaptiveBlock(
        id: id,
        pageNumber: pageNumber,
        type: type,
        text: text,
        charStart: charStart ?? this.charStart,
        charEnd: charEnd ?? this.charEnd,
        rtl: rtl,
        pageSource: pageSource,
        headingLevel: headingLevel,
        lines: lines,
        rect: rect,
        fallback: fallback,
        description: description,
        ocrConfidence: ocrConfidence,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'pageNumber': pageNumber,
        'type': type.name,
        'text': text,
        'charStart': charStart,
        'charEnd': charEnd,
        'rtl': rtl,
        'pageSource': pageSource.name,
        if (headingLevel != null) 'headingLevel': headingLevel,
        if (rect != null) 'rect': [rect!.left, rect!.top, rect!.right, rect!.bottom],
        'lines': [for (final line in lines) line.toJson()],
        if (fallback != AdaptiveFallbackKind.none) 'fallback': fallback.name,
        if (description != null) 'description': description,
        if (ocrConfidence != null) 'ocrConfidence': ocrConfidence,
      };

  static AdaptiveBlock? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final pageNumber = raw['pageNumber'];
    final typeName = raw['type'];
    final text = raw['text'];
    final charStart = raw['charStart'];
    final charEnd = raw['charEnd'];
    final rtl = raw['rtl'];
    if (id is! String ||
        pageNumber is! int ||
        typeName is! String ||
        text is! String ||
        charStart is! int ||
        charEnd is! int ||
        rtl is! bool) {
      return null;
    }
    T? byName<T extends Enum>(List<T> values, Object? name) {
      for (final value in values) {
        if (value.name == name) return value;
      }
      return null;
    }

    final lines = <AdaptiveSourceLine>[];
    final rawLines = raw['lines'];
    if (rawLines is List) {
      for (final line in rawLines) {
        final parsed = AdaptiveSourceLine.fromJson(line);
        if (parsed != null) lines.add(parsed);
      }
    }
    Rect? rect;
    final rawRect = raw['rect'];
    if (rawRect is List &&
        rawRect.length >= 4 &&
        rawRect.take(4).every((value) => value is num)) {
      rect = Rect.fromLTRB(
        (rawRect[0] as num).toDouble(),
        (rawRect[1] as num).toDouble(),
        (rawRect[2] as num).toDouble(),
        (rawRect[3] as num).toDouble(),
      );
    }
    return AdaptiveBlock(
      id: id,
      pageNumber: pageNumber,
      type: byName(AdaptiveBlockType.values, typeName) ??
          AdaptiveBlockType.paragraph,
      text: text,
      charStart: charStart,
      charEnd: charEnd,
      rtl: rtl,
      pageSource: byName(AdaptivePageSource.values, raw['pageSource']) ??
          AdaptivePageSource.text,
      headingLevel: raw['headingLevel'] is int ? raw['headingLevel'] as int : null,
      lines: List.unmodifiable(lines),
      rect: rect,
      fallback: byName(AdaptiveFallbackKind.values, raw['fallback']) ??
          AdaptiveFallbackKind.none,
      description: raw['description'] is String
          ? raw['description'] as String
          : null,
      ocrConfidence: raw['ocrConfidence'] is num
          ? (raw['ocrConfidence'] as num).toDouble().clamp(0.0, 1.0).toDouble()
          : null,
    );
  }
}

/// Extraction result for a single original PDF page.
class AdaptivePageData {
  const AdaptivePageData({
    required this.pageNumber,
    required this.width,
    required this.height,
    required this.source,
    required this.blocks,
    required this.sourceText,
    required this.rtl,
  });

  final int pageNumber;

  /// Displayed page size in PDF points (after page rotation).
  final double width;
  final double height;
  final AdaptivePageSource source;
  final List<AdaptiveBlock> blocks;

  /// Canonical text of the page in reading order: every block's verbatim text
  /// joined with a newline. Source ranges in the app address this string.
  final String sourceText;
  final bool rtl;

  bool get hasText => blocks.any((block) => block.text.isNotEmpty);

  /// Mean Tesseract word confidence (`0..1`) across OCR blocks on this page,
  /// optionally excluding hidden blocks (such as running headers/footers), or
  /// `null` when extracted from a native PDF text layer.
  double? averageOcrConfidence({Set<String> excludeBlockIds = const {}}) {
    final values = blocks
        .where((block) => !excludeBlockIds.contains(block.id))
        .map((block) => block.ocrConfidence)
        .whereType<double>()
        .toList();
    if (values.isEmpty) return null;
    return values.reduce((a, b) => a + b) / values.length;
  }
}

/// Resolves a selection or highlight created on the fixed PDF page back into
/// canonical `[start, end)` offsets inside [page.sourceText], so highlights
/// stay word-accurate across reflows.
({int start, int end})? resolveAdaptiveRangeForHighlight(
  AdaptivePageData page,
  String text,
  List<Rect> rects,
) {
  final needle = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (needle.isEmpty || page.sourceText.isEmpty) return null;

  for (final block in page.blocks) {
    if (block.text.isEmpty || block.rect == null) continue;
    final overlaps = rects.isEmpty ||
        rects.any((rect) => rect.overlaps(block.rect!));
    if (!overlaps) continue;
    final idx = block.text.indexOf(needle);
    if (idx >= 0) {
      return (start: block.charStart + idx, end: block.charStart + idx + needle.length);
    }
    final rawTrimmed = text.trim();
    if (rawTrimmed.isNotEmpty) {
      final rawIdx = block.text.indexOf(rawTrimmed);
      if (rawIdx >= 0) {
        return (
          start: block.charStart + rawIdx,
          end: block.charStart + rawIdx + rawTrimmed.length,
        );
      }
    }
  }

  final globalIdx = page.sourceText.indexOf(needle);
  if (globalIdx >= 0) {
    return (start: globalIdx, end: globalIdx + needle.length);
  }
  return null;
}

/// A position in the adaptive document expressed against original page text.
class AdaptiveAnchor {
  const AdaptiveAnchor({
    required this.blockId,
    required this.blockOffset,
    required this.sourcePage,
    required this.sourceStart,
    required this.sourceEnd,
    required this.quote,
  });

  final String blockId;

  /// Offset inside the block text (0 when the block starts here).
  final int blockOffset;

  /// 1-based original PDF page number.
  final int sourcePage;

  /// Range in that page's [AdaptivePageData.sourceText].
  final int sourceStart;
  final int sourceEnd;

  /// Short excerpt used for accessibility labels and bookmark lists.
  final String quote;

  AdaptiveAnchor copyWith({int? blockOffset, int? sourceStart, int? sourceEnd, String? quote}) =>
      AdaptiveAnchor(
        blockId: blockId,
        blockOffset: blockOffset ?? this.blockOffset,
        sourcePage: sourcePage,
        sourceStart: sourceStart ?? this.sourceStart,
        sourceEnd: sourceEnd ?? this.sourceEnd,
        quote: quote ?? this.quote,
      );

  Map<String, dynamic> toJson() => {
        'blockId': blockId,
        'blockOffset': blockOffset,
        'sourcePage': sourcePage,
        'sourceStart': sourceStart,
        'sourceEnd': sourceEnd,
        'quote': quote,
      };

  static AdaptiveAnchor? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final blockId = raw['blockId'];
    final blockOffset = raw['blockOffset'];
    final sourcePage = raw['sourcePage'];
    final sourceStart = raw['sourceStart'];
    final sourceEnd = raw['sourceEnd'];
    final quote = raw['quote'];
    if (blockId is! String ||
        blockId.isEmpty ||
        blockOffset is! int ||
        sourcePage is! int ||
        sourcePage < 1 ||
        sourceStart is! int ||
        sourceEnd is! int) {
      return null;
    }
    return AdaptiveAnchor(
      blockId: blockId,
      blockOffset: blockOffset < 0 ? 0 : blockOffset,
      sourcePage: sourcePage,
      sourceStart: sourceStart < 0 ? 0 : sourceStart,
      sourceEnd: sourceEnd < sourceStart ? sourceStart : sourceEnd,
      quote: quote is String ? quote : '',
    );
  }
}

/// A text selection inside an adaptive block, already mapped to source ranges
/// and normalized rectangles on the original PDF page.
class AdaptiveTextSelection {
  const AdaptiveTextSelection({
    required this.blockId,
    required this.sourcePage,
    required this.blockStart,
    required this.blockEnd,
    required this.pageStart,
    required this.pageEnd,
    required this.text,
    required this.rects,
  });

  final String blockId;
  final int sourcePage;
  final int blockStart;
  final int blockEnd;
  final int pageStart;
  final int pageEnd;
  final String text;
  final List<Rect> rects;
}

enum AdaptiveAnnotationKind { bookmark, note }

/// A bookmark or note anchored to original page text rather than to a
/// reflowed page number.
class AdaptiveAnnotation {
  const AdaptiveAnnotation({
    required this.id,
    required this.kind,
    required this.anchor,
    required this.createdAt,
    this.note = '',
  });

  final String id;
  final AdaptiveAnnotationKind kind;
  final AdaptiveAnchor anchor;
  final DateTime createdAt;
  final String note;

  AdaptiveAnnotation copyWith({String? note, AdaptiveAnchor? anchor}) =>
      AdaptiveAnnotation(
        id: id,
        kind: kind,
        anchor: anchor ?? this.anchor,
        createdAt: createdAt,
        note: note ?? this.note,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind.name,
        'anchor': anchor.toJson(),
        'createdAt': createdAt.toIso8601String(),
        if (note.isNotEmpty) 'note': note,
      };

  static AdaptiveAnnotation? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final kind = raw['kind'];
    final anchor = AdaptiveAnchor.fromJson(raw['anchor']);
    if (id is! String || id.isEmpty || kind is! String || anchor == null) {
      return null;
    }
    AdaptiveAnnotationKind? parsedKind;
    for (final value in AdaptiveAnnotationKind.values) {
      if (value.name == kind) {
        parsedKind = value;
        break;
      }
    }
    if (parsedKind == null) return null;
    return AdaptiveAnnotation(
      id: id,
      kind: parsedKind,
      anchor: anchor,
      createdAt: DateTime.tryParse(raw['createdAt'] as String? ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
      note: raw['note'] is String ? raw['note'] as String : '',
    );
  }
}

/// Union rectangle of a set of normalized rectangles.
Rect unionRects(Iterable<Rect> rects) {
  var left = double.infinity;
  var top = double.infinity;
  var right = double.negativeInfinity;
  var bottom = double.negativeInfinity;
  for (final rect in rects) {
    if (rect.left < left) left = rect.left;
    if (rect.top < top) top = rect.top;
    if (rect.right > right) right = rect.right;
    if (rect.bottom > bottom) bottom = rect.bottom;
  }
  if (!left.isFinite) return Rect.zero;
  return Rect.fromLTRB(left, top, right, bottom);
}

/// Builds a short human-readable excerpt for labels and bookmarks.
String excerptForText(String text, {int maxCharacters = 64}) {
  final collapsed = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (collapsed.length <= maxCharacters) return collapsed;
  return '${collapsed.substring(0, maxCharacters).trimRight()}…';
}

AdaptiveAnchor anchorForBlock(AdaptiveBlock block, {int blockOffset = 0}) {
  final offset = blockOffset.clamp(0, block.text.length);
  return AdaptiveAnchor(
    blockId: block.id,
    blockOffset: offset,
    sourcePage: block.pageNumber,
    sourceStart: (block.charStart + offset).clamp(block.charStart, block.charEnd),
    sourceEnd: block.charEnd,
    quote: excerptForText(offset == 0 ? block.text : block.text.substring(offset)),
  );
}

/// One normalized rectangle per source line intersecting the block range.
List<Rect> adaptiveRectsForBlockRange(
  AdaptiveBlock block,
  int localStart,
  int localEnd,
) {
  final start = localStart.clamp(0, block.text.length);
  final end = localEnd.clamp(start, block.text.length);
  final rects = <Rect>[];
  for (final line in block.lines) {
    if (line.end > start && line.start < end) {
      // Ignore separator-only lines.
      if (line.text.trim().isEmpty) continue;
      rects.add(line.rect);
    }
  }
  if (rects.isEmpty) {
    final rect = block.rect;
    if (rect != null && rect.width > 0 && rect.height > 0) rects.add(rect);
  }
  return rects;
}

int _annotationSequence = 0;

String createAdaptiveAnnotationId(AdaptiveAnnotationKind kind) {
  _annotationSequence++;
  final stamp = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
  return '${kind == AdaptiveAnnotationKind.bookmark ? 'bm' : 'nt'}-$stamp-'
      '${_annotationSequence.toRadixString(36)}';
}

/// Persists the last adaptive reading position per document, keyed by content
/// id and original text range (never by reflowed page number).
class AdaptivePositionStore {
  static const String keyPrefix = 'dastresa.adaptivePosition.v1.';

  static String storageKey(String documentId) => '$keyPrefix$documentId';

  static Future<AdaptiveAnchor?> load(
    String documentId, {
    SharedPreferences? prefs,
  }) async {
    final store = prefs ?? await SharedPreferences.getInstance();
    final raw = store.getString(storageKey(documentId));
    if (raw == null || raw.isEmpty) return null;
    try {
      return AdaptiveAnchor.fromJson(jsonDecode(raw));
    } catch (_) {
      return null;
    }
  }

  static Future<void> save(
    String documentId,
    AdaptiveAnchor anchor, {
    SharedPreferences? prefs,
  }) async {
    final store = prefs ?? await SharedPreferences.getInstance();
    await store.setString(storageKey(documentId), jsonEncode(anchor.toJson()));
  }

  static Future<void> clear(
    String documentId, {
    SharedPreferences? prefs,
  }) async {
    final store = prefs ?? await SharedPreferences.getInstance();
    await store.remove(storageKey(documentId));
  }
}

/// Persists bookmarks and notes per document, anchored to original page text.
class AdaptiveAnnotationStore {
  static const String keyPrefix = 'dastresa.adaptiveAnnotations.v1.';

  static String storageKey(String documentId) => '$keyPrefix$documentId';

  static Future<List<AdaptiveAnnotation>> loadForDocument(
    String documentId, {
    SharedPreferences? prefs,
  }) async {
    final store = prefs ?? await SharedPreferences.getInstance();
    final raw = store.getString(storageKey(documentId));
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      final result = <AdaptiveAnnotation>[];
      for (final entry in decoded) {
        final parsed = AdaptiveAnnotation.fromJson(entry);
        if (parsed != null) result.add(parsed);
      }
      result.sort((a, b) => a.createdAt.compareTo(b.createdAt));
      return result;
    } catch (_) {
      return [];
    }
  }

  static Future<void> save(
    String documentId,
    AdaptiveAnnotation annotation, {
    SharedPreferences? prefs,
  }) async {
    final store = prefs ?? await SharedPreferences.getInstance();
    final list = await loadForDocument(documentId, prefs: store);
    final index = list.indexWhere((item) => item.id == annotation.id);
    if (index >= 0) {
      list[index] = annotation;
    } else {
      list.add(annotation);
    }
    await _write(store, documentId, list);
  }

  static Future<void> remove(
    String documentId,
    String annotationId, {
    SharedPreferences? prefs,
  }) async {
    final store = prefs ?? await SharedPreferences.getInstance();
    final list = await loadForDocument(documentId, prefs: store);
    list.removeWhere((item) => item.id == annotationId);
    await _write(store, documentId, list);
  }

  static Future<void> _write(
    SharedPreferences store,
    String documentId,
    List<AdaptiveAnnotation> list,
  ) async {
    final ok = await store.setString(
      storageKey(documentId),
      jsonEncode([for (final item in list) item.toJson()]),
    );
    if (!ok) throw StateError('Could not save adaptive annotations');
  }
}
