import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A persistent text highlight anchored to normalized page coordinates.
///
/// Every rectangle is expressed in 0..1 page space with a top-left origin on
/// the displayed page, so it stays valid under zoom, scroll, rotation and
/// reopening. Screen-space coordinates are never stored.
class PdfHighlight {
  const PdfHighlight({
    required this.id,
    required this.documentId,
    required this.pageNumber,
    required this.rects,
    required this.text,
    required this.color,
    this.createdAt,
    this.charStart,
    this.charEnd,
  });

  final String id;
  final String documentId;
  final int pageNumber;
  final List<Rect> rects;
  final String text;

  /// ARGB color value (opaque); the painter applies its own translucency.
  final int color;
  final DateTime? createdAt;

  /// Optional range in the original page's adaptive source text. Highlights
  /// created in Adaptive Reading Mode carry it so they still match after
  /// typography changes repaginate the text; older highlights leave it null.
  final int? charStart;
  final int? charEnd;

  bool hasSourceRangeOnPage(int page) =>
      pageNumber == page &&
      charStart != null &&
      charEnd != null &&
      charStart! >= 0 &&
      charEnd! > charStart!;

  PdfHighlight copyWith({int? color}) => PdfHighlight(
        id: id,
        documentId: documentId,
        pageNumber: pageNumber,
        rects: rects,
        text: text,
        color: color ?? this.color,
        createdAt: createdAt,
        charStart: charStart,
        charEnd: charEnd,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'documentId': documentId,
        'pageNumber': pageNumber,
        'rects': [
          for (final rect in rects)
            [rect.left, rect.top, rect.right, rect.bottom],
        ],
        'text': text,
        'color': color,
        if (createdAt != null) 'createdAt': createdAt!.toIso8601String(),
        if (charStart != null && charEnd != null) 'charStart': charStart,
        if (charStart != null && charEnd != null) 'charEnd': charEnd,
      };

  factory PdfHighlight.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final documentId = json['documentId'];
    final pageNumber = json['pageNumber'];
    final rawRects = json['rects'];
    final text = json['text'];
    final color = json['color'];
    if (id is! String ||
        id.isEmpty ||
        documentId is! String ||
        documentId.isEmpty ||
        pageNumber is! int ||
        pageNumber < 1 ||
        rawRects is! List ||
        text is! String ||
        color is! num) {
      throw const FormatException('Invalid PDF highlight');
    }
    final rects = <Rect>[];
    for (final raw in rawRects) {
      if (raw is! List || raw.length < 4) continue;
      final values = raw.take(4).map((value) => value is num ? value.toDouble() : double.nan).toList();
      if (values.any((value) => !value.isFinite)) continue;
      final rect = Rect.fromLTRB(
        values[0].clamp(0.0, 1.0),
        values[1].clamp(0.0, 1.0),
        values[2].clamp(0.0, 1.0),
        values[3].clamp(0.0, 1.0),
      );
      if (rect.width > 0 && rect.height > 0) rects.add(rect);
    }
    if (rects.isEmpty) throw const FormatException('Highlight has no rects');
    final createdAtRaw = json['createdAt'];
    final rawCharStart = json['charStart'];
    final rawCharEnd = json['charEnd'];
    final charStart = rawCharStart is int && rawCharStart >= 0 ? rawCharStart : null;
    final charEnd =
        rawCharEnd is int && charStart != null && rawCharEnd > charStart ? rawCharEnd : null;
    return PdfHighlight(
      id: id,
      documentId: documentId,
      pageNumber: pageNumber,
      rects: List.unmodifiable(rects),
      text: text,
      color: color.toInt(),
      createdAt: createdAtRaw is String ? DateTime.tryParse(createdAtRaw) : null,
      charStart: charStart != null && charEnd != null ? charStart : null,
      charEnd: charEnd,
    );
  }
}

int _highlightIdSequence = 0;

String createPdfHighlightId(String documentId) {
  _highlightIdSequence++;
  final stamp = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
  final docPrefix = documentId.length >= 8
      ? documentId.substring(0, 8)
      : documentId;
  return 'hl-$docPrefix-$stamp-${_highlightIdSequence.toRadixString(36)}';
}

