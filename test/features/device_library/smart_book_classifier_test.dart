import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:dastresa_mobile/app/providers.dart';
import 'package:dastresa_mobile/core/contracts/saved_quote_repository.dart';
import 'package:dastresa_mobile/core/models/app_settings.dart';
import 'package:dastresa_mobile/core/settings/settings_controller.dart';
import 'package:dastresa_mobile/core/settings/settings_repository.dart';
import 'package:dastresa_mobile/features/device_library/smart_book_classifier.dart';
import 'package:dastresa_mobile/features/home/library_tab.dart';
import 'package:dastresa_mobile/features/reading_progress/data/repositories/shared_prefs_reading_progress_repository.dart';
import 'package:dastresa_mobile/features/reading_progress/domain/entities/reading_progress.dart';
import 'package:dastresa_mobile/features/study_analytics/data/repositories/shared_prefs_study_analytics_repository.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _EmptyQuotesRepo implements SavedQuoteRepository {
  @override
  Stream<void> get changes => const Stream<void>.empty();

  @override
  Future<List<SavedQuoteEntry>> loadAll({
    required List<RecentDocument> recentDocuments,
  }) async => const [];

  @override
  void dispose() {}
}

void main() {
  test('classifyBook detects Persian and English categories accurately', () {
    expect(
      classifyBook(title: 'هوش-مصنوعی-در-خدمت-سلطه.pdf'),
      BookCategory.scienceTech,
    );
    expect(
      classifyBook(title: 'Life-as-Politics_Engare.net_.pdf'),
      BookCategory.historyPolitics,
    );
    expect(
      classifyBook(title: 'رمان کلاسیک فارسی.pdf'),
      BookCategory.literature,
    );
    expect(
      classifyBook(title: 'Atomic_Habits_Summary.pdf'),
      BookCategory.psychology,
    );
    expect(
      classifyBook(title: 'فاکتور خرید ماهانه.pdf'),
      BookCategory.documents,
    );
    expect(classifyBook(title: 'کتاب اقتصاد کلان.pdf'), BookCategory.business);
    expect(
      classifyBook(title: 'جزوه درس الگوریتم.pdf'),
      BookCategory.education,
    );
    expect(classifyBook(title: 'random_scan_12345.pdf'), BookCategory.other);
  });

  testWidgets(
    'LibraryTab supports smart category grouping, category filter chips, and sort sheet',
    (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(800, 1400);
      addTearDown(tester.view.reset);

      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final settingsRepo = SettingsRepository(prefs);
      final progressRepo = SharedPrefsReadingProgressRepository(prefs);
      final studyRepo = SharedPrefsStudyAnalyticsRepository(prefs);
      addTearDown(progressRepo.dispose);
      addTearDown(studyRepo.dispose);

      await settingsRepo.save(
        AppSettings(
          recentDocuments: [
            RecentDocument(
              path: '/tmp/ai.pdf',
              title: 'هوش مصنوعی و آینده.pdf',
              lastPage: 2,
              lastOpenedAt: DateTime.utc(2026, 12, 31),
            ),
            RecentDocument(
              path: '/tmp/politics.pdf',
              title: 'Life-as-Politics.pdf',
              lastPage: 5,
              lastOpenedAt: DateTime.utc(2026, 12, 30),
            ),
            RecentDocument(
              path: '/tmp/novel.pdf',
              title: 'داستان کوتاه شب.pdf',
              lastPage: 1,
              lastOpenedAt: DateTime.utc(2026, 12, 29),
            ),
          ],
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            settingsRepositoryProvider.overrideWithValue(settingsRepo),
            settingsControllerProvider.overrideWith(
              (_) => SettingsController(settingsRepo),
            ),
            readingProgressRepositoryProvider.overrideWithValue(progressRepo),
            studyAnalyticsRepositoryProvider.overrideWithValue(studyRepo),
            savedQuoteRepositoryProvider.overrideWithValue(_EmptyQuotesRepo()),
          ],
          child: const MaterialApp(
            locale: Locale('fa'),
            supportedLocales: [Locale('fa'), Locale('en')],
            localizationsDelegates: [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: LibraryTab(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Enable smart categories via 1-tap chip
      await tester.tap(find.byKey(const ValueKey('library_smart_group_chip')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('library_category_scienceTech')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('library_category_historyPolitics')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('library_category_literature')),
        findsOneWidget,
      );

      // Filter to Science & Tech only
      await tester.ensureVisible(
        find.byKey(const ValueKey('library_category_scienceTech')),
      );
      await tester.tap(
        find.byKey(const ValueKey('library_category_scienceTech')),
      );
      await tester.pumpAndSettle();
      expect(find.text('هوش مصنوعی و آینده'), findsOneWidget);
      expect(find.text('Life-as-Politics'), findsNothing);

      // Reset to All topics and open sort/group bottom sheet
      await tester.ensureVisible(
        find.byKey(const ValueKey('library_category_all')),
      );
      await tester.tap(find.byKey(const ValueKey('library_category_all')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('library_sort_button')));
      await tester.pumpAndSettle();

      expect(find.text('مرتب‌سازی بر اساس'), findsOneWidget);
      expect(find.text('دسته‌بندی و نمایش'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('library_sort_option_titleAsc')),
      );
      await tester.pumpAndSettle();
      final sortButton = tester.widget<IconButton>(
        find.byKey(const ValueKey('library_sort_button')),
      );
      expect(sortButton.tooltip, 'مرتب‌سازی: نام کتاب (الف تا ی)');
    },
  );

  test(
    'sortLibraryDocuments places only explicitly completed books at the end',
    () {
      final completedDoc = RecentDocument(
        path: '/tmp/completed.pdf',
        title: 'A - Completed.pdf',
        lastPage: 20,
        lastOpenedAt: DateTime.utc(2026, 12, 31),
      );
      final fullNotCheckedDoc = RecentDocument(
        path: '/tmp/full.pdf',
        title: 'C - 100pct Not Checked.pdf',
        lastPage: 20,
        lastOpenedAt: DateTime.utc(2026, 12, 29),
      );
      final activeDoc = RecentDocument(
        path: '/tmp/active.pdf',
        title: 'B - Active.pdf',
        lastPage: 5,
        lastOpenedAt: DateTime.utc(2026, 12, 30),
      );

      final progressByPath = <String, ReadingProgress?>{
        completedDoc.path: ReadingProgress(
          documentId: 'id-completed',
          lastPath: completedDoc.path,
          lastSourcePage: 20,
          sourcePageCount: 20,
          status: ReadingStatus.completed,
          updatedAtUtc: DateTime.utc(2026, 12, 31),
          completedAtUtc: DateTime.utc(2026, 12, 31),
        ),
        fullNotCheckedDoc.path: ReadingProgress(
          documentId: 'id-full',
          lastPath: fullNotCheckedDoc.path,
          lastSourcePage: 20,
          sourcePageCount: 20,
          status: ReadingStatus.inProgress,
          updatedAtUtc: DateTime.utc(2026, 12, 29),
        ),
        activeDoc.path: ReadingProgress(
          documentId: 'id-active',
          lastPath: activeDoc.path,
          lastSourcePage: 5,
          sourcePageCount: 20,
          status: ReadingStatus.inProgress,
          updatedAtUtc: DateTime.utc(2026, 12, 30),
        ),
      };

      final byRecent = sortLibraryDocuments(
        [completedDoc, fullNotCheckedDoc, activeDoc],
        sortMode: LibrarySortMode.recent,
        progressByPath: progressByPath,
        deviceByPath: const {},
        fa: true,
      );
      expect(byRecent.map((d) => d.path).toList(), [
        activeDoc.path,
        fullNotCheckedDoc.path,
        completedDoc.path,
      ]);

      final byTitle = sortLibraryDocuments(
        [completedDoc, fullNotCheckedDoc, activeDoc],
        sortMode: LibrarySortMode.titleAsc,
        progressByPath: progressByPath,
        deviceByPath: const {},
        fa: true,
      );
      expect(byTitle.map((d) => d.path).toList(), [
        activeDoc.path,
        fullNotCheckedDoc.path,
        completedDoc.path,
      ]);
    },
  );

  test(
    'sortLibraryDocuments places only explicitly completed books at the end',
    () {
      final completedDoc = RecentDocument(
        path: '/tmp/completed.pdf',
        title: 'A - Completed.pdf',
        lastPage: 20,
        lastOpenedAt: DateTime.utc(2026, 12, 31),
      );
      final fullNotCheckedDoc = RecentDocument(
        path: '/tmp/full.pdf',
        title: 'C - 100pct Not Checked.pdf',
        lastPage: 20,
        lastOpenedAt: DateTime.utc(2026, 12, 29),
      );
      final activeDoc = RecentDocument(
        path: '/tmp/active.pdf',
        title: 'B - Active.pdf',
        lastPage: 5,
        lastOpenedAt: DateTime.utc(2026, 12, 30),
      );

      final progressByPath = <String, ReadingProgress?>{
        completedDoc.path: ReadingProgress(
          documentId: 'id-completed',
          lastPath: completedDoc.path,
          lastSourcePage: 20,
          sourcePageCount: 20,
          status: ReadingStatus.completed,
          updatedAtUtc: DateTime.utc(2026, 12, 31),
          completedAtUtc: DateTime.utc(2026, 12, 31),
        ),
        fullNotCheckedDoc.path: ReadingProgress(
          documentId: 'id-full',
          lastPath: fullNotCheckedDoc.path,
          lastSourcePage: 20,
          sourcePageCount: 20,
          status: ReadingStatus.inProgress,
          updatedAtUtc: DateTime.utc(2026, 12, 29),
        ),
        activeDoc.path: ReadingProgress(
          documentId: 'id-active',
          lastPath: activeDoc.path,
          lastSourcePage: 5,
          sourcePageCount: 20,
          status: ReadingStatus.inProgress,
          updatedAtUtc: DateTime.utc(2026, 12, 30),
        ),
      };

      final byRecent = sortLibraryDocuments(
        [completedDoc, fullNotCheckedDoc, activeDoc],
        sortMode: LibrarySortMode.recent,
        progressByPath: progressByPath,
        deviceByPath: const {},
        fa: true,
      );
      expect(byRecent.map((d) => d.path).toList(), [
        activeDoc.path,
        fullNotCheckedDoc.path,
        completedDoc.path,
      ]);

      final byTitle = sortLibraryDocuments(
        [completedDoc, fullNotCheckedDoc, activeDoc],
        sortMode: LibrarySortMode.titleAsc,
        progressByPath: progressByPath,
        deviceByPath: const {},
        fa: true,
      );
      expect(byTitle.map((d) => d.path).toList(), [
        activeDoc.path,
        fullNotCheckedDoc.path,
        completedDoc.path,
      ]);
    },
  );
}
