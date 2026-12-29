import 'dart:math' as math;

const String _persianDigits = '۰۱۲۳۴۵۶۷۸۹';

/// Bounding box of a single PDF glyph in page coordinates, with `top` greater
/// than `bottom`.
typedef GlyphBox = ({double left, double bottom, double right, double top});

/// Replaces Latin digits with Persian ones for a native reading experience.
String toPersianDigits(String input) {
  final buffer = StringBuffer();
  for (final rune in input.runes) {
    final char = String.fromCharCode(rune);
    final index = int.tryParse(char);
    buffer.write(index == null ? char : _persianDigits[index]);
  }
  return buffer.toString();
}

/// True when [input] contains at least one RTL-script letter.
bool containsRtlScript(String input) => input.runes.any(_isRtlLetter);

/// True when the text is predominantly Arabic-script, used to choose a
/// suitable text direction for mixed content.
bool isMostlyRtl(String text) {
  var rtl = 0;
  var ltr = 0;
  for (final rune in text.runes) {
    if ((rune >= 0x0600 && rune <= 0x06FF) ||
        (rune >= 0x0750 && rune <= 0x077F) ||
        (rune >= 0xFB50 && rune <= 0xFDFF) ||
        (rune >= 0xFE70 && rune <= 0xFEFF)) {
      rtl++;
    } else if ((rune >= 0x41 && rune <= 0x5A) ||
        (rune >= 0x61 && rune <= 0x7A)) {
      ltr++;
    }
  }
  return rtl >= ltr;
}

/// Normalizes Arabic/Persian letter variants before synthesis while
/// preserving offsets used for paragraph highlighting.
String normalizeForSpeech(String input) {
  return input
      .replaceAll('\u064A', '\u06CC') // Arabic yeh -> Persian yeh
      .replaceAll('\u0643', '\u06A9') // Arabic kaf -> Persian kaf
      .replaceAll(RegExp(r'[\u200D\uFEFF]'), '')
      .replaceAll(RegExp(r'\r\n'), '\n')
      .trim();
}

