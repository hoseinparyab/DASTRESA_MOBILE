import 'dart:convert';

import 'package:dastresa_mobile/features/annotations/data/mappers/adaptive_annotation_mapper.dart';
import 'package:dastresa_mobile/features/annotations/data/repositories/shared_prefs_annotation_repository.dart';
import 'package:dastresa_mobile/features/annotations/domain/entities/document_anchor.dart';
import 'package:dastresa_mobile/features/pdf_reader/adaptive_reading/adaptive_document.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('SharedPrefsAnnotationRepository legacy compatibility', () {
    test(
      'loads legacy AdaptiveAnnotationStore records without data loss',
      () async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final legacy = AdaptiveAnnotation(
          id: 'bm-legacy-1',
          kind: AdaptiveAnnotationKind.bookmark,
          anchor: const AdaptiveAnchor(
            blockId: 'b-10',
            blockOffset: 3,
            sourcePage: 7,
            sourceStart: 12,
            sourceEnd: 35,
            quote: 'نشانک قدیمی فارسی',
          ),
          createdAt: DateTime.utc(2026, 12, 10, 9, 30),
          note: 'توضیح قدیمی',
        );
        await AdaptiveAnnotationStore.save('doc-hash-1', legacy, prefs: prefs);

        final repo = SharedPrefsAnnotationRepository(prefs);
        addTearDown(repo.dispose);
        final loaded = await repo.loadForDocument('doc-hash-1');

        expect(loaded, hasLength(1));
        expect(loaded.first.id, 'bm-legacy-1');
        expect(loaded.first.kind, AnnotationKind.bookmark);
        expect(loaded.first.anchor.sourcePage, 7);
        expect(loaded.first.anchor.sourceStart, 12);
        expect(loaded.first.anchor.sourceEnd, 35);
        expect(loaded.first.anchor.quote, 'نشانک قدیمی فارسی');
        expect(loaded.first.note, 'توضیح قدیمی');
      },
    );

    test(
      'writes JSON readable back by legacy AdaptiveAnnotationStore',
      () async {
        final prefs = await SharedPreferences.getInstance();
        final repo = SharedPrefsAnnotationRepository(prefs);
        addTearDown(repo.dispose);

        final changedDocs = <DocumentId>[];
        final sub = repo.changes.listen(changedDocs.add);
        addTearDown(sub.cancel);

        final annotation = DocumentAnnotation(
          id: 'nt-new-1',
          kind: AnnotationKind.note,
          anchor: const DocumentAnchor(
            blockId: 'pdf-page-2',
            blockOffset: 0,
            sourcePage: 2,
            sourceStart: 4,
            sourceEnd: 24,
            quote: 'جمله انتخاب‌شده',
          ),
          createdAt: DateTime.utc(2026, 12, 31, 6, 0),
          note: 'یادداشت جدید',
        );
        await repo.save('doc-hash-2', annotation);

        final legacyRead = await AdaptiveAnnotationStore.loadForDocument(
          'doc-hash-2',
          prefs: prefs,
        );
        expect(legacyRead, hasLength(1));
        expect(legacyRead.first.id, 'nt-new-1');
        expect(legacyRead.first.kind, AdaptiveAnnotationKind.note);
        expect(legacyRead.first.note, 'یادداشت جدید');
        expect(changedDocs, ['doc-hash-2']);

        await repo.remove('doc-hash-2', 'nt-new-1');
        expect(
          await AdaptiveAnnotationStore.loadForDocument(
            'doc-hash-2',
            prefs: prefs,
          ),
          isEmpty,
        );
      },
    );

    test(
      'skips malformed entries while preserving valid annotations',
      () async {
        final prefs = await SharedPreferences.getInstance();
        final valid = {
          'id': 'bm-ok',
          'kind': 'bookmark',
          'anchor': {
            'blockId': 'pdf-page-1',
            'blockOffset': 0,
            'sourcePage': 1,
            'sourceStart': 0,
            'sourceEnd': 8,
            'quote': 'معتبر',
          },
          'createdAt': '2026-12-30T10:00:00.000Z',
        };
        await prefs.setString(
          SharedPrefsAnnotationRepository.storageKey('doc-corrupt'),
          jsonEncode([
            valid,
            {'broken': true},
            'garbage',
          ]),
        );

        final repo = SharedPrefsAnnotationRepository(prefs);
        addTearDown(repo.dispose);
        final loaded = await repo.loadForDocument('doc-corrupt');
        expect(loaded, hasLength(1));
        expect(loaded.first.id, 'bm-ok');
      },
    );
  });

  group('SharedPrefsReadingPositionRepository & mapper', () {
    test(
      'preserves reading positions across legacy and repository APIs',
      () async {
        final prefs = await SharedPreferences.getInstance();
        final repo = SharedPrefsReadingPositionRepository(prefs);
        const anchor = DocumentAnchor(
          blockId: 'b-4',
          blockOffset: 10,
          sourcePage: 12,
          sourceStart: 40,
          sourceEnd: 88,
          quote: 'موقعیت مطالعه',
        );
        await repo.save('doc-pos', anchor);

        final legacy = await AdaptivePositionStore.load(
          'doc-pos',
          prefs: prefs,
        );
        expect(legacy, isNotNull);
        expect(legacy!.sourcePage, 12);
        expect(toDomainAnchor(legacy).sourceStart, 40);

        final loaded = await repo.load('doc-pos');
        expect(loaded, isNotNull);
        expect(loaded!.quote, 'موقعیت مطالعه');

        await repo.clear('doc-pos');
        expect(await repo.load('doc-pos'), isNull);
      },
    );
  });
}
