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
import 'core/widgets/dastresa_loading.dart';
import 'features/tts/dastresa_audio_handler.dart';
import 'features/tts/tts_cache.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Keep the status bar readable on every reader theme.
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
    ),
  );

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
      // Keep the initial animation visible briefly while startup runs.
      final minimum = Future<void>.delayed(const Duration(milliseconds: 800));
      final prefs = await SharedPreferences.getInstance();
      final cache = await _createCache();
      final audioHandler = await _createAudioHandler();
      await minimum;
      return ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          ttsCacheProvider.overrideWithValue(cache),
          audioHandlerProvider.overrideWithValue(audioHandler),
        ],
        child: const DastresaApp(),
      );
    } catch (error, stack) {
      return DastresaErrorApp(message: '$error\n$stack');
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

Future<DastresaAudioHandler> _createAudioHandler() async {
  try {
    return await AudioService.init<DastresaAudioHandler>(
      builder: DastresaAudioHandler.new,
      config: const AudioServiceConfig(
        androidNotificationChannelId:
            'ir.dastresa.dastresa_mobile.channel.audio',
        androidNotificationChannelName: 'خوانش صوتی دسترسا',
        androidNotificationOngoing: true,
      ),
    );
  } catch (_) {
    return DastresaAudioHandler();
  }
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