/// Local persistence for highlights, namespaced per document in the existing
/// `dastresa.*` SharedPreferences space. The original PDF is never written.
class PdfHighlightStore {
  static const keyPrefix = 'dastresa.pdfHighlights.v1.';

  /// Bumped whenever stored highlights change so open tabs can refresh lazily.
  static final ValueNotifier<int> revision = ValueNotifier<int>(0);

  static String storageKey(String documentId) => '$keyPrefix$documentId';

  static Future<List<PdfHighlight>> loadAll({SharedPreferences? prefs}) async {
    final store = prefs ?? await SharedPreferences.getInstance();
    final result = <PdfHighlight>[];
    for (final key in store.getKeys()) {
      if (!key.startsWith(keyPrefix)) continue;
      final raw = store.getString(key);
      if (raw == null || raw.isEmpty) continue;
      try {
        final decoded = jsonDecode(raw);
        if (decoded is! List) continue;
        for (final entry in decoded) {
          if (entry is! Map) continue;
          try {
            result.add(PdfHighlight.fromJson(entry.cast<String, dynamic>()));
          } catch (_) {
            // Skip corrupted highlight entries safely.
          }
        }
      } catch (_) {}
    }
    result.sort((a, b) {
      final at = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final bt = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      return bt.compareTo(at);
    });
    return result;
  }

  static Future<List<PdfHighlight>> loadForDocument(
    String documentId, {
    SharedPreferences? prefs,
  }) async {
    final store = prefs ?? await SharedPreferences.getInstance();
    final raw = store.getString(storageKey(documentId));
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      final result = <PdfHighlight>[];
      for (final entry in decoded) {
        if (entry is! Map) continue;
        try {
          final highlight = PdfHighlight.fromJson(
            entry.cast<String, dynamic>(),
          );
          if (highlight.documentId == documentId) result.add(highlight);
        } catch (_) {
          // Skip a single corrupted entry without losing the rest.
        }
      }
      return result;
    } catch (_) {
      return [];
    }
  }

  static Future<void> save(
    PdfHighlight highlight, {
    SharedPreferences? prefs,
  }) async {
    final store = prefs ?? await SharedPreferences.getInstance();
    final list = await loadForDocument(highlight.documentId, prefs: store);
    final index = list.indexWhere((item) => item.id == highlight.id);
    if (index >= 0) {
      list[index] = highlight;
    } else {
      list.add(highlight);
    }
    final ok = await store.setString(
      storageKey(highlight.documentId),
      jsonEncode([for (final item in list) item.toJson()]),
    );
    if (!ok) throw StateError('Could not save PDF highlight');
    revision.value++;
  }

  static Future<void> delete(
    String documentId,
    String highlightId, {
    SharedPreferences? prefs,
  }) async {
    final store = prefs ?? await SharedPreferences.getInstance();
    final list = await loadForDocument(documentId, prefs: store);
    list.removeWhere((item) => item.id == highlightId);
    final ok = await store.setString(
      storageKey(documentId),
      jsonEncode([for (final item in list) item.toJson()]),
    );
    if (!ok) throw StateError('Could not delete PDF highlight');
    revision.value++;
  }
}

// -----------------------------------------------------------------------------
// Highlight palette
// -----------------------------------------------------------------------------

class PdfHighlightColorPreset {
  const PdfHighlightColorPreset(
    this.color,
    this.labelKey, {
    required this.roleFa,
    required this.roleEn,
  });

  final Color color;
  final String labelKey;
  final String roleFa;
  final String roleEn;

  String role(bool fa) => fa ? roleFa : roleEn;
}

const pdfHighlightDefaultColor = Color(0xFFFFD54F);
const pdfHighlightPaintAlpha = 0.42;

