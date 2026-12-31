import 'dart:async';

import 'package:dastresa_mobile/features/annotations/domain/entities/document_anchor.dart';
import 'package:dastresa_mobile/features/annotations/domain/repositories/annotation_repository.dart';
import 'package:dastresa_mobile/features/annotations/domain/use_cases/toggle_page_bookmark.dart';
import 'package:flutter_test/flutter_test.dart';

class _InMemoryAnnotationRepository implements AnnotationRepository {
  final Map<DocumentId, List<DocumentAnnotation>> _store = {};
  final StreamController<DocumentId> _changes =
      StreamController<DocumentId>.broadcast();

  @override
  Stream<DocumentId> get changes => _changes.stream;

  @override
  Future<List<DocumentAnnotation>> loadForDocument(
    DocumentId documentId,
  ) async {
    final items = [...?_store[documentId]];
    items.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return items;
  }

  @override
  Future<void> save(
    DocumentId documentId,
    DocumentAnnotation annotation,
  ) async {
    final items = _store.putIfAbsent(documentId, () => []);
    final index = items.indexWhere((e) => e.id == annotation.id);
    if (index >= 0) {
      items[index] = annotation;
    } else {
      items.add(annotation);
    }
    _changes.add(documentId);
  }

  @override
  Future<void> remove(DocumentId documentId, String annotationId) async {
    final items = _store[documentId];
    if (items == null) return;
    items.removeWhere((e) => e.id == annotationId);
    _changes.add(documentId);
  }

  @override
  void dispose() {
    unawaited(_changes.close());
  }
}

void main() {
  group('DocumentAnchor & DocumentAnnotation domain validation', () {
    test('normalizes negative offsets and inverted sourceEnd cleanly', () {
      final parsed = DocumentAnchor.fromJson({
        'blockId': 'b-1',
        'blockOffset': -5,
        'sourcePage': 3,
        'sourceStart': -2,
        'sourceEnd': -10,
        'quote': 'متن نمونه فارسی (RTL)',
      });
      expect(parsed, isNotNull);
      expect(parsed!.blockOffset, 0);
      expect(parsed.sourceStart, 0);
      expect(parsed.sourceEnd, 0);
      expect(parsed.sourcePage, 3);
      expect(parsed.quote, 'متن نمونه فارسی (RTL)');
    });

    test('rejects invalid page numbers, unknown kinds, and bad timestamps', () {
      expect(
        DocumentAnchor.fromJson({
          'blockId': 'b-1',
          'blockOffset': 0,
          'sourcePage': 0,
          'sourceStart': 0,
          'sourceEnd': 4,
          'quote': 'x',
        }),
        isNull,
      );
      expect(
        DocumentAnnotation.fromJson({
          'id': 'bm-1',
          'kind': 'unknown',
          'anchor': {
            'blockId': 'b-1',
            'blockOffset': 0,
            'sourcePage': 1,
            'sourceStart': 0,
            'sourceEnd': 4,
            'quote': 'x',
          },
          'createdAt': '2026-12-31T00:00:00.000Z',
        }),
        isNull,
      );
      expect(
        DocumentAnnotation.fromJson({
          'id': 'bm-1',
          'kind': 'bookmark',
          'anchor': {
            'blockId': 'b-1',
            'blockOffset': 0,
            'sourcePage': 1,
            'sourceStart': 0,
            'sourceEnd': 4,
            'quote': 'x',
          },
          'createdAt': 'not-a-date',
        }),
        isNull,
      );
    });
  });

  group('TogglePageBookmark use case', () {
    test(
      'adds a bookmark when absent and removes only same-page bookmarks',
      () async {
        final repo = _InMemoryAnnotationRepository();
        addTearDown(repo.dispose);
        final useCase = TogglePageBookmark(repo);

        // Seed a note on page 2 and a bookmark on page 5.
        await repo.save(
          'doc-1',
          DocumentAnnotation(
            id: 'nt-keep',
            kind: AnnotationKind.note,
            anchor: const DocumentAnchor(
              blockId: 'pdf-page-2',
              blockOffset: 0,
              sourcePage: 2,
              sourceStart: 0,
              sourceEnd: 10,
              quote: 'یادداشت',
            ),
            createdAt: DateTime.utc(2026, 12, 1),
            note: 'نکته مهم',
          ),
        );
        await repo.save(
          'doc-1',
          DocumentAnnotation(
            id: 'bm-other',
            kind: AnnotationKind.bookmark,
            anchor: const DocumentAnchor(
              blockId: 'pdf-page-5',
              blockOffset: 0,
              sourcePage: 5,
              sourceStart: 0,
              sourceEnd: 5,
              quote: 'صفحه ۵',
            ),
            createdAt: DateTime.utc(2026, 12, 2),
          ),
        );

        final added = await useCase(
          documentId: 'doc-1',
          sourcePage: 2,
          pageText: '   متن   صفحه دوم برای نشانک   ',
          fallbackLabel: 'صفحه ۲',
          now: DateTime.utc(2026, 12, 3),
        );
        expect(added.status, BookmarkToggleStatus.added);
        expect(added.annotation?.anchor.quote, 'متن صفحه دوم برای نشانک');
        expect((await repo.loadForDocument('doc-1')).length, 3);

        // Toggle again removes the page 2 bookmark, leaving note and page 5.
        final removed = await useCase(
          documentId: 'doc-1',
          sourcePage: 2,
          pageText: 'متن صفحه دوم',
          fallbackLabel: 'صفحه ۲',
        );
        expect(removed.status, BookmarkToggleStatus.removed);
        expect(removed.removedCount, 1);

        final remaining = await repo.loadForDocument('doc-1');
        expect(remaining.map((e) => e.id).toList(), ['nt-keep', 'bm-other']);
      },
    );

    test(
      'uses fallbackLabel when page text is empty (e.g. scanned page)',
      () async {
        final repo = _InMemoryAnnotationRepository();
        addTearDown(repo.dispose);
        final useCase = TogglePageBookmark(repo);

        final result = await useCase(
          documentId: 'doc-scan',
          sourcePage: 4,
          pageText: '   ',
          fallbackLabel: 'صفحه ۴',
        );
        expect(result.status, BookmarkToggleStatus.added);
        expect(result.annotation?.anchor.quote, 'صفحه ۴');
        expect(result.annotation?.anchor.sourceEnd, 1);
      },
    );
  });
}
