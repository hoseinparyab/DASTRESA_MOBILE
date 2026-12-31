enum SearchIndexState { notIndexed, indexing, partial, ready, failed }

enum GlobalSearchResultKind { book, passage, note }

class SearchIndexedPage {
  const SearchIndexedPage({
    required this.documentId,
    required this.sourcePage,
    required this.source,
    required this.text,
    required this.indexedAtUtc,
  });

  final String documentId;
  final int sourcePage;

  /// `'text'` (digital PDF) or `'ocr'` (local Tesseract extraction).
  final String source;
  final String text;
  final DateTime indexedAtUtc;

  Map<String, dynamic> toJson() => {
    'd': documentId,
    'p': sourcePage,
    's': source,
    't': text,
    'a': indexedAtUtc.toUtc().toIso8601String(),
  };

  static SearchIndexedPage? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final d = raw['d'];
    final p = raw['p'];
    final s = raw['s'];
    final t = raw['t'];
    final a = raw['a'];
    final at = a is String ? DateTime.tryParse(a)?.toUtc() : null;
    if (d is! String || p is! int || p < 1 || t is! String || at == null) {
      return null;
    }
    return SearchIndexedPage(
      documentId: d,
      sourcePage: p,
      source: s == 'ocr' ? 'ocr' : 'text',
      text: t,
      indexedAtUtc: at,
    );
  }
}

class GlobalSearchResult {
  const GlobalSearchResult({
    required this.kind,
    required this.documentId,
    required this.documentTitle,
    required this.documentPath,
    this.sourcePage,
    required this.snippet,
    this.matchStart = 0,
    this.matchEnd = 0,
    this.source = 'text',
    this.noteId,
  });

  final GlobalSearchResultKind kind;
  final String documentId;
  final String documentTitle;
  final String documentPath;
  final int? sourcePage;
  final String snippet;
  final int matchStart;
  final int matchEnd;
  final String source;
  final String? noteId;
}
