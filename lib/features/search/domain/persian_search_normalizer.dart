import 'dart:math' as math;

/// Result of normalizing text for offline Persian/Arabic/Latin search while
/// retaining an exact character map back to the original unmodified string.
class NormalizedTextMap {
  const NormalizedTextMap({
    required this.normalized,
    required this.originalIndices,
  });

  final String normalized;

  /// `originalIndices[i]` is the index in the original string where
  /// `normalized[i]` came from.
  final List<int> originalIndices;
}

const Map<int, String> _charFolds = {
  0x064A: 'ی', // Arabic Yeh
  0x0649: 'ی', // Alef Maksura
  0x0643: 'ک', // Arabic Kaf
  0x0629: 'ه', // Teh Marbuta
  0x0623: 'ا', // Alef with Hamza above
  0x0625: 'ا', // Alef with Hamza below
  0x06F0: '0',
  0x06F1: '1',
  0x06F2: '2',
  0x06F3: '3',
  0x06F4: '4',
  0x06F5: '5',
  0x06F6: '6',
  0x06F7: '7',
  0x06F8: '8',
  0x06F9: '9',
  0x0660: '0',
  0x0661: '1',
  0x0662: '2',
  0x0663: '3',
  0x0664: '4',
  0x0665: '5',
  0x0666: '6',
  0x0667: '7',
  0x0668: '8',
  0x0669: '9',
};

bool _isStrippedMark(int codeUnit) {
  // Arabic diacritics (harakat), superscript alef, and tatweel.
  return (codeUnit >= 0x064B && codeUnit <= 0x065F) ||
      codeUnit == 0x0670 ||
      codeUnit == 0x0640;
}

bool _isWhitespaceOrZwnj(int codeUnit) {
  return codeUnit == 0x20 ||
      codeUnit == 0x09 ||
      codeUnit == 0x0A ||
      codeUnit == 0x0D ||
      codeUnit == 0x00A0 ||
      codeUnit == 0x200C ||
      codeUnit == 0x200B;
}

/// Builds a normalized representation suitable for matching Persian/Arabic
/// variants, ZWNJ/half-space, diacritics, and mixed numerals, while preserving
/// exact indices back into [original].
NormalizedTextMap buildNormalizedTextMap(String original) {
  final buffer = StringBuffer();
  final indices = <int>[];
  var pendingSpace = false;
  var pendingSpaceIndex = -1;

  for (var i = 0; i < original.length; i++) {
    final code = original.codeUnitAt(i);
    if (_isStrippedMark(code)) continue;
    if (_isWhitespaceOrZwnj(code)) {
      if (buffer.isNotEmpty && !pendingSpace) {
        pendingSpace = true;
        pendingSpaceIndex = i;
      }
      continue;
    }
    if (pendingSpace) {
      buffer.write(' ');
      indices.add(pendingSpaceIndex);
      pendingSpace = false;
    }
    final folded = _charFolds[code];
    if (folded != null) {
      buffer.write(folded);
      indices.add(i);
    } else {
      buffer.write(original[i].toLowerCase());
      indices.add(i);
    }
  }

  return NormalizedTextMap(
    normalized: buffer.toString(),
    originalIndices: indices,
  );
}

String normalizeSearchQuery(String raw) =>
    buildNormalizedTextMap(raw).normalized.trim();

/// Finds up to [maxMatches] occurrences of [rawQuery] inside [originalText],
/// returning `(start, end)` spans in the **original** unmodified text.
List<({int start, int end})> findNormalizedMatches(
  String originalText,
  String rawQuery, {
  int maxMatches = 3,
}) {
  final query = normalizeSearchQuery(rawQuery);
  if (query.isEmpty || originalText.isEmpty || maxMatches <= 0) return const [];

  final map = buildNormalizedTextMap(originalText);
  if (map.normalized.isEmpty) return const [];

  final matches = <({int start, int end})>[];
  var searchFrom = 0;
  while (matches.length < maxMatches && searchFrom <= map.normalized.length) {
    final idx = map.normalized.indexOf(query, searchFrom);
    if (idx < 0) break;
    final endIdx = idx + query.length - 1;
    if (idx >= map.originalIndices.length ||
        endIdx >= map.originalIndices.length) {
      break;
    }
    final origStart = map.originalIndices[idx];
    final origEnd = math.min(
      originalText.length,
      map.originalIndices[endIdx] + 1,
    );
    matches.add((start: origStart, end: math.max(origStart + 1, origEnd)));
    searchFrom = idx + query.length;
  }
  return matches;
}

/// Builds a concise excerpt around `[matchStart, matchEnd)` in [originalText]
/// returning the adjusted highlight span inside the snippet itself.
({String snippet, int start, int end}) buildHighlightedSnippet(
  String originalText,
  int matchStart,
  int matchEnd, {
  int radius = 50,
}) {
  final safeStart = matchStart.clamp(0, originalText.length);
  final safeEnd = matchEnd.clamp(safeStart, originalText.length);
  final sliceStart = math.max(0, safeStart - radius);
  final sliceEnd = math.min(originalText.length, safeEnd + radius);
  final prefix = sliceStart > 0 ? '…' : '';
  final suffix = sliceEnd < originalText.length ? '…' : '';
  final body = originalText.substring(sliceStart, sliceEnd);
  final snippet = '$prefix$body$suffix';
  final adjStart = prefix.length + (safeStart - sliceStart);
  final adjEnd = prefix.length + (safeEnd - sliceStart);
  return (snippet: snippet, start: adjStart, end: adjEnd);
}