/// Restores Persian text extracted from a PDF by PDFium into logical reading
/// order using the glyph geometry.
///
/// PDFium returns characters in content-stream order, which for many Persian
/// (Word-exported) PDFs means that visual glyph order, superscripts, mirrored
/// brackets and Latin phrases embedded in RTL lines end up in the wrong place.
/// Here each physical line is rebuilt from the character boxes, brackets are
/// paired and resolved with the bidi rules, and the line is reordered into
/// logical order. The raw newlines from PDFium are ignored because they often
/// mark text-run boundaries rather than real line breaks.
///
/// [text] and [boxes] must describe the same characters. When they do not
/// (for example when geometry is unavailable), a conservative string-level
/// repair is applied instead.
String normalizeExtractedPdfText(String text, List<GlyphBox> boxes) {
  if (text.isEmpty) return '';

  List<int> codes;
  if (text.runes.length == boxes.length) {
    codes = text.runes.toList(growable: false);
  } else if (text.length == boxes.length) {
    codes = text.codeUnits;
  } else {
    return repairExtractedPersianText(text);
  }

  final glyphs = <_Glyph>[];
  final marks = <_Glyph>[];
  for (var i = 0; i < codes.length; i++) {
    final code = codes[i];
    if (code == 0x0A || code == 0x0D) continue;
    final box = boxes[i];
    final glyph = _Glyph(
      index: i,
      code: code,
      left: box.left,
      bottom: box.bottom,
      right: box.right,
      top: box.top,
    );
    if (_isCombiningMark(code)) {
      marks.add(glyph);
    } else {
      glyphs.add(glyph);
    }
  }
  if (glyphs.isEmpty) return '';

  // Combining marks are often placed slightly off their base letter and may
  // even be emitted far apart from it. Attach each one to the nearest base on
  // the same line (small vertical differences should not outweigh x).
  for (final mark in marks) {
    _Glyph? best;
    var bestScore = double.infinity;
    for (final glyph in glyphs) {
      if (_isSpace(glyph.code)) continue;
      final dx = (mark.cx - glyph.cx).abs();
      final dy = (mark.cy - glyph.cy).abs();
      final score = dx + 0.25 * dy;
      if (score < bestScore) {
        bestScore = score;
        best = glyph;
      }
    }
    if (best != null && bestScore < 60) best.marks.add(mark);
  }

  // Group base glyphs into physical lines by vertical position.
  final byY = List<_Glyph>.of(glyphs)..sort((a, b) => b.cy.compareTo(a.cy));
  final lines = <List<_Glyph>>[];
  for (final glyph in byY) {
    var placed = false;
    if (lines.isNotEmpty) {
      final current = lines.last;
      var sumCy = 0.0;
      var sumHeight = 0.0;
      for (final item in current) {
        sumCy += item.cy;
        sumHeight += item.height;
      }
      final lineCy = sumCy / current.length;
      final lineHeight = sumHeight / current.length;
      final tolerance =
          0.55 * math.max(math.max(glyph.height, lineHeight), 8.0);
      if ((glyph.cy - lineCy).abs() <= tolerance) {
        current.add(glyph);
        placed = true;
      }
    }
    if (!placed) lines.add([glyph]);
  }

  final output = <String>[];
  for (final line in lines) {
    final visual = List<_Glyph>.of(line)
      ..sort((a, b) {
        final byX = a.cx.compareTo(b.cx);
        return byX != 0 ? byX : a.index.compareTo(b.index);
      });

    // Drop phantom spaces that PDFium sometimes inserts overlapping adjacent
    // glyphs inside a single word. Real word gaps are not negative.
    final kept = <_Glyph>[];
    for (var i = 0; i < visual.length; i++) {
      final glyph = visual[i];
      if (_isSpace(glyph.code)) {
        _Glyph? left;
        _Glyph? right;
        for (var j = i - 1; j >= 0; j--) {
          if (!_isSpace(visual[j].code)) {
            left = visual[j];
            break;
          }
        }
        for (var j = i + 1; j < visual.length; j++) {
          if (!_isSpace(visual[j].code)) {
            right = visual[j];
            break;
          }
        }
        if (left != null && right != null) {
          final gap = right.left - left.right;
          if (gap < -0.12) continue;
        }
      }
      kept.add(glyph);
    }

    final spaced = <_Glyph>[];
    for (var i = 0; i < kept.length; i++) {
      final glyph = kept[i];
      if (i > 0 &&
          _isRtlLetter(kept[i - 1].code) &&
          _isRtlLetter(glyph.code) &&
          _joinsToLeft(glyph.code)) {
        final previous = kept[i - 1];
        final gap = glyph.left - previous.right;
        // Some PDFs encode a word separator as a large text-positioning
        // adjustment instead of a space glyph. The extracted space may then
        // be stranded elsewhere on the line. Recover a separator from the
        // visible gap, but keep the threshold below normal inter-word spacing.
        final threshold = math.max(
          0.75,
          0.075 * math.max(previous.height, glyph.height),
        );
        if (gap > threshold) {
          spaced.add(
            _Glyph(
              index: glyph.index,
              code: 0x20,
              left: previous.right,
              right: glyph.left,
              bottom: math.min(previous.bottom, glyph.bottom),
              top: math.max(previous.top, glyph.top),
            ),
          );
        }
      }
      spaced.add(glyph);
    }

    final resolved = _resolveLine(spaced);
    final cleaned = _cleanupExtractedLine(resolved);
    if (cleaned.isNotEmpty) output.add(cleaned);
  }
  return output.join('\n');
}

bool _joinsToLeft(int code) =>
    code != 0x0621 && // ء
    code != 0x0622 && // آ
    code != 0x0623 && // أ
    code != 0x0624 && // ؤ
    code != 0x0625 && // إ
    code != 0x0627 && // ا
    code != 0x0629 && // ة
    code != 0x062F && // د
    code != 0x0630 && // ذ
    code != 0x0631 && // ر
    code != 0x0632 && // ز
    code != 0x0648 && // و
    code != 0x0698; // ژ

/// One glyph positioned in display space (top-left origin, y grows downward),
/// already ordered visually from left to right on its physical line.
typedef VisualGlyph = ({
  int code,
  double left,
  double top,
  double right,
  double bottom,
});