const pdfHighlightColorPresets = <PdfHighlightColorPreset>[
  PdfHighlightColorPreset(
    Color(0xFFFFD54F),
    'pdf_color_yellow',
    roleFa: 'مهم',
    roleEn: 'Important',
  ),
  PdfHighlightColorPreset(
    Color(0xFF81C784),
    'pdf_color_green',
    roleFa: 'نکته کلیدی',
    roleEn: 'Key point',
  ),
  PdfHighlightColorPreset(
    Color(0xFF64B5F6),
    'pdf_color_blue',
    roleFa: 'مرور بعدی',
    roleEn: 'Review',
  ),
  PdfHighlightColorPreset(
    Color(0xFFF48FB1),
    'pdf_color_pink',
    roleFa: 'پرسش',
    roleEn: 'Question',
  ),
  PdfHighlightColorPreset(
    Color(0xFFFFB74D),
    'pdf_color_orange',
    roleFa: 'مثال',
    roleEn: 'Example',
  ),
  PdfHighlightColorPreset(
    Color(0xFFB39DDB),
    'pdf_color_purple',
    roleFa: 'تعریف',
    roleEn: 'Definition',
  ),
];

PdfHighlightColorPreset? findHighlightPreset(Color color) {
  final argb = color.toARGB32();
  for (final preset in pdfHighlightColorPresets) {
    if (preset.color.toARGB32() == argb) return preset;
  }
  return null;
}

// -----------------------------------------------------------------------------
// Geometry (normalized, top-left origin)
// -----------------------------------------------------------------------------

Rect normalizePdfRect(PdfRect rect, PdfPage page) {
  final r = rect.toRect(page: page);
  return Rect.fromLTRB(
    (r.left / page.width).clamp(0.0, 1.0),
    (r.top / page.height).clamp(0.0, 1.0),
    (r.right / page.width).clamp(0.0, 1.0),
    (r.bottom / page.height).clamp(0.0, 1.0),
  );
}

Rect denormalizePdfRect(Rect pageRect, Rect normalized) => Rect.fromLTRB(
      pageRect.left + normalized.left * pageRect.width,
      pageRect.top + normalized.top * pageRect.height,
      pageRect.left + normalized.right * pageRect.width,
      pageRect.top + normalized.bottom * pageRect.height,
    );

/// Punctuation that separates words. Connectors such as ZWNJ, hyphen and
/// apostrophe deliberately stay inside words (`نقل‌قول`, `well-known`).
const _pdfWordSeparators = <int>{
  0x21, 0x22, 0x23, 0x25, 0x26, 0x28, 0x29, 0x2A, 0x2C, 0x2E, 0x2F, 0x3A,
  0x3B, 0x3C, 0x3D, 0x3E, 0x3F, 0x40, 0x5B, 0x5C, 0x5D, 0x5E, 0x60, 0x7B,
  0x7C, 0x7D, 0x7E, 0xA1, 0xAB, 0xBB, 0x2013, 0x2014, 0x2018, 0x2019, 0x201C,
  0x201D, 0x2026, 0x2039, 0x203A, 0x060C, 0x061B, 0x061F, 0x066A, 0x066B,
  0x066C, 0x06D4,
};

bool _isPdfSpaceUnit(int unit) =>
    unit == 0x20 || // space
    unit == 0x09 || // tab
    unit == 0x0A || // LF
    unit == 0x0D || // CR
    unit == 0x0B || // VT
    unit == 0x0C || // FF
    unit == 0xA0; // NBSP

bool _isPdfWordUnit(int unit) =>
    !_isPdfSpaceUnit(unit) && !_pdfWordSeparators.contains(unit);

/// Expands a selection expressed as UTF-16 indices (`[start]` inclusive,
/// `[end]` exclusive) to the enclosing whitespace/punctuation-delimited word.
///
/// pdfrx's built-in long-press selects a PDF text fragment, which for shaped
/// Persian text can be a single glyph or ligature. Expanding the range keeps
/// the selection on real word boundaries for RTL and Latin text while treating
/// ZWNJ (U+200C) as part of the word. A selection that contains only
/// punctuation (for example a full stop) is kept as-is.
({int start, int end}) expandPdfTextWord(
  String text,
  int start,
  int end,
) {
  if (text.isEmpty) return (start: 0, end: 0);
  var first = start.clamp(0, text.length - 1);
  var last = (end - 1).clamp(0, text.length - 1);
  if (first > last) {
    final swap = first;
    first = last;
    last = swap;
  }
  // Trim whitespace and punctuation at the edges of the fragment. A fragment
  // that has no word unit at all (e.g. only a full stop) stays untouched.
  while (first <= last && !_isPdfWordUnit(text.codeUnitAt(first))) {
    first++;
  }
  while (last >= first && !_isPdfWordUnit(text.codeUnitAt(last))) {
    last--;
  }
  if (first > last) {
    final rawStart = start.clamp(0, text.length);
    final rawEnd = end.clamp(0, text.length);
    return rawStart <= rawEnd
        ? (start: rawStart, end: rawEnd)
        : (start: rawEnd, end: rawStart);
  }
  while (first > 0 && _isPdfWordUnit(text.codeUnitAt(first - 1))) {
    first--;
  }
  while (last + 1 < text.length && _isPdfWordUnit(text.codeUnitAt(last + 1))) {
    last++;
  }
  return (start: first, end: last + 1);
}

