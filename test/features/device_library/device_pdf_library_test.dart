import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:dastresa_mobile/app/providers.dart';
import 'package:dastresa_mobile/core/contracts/saved_quote_repository.dart';
import 'package:dastresa_mobile/core/models/app_settings.dart';
import 'package:dastresa_mobile/core/settings/settings_controller.dart';
import 'package:dastresa_mobile/core/settings/settings_repository.dart';
import 'package:dastresa_mobile/core/utils/hash_utils.dart';
import 'package:dastresa_mobile/features/device_library/device_pdf_controller.dart';
import 'package:dastresa_mobile/features/device_library/device_pdf_service.dart';
import 'package:dastresa_mobile/features/home/library_tab.dart';
import 'package:dastresa_mobile/features/reading_progress/data/repositories/shared_prefs_reading_progress_repository.dart';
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

class _FakeDevicePdfService extends DevicePdfService {
  _FakeDevicePdfService({
    required this.supported,
    required this.granted,
    required this.pdfs,
  });

  final bool supported;
  bool granted;
  final List<DevicePdfEntry> pdfs;

  @override
  bool get isSupportedPlatform => supported;

  @override
  Future<bool> hasStoragePermission() async => granted;

  @override
  Future<bool> requestStoragePermission() async {
    granted = true;
    return true;
  }

  @override
  Future<List<DevicePdfEntry>> scanDevicePdfs() async =>
      granted ? pdfs : const [];
}

void main() {
  test(
    'DevicePdfEntry blocks restricted internal paths and strips RTLO chars',
    () {
      expect(
        DevicePdfEntry.fromMap({
          'path': '/data/user/0/app/shared_prefs/secret.xml',
          'title': 'secret.xml',
        }),
        isNull,
      );
      expect(
        DevicePdfEntry.fromMap({
          'path': '/storage/emulated/0/Download/key.keystore',
          'title': 'key.keystore',
        }),
        isNull,
      );

      final entry = DevicePdfEntry.fromMap({
        'path': '/storage/emulated/0/Download/book.pdf',
        'title': 'کتاب\u202E.pdf',
        'sizeBytes': 2 * 1024 * 1024,
        'modifiedMs': 1700000000000,
        'folder': 'Download',
      });
      expect(entry, isNotNull);
      expect(entry!.title.contains('\u202E'), isFalse);
      expect(entry.folder, 'Download');
    },
  );

  testWidgets(
    'Library shows opt-in banner when denied and loads all device PDFs when granted',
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

      final existingDoc = RecentDocument(
        path: '/storage/emulated/0/Download/existing.pdf',
        title: 'کتاب بازشده.pdf',
        lastPage: 4,
        lastOpenedAt: DateTime.utc(2026, 12, 31),
      );
      await settingsRepo.save(AppSettings(recentDocuments: [existingDoc]));

      final fakeService = _FakeDevicePdfService(
        supported: true,
        granted: false,
        pdfs: const [
          DevicePdfEntry(
            path: '/storage/emulated/0/Download/existing.pdf',
            title: 'کتاب بازشده.pdf',
            sizeBytes: 1024 * 500,
            modifiedMs: 1700000000000,
            folder: 'Download',
          ),
          DevicePdfEntry(
            path: '/storage/emulated/0/Documents/device_only.pdf',
            title: 'مقاله دستگاه.pdf',
            sizeBytes: 2 * 1024 * 1024,
            modifiedMs: 1700000000000,
            folder: 'Documents',
          ),
        ],
      );
      final controller = DeviceLibraryController(fakeService);
      await controller.refreshStatusAndScan();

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
            devicePdfServiceProvider.overrideWithValue(fakeService),
            deviceLibraryControllerProvider.overrideWith((_) => controller),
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

      // Denied state: shows opt-in button, hides device shelf & unopened PDF
      expect(
        find.byKey(const ValueKey('library_grant_storage_access')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('library_shelf_device')), findsNothing);
      expect(find.text('مقاله دستگاه'), findsNothing);
      expect(find.text('کتاب بازشده'), findsOneWidget);

      // Grant permission via opt-in button -> loads all device PDFs, deduplicated
      await tester.tap(
        find.byKey(const ValueKey('library_grant_storage_access')),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('library_grant_storage_access')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('library_shelf_device')),
        findsOneWidget,
      );
      expect(find.text('کتاب بازشده'), findsOneWidget); // deduplicated (once)
      expect(find.text('مقاله دستگاه'), findsOneWidget);

      // Unopened device PDF can be added straight to Reading Queue
      final deviceId = sha256Hex(
        '/storage/emulated/0/Documents/device_only.pdf',
      );
      await tester.tap(find.byKey(ValueKey('library_queue_toggle_$deviceId')));
      await tester.pumpAndSettle();

      expect(
        progressRepo
            .findByPathSync('/storage/emulated/0/Documents/device_only.pdf')
            ?.inReadingQueue,
        isTrue,
      );
    },
  );
}
