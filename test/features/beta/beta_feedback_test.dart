import 'package:dastresa_mobile/core/config/app_config.dart';
import 'package:dastresa_mobile/core/settings/settings_repository.dart';
import 'package:dastresa_mobile/features/beta/beta_feedback_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('betaWelcomeDismissed persists across reloads', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final repo = SettingsRepository(prefs);
    expect(repo.load().betaWelcomeDismissed, isFalse);

    await repo.save(repo.load().copyWith(betaWelcomeDismissed: true));
    expect(repo.load().betaWelcomeDismissed, isTrue);
  });

  test('feedbackFormUrl uses HTTPS Google Form endpoint', () {
    final uri = Uri.tryParse(AppConfig.feedbackFormUrl);
    expect(uri, isNotNull);
    expect(uri!.scheme, 'https');
    expect(uri.host, 'docs.google.com');
    expect(AppConfig.feedbackFormUrl, contains('/viewform'));
  });

  testWidgets(
    'Beta welcome dialog displays thank-you message and feedback CTA',
    (tester) async {
      bool? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: FilledButton(
                onPressed: () async {
                  result = await showBetaWelcomeDialog(context, fa: true);
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text('بتا'), findsOneWidget);
      expect(find.textContaining('سپاسگزاریم'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('beta_welcome_feedback')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('beta_welcome_feedback')));
      await tester.pumpAndSettle();
      expect(result, isTrue);
    },
  );
}