/// Resolves a long-press text fragment to the word that should be selected.
///
/// The fragment under the finger may be a single glyph, a ligature, or the
/// whitespace between two words. Whitespace-only ranges snap to the nearest
/// non-whitespace character on either side before expanding to word boundaries.
({int start, int end}) nearestWordTextRange(
  String text,
  int start,
  int end,
) {
  if (text.isEmpty) return (start: 0, end: 0);
  final first = start.clamp(0, text.length - 1);
  final last = (end - 1).clamp(first, text.length - 1);
  for (var i = first; i <= last; i++) {
    if (_isPdfWordUnit(text.codeUnitAt(i))) {
      return expandPdfTextWord(text, first, last + 1);
    }
  }
  var left = first - 1;
  var right = last + 1;
  while (left >= 0 || right < text.length) {
    if (left >= 0 && _isPdfWordUnit(text.codeUnitAt(left))) {
      return expandPdfTextWord(text, left, left + 1);
    }
    if (right < text.length && _isPdfWordUnit(text.codeUnitAt(right))) {
      return expandPdfTextWord(text, right, right + 1);
    }
    left--;
    right++;
  }
  // The whole text has no word units; keep the complete span so callers can
  // still treat it as selected.
  return (start: 0, end: text.length);
}

/// Converts pdfrx text selection ranges into one normalized rectangle per
/// visual text line. When [onlyPage] is given, other pages are ignored.
List<Rect> normalizedLineRectsForRanges(
  Iterable<PdfPageTextRange> ranges,
  PdfDocument document, {
  int? onlyPage,
}) {
  final raw = <Rect>[];
  for (final range in ranges) {
    if (onlyPage != null && range.pageNumber != onlyPage) continue;
    final index = range.pageNumber - 1;
    if (index < 0 || index >= document.pages.length) continue;
    final page = document.pages[index];
    final fragments = range.enumerateFragmentBoundingRects().toList();
    if (fragments.isEmpty) {
      final rect = normalizePdfRect(range.bounds, page);
      if (rect.width > 0.0005 && rect.height > 0.0002) raw.add(rect);
      continue;
    }
    for (final fragment in fragments) {
      final rect = normalizePdfRect(fragment.bounds, page);
      if (rect.width > 0.0005 && rect.height > 0.0002) raw.add(rect);
    }
  }
  return mergeNormalizedLineRects(raw);
}

/// Merges character/fragment boxes that belong to the same visual line.
List<Rect> mergeNormalizedLineRects(List<Rect> input) {
  if (input.length <= 1) return List.unmodifiable(input);
  final sorted = [...input]..sort((a, b) {
      final byTop = a.top.compareTo(b.top);
      return byTop != 0 ? byTop : a.left.compareTo(b.left);
    });
  final groups = <Rect>[];
  for (final rect in sorted) {
    var merged = false;
    for (var i = 0; i < groups.length; i++) {
      final g = groups[i];
      final overlap = (g.bottom < rect.bottom ? g.bottom : rect.bottom) -
          (g.top > rect.top ? g.top : rect.top);
      final minHeight = g.height < rect.height ? g.height : rect.height;
      if (overlap < minHeight * 0.55) continue;
      final gap = rect.left > g.right
          ? rect.left - g.right
          : g.left > rect.right
              ? g.left - rect.right
              : 0.0;
      final tolerance = (g.height > rect.height ? g.height : rect.height) * 1.8;
      if (gap > tolerance && gap > 0.035) continue;
      groups[i] = g.expandToInclude(rect);
      merged = true;
      break;
    }
    if (!merged) groups.add(rect);
  }
  groups.sort((a, b) {
    final byTop = a.top.compareTo(b.top);
    return byTop != 0 ? byTop : b.right.compareTo(a.right);
  });
  return List.unmodifiable(groups);
}

