import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/contracts/saved_quote_repository.dart';
import '../core/contracts/speech_engine.dart';
import '../core/contracts/summary_provider.dart';
import '../core/contracts/word_meaning_provider.dart';
import '../core/models/app_settings.dart';
import '../core/settings/secure_config_store.dart';
import '../core/settings/settings_controller.dart';
import '../core/settings/settings_repository.dart';
import '../features/annotations/data/repositories/shared_prefs_annotation_repository.dart';
import '../features/annotations/data/repositories/shared_prefs_hub_loader.dart';
import '../features/annotations/domain/repositories/annotation_repository.dart';
import '../features/annotations/domain/use_cases/toggle_page_bookmark.dart';
import '../features/device_library/device_pdf_controller.dart';
import '../features/device_library/device_pdf_service.dart';
import '../features/dictionary/gemini_word_meaning_client.dart';
import '../features/reading_profiles/data/repositories/shared_prefs_book_profile_repository.dart';
import '../features/reading_progress/data/repositories/shared_prefs_reading_progress_repository.dart';
import '../features/reading_progress/domain/repositories/reading_progress_repository.dart';
import '../features/search/data/repositories/shared_prefs_search_index_repository.dart';
import '../features/study_analytics/data/repositories/shared_prefs_study_analytics_repository.dart';
import '../features/study_analytics/domain/repositories/study_analytics_repository.dart';
import '../features/study_analytics/domain/services/study_session_tracker.dart';
import '../features/highlight/saved_quote_repository.dart';
import '../features/summary/summary_client.dart';
import '../features/tts/dastresa_audio_handler.dart';
import '../features/tts/gradio_tts_client.dart';
import '../features/tts/neural_speech_engine.dart';
import '../features/tts/tts_cache.dart';

/// Overridden in `main()` after `SharedPreferences.getInstance()`.
final sharedPreferencesProvider = Provider<SharedPreferences>(
  (ref) => throw StateError('sharedPreferencesProvider was not overridden'),
);

/// Overridden in `main()` after creating the cache directory.
final ttsCacheProvider = Provider<TtsCache>(
  (ref) => throw StateError('ttsCacheProvider was not overridden'),
);

/// Overridden in `main()` after `AudioService.init()`.
final audioHandlerProvider = Provider<DastresaAudioHandler?>((ref) => null);

final secureConfigStoreProvider = Provider<SecureConfigStore>(
  (ref) => SecureConfigStore(),
);

final settingsRepositoryProvider = Provider<SettingsRepository>(
  (ref) => SettingsRepository(ref.watch(sharedPreferencesProvider)),
);

final settingsControllerProvider =
    StateNotifierProvider<SettingsController, AppSettings>(
      (ref) => SettingsController(ref.watch(settingsRepositoryProvider)),
    );

final ttsClientProvider = Provider<GradioTtsClient>(
  (ref) => GradioTtsClient(
    secrets: ref.watch(secureConfigStoreProvider),
    cache: ref.watch(ttsCacheProvider),
  ),
);

final speechEngineProvider = Provider<SpeechEngine>((ref) {
  final engine = NeuralSpeechEngine(
    client: ref.watch(ttsClientProvider),
    audioHandler: ref.watch(audioHandlerProvider),
  );
  ref.onDispose(() {
    engine.dispose();
  });
  return engine;
});

final summaryProvider = Provider<SummaryProvider>(
  (ref) => DastresaSummaryClient(ref.watch(secureConfigStoreProvider)),
);

final wordMeaningProvider = Provider<WordMeaningProvider>(
  (ref) => GeminiWordMeaningClient(ref.watch(secureConfigStoreProvider)),
);

final savedQuoteRepositoryProvider = Provider<SavedQuoteRepository>((ref) {
  final repository = SharedPrefsSavedQuoteRepository(
    ref.watch(sharedPreferencesProvider),
    progressRepository: ref.watch(readingProgressRepositoryProvider),
    annotationRepository: ref.watch(annotationRepositoryProvider),
  );
  ref.onDispose(repository.dispose);
  return repository;
});

