import 'package:dastresa_mobile/app/theme/app_theme.dart';
import 'package:dastresa_mobile/core/models/app_settings.dart';
import 'package:dastresa_mobile/core/platform/focus_dnd_service.dart';
import 'package:dastresa_mobile/features/study_analytics/domain/entities/study_models.dart';
import 'package:dastresa_mobile/features/study_analytics/domain/services/study_session_tracker.dart';
import 'package:dastresa_mobile/features/study_analytics/presentation/widgets/focus_session_bar.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'FocusDndService enables and restores interruption filter safely',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      const channel = MethodChannel(
        'ir.dastresa.dastresa_mobile/focus_dnd_test',
      );
      final calls = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add('${call.method}:${call.arguments}');
            switch (call.method) {
              case 'isAccessGranted':
                return true;
              case 'setFocusDndEnabled':
                return true;
              default:
                return false;
            }
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );

      final service = FocusDndService(channel: channel);
      expect(await service.isAccessGranted(), isTrue);
      expect(await service.setEnabled(true), isTrue);
      expect(service.isDndActive, isTrue);

      await service.restoreIfActive();
      expect(service.isDndActive, isFalse);
      expect(calls, [
        'isAccessGranted:null',
        'setFocusDndEnabled:{enabled: true}',
        'setFocusDndEnabled:{enabled: false}',
      ]);
    },
  );

  testWidgets(
    'FocusSessionBar displays notifications_off icon when DND is active',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FocusSessionBar(
              snapshot: const StudyTrackerSnapshot(
                phase: TrackerPhase.reading,
                mode: StudyMode.focus,
                elapsedMs: 65000,
                focusGoalMinutes: 25,
              ),
              palette: ReaderPalette.of(ReaderThemeId.paper),
              fa: true,
              dndSilenced: true,
              onPauseResume: () {},
              onEndFocus: () {},
              onConfirmContinue: () {},
            ),
          ),
        ),
      );

      expect(find.byIcon(Icons.notifications_off_outlined), findsOneWidget);
    },
  );
}
