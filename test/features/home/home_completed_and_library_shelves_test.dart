import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:dastresa_mobile/app/providers.dart';
import 'package:dastresa_mobile/core/contracts/saved_quote_repository.dart';
import 'package:dastresa_mobile/core/models/app_settings.dart';
import 'package:dastresa_mobile/core/settings/settings_controller.dart';
import 'package:dastresa_mobile/core/settings/settings_repository.dart';
import 'package:dastresa_mobile/core/utils/hash_utils.dart';
import 'package:dastresa_mobile/features/home/home_screen.dart';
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

class _StaticQuotesRepo implements SavedQuoteRepository {
  _StaticQuotesRepo(this.entries);

  final List<SavedQuoteEntry> entries;

  @override
  Stream<void> get changes => const Stream<void>.empty();

  @override
  Future<List<SavedQuoteEntry>> loadAll({
    required List<RecentDocument> recentDocuments,
  }) async => entries;

  @override
  void dispose() {}
}

void main() {
  testWidgets(
    'Home hero card guides user to Library when active book is completed',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final settingsRepo = SettingsRepository(prefs);
      final progressRepo = SharedPrefsReadingProgressRepository(prefs);
      final studyRepo = SharedPrefsStudyAnalyticsRepository(prefs);
      addTearDown(progressRepo.dispose);
      addTearDown(studyRepo.dispose);

      final doc = RecentDocument(
        path: '/tmp/book1.pdf',
        title: 'کتاب اول.pdf',
        lastPage: 40,
        lastOpenedAt: DateTime.utc(2026, 12, 31),
      );
      await settingsRepo.save(AppSettings(recentDocuments: [doc]));
      await progressRepo.save(
        ReadingProgress(
          documentId: sha256Hex(doc.path),
          lastPath: doc.path,
          lastSourcePage: 40,
          sourcePageCount: 40,
          status: ReadingStatus.completed,
          updatedAtUtc: DateTime.utc(2026, 12, 31),
          completedAtUtc: DateTime.utc(2026, 12, 31),
        ),
      );

      var openedLibrary = false;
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
          child: MaterialApp(
            locale: const Locale('fa'),
            supportedLocales: const [Locale('fa'), Locale('en')],
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: HomeScreen(onOpenLibrary: () => openedLibrary = true),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('مطالعه «کتاب اول» تمام شد!'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('home_completed_open_library')),
      );
      expect(openedLibrary, isTrue);
    },
  );

  testWidgets(
    'Library shelf filters show All, Queue, Completed, and Favorites correctly',
    (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(800, 1200);
      addTearDown(tester.view.reset);

      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final settingsRepo = SettingsRepository(prefs);
      final progressRepo = SharedPrefsReadingProgressRepository(prefs);
      final studyRepo = SharedPrefsStudyAnalyticsRepository(prefs);
      addTearDown(progressRepo.dispose);
      addTearDown(studyRepo.dispose);

      final docDone = RecentDocument(
        path: '/tmp/done.pdf',
        title: 'کتاب تمام‌شده.pdf',
        lastPage: 20,
        lastOpenedAt: DateTime.utc(2026, 12, 30),
      );
      final docQueued = RecentDocument(
        path: '/tmp/queue.pdf',
        title: 'کتاب در صف.pdf',
        lastPage: 1,
        lastOpenedAt: DateTime.utc(2026, 12, 29),
      );
      await settingsRepo.save(
        AppSettings(recentDocuments: [docDone, docQueued]),
      );
      await progressRepo.save(
        ReadingProgress(
          documentId: sha256Hex(docDone.path),
          lastPath: docDone.path,
          lastSourcePage: 20,
          sourcePageCount: 20,
          status: ReadingStatus.completed,
          isFavorite: true,
          updatedAtUtc: DateTime.utc(2026, 12, 30),
          completedAtUtc: DateTime.utc(2026, 12, 30),
        ),
      );
      await progressRepo.save(
        ReadingProgress(
          documentId: sha256Hex(docQueued.path),
          lastPath: docQueued.path,
          lastSourcePage: 1,
          sourcePageCount: 50,
          inReadingQueue: true,
          updatedAtUtc: DateTime.utc(2026, 12, 29),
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

      expect(find.text('کتاب تمام‌شده'), findsOneWidget);
      expect(find.text('کتاب در صف'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('library_shelf_queue')));
      await tester.pumpAndSettle();
      expect(find.text('کتاب در صف'), findsOneWidget);
      expect(find.text('کتاب تمام‌شده'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('library_shelf_completed')));
      await tester.pumpAndSettle();
      expect(find.text('کتاب تمام‌شده'), findsOneWidget);
      expect(find.text('کتاب در صف'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('library_shelf_favorites')));
      await tester.pumpAndSettle();
      expect(find.text('کتاب تمام‌شده'), findsOneWidget);
      expect(find.text('کتاب در صف'), findsNothing);
    },
  );

  testWidgets(
    'Library card exposes quick queue toggle button directly on the card',
    (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(800, 1200);
      addTearDown(tester.view.reset);

      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final settingsRepo = SettingsRepository(prefs);
      final progressRepo = SharedPrefsReadingProgressRepository(prefs);
      final studyRepo = SharedPrefsStudyAnalyticsRepository(prefs);
      addTearDown(progressRepo.dispose);
      addTearDown(studyRepo.dispose);

      final doc = RecentDocument(
        path: '/tmp/quick_queue.pdf',
        title: 'کتاب تست صف.pdf',
        lastPage: 3,
        lastOpenedAt: DateTime.utc(2026, 12, 31),
      );
      final docId = sha256Hex(doc.path);
      await settingsRepo.save(AppSettings(recentDocuments: [doc]));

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

      final queueToggle = find.byKey(ValueKey('library_queue_toggle_$docId'));
      expect(queueToggle, findsOneWidget);
      await tester.tap(queueToggle);
      await tester.pumpAndSettle();

      expect(progressRepo.findByPathSync(doc.path)?.inReadingQueue, isTrue);

      await tester.tap(find.byKey(const ValueKey('library_shelf_queue')));
      await tester.pumpAndSettle();
      expect(find.text('کتاب تست صف'), findsOneWidget);

      await tester.tap(queueToggle);
      await tester.pumpAndSettle();
      expect(progressRepo.findByPathSync(doc.path)?.inReadingQueue, isFalse);
      expect(find.text('کتاب تست صف'), findsNothing);
    },
  );

  testWidgets(
    'Home focuses on active book without Recent Documents and shows exact quote location',
    (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(800, 1000);
      addTearDown(tester.view.reset);

      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final settingsRepo = SettingsRepository(prefs);
      final progressRepo = SharedPrefsReadingProgressRepository(prefs);
      final studyRepo = SharedPrefsStudyAnalyticsRepository(prefs);
      addTearDown(progressRepo.dispose);
      addTearDown(studyRepo.dispose);

      final activeDoc = RecentDocument(
        path: '/tmp/active.pdf',
        title: 'فلسفه زندگی.pdf',
        lastPage: 12,
        lastOpenedAt: DateTime.utc(2026, 12, 31),
      );
      final olderDoc = RecentDocument(
        path: '/tmp/older.pdf',
        title: 'کتاب قدیمی.pdf',
        lastPage: 5,
        lastOpenedAt: DateTime.utc(2026, 12, 20),
      );
      await settingsRepo.save(
        AppSettings(recentDocuments: [activeDoc, olderDoc]),
      );
      await progressRepo.save(
        ReadingProgress(
          documentId: sha256Hex(activeDoc.path),
          lastPath: activeDoc.path,
          lastSourcePage: 12,
          sourcePageCount: 40,
          status: ReadingStatus.inProgress,
          updatedAtUtc: DateTime.utc(2026, 12, 31),
        ),
      );

      final quotesRepo = _StaticQuotesRepo([
        SavedQuoteEntry(
          text: 'این یک جملهٔ نمونه برای هایلایت است.',
          documentTitle: 'فلسفه زندگی',
          documentPath: activeDoc.path,
          documentId: sha256Hex(activeDoc.path),
          pageNumber: 12,
          totalPages: 40,
          badgeColorValue: 0xFFFDE047,
          kind: 'highlight',
          targetRects: const [(left: 0.1, top: 0.45, right: 0.9, bottom: 0.50)],
        ),
        const SavedQuoteEntry(
          text: 'گزیده بدون نام معتبر',
          documentTitle: 'abcdef1234567890abcdef1234567890abcdef1234567890abcdef1234567890',
          pageNumber: 3,
          badgeColorValue: 0xFFBFDBFE,
          kind: 'note',
        ),
      ]);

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
            savedQuoteRepositoryProvider.overrideWithValue(quotesRepo),
          ],
          child: const MaterialApp(
            locale: Locale('fa'),
            supportedLocales: [Locale('fa'), Locale('en')],
            localizationsDelegates: [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: HomeScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Recent Documents section removed from Home
      expect(find.text('اسناد اخیر'), findsNothing);
      expect(find.text('کتاب قدیمی'), findsNothing);

      // Active book progress and remaining pages shown
      expect(find.text('فلسفه زندگی'), findsWidgets);
      expect(find.text('۲۸ صفحه باقی‌مانده'), findsOneWidget);

      // Current book highlight shown with exact kind, page, total & region
      expect(find.text('گزیده‌های این کتاب'), findsOneWidget);
      expect(find.text('هایلایت'), findsOneWidget);
      expect(find.text('صفحه ۱۲ از ۴۰ • میانهٔ صفحه'), findsOneWidget);
      expect(find.text('برو به صفحه'), findsOneWidget);
    },
  );
}
