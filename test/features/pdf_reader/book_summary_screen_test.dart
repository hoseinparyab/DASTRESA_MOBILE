import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:dastresa_mobile/app/providers.dart';
import 'package:dastresa_mobile/core/contracts/saved_quote_repository.dart';
import 'package:dastresa_mobile/core/models/app_settings.dart';
import 'package:dastresa_mobile/core/settings/settings_controller.dart';
import 'package:dastresa_mobile/core/settings/settings_repository.dart';
import 'package:dastresa_mobile/core/utils/hash_utils.dart';
import 'package:dastresa_mobile/features/pdf_reader/book_summary_screen.dart';
import 'package:dastresa_mobile/features/reading_progress/data/repositories/shared_prefs_reading_progress_repository.dart';
import 'package:dastresa_mobile/features/reading_progress/domain/entities/reading_progress.dart';
import 'package:dastresa_mobile/features/study_analytics/data/repositories/shared_prefs_study_analytics_repository.dart';
import 'package:dastresa_mobile/features/study_analytics/domain/entities/study_models.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
    'BookSummaryScreen displays title, page progress, study time, highlights and notes',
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

      const path = '/tmp/sample_history.pdf';
      final docId = sha256Hex(path);
      await progressRepo.save(
        ReadingProgress(
          documentId: docId,
          lastPath: path,
          lastSourcePage: 14,
          sourcePageCount: 42,
          status: ReadingStatus.inProgress,
          updatedAtUtc: DateTime.utc(2026, 12, 31),
        ),
      );
      await studyRepo.upsertCheckpoint(
        session: StudySession(
          id: 's1',
          documentId: docId,
          mode: StudyMode.regular,
          startedAtUtc: DateTime.utc(2026, 12, 30, 10),
          endedAtUtc: DateTime.utc(2026, 12, 30, 11, 25),
          activeDurationMs: 85 * 60 * 1000, // 1h 25m
          state: StudySessionState.finished,
        ),
        newSegments: const [],
      );

      final quotesRepo = _StaticQuotesRepo([
        SavedQuoteEntry(
          text: 'نکته مهم درباره تاریخ معاصر.',
          documentTitle: 'تاریخ معاصر',
          documentPath: path,
          documentId: docId,
          pageNumber: 10,
          totalPages: 42,
          badgeColorValue: 0xFFFDE047,
          kind: 'highlight',
          targetRects: const [(left: 0.1, top: 0.15, right: 0.9, bottom: 0.2)],
        ),
        SavedQuoteEntry(
          text: 'این بخش برای آزمون مهم است.',
          documentTitle: 'تاریخ معاصر',
          documentPath: path,
          documentId: docId,
          pageNumber: 12,
          totalPages: 42,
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
            home: BookSummaryScreen(
              path: path,
              title: 'تاریخ معاصر.pdf',
              initialPage: 14,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('تاریخ معاصر'), findsOneWidget);
      expect(find.text('صفحه ۱۴ از ۴۲'), findsOneWidget);
      expect(find.text('۱ ساعت و ۲۵ دقیقه'), findsOneWidget);
      expect(find.text('۲ مورد'), findsOneWidget);
      expect(find.text('۲۸ صفحه باقی‌مانده'), findsOneWidget);
      expect(find.text('نکته مهم درباره تاریخ معاصر.'), findsOneWidget);
      expect(find.text('این بخش برای آزمون مهم است.'), findsOneWidget);
      expect(find.text('هایلایت • صفحه ۱۰ از ۴۲ • بالای صفحه'), findsOneWidget);
      expect(find.text('ادامهٔ مطالعه از صفحه ۱۴'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('book_summary_start_over')),
        findsOneWidget,
      );
    },
  );
}