const pdfHighlightHitSlop = 0.008;

/// Finds the top-most highlight of [pageNumber] at a normalized point.
PdfHighlight? findPdfHighlightAt(
  Iterable<PdfHighlight> highlights,
  int pageNumber,
  Offset normalized,
) {
  final list = highlights.toList(growable: false);
  for (var i = list.length - 1; i >= 0; i--) {
    final highlight = list[i];
    if (highlight.pageNumber != pageNumber) continue;
    for (final rect in highlight.rects) {
      if (rect.inflate(pdfHighlightHitSlop).contains(normalized)) {
        return highlight;
      }
    }
  }
  return null;
}

// -----------------------------------------------------------------------------
// OCR hOCR model, parser and selection helpers
// -----------------------------------------------------------------------------

class OcrWord {
  const OcrWord({
    required this.index,
    required this.lineIndex,
    required this.text,
    required this.bounds,
    this.confidence,
  });

  final int index;
  final int lineIndex;
  final String text;

  /// Normalized 0..1 bounds on the displayed page.
  final Rect bounds;

  /// Tesseract word confidence from hOCR `x_wconf`, normalized to 0..1, or
  /// null when the OCR engine did not report one.
  final double? confidence;
}

class OcrLine {
  const OcrLine({required this.bounds, required this.words});

  final Rect bounds;
  final List<OcrWord> words;

  String get text => words.map((word) => word.text).join(' ');
}

class OcrSelection {
  const OcrSelection(this.a, this.b);

  final int a;
  final int b;
}

class ParsedOcr {
  const ParsedOcr(this.lines, this.words);

  static const empty = ParsedOcr([], []);

  final List<OcrLine> lines;

  /// Flattened reading order; index matches [OcrWord.index].
  final List<OcrWord> words;
}

class OcrSelectionData {
  const OcrSelectionData({
    required this.rects,
    required this.text,
    required this.lineCount,
  });

  final List<Rect> rects;
  final String text;
  final int lineCount;
}

final _rtlChars = RegExp(
  r'[\u0590-\u05FF\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF\uFB50-\uFDFF\uFE70-\uFEFF]',
);

String _unescapeXml(String input) => input
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAll('&#39;', "'")
    .replaceAll('&amp;', '&')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

Map<String, String> _attrs(String raw) {
  final out = <String, String>{};
  final re = RegExp(r'''([\w:-]+)\s*=\s*(['"])(.*?)\2''', dotAll: true);
  for (final match in re.allMatches(raw)) {
    out[match.group(1)!.toLowerCase()] = match.group(3)!;
  }
  return out;
}

Rect? _bbox(String? title) {
  if (title == null) return null;
  final match =
      RegExp(r'bbox\s+(-?\d+)\s+(-?\d+)\s+(-?\d+)\s+(-?\d+)').firstMatch(title);
  if (match == null) return null;
  return Rect.fromLTRB(
    double.parse(match.group(1)!),
    double.parse(match.group(2)!),
    double.parse(match.group(3)!),
    double.parse(match.group(4)!),
  );
}

/// Tesseract stores word confidence in the hOCR title as `x_wconf 0..100`.
double? _wconf(String? title) {
  if (title == null) return null;
  final match = RegExp(r'x_wconf\s+(-?\d+(?:\.\d+)?)').firstMatch(title);
  if (match == null) return null;
  final value = double.tryParse(match.group(1)!);
  if (value == null) return null;
  return (value / 100).clamp(0.0, 1.0).toDouble();
}

