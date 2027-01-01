import 'package:dastresa_mobile/core/models/app_settings.dart';
import 'package:dastresa_mobile/features/reading_profiles/data/repositories/shared_prefs_book_profile_repository.dart';
import 'package:dastresa_mobile/features/reading_profiles/domain/entities/book_reading_profile.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('BookReadingProfile merges overrides and persists per book', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final repo = BookReadingProfileRepository(prefs);
    addTearDown(repo.dispose);

    var revisions = 0;
    final sub = repo.changes.listen((_) => revisions++);
    addTearDown(sub.cancel);

    const global = AppSettings(
      fontScale: 1.0,
      themeId: ReaderThemeId.light,
      invertPdf: false,
      highContrastPdf: false,
      paperMode: false,
      showReadingRuler: false,
    );

    final bookA = BookReadingProfile(
      documentId: 'doc_a',
      fontScale: 1.6,
      themeId: ReaderThemeId.sepia,
      paperMode: true,
      showReadingRuler: true,
      pdfBrightness: -0.1,
      pdfContrast: 1.25,
      pdfZoomFactor: 1.4,
      updatedAtUtc: DateTime.utc(2027, 1, 1),
    );
    await repo.save(bookA);
    await Future<void>.delayed(Duration.zero);

    expect(revisions, 1);
    final loadedA = repo.loadSync('doc_a')!;
    expect(loadedA.pdfZoomFactor, closeTo(1.4, 1e-6));
    expect(loadedA.paperMode, isTrue);

    final effectiveA = loadedA.applyTo(global);
    expect(effectiveA.fontScale, closeTo(1.6, 1e-6));
    expect(effectiveA.themeId, ReaderThemeId.sepia);
    expect(effectiveA.paperMode, isTrue);
    expect(effectiveA.showReadingRuler, isTrue);
    expect(effectiveA.pdfBrightness, closeTo(-0.1, 1e-6));
    expect(effectiveA.pdfContrast, closeTo(1.25, 1e-6));
    // Global remains untouched.
    expect(global.themeId, ReaderThemeId.light);
    expect(global.paperMode, isFalse);

    // Updating a single field preserves all other book overrides.
    await repo.save(loadedA.copyWith(fontScale: 2.0, paperMode: false));
    final reloaded = BookReadingProfileRepository(prefs);
    addTearDown(reloaded.dispose);
    final updatedA = reloaded.loadSync('doc_a')!;
    expect(updatedA.fontScale, closeTo(2.0, 1e-6));
    expect(updatedA.paperMode, isFalse);
    expect(updatedA.themeId, ReaderThemeId.sepia);
    expect(updatedA.pdfZoomFactor, closeTo(1.4, 1e-6));

    // Book B stays completely independent.
    expect(reloaded.loadSync('doc_b'), isNull);
    await repo.save(
      BookReadingProfile(
        documentId: 'doc_b',
        themeId: ReaderThemeId.dark,
        invertPdf: true,
        updatedAtUtc: DateTime.utc(2027, 1, 1),
      ),
    );
    await repo.reset('doc_a');
    expect(repo.loadSync('doc_a'), isNull);
    expect(repo.loadSync('doc_b')?.themeId, ReaderThemeId.dark);
  });
}