/// Rebuilds a single physical line from glyphs sorted visually (left-to-right
/// in display space) using the same bidi, bracket, digit and spacing rules as
/// [normalizeExtractedPdfText]. Works for rotated pages too because the input
/// positions are already in display coordinates.
String normalizeVisualLineGlyphs(List<VisualGlyph> input) {
  if (input.isEmpty) return '';
  final bases = <_Glyph>[];
  final marks = <_Glyph>[];
  for (var i = 0; i < input.length; i++) {
    final glyph = input[i];
    final converted = _Glyph(
      index: i,
      code: glyph.code,
      left: glyph.left,
      bottom: -glyph.bottom,
      right: glyph.right,
      top: -glyph.top,
    );
    if (_isCombiningMark(glyph.code)) {
      marks.add(converted);
    } else {
      bases.add(converted);
    }
  }
  if (bases.isEmpty) return '';
  for (final mark in marks) {
    _Glyph? best;
    var bestScore = double.infinity;
    for (final base in bases) {
      if (_isSpace(base.code)) continue;
      final dx = (mark.cx - base.cx).abs();
      final dy = (mark.cy - base.cy).abs();
      final score = dx + 0.25 * dy;
      if (score < bestScore) {
        bestScore = score;
        best = base;
      }
    }
    if (best != null && bestScore < 80) best.marks.add(mark);
  }

  final visual = List<_Glyph>.of(bases)
    ..sort((a, b) {
      final byX = a.cx.compareTo(b.cx);
      return byX != 0 ? byX : a.index.compareTo(b.index);
    });

  // Drop phantom spaces that overlap adjacent glyphs inside a single word.
  final kept = <_Glyph>[];
  for (var i = 0; i < visual.length; i++) {
    final glyph = visual[i];
    if (_isSpace(glyph.code)) {
      _Glyph? left;
      _Glyph? right;
      for (var j = i - 1; j >= 0; j--) {
        if (!_isSpace(visual[j].code)) {
          left = visual[j];
          break;
        }
      }
      for (var j = i + 1; j < visual.length; j++) {
        if (!_isSpace(visual[j].code)) {
          right = visual[j];
          break;
        }
      }
      if (left != null && right != null) {
        final gap = right.left - left.right;
        if (gap < -0.12) continue;
      }
    }
    kept.add(glyph);
  }

  // Recover word separators that the PDF encoded as a positioning jump.
  final spaced = <_Glyph>[];
  for (var i = 0; i < kept.length; i++) {
    final glyph = kept[i];
    if (i > 0 &&
        _isRtlLetter(kept[i - 1].code) &&
        _isRtlLetter(glyph.code) &&
        _joinsToLeft(glyph.code)) {
      final previous = kept[i - 1];
      final gap = glyph.left - previous.right;
      final threshold = math.max(
        0.75,
        0.075 * math.max(previous.height, glyph.height),
      );
      if (gap > threshold) {
        spaced.add(
          _Glyph(
            index: glyph.index,
            code: 0x20,
            left: previous.right,
            right: glyph.left,
            bottom: math.min(previous.bottom, glyph.bottom),
            top: math.max(previous.top, glyph.top),
          ),
        );
      }
    }
    spaced.add(glyph);
  }

  return _cleanupExtractedLine(_resolveLine(spaced));
}

/// Maps indices of pdfrx's formatted page text back onto raw PDFium text and
/// normalizes the selected range from the raw glyph geometry.
///
/// pdfrx's formatter rewrites space rectangles (and occasionally line feeds)
/// before exposing selection ranges. Those synthesized space boxes can put
/// Persian/Latin words out of order when re-normalized. Raw text keeps the
/// original glyph boxes and character order, so the formatted range is mapped
/// back to raw indices before running [normalizeExtractedPdfText].
String normalizeExtractedPdfRange({
  required String rawText,
  required List<GlyphBox> rawBoxes,
  required String formattedText,
  required int start,
  required int end,
}) {
  if (formattedText.isEmpty) return '';
  final safeStart = start.clamp(0, formattedText.length);
  final safeEnd = end.clamp(safeStart, formattedText.length);
  final formattedSlice = formattedText.substring(safeStart, safeEnd);
  if (formattedSlice.trim().isEmpty) return '';
  if (!containsRtlScript(rawText) || rawBoxes.length != rawText.length) {
    return repairExtractedPersianText(formattedSlice).trim();
  }
  final mapping = _mapFormattedTextToRaw(rawText, formattedText);
  if (mapping == null) {
    return repairExtractedPersianText(formattedSlice).trim();
  }
  int? rawStart;
  int? rawEnd;
  for (var i = safeStart; i < safeEnd; i++) {
    final rawIndex = mapping[i];
    if (rawIndex < 0) continue;
    rawStart ??= rawIndex;
    rawEnd = rawIndex;
  }
  if (rawStart == null || rawEnd == null) return '';
  final rawEndExclusive = rawEnd + 1;
  final sliceBoxes = <GlyphBox>[
    for (var i = rawStart; i < rawEndExclusive; i++) rawBoxes[i],
  ];
  final normalized = normalizeExtractedPdfText(
    rawText.substring(rawStart, rawEndExclusive),
    sliceBoxes,
  ).trim();
  if (normalized.isNotEmpty) return normalized;
  return repairExtractedPersianText(formattedSlice).trim();
}

