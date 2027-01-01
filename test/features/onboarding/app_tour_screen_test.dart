import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:dastresa_mobile/app/providers.dart';
import 'package:dastresa_mobile/core/settings/settings_controller.dart';
import 'package:dastresa_mobile/core/settings/settings_repository.dart';
import 'package:dastresa_mobile/features/onboarding/app_tour_screen.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'AppTourScreen navigates through all 10 slides and marks tour complete',
    (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(800, 1000);
      addTearDown(tester.view.reset);

      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final settingsRepo = SettingsRepository(prefs);
      final settingsController = SettingsController(settingsRepo);
      var finished = false;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            settingsRepositoryProvider.overrideWithValue(settingsRepo),
            settingsControllerProvider.overrideWith((_) => settingsController),
          ],
          child: MaterialApp(
            locale: const Locale('fa'),
            supportedLocales: const [Locale('fa'), Locale('en')],
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: AppTourScreen(onFinished: () => finished = true),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('خوش آمدید به دسترسا'), findsOneWidget);
      expect(find.text('۱ از ۱۰'), findsOneWidget);

      for (var i = 0; i < 9; i++) {
        await tester.tap(find.byKey(const ValueKey('app_tour_next')));
        await tester.pumpAndSettle();
      }

      expect(find.text('۱۰ از ۱۰'), findsOneWidget);
      expect(find.text('پروفایل‌های دسترس‌پذیری و شروع آرام'), findsOneWidget);
      expect(find.text('شروع استفاده'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('app_tour_next')));
      await tester.pumpAndSettle();

      expect(finished, isTrue);
      expect(settingsController.state.appTourCompleted, isTrue);
    },
  );
}