/// Parses Tesseract hOCR output into reading-order lines and words normalized
/// to the rendered bitmap size ([width] x [height]). RTL lines are ordered
/// right-to-left; Latin lines left-to-right.
ParsedOcr parseHocr(String xml, int width, int height) {
  if (width <= 0 || height <= 0 || xml.isEmpty) return ParsedOcr.empty;
  final token = RegExp(r'<(/?)([a-zA-Z0-9]+)([^>]*)>|([^<]+)');
  final stack = <_SpanFrame>[];
  final rawLines = <int, _RawLine>{};
  final rawWords = <_RawWord>[];
  var lineSeq = 0;

  for (final match in token.allMatches(xml)) {
    final closing = match.group(1) == '/';
    final tag = (match.group(2) ?? '').toLowerCase();
    final textToken = match.group(4);
    if (textToken != null) {
      if (stack.isNotEmpty && stack.last.isWord) {
        stack.last.text.write(textToken);
      }
      continue;
    }
    if (closing) {
      if (tag != 'span' || stack.isEmpty) continue;
      final frame = stack.removeLast();
      if (frame.isWord) {
        final text = _unescapeXml(frame.text.toString());
        final box = frame.bbox;
        if (text.isNotEmpty && box != null && !box.isEmpty) {
          int? lineId = frame.lineId;
          if (lineId == null) {
            for (final parent in stack.reversed) {
              if (parent.lineId != null) {
                lineId = parent.lineId;
                break;
              }
            }
          }
          final id = lineId ?? lineSeq++;
          final parentLineBox = lineId == null
              ? null
              : rawLines[lineId]?.bbox;
          rawLines.putIfAbsent(
            id,
            () => _RawLine(id, frame.lineBbox ?? parentLineBox ?? box),
          );
          rawWords.add(_RawWord(text, box, id, frame.confidence));
        }
      }
      continue;
    }
    if (tag != 'span') continue;
    final attrs = _attrs(match.group(3) ?? '');
    final classes = (attrs['class'] ?? '').split(RegExp(r'\s+'));
    final isWord = classes.contains('ocrx_word');
    final isLine = classes.contains('ocr_line');
    final box = _bbox(attrs['title']);
    int? parentLineId;
    Rect? parentLineBox;
    for (final parent in stack.reversed) {
      if (parent.lineId != null) {
        parentLineId = parent.lineId;
        parentLineBox = parent.lineBbox;
        break;
      }
    }
    final lineId = isLine ? lineSeq++ : parentLineId;
    final frame = _SpanFrame(
      tag: tag,
      isWord: isWord,
      text: StringBuffer(),
      bbox: box,
      lineId: lineId,
      lineBbox: isLine ? box : parentLineBox,
      confidence: isWord ? _wconf(attrs['title']) : null,
    );
    stack.add(frame);
  }

  final tempLines = <int, List<OcrWord>>{};
  final normalizedLines = <int, Rect>{};
  for (final rawWord in rawWords) {
    final norm = Rect.fromLTRB(
      (rawWord.box.left / width).clamp(0.0, 1.0),
      (rawWord.box.top / height).clamp(0.0, 1.0),
      (rawWord.box.right / width).clamp(0.0, 1.0),
      (rawWord.box.bottom / height).clamp(0.0, 1.0),
    );
    if (norm.width <= 0 || norm.height <= 0) continue;
    tempLines.putIfAbsent(rawWord.lineId, () => []).add(
          OcrWord(
            index: -1,
            lineIndex: -1,
            text: rawWord.text,
            bounds: norm,
            confidence: rawWord.confidence,
          ),
        );
    final lineBox = rawLines[rawWord.lineId]?.bbox;
    final normLine = lineBox == null
        ? norm
        : Rect.fromLTRB(
            (lineBox.left / width).clamp(0.0, 1.0),
            (lineBox.top / height).clamp(0.0, 1.0),
            (lineBox.right / width).clamp(0.0, 1.0),
            (lineBox.bottom / height).clamp(0.0, 1.0),
          );
    normalizedLines.update(
      rawWord.lineId,
      (rect) => rect.expandToInclude(normLine),
      ifAbsent: () => normLine,
    );
  }

  final orderedLineIds = tempLines.keys.toList()
    ..sort((a, b) {
      final byTop = normalizedLines[a]!.top.compareTo(normalizedLines[b]!.top);
      if (byTop != 0) return byTop;
      return normalizedLines[b]!.right.compareTo(normalizedLines[a]!.right);
    });

  final lines = <OcrLine>[];
  final flatWords = <OcrWord>[];
  for (final lineId in orderedLineIds) {
    final words = tempLines[lineId]!;
    final rtl = words.any((word) => _rtlChars.hasMatch(word.text));
    words.sort((a, b) {
      return rtl
          ? b.bounds.right.compareTo(a.bounds.right)
          : a.bounds.left.compareTo(b.bounds.left);
    });
    final lineIndex = lines.length;
    final lineWords = <OcrWord>[];
    for (final word in words) {
      final ordered = OcrWord(
        index: flatWords.length,
        lineIndex: lineIndex,
        text: word.text,
        bounds: word.bounds,
        confidence: word.confidence,
      );
      flatWords.add(ordered);
      lineWords.add(ordered);
    }
    lines.add(
      OcrLine(bounds: normalizedLines[lineId]!, words: lineWords),
    );
  }
  return ParsedOcr(lines, flatWords);
}

