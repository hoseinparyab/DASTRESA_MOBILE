import 'package:dastresa_mobile/features/search/data/repositories/shared_prefs_search_index_repository.dart';
import 'package:dastresa_mobile/features/search/domain/entities/search_models.dart';
import 'package:dastresa_mobile/features/search/domain/persian_search_normalizer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Persian search normalization & exact span mapping', () {
    test(
      'matches Arabic Yeh/Kaf, diacritics, ZWNJ, and Persian/Latin numerals',
      () {
        const original = 'كتابِ آموزشیِ می‌رود در صفحهٔ ۴۲ با Flutter 3.50!';
        final hits1 = findNormalizedMatches(original, 'کتاب');
        expect(hits1, isNotEmpty);
        expect(original.substring(hits1.first.start, hits1.first.end), 'كتاب');

        final hits2 = findNormalizedMatches(original, 'مي رود');
        expect(hits2, isNotEmpty);
        expect(
          original.substring(hits2.first.start, hits2.first.end),
          'می‌رود',
        );

        final hits3 = findNormalizedMatches(original, '42');
        expect(hits3, isNotEmpty);
        expect(original.substring(hits3.first.start, hits3.first.end), '۴۲');

        final hits4 = findNormalizedMatches(original, 'flutter 3.50');
        expect(hits4, isNotEmpty);
        expect(
          original.substring(hits4.first.start, hits4.first.end),
          'Flutter 3.50',
        );
      },
    );

    test(
      'buildHighlightedSnippet preserves original text and offset bounds',
      () {
        const text = 'پیش‌گفتار کتاب درباره خواندن آرام و دسترس‌پذیر است.';
        final hits = findNormalizedMatches(text, 'دسترس پذیر');
        final snip = buildHighlightedSnippet(
          text,
          hits.first.start,
          hits.first.end,
          radius: 10,
        );
        expect(snip.snippet.substring(snip.start, snip.end), 'دسترس‌پذیر');
      },
    );
  });

  group('SharedPrefsSearchIndexRepository', () {
    test(
      'tracks index states, searches offline, paginates, and deletes cleanly',
      () async {
        final prefs = await SharedPreferences.getInstance();
        final repo = SharedPrefsSearchIndexRepository(prefs);
        addTearDown(repo.dispose);

        expect(
          repo.stateForDocument('doc-1', totalPages: 2),
          SearchIndexState.notIndexed,
        );

        await repo.upsertPage(
          documentId: 'doc-1',
          sourcePage: 1,
          text: 'مقدمه درباره فلسفه و سیاست در خاورمیانه.',
          source: 'text',
        );
        expect(
          repo.stateForDocument('doc-1', totalPages: 2),
          SearchIndexState.partial,
        );

        await repo.upsertPage(
          documentId: 'doc-1',
          sourcePage: 2,
          text: 'فصل دوم درباره سیاست روزمره و زندگی است.',
          source: 'ocr',
        );
        expect(
          repo.stateForDocument('doc-1', totalPages: 2),
          SearchIndexState.ready,
        );

        final page1Results = repo.searchPassages(
          'سیاست',
          titleForDoc: (_) => 'زندگی به مثابه سیاست',
          pathForDoc: (_) => '/life.pdf',
          limit: 1,
          offset: 0,
        );
        expect(page1Results.length, 1);
        expect(page1Results.first.sourcePage, 1);

        final page2Results = repo.searchPassages(
          'سیاست',
          titleForDoc: (_) => 'زندگی به مثابه سیاست',
          pathForDoc: (_) => '/life.pdf',
          limit: 1,
          offset: 1,
        );
        expect(page2Results.length, 1);
        expect(page2Results.first.sourcePage, 2);
        expect(page2Results.first.source, 'ocr');

        await repo.deleteDocument('doc-1');
        expect(repo.indexedPageCount('doc-1'), 0);
        expect(
          repo.stateForDocument('doc-1', totalPages: 2),
          SearchIndexState.notIndexed,
        );
      },
    );
  });
}