/// Maps each UTF-16 index of [formattedText] to its source index in
/// [rawText]. pdfrx formats text by writing raw runs and replacing whitespace
/// runs with a single space, so formatted text is a subsequence of raw text
/// with `\r` characters dropped.
List<int>? _mapFormattedTextToRaw(String rawText, String formattedText) {
  final mapping = List<int>.filled(formattedText.length, -1);
  var rawIndex = 0;
  var formattedIndex = 0;
  while (formattedIndex < formattedText.length) {
    final formattedCode = formattedText.codeUnitAt(formattedIndex);
    while (rawIndex < rawText.length && rawText.codeUnitAt(rawIndex) == 0x0D) {
      rawIndex++;
    }
    if (rawIndex >= rawText.length) return null;
    final rawCode = rawText.codeUnitAt(rawIndex);
    if (rawCode == formattedCode) {
      mapping[formattedIndex] = rawIndex;
      rawIndex++;
      formattedIndex++;
      continue;
    }
    if (formattedCode == 0x20 && _isSpace(rawCode)) {
      mapping[formattedIndex] = rawIndex;
      rawIndex++;
      while (rawIndex < rawText.length &&
          _isSpace(rawText.codeUnitAt(rawIndex))) {
        rawIndex++;
      }
      formattedIndex++;
      continue;
    }
    final next = rawText.indexOf(String.fromCharCode(formattedCode), rawIndex);
    if (next < 0) return null;
    rawIndex = next;
  }
  return mapping;
}

/// String-only fallback used when glyph geometry is unavailable.
///
/// It repairs the most visible extraction artifacts: mirrored guillemets,
/// reversed parenthesized Latin phrases such as `) Fury Epic Operation)`,
/// flipped round parentheses and Latin digits inside Persian text.
String repairExtractedPersianText(String input) {
  var text = input.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

  // Parentheses are safe to repair at string level: a reversed Latin
  // parenthetical has two closing parens `) ... )`, and flipped round parens
  // only appear when the paren depth goes negative. Guillemets are left to the
  // geometry-aware normalizer because continuation lines can legitimately
  // start with a closing `»`.
  const latinWords = r'[A-Za-z][A-Za-z0-9.\x27\u2019&/+-]*';
  String reverseLatinWords(String value) =>
      value.trim().split(RegExp(r'[ \t]+')).reversed.join(' ');
  text = text.replaceAllMapped(
    RegExp('\\)[ \\t]*($latinWords(?:[ \\t]+$latinWords)*)[ \\t]*\\)'),
    (m) => '(${reverseLatinWords(m[1]!)})',
  );
  text = text.replaceAllMapped(
    RegExp('\\([ \\t]*($latinWords(?:[ \\t]+$latinWords)*)[ \\t]*\\('),
    (m) => '(${reverseLatinWords(m[1]!)})',
  );

  final lines = text.split('\n').map((line) {
    var value = line;
    if (_hasNegativeParenDepth(value)) {
      value = value.replaceAllMapped(
        RegExp(r'\)([^()\n]*?)\('),
        (m) => '(${m[1]})',
      );
    }
    return _cleanupExtractedLine(value);
  });
  return lines.join('\n');
}

bool _hasNegativeParenDepth(String line) {
  var depth = 0;
  for (final rune in line.runes) {
    if (rune == 0x28) {
      depth++;
    } else if (rune == 0x29) {
      depth--;
      if (depth < 0) return true;
    }
  }
  return false;
}

const Set<int> _spaces = {
  0x20, 0x09, 0xA0, 0x2000, 0x2001, 0x2002, 0x2003, 0x2004, //
  0x2005, 0x2006, 0x2007, 0x2008, 0x2009, 0x200A, 0x202F,
};

const Map<int, int> _openToClose = {
  0x28: 0x29, // ( )
  0x5B: 0x5D, // [ ]
  0x7B: 0x7D, // { }
  0xAB: 0xBB, // « »
  0x2039: 0x203A, // ‹ ›
  0x27E8: 0x27E9, // ⟨ ⟩
};