final savedQuotesProvider =
    StateNotifierProvider<
      SavedQuotesController,
      AsyncValue<List<SavedQuoteEntry>>
    >(
      (ref) => SavedQuotesController(
        ref.watch(savedQuoteRepositoryProvider),
        () => ref.read(settingsControllerProvider).recentDocuments,
      ),
    );

final annotationRepositoryProvider = Provider<AnnotationRepository>((ref) {
  final repository = SharedPrefsAnnotationRepository(
    ref.watch(sharedPreferencesProvider),
  );
  ref.onDispose(repository.dispose);
  return repository;
});

final readingPositionRepositoryProvider = Provider<ReadingPositionRepository>((
  ref,
) {
  return SharedPrefsReadingPositionRepository(
    ref.watch(sharedPreferencesProvider),
  );
});

final togglePageBookmarkProvider = Provider<TogglePageBookmark>(
  (ref) => TogglePageBookmark(ref.watch(annotationRepositoryProvider)),
);

final readingProgressRepositoryProvider = Provider<ReadingProgressRepository>((
  ref,
) {
  final repository = SharedPrefsReadingProgressRepository(
    ref.watch(sharedPreferencesProvider),
  );
  ref.onDispose(repository.dispose);
  return repository;
});

/// Increments whenever persisted reading progress changes so Library/History
/// rebuild immediately without polling or reopening documents.
final readingProgressRevisionProvider = StreamProvider<int>((ref) async* {
  final repo = ref.watch(readingProgressRepositoryProvider);
  var rev = 0;
  yield rev;
  await for (final _ in repo.changes) {
    yield ++rev;
  }
});

final studyAnalyticsRepositoryProvider = Provider<StudyAnalyticsRepository>((
  ref,
) {
  final repository = SharedPrefsStudyAnalyticsRepository(
    ref.watch(sharedPreferencesProvider),
  );
  ref.onDispose(repository.dispose);
  return repository;
});

final studyAnalyticsRevisionProvider = StreamProvider<int>((ref) async* {
  final repo = ref.watch(studyAnalyticsRepositoryProvider);
  var rev = 0;
  yield rev;
  await for (final _ in repo.changes) {
    yield ++rev;
  }
});

final studyTrackerProvider = Provider<StudySessionTracker>((ref) {
  final tracker = StudySessionTracker(
    repository: ref.watch(studyAnalyticsRepositoryProvider),
  );
  ref.onDispose(tracker.dispose);
  return tracker;
});

final unifiedNotesHubProvider = Provider<UnifiedNotesHubService>(
  (ref) => UnifiedNotesHubService(
    prefs: ref.watch(sharedPreferencesProvider),
    annotations: ref.watch(annotationRepositoryProvider),
    progress: ref.watch(readingProgressRepositoryProvider),
  ),
);

final bookProfileRepositoryProvider = Provider<BookReadingProfileRepository>((
  ref,
) {
  final repo = BookReadingProfileRepository(
    ref.watch(sharedPreferencesProvider),
  );
  ref.onDispose(repo.dispose);
  return repo;
});

final bookProfileRevisionProvider = StreamProvider<int>((ref) async* {
  final repo = ref.watch(bookProfileRepositoryProvider);
  var rev = 0;
  yield rev;
  await for (final _ in repo.changes) {
    yield ++rev;
  }
});

final searchIndexRepositoryProvider =
    Provider<SharedPrefsSearchIndexRepository>((ref) {
      final repo = SharedPrefsSearchIndexRepository(
        ref.watch(sharedPreferencesProvider),
      );
      ref.onDispose(repo.dispose);
      return repo;
    });

final devicePdfServiceProvider = Provider<DevicePdfService>(
  (_) => const DevicePdfService(),
);

final deviceLibraryControllerProvider =
    StateNotifierProvider<DeviceLibraryController, DeviceLibraryState>(
      (ref) => DeviceLibraryController(ref.watch(devicePdfServiceProvider)),
    );
