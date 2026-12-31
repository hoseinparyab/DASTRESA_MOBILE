import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/entities/search_models.dart';
import '../../domain/persian_search_normalizer.dart';

/// Lightweight offline incremental text index storing already-extracted digital
/// PDF and OCR page text in app-private storage (`dastresa.searchIndex.v1`).
///
/// Never runs background OCR across the whole library and never transmits
/// queries or indexed text off-device.
class SharedPrefsSearchIndexRepository {
  SharedPrefsSearchIndexRepository(this._prefs) {
    _hydrate();
  }

  static const String storageKey = 'dastresa.searchIndex.v1';
  static const int maxCharsPerPage = 12000;
  static const int maxIndexedPagesPerDoc = 150;
  static const int maxTotalPages = 1500;

  final SharedPreferences _prefs;
  final Map<String, Map<int, SearchIndexedPage>> _byDoc = {};
  final StreamController<void> _changes = StreamController<void>.broadcast();

  Stream<void> get changes => _changes.stream;

  void _hydrate() {
    _byDoc.clear();
    final raw = _prefs.getString(storageKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      for (final entry in decoded) {
        final parsed = SearchIndexedPage.fromJson(entry);
        if (parsed != null) {
          _byDoc.putIfAbsent(parsed.documentId, () => {})[parsed.sourcePage] =
              parsed;
        }
      }
    } catch (_) {}
  }

  int indexedPageCount(String documentId) => _byDoc[documentId]?.length ?? 0;

  SearchIndexState stateForDocument(String documentId, {int? totalPages}) {
    final count = indexedPageCount(documentId);
    if (count == 0) return SearchIndexState.notIndexed;
    if (totalPages != null && totalPages > 0 && count >= totalPages) {
      return SearchIndexState.ready;
    }
    return SearchIndexState.partial;
  }

  Future<void> upsertPage({
    required String documentId,
    required int sourcePage,
    required String text,
    String source = 'text',
  }) async {
    final trimmed = text.trim();
    if (documentId.isEmpty || sourcePage < 1 || trimmed.isEmpty) return;
    final clipped = trimmed.length > maxCharsPerPage
        ? trimmed.substring(0, maxCharsPerPage)
        : trimmed;
    final pages = _byDoc.putIfAbsent(documentId, () => {});
    final existing = pages[sourcePage];
    if (existing != null &&
        existing.text == clipped &&
        existing.source == source) {
      return;
    }
    pages[sourcePage] = SearchIndexedPage(
      documentId: documentId,
      sourcePage: sourcePage,
      source: source == 'ocr' ? 'ocr' : 'text',
      text: clipped,
      indexedAtUtc: DateTime.now().toUtc(),
    );
    if (pages.length > maxIndexedPagesPerDoc) {
      final sorted = pages.values.toList()
        ..sort((a, b) => a.indexedAtUtc.compareTo(b.indexedAtUtc));
      pages.remove(sorted.first.sourcePage);
    }
    _enforceGlobalCap();
    await _persist();
  }

  void _enforceGlobalCap() {
    var total = 0;
    for (final m in _byDoc.values) {
      total += m.length;
    }
    if (total <= maxTotalPages) return;
    final all = <SearchIndexedPage>[for (final m in _byDoc.values) ...m.values]
      ..sort((a, b) => a.indexedAtUtc.compareTo(b.indexedAtUtc));
    final toDrop = total - maxTotalPages;
    for (var i = 0; i < toDrop; i++) {
      final p = all[i];
      _byDoc[p.documentId]?.remove(p.sourcePage);
      if (_byDoc[p.documentId]?.isEmpty == true) {
        _byDoc.remove(p.documentId);
      }
    }
  }

  List<GlobalSearchResult> searchPassages(
    String rawQuery, {
    required String Function(String docId) titleForDoc,
    required String Function(String docId) pathForDoc,
    String? documentIdFilter,
    int limit = 25,
    int offset = 0,
  }) {
    final normalizedQuery = normalizeSearchQuery(rawQuery);
    if (normalizedQuery.isEmpty) return const [];

    final matches = <GlobalSearchResult>[];
    for (final entry in _byDoc.entries) {
      if (documentIdFilter != null && entry.key != documentIdFilter) continue;
      final pageNumbers = entry.value.keys.toList()..sort();
      for (final p in pageNumbers) {
        final page = entry.value[p]!;
        final hits = findNormalizedMatches(page.text, rawQuery, maxMatches: 1);
        if (hits.isEmpty) continue;
        final hit = hits.first;
        final snip = buildHighlightedSnippet(page.text, hit.start, hit.end);
        matches.add(
          GlobalSearchResult(
            kind: GlobalSearchResultKind.passage,
            documentId: entry.key,
            documentTitle: titleForDoc(entry.key),
            documentPath: pathForDoc(entry.key),
            sourcePage: p,
            snippet: snip.snippet,
            matchStart: snip.start,
            matchEnd: snip.end,
            source: page.source,
          ),
        );
      }
    }
    if (offset >= matches.length) return const [];
    final end = (offset + limit).clamp(offset, matches.length);
    return matches.sublist(offset, end);
  }

  Future<void> deleteDocument(String documentId) async {
    if (_byDoc.remove(documentId) != null) {
      await _persist();
    }
  }

  Future<void> clearAll() async {
    _byDoc.clear();
    await _prefs.remove(storageKey);
    if (!_changes.isClosed) _changes.add(null);
  }

  Future<void> _persist() async {
    final flat = <Map<String, dynamic>>[
      for (final m in _byDoc.values)
        for (final p in m.values) p.toJson(),
    ];
    final ok = await _prefs.setString(storageKey, jsonEncode(flat));
    if (!ok) throw StateError('Could not save offline search index');
    if (!_changes.isClosed) _changes.add(null);
  }

  void dispose() {
    unawaited(_changes.close());
  }
}