const Map<int, int> _closeToOpen = {
  0x29: 0x28,
  0x5D: 0x5B,
  0x7D: 0x7B,
  0xBB: 0xAB,
  0x203A: 0x2039,
  0x27E9: 0x27E8,
};

const Map<int, int> _mirror = {..._openToClose, ..._closeToOpen};

bool _isSpace(int code) => _spaces.contains(code);

bool _isCombiningMark(int code) =>
    (code >= 0x064B && code <= 0x065F) ||
    code == 0x0670 ||
    (code >= 0x0610 && code <= 0x061A) ||
    (code >= 0x06D6 && code <= 0x06ED) ||
    code == 0x200C ||
    code == 0x200D;

bool _isRtlLetter(int code) {
  if (code >= 0x0590 && code <= 0x08FF) {
    if (code >= 0x0600 && code <= 0x0605) return false;
    if (code >= 0x0660 && code <= 0x0669) return false;
    if (code >= 0x06F0 && code <= 0x06F9) return false;
    return true;
  }
  return (code >= 0xFB1D && code <= 0xFDFF) ||
      (code >= 0xFE70 && code <= 0xFEFC);
}

bool _isLatinLetter(int code) =>
    (code >= 0x41 && code <= 0x5A) ||
    (code >= 0x61 && code <= 0x7A) ||
    (code >= 0xC0 && code <= 0x24F);

bool _isDigit(int code) =>
    (code >= 0x30 && code <= 0x39) ||
    (code >= 0x0660 && code <= 0x0669) ||
    (code >= 0x06F0 && code <= 0x06F9);

enum _Strength { neutral, rtl, ltr, number }

_Strength _strength(int code) {
  if (_isRtlLetter(code)) return _Strength.rtl;
  if (_isLatinLetter(code)) return _Strength.ltr;
  if (_isDigit(code)) return _Strength.number;
  return _Strength.neutral;
}

({int open, int close})? _bracketFamily(int code) {
  final close = _openToClose[code];
  if (close != null) return (open: code, close: close);
  final open = _closeToOpen[code];
  if (open != null) return (open: open, close: code);
  return null;
}

class _Glyph {
  _Glyph({
    required this.index,
    required this.code,
    required this.left,
    required this.bottom,
    required this.right,
    required this.top,
  });

  final int index;
  final int code;
  final double left;
  final double bottom;
  final double right;
  final double top;
  final List<_Glyph> marks = [];

  double get cx => (left + right) / 2;
  double get cy => (top + bottom) / 2;
  double get height => (top - bottom).abs();

  String get marksText {
    if (marks.isEmpty) return '';
    final ordered = List<_Glyph>.of(marks)
      ..sort((a, b) => a.index.compareTo(b.index));
    final buffer = StringBuffer();
    for (final mark in ordered) {
      buffer.writeCharCode(mark.code);
    }
    return buffer.toString();
  }
}

