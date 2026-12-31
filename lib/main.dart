import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app/app.dart';
import 'app/providers.dart';
import 'app/theme/app_theme.dart';
import 'core/models/app_settings.dart';
import 'core/security/ocr_bounds.dart';
import 'core/widgets/dastresa_loading.dart';
import 'features/study_analytics/data/repositories/shared_prefs_study_analytics_repository.dart';
import 'package:path_provider/path_provider.dart';
import 'features/tts/dastresa_audio_handler.dart';
import 'features/tts/tts_cache.dart';
import 'superwall_setup.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Keep the status bar readable on every reader theme.
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
    ),
  );

  configureSuperwall();

  runApp(const _StartupApp());
}

class _StartupApp extends StatefulWidget {
  const _StartupApp();
  @override
  State<_StartupApp> createState() => _StartupAppState();
}

class _StartupAppState extends State<_StartupApp> {
  late final Future<Widget> _startup = _initialize();

  Future<Widget> _initialize() async {
    try {
      // Load preferences and cache directory concurrently with no artificial
      // delay so the first frame renders as soon as storage is ready.
      final results = await Future.wait<Object>([
        SharedPreferences.getInstance(),
        _createCache(),
      ]);
      final prefs = results[0] as SharedPreferences;
      final cache = results[1] as TtsCache;
      final audioHandler = DastresaAudioHandler();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _bindAudioService(audioHandler);
        unawaited(_runStartupHousekeeping(cache, prefs));
      });
      return ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          ttsCacheProvider.overrideWithValue(cache),
          audioHandlerProvider.overrideWithValue(audioHandler),
        ],
        child: const DastresaApp(),
      );
    } catch (error, stack) {
      return DastresaErrorApp(
        message: kDebugMode
            ? '$error\n$stack'
            : 'لطفاً برنامه را ببندید و دوباره باز کنید.',
      );
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Widget>(
    future: _startup,
    builder: (context, snapshot) {
      if (snapshot.hasData) return snapshot.data!;
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildAppTheme(ReaderThemeId.dark),
        home: const Scaffold(
          body: SafeArea(
            child: DastresaLoading(
              label: 'در حال راه‌اندازی دسترسا',
              fullScreen: true,
            ),
          ),
        ),
      );
    },
  );
}

bool _audioServiceBound = false;

Future<void> _bindAudioService(DastresaAudioHandler handler) async {
  if (_audioServiceBound) return;
  _audioServiceBound = true;
  try {
    await AudioService.init<DastresaAudioHandler>(
      builder: () => handler,
      config: const AudioServiceConfig(
        androidNotificationChannelId:
            'ir.dastresa.dastresa_mobile.channel.audio',
        androidNotificationChannelName: 'خوانش صوتی دسترسا',
        androidNotificationOngoing: true,
      ),
    );
  } catch (_) {
    // Platform media controls may be unavailable on desktop/headless runs.
  }
}

Future<void> _runStartupHousekeeping(
  TtsCache cache,
  SharedPreferences prefs,
) async {
  try {
    final studyRepo = SharedPrefsStudyAnalyticsRepository(prefs);
    await studyRepo.recoverOpenSessions();
    studyRepo.dispose();
  } catch (_) {}
  if (kIsWeb) return;
  try {
    final temp = await getTemporaryDirectory();
    await cleanupStaleOcrTempDirs(temp);
  } catch (_) {}
  try {
    await cache.prune();
  } catch (_) {}
}

Future<TtsCache> _createCache() async {
  if (kIsWeb) {
    return TtsCache.at(Directory('dastresa_tts'));
  }
  try {
    return await TtsCache.create();
  } catch (_) {
    return TtsCache.at(
      Directory(
        '${Directory.systemTemp.path}${Platform.pathSeparator}dastresa_tts',
      ),
    );
  }
}
