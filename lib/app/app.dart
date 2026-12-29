import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/settings/accessibility_resolver.dart';
import '../features/home/app_shell.dart';
import '../features/onboarding/onboarding_screen.dart';
import 'providers.dart';
import 'theme/app_theme.dart';

class DastresaApp extends ConsumerWidget {
  const DastresaApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsControllerProvider);
    final resolved = AccessibilityResolver.resolve(
      settings,
      system: SystemAccessibilitySnapshot.maybeOf(context),
    );
    final effective = resolved.effectiveSettings;

    return MaterialApp(
      title: 'Dastresa',
      debugShowCheckedModeBanner: false,
      locale: Locale(effective.localeCode),
      supportedLocales: const [Locale('fa'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: buildAppTheme(
        effective.themeId,
        minTargetDp: resolved.minTargetDp,
        reduceMotion: resolved.reduceMotion,
      ),
      home: effective.onboardingComplete
          ? const AppShell()
          : const OnboardingScreen(),
    );
  }
}

class DastresaErrorApp extends StatelessWidget {
  const DastresaErrorApp({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          body: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.error_outline, size: 64),
                  const SizedBox(height: 16),
                  Text(
                    'دسترسا نتوانست شروع شود.\n$message',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 18, height: 1.7),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
