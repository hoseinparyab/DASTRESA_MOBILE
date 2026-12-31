import 'package:dastresa_mobile/core/models/app_settings.dart';
import 'package:dastresa_mobile/features/reading_profiles/data/repositories/shared_prefs_book_profile_repository.dart';
import 'package:dastresa_mobile/features/reading_profiles/domain/entities/book_reading_profile.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('merges only explicit non-null book overrides and clamps values', () {
    const global = AppSettings(
      fontScale: 1.2,
      lineHeight: 1.8,
      themeId: ReaderThemeId.dark,
      paperMode: false,
    );
    final book = BookReadingProfile(
      documentId: 'doc-1',
      fontScale: 9.0, // clamped to 3.0
      themeId: ReaderThemeId.paper,
      paperMode: true,
      updatedAtUtc: DateTime.utc(2026, 12, 31),
    );

    final effective = book.applyTo(global);
    expect(effective.fontScale, 3.0);
    expect(effective.themeId, ReaderThemeId.paper);
    expect(effective.paperMode, isTrue);
    // Unset override inherits global default.
    expect(effective.lineHeight, 1.8);
  });

  test('persists independent profiles per book, ignores unknown fields, and resets cleanly', () async {
    final prefs = await SharedPreferences.getInstance();
    final repo = BookReadingProfileRepository(prefs);
    addTearDown(repo.dispose);

    await repo.save(
      BookReadingProfile(
        documentId: 'book-a',
        themeId: ReaderThemeId.sepia,
        fontScale: 1.6,
        updatedAtUtc: DateTime.utc(2026, 12, 31),
      ),
    );
    await repo.save(
      BookReadingProfile(
        documentId: 'book-b',
        themeId: ReaderThemeId.highContrast,
        updatedAtUtc: DateTime.utc(2026, 12, 31),
      ),
    );

    final reloaded = BookReadingProfileRepository(prefs);
    addTearDown(reloaded.dispose);
    expect(reloaded.loadSync('book-a')?.themeId, ReaderThemeId.sepia);
    expect(reloaded.loadSync('book-b')?.themeId, ReaderThemeId.highContrast);

    // Unknown JSON field ignored safely during parsing.
    final parsed = BookReadingProfile.fromJson({
      'documentId': 'book-c',
      'fontScale': 1.4,
      'futureField': 'ignored',
      'updatedAtUtc': '2026-12-31T00:00:00.000Z',
    });
    expect(parsed?.fontScale, 1.4);

    // Resetting book-a leaves book-b completely untouched.
    await reloaded.reset('book-a');
    expect(reloaded.loadSync('book-a'), isNull);
    expect(reloaded.loadSync('book-b')?.themeId, ReaderThemeId.highContrast);
  });
}