/// Finds the nearest OCR word to a normalized long-press position.
OcrWord? nearestOcrWord(ParsedOcr parsed, Offset normalized) {
  OcrWord? best;
  var bestDistance = double.infinity;
  for (final word in parsed.words) {
    final bounds = word.bounds;
    final hit = Rect.fromLTRB(
      bounds.left - 0.012,
      bounds.top - 0.012,
      bounds.right + 0.012,
      bounds.bottom + 0.012,
    );
    final dx = normalized.dx < hit.left
        ? hit.left - normalized.dx
        : normalized.dx > hit.right
            ? normalized.dx - hit.right
            : 0.0;
    final dy = normalized.dy < hit.top
        ? hit.top - normalized.dy
        : normalized.dy > hit.bottom
            ? normalized.dy - hit.bottom
            : 0.0;
    final distance = dx * 1.3 + dy;
    if (distance < bestDistance) {
      bestDistance = distance;
      best = word;
    }
  }
  return bestDistance <= 0.045 ? best : null;
}

/// Builds one padded rectangle per selected text line plus the selected text.
OcrSelectionData buildOcrSelection(ParsedOcr parsed, OcrSelection selection) {
  if (parsed.words.isEmpty) {
    return const OcrSelectionData(rects: [], text: '', lineCount: 0);
  }
  var a = selection.a.clamp(0, parsed.words.length - 1);
  var b = selection.b.clamp(0, parsed.words.length - 1);
  if (a > b) {
    final temp = a;
    a = b;
    b = temp;
  }
  final byLine = <int, List<OcrWord>>{};
  for (var i = a; i <= b; i++) {
    final word = parsed.words[i];
    byLine.putIfAbsent(word.lineIndex, () => []).add(word);
  }
  final lineIds = byLine.keys.toList()
    ..sort((x, y) => parsed.lines[x].bounds.top.compareTo(parsed.lines[y].bounds.top));
  final rects = <Rect>[];
  final buffer = StringBuffer();
  for (final lineId in lineIds) {
    final words = byLine[lineId]!;
    var rect = words.first.bounds;
    for (final word in words.skip(1)) {
      rect = rect.expandToInclude(word.bounds);
    }
    rects.add(
      Rect.fromLTRB(
        (rect.left - 0.004).clamp(0.0, 1.0),
        (rect.top - 0.004).clamp(0.0, 1.0),
        (rect.right + 0.004).clamp(0.0, 1.0),
        (rect.bottom + 0.004).clamp(0.0, 1.0),
      ),
    );
    if (buffer.isNotEmpty) buffer.write('\n');
    buffer.write(words.map((word) => word.text).join(' '));
  }
  return OcrSelectionData(
    rects: rects,
    text: buffer.toString(),
    lineCount: rects.length,
  );
}

class _SpanFrame {
  _SpanFrame({
    required this.tag,
    this.isWord = false,
    StringBuffer? text,
    this.bbox,
    this.lineId,
    this.lineBbox,
    this.confidence,
  }) : text = text ?? StringBuffer();

  final String tag;
  final bool isWord;
  final StringBuffer text;
  final Rect? bbox;
  int? lineId;
  final Rect? lineBbox;
  final double? confidence;
}

class _RawLine {
  _RawLine(this.id, this.bbox);

  final int id;
  final Rect bbox;
}

class _RawWord {
  _RawWord(this.text, this.box, this.lineId, this.confidence);

  final String text;
  final Rect box;
  final int lineId;
  final double? confidence;
}