String _resolveLine(List<_Glyph> visual) {
  final n = visual.length;
  if (n == 0) return '';

  final codes = List<int>.generate(n, (i) => visual[i].code);
  final strengths = List<_Strength>.generate(n, (i) => _strength(codes[i]));
  final levels = List<int?>.filled(n, null);
  final overrides = <int, int>{};

  // Pair brackets in visual order. Some PDFs map the opening Latin
  // parenthesis to ')' as well, so an unmatched closing glyph is treated as a
  // visual opener when its matching closer follows.
  final stack = <({int index, int open, int close})>[];
  final pairs = <({int openIndex, int closeIndex})>[];
  for (var i = 0; i < n; i++) {
    final family = _bracketFamily(codes[i]);
    if (family == null) continue;
    if (stack.isNotEmpty &&
        stack.last.open == family.open &&
        stack.last.close == family.close) {
      final opener = stack.removeLast();
      pairs.add((openIndex: opener.index, closeIndex: i));
    } else {
      stack.add((index: i, open: family.open, close: family.close));
    }
  }

  for (final pair in pairs) {
    var hasLtr = false;
    var hasRtl = false;
    var ltrCount = 0;
    var rtlCount = 0;
    for (var i = pair.openIndex + 1; i < pair.closeIndex; i++) {
      if (strengths[i] == _Strength.ltr) {
        hasLtr = true;
        ltrCount++;
      } else if (strengths[i] == _Strength.rtl) {
        hasRtl = true;
        rtlCount++;
      }
    }
    final int direction;
    if (hasLtr && !hasRtl) {
      direction = 2;
    } else if (hasLtr && hasRtl) {
      direction = ltrCount >= rtlCount ? 2 : 1;
    } else if (hasRtl) {
      direction = 1;
    } else {
      direction = 2;
    }
    levels[pair.openIndex] = direction;
    levels[pair.closeIndex] = direction;
    if (direction == 2) {
      final family = _bracketFamily(codes[pair.openIndex])!;
      overrides[pair.openIndex] = family.open;
      overrides[pair.closeIndex] = family.close;
    }
  }

  for (var i = 0; i < n; i++) {
    if (levels[i] != null) continue;
    switch (strengths[i]) {
      case _Strength.rtl:
        levels[i] = 1;
      case _Strength.ltr:
      case _Strength.number:
        levels[i] = 2;
      case _Strength.neutral:
        break;
    }
  }

  int? resolvedLevel(int i) {
    if (i < 0 || i >= n) return null;
    switch (strengths[i]) {
      case _Strength.rtl:
        return 1;
      case _Strength.ltr:
        return 2;
      case _Strength.number:
        return 2;
      case _Strength.neutral:
        return levels[i];
    }
  }

  var i = 0;
  while (i < n) {
    if (levels[i] != null) {
      i++;
      continue;
    }
    var j = i;
    while (j < n && levels[j] == null) {
      j++;
    }
    final previous = resolvedLevel(i - 1);
    final next = resolvedLevel(j);
    final direction = previous != null && previous == next ? previous : 1;
    for (var k = i; k < j; k++) {
      levels[k] = direction;
    }
    i = j;
  }
  for (var k = 0; k < n; k++) {
    levels[k] ??= 1;
  }

  final runs = <({int level, int start, int end})>[];
  var runStart = 0;
  for (var k = 1; k <= n; k++) {
    if (k == n || levels[k] != levels[runStart]) {
      runs.add((level: levels[runStart]!, start: runStart, end: k));
      runStart = k;
    }
  }

  final buffer = StringBuffer();
  for (final run in runs.reversed) {
    if (run.level == 1) {
      for (var k = run.end - 1; k >= run.start; k--) {
        final override = overrides[k];
        final code = override ?? _mirror[codes[k]] ?? codes[k];
        buffer.writeCharCode(code);
        buffer.write(visual[k].marksText);
      }
    } else {
      for (var k = run.start; k < run.end; k++) {
        buffer.writeCharCode(overrides[k] ?? codes[k]);
        buffer.write(visual[k].marksText);
      }
    }
  }
  return buffer.toString();
}

String _cleanupExtractedLine(String line) {
  final cleaned = StringBuffer();
  for (final rune in line.runes) {
    if (rune < 0x20 || rune == 0xFEFF) continue;
    if (rune == 0xF0B7 || rune == 0xF0A7 || rune == 0xF0D8 || rune == 0xF076) {
      cleaned.writeCharCode(0x2022);
      continue;
    }
    if (rune >= 0xE000 && rune <= 0xF8FF) continue;
    cleaned.writeCharCode(rune);
  }
  var value = cleaned.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  if (value.isEmpty) return '';

  final convertDigits = value.runes.any(_isRtlLetter);
  if (convertDigits) {
    final tokens = value.split(' ');
    for (var i = 0; i < tokens.length; i++) {
      tokens[i] = _convertDigitsInToken(tokens[i]);
    }
    value = tokens.join(' ');
  }

  value = value
      .replaceAll(RegExp(r'\(\s+'), '(')
      .replaceAll(RegExp(r'\s+\)'), ')')
      .replaceAll(RegExp(r'\[\s+'), '[')
      .replaceAll(RegExp(r'\s+\]'), ']')
      .replaceAll(RegExp(r'\s+(?=[\.\u060C\u061B:\u061F!])'), '')
      .replaceAllMapped(
        RegExp(r'([\.!\?\u061F:\u061B])\s+([\u06F0-\u06F9]+)(?=\s|$)'),
        (m) => '${m[1]}${m[2]}',
      );
  return value.trim();
}

String _convertDigitsInToken(String token) {
  for (final rune in token.runes) {
    if ((rune >= 0x41 && rune <= 0x5A) || (rune >= 0x61 && rune <= 0x7A)) {
      return token;
    }
  }
  final buffer = StringBuffer();
  for (final rune in token.runes) {
    if (rune >= 0x30 && rune <= 0x39) {
      buffer.writeCharCode(0x06F0 + rune - 0x30);
    } else {
      buffer.writeCharCode(rune);
    }
  }
  return buffer.toString();
}
