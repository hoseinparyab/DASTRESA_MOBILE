import 'package:dastresa_mobile/features/reading_progress/data/repositories/shared_prefs_reading_progress_repository.dart';
import 'package:dastresa_mobile/features/reading_progress/domain/entities/reading_progress.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('ReadingProgress math & lifecycle', () {
    test(
      'handles unopened and unknown page metadata without divide-by-zero',
      () {
        final p = ReadingProgress(
          documentId: 'doc-new',
          lastPath: '/tmp/a.pdf',
          updatedAtUtc: DateTime.utc(2026, 12, 31),
        );
        expect(p.isOpened, isFalse);
        expect(p.hasKnownPageCount, isFalse);
        expect(p.remainingAfterCurrent, isNull);
        expect(p.positionPercent, 0.0);
        expect(p.status, ReadingStatus.notStarted);
      },
    );

    test('computes 35% example (42 of 120, 78 remaining) accurately', () {
      final p =
          ReadingProgress(
            documentId: 'doc-120',
            lastPath: '/tmp/book.pdf',
            updatedAtUtc: DateTime.utc(2026, 12, 31),
          ).recordSettledPage(
            sourcePage: 42,
            pageCount: 120,
            nowUtc: DateTime.utc(2026, 12, 31, 6, 0),
          );
      expect(p.safeCurrentPage, 42);
      expect(p.remainingAfterCurrent, 78);
      expect(p.positionPercent, closeTo(35.0, 0.01));
      expect(p.status, ReadingStatus.inProgress);
      expect(p.viewedPageCount, 1);
    });

    test('single-page and final-page jump do not auto-complete', () {
      final single =
          ReadingProgress(
            documentId: 'doc-1',
            lastPath: '/tmp/one.pdf',
            updatedAtUtc: DateTime.utc(2026, 12, 31),
          ).recordSettledPage(
            sourcePage: 1,
            pageCount: 1,
            nowUtc: DateTime.utc(2026, 12, 31),
          );
      expect(single.remainingAfterCurrent, 0);
      expect(single.positionPercent, 100.0);
      expect(single.status, ReadingStatus.inProgress);

      final jumped = single.markCompleted(DateTime.utc(2026, 12, 31, 7, 0));
      expect(jumped.status, ReadingStatus.completed);
      expect(jumped.completedAtUtc, isNotNull);

      final reopened = jumped.reopen(DateTime.utc(2026, 12, 31, 8, 0));
      expect(reopened.status, ReadingStatus.inProgress);
      expect(reopened.completedAtUtc, isNull);
    });

    test('resume tracks last position while furthest tracks farthest page', () {
      final base =
          ReadingProgress(
                documentId: 'doc-jump',
                lastPath: '/tmp/j.pdf',
                updatedAtUtc: DateTime.utc(2026, 12, 31),
              )
              .recordSettledPage(
                sourcePage: 10,
                pageCount: 50,
                nowUtc: DateTime.utc(2026, 12, 31),
              )
              .recordSettledPage(
                sourcePage: 11,
                pageCount: 50,
                nowUtc: DateTime.utc(2026, 12, 31),
              )
              .recordSettledPage(
                sourcePage: 40,
                pageCount: 50,
                nowUtc: DateTime.utc(2026, 12, 31),
              )
              .recordSettledPage(
                sourcePage: 12,
                pageCount: 50,
                nowUtc: DateTime.utc(2026, 12, 31),
              );

      expect(base.lastSourcePage, 12);
      expect(base.furthestSourcePage, 40);
      expect(base.viewedPageCount, 4);
      expect(base.viewedRanges, [
        const PageRange(10, 12),
        const PageRange(40, 40),
      ]);
    });

    test('clamps page and viewed ranges when a PDF is shortened', () {
      final shortened =
          ReadingProgress(
                documentId: 'doc-short',
                lastPath: '/tmp/s.pdf',
                updatedAtUtc: DateTime.utc(2026, 12, 31),
              )
              .recordSettledPage(
                sourcePage: 20,
                pageCount: 30,
                nowUtc: DateTime.utc(2026, 12, 31),
              )
              .recordSettledPage(
                sourcePage: 25,
                pageCount: 10,
                nowUtc: DateTime.utc(2026, 12, 31),
              );

      expect(shortened.safeCurrentPage, 10);
      expect(shortened.sourcePageCount, 10);
      expect(shortened.viewedRanges, [const PageRange(10, 10)]);
    });
  });

  group('SharedPrefsReadingProgressRepository', () {
    test(
      'persists, reloads by id and path, and preserves reflow anchor',
      () async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final repo = SharedPrefsReadingProgressRepository(prefs);
        addTearDown(repo.dispose);

        final saved =
            ReadingProgress(
              documentId: 'sha-abc',
              lastPath: '/storage/emulated/0/book.pdf',
              updatedAtUtc: DateTime.utc(2026, 12, 31, 6, 0),
            ).recordSettledPage(
              sourcePage: 7,
              pageCount: 20,
              viewportOffset: 0.45,
              blockId: 'p7-b2',
              charOffset: 18,
              nowUtc: DateTime.utc(2026, 12, 31, 6, 5),
            );
        await repo.save(saved);

        final reloadedRepo = SharedPrefsReadingProgressRepository(prefs);
        addTearDown(reloadedRepo.dispose);
        final found = reloadedRepo.findByPathSync(
          '/storage/emulated/0/book.pdf',
        );
        expect(found, isNotNull);
        expect(found!.documentId, 'sha-abc');
        expect(found.safeCurrentPage, 7);
        expect(found.sourceBlockId, 'p7-b2');
        expect(found.sourceCharOffset, 18);
        expect(found.remainingAfterCurrent, 13);
      },
    );

    test(
      'toggles favorite and reading queue flags and clears queue on completion',
      () {
        final base = ReadingProgress(
          documentId: 'doc-shelf',
          lastPath: '/tmp/shelf.pdf',
          updatedAtUtc: DateTime.utc(2026, 12, 31),
        );
        final favQueued = base
            .toggleFavorite(DateTime.utc(2026, 12, 31, 7, 0))
            .toggleReadingQueue(DateTime.utc(2026, 12, 31, 7, 5));
        expect(favQueued.isFavorite, isTrue);
        expect(favQueued.inReadingQueue, isTrue);

        final roundTrip = ReadingProgress.fromJson(favQueued.toJson());
        expect(roundTrip?.isFavorite, isTrue);
        expect(roundTrip?.inReadingQueue, isTrue);

        final completed = favQueued.markCompleted(
          DateTime.utc(2026, 12, 31, 8, 0),
        );
        expect(completed.status, ReadingStatus.completed);
        expect(completed.isFavorite, isTrue);
        expect(completed.inReadingQueue, isFalse);
      },
    );

    test('toggles favorite and reading queue flags and clears queue on completion', () {
      final base = ReadingProgress(
        documentId: 'doc-shelf',
        lastPath: '/tmp/shelf.pdf',
        updatedAtUtc: DateTime.utc(2026, 12, 31),
      );
      final favQueued = base
          .toggleFavorite(DateTime.utc(2026, 12, 31, 7, 0))
          .toggleReadingQueue(DateTime.utc(2026, 12, 31, 7, 5));
      expect(favQueued.isFavorite, isTrue);
      expect(favQueued.inReadingQueue, isTrue);

      final roundTrip = ReadingProgress.fromJson(favQueued.toJson());
      expect(roundTrip?.isFavorite, isTrue);
      expect(roundTrip?.inReadingQueue, isTrue);

      final completed = favQueued.markCompleted(
        DateTime.utc(2026, 12, 31, 8, 0),
      );
      expect(completed.status, ReadingStatus.completed);
      expect(completed.isFavorite, isTrue);
      expect(completed.inReadingQueue, isFalse);
    });
  });
}
