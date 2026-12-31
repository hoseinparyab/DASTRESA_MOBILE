import 'dart:ui' as ui;

import 'package:dastresa_mobile/app/theme/app_theme.dart';
import 'package:dastresa_mobile/core/models/app_settings.dart';
import 'package:dastresa_mobile/features/study_analytics/domain/entities/study_models.dart';
import 'package:dastresa_mobile/features/study_analytics/domain/services/study_session_tracker.dart';
import 'package:dastresa_mobile/features/study_analytics/presentation/widgets/focus_session_bar.dart';
import 'package:dastresa_mobile/features/study_analytics/presentation/widgets/monthly_story_card.dart';
import 'package:dastresa_mobile/features/study_analytics/presentation/widgets/study_dashboard_section.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'StudyDashboardSection shows empty state and populated goal >100%',
    (tester) async {
      const emptyToday = DailyStudySummary(
        localDate: '2026-12-31',
        label: 'پ',
        totalMs: 0,
        focusMs: 0,
        sessionCount: 0,
      );
      final emptyMonth = aggregateMonth(
        year: 1405,
        month: 10,
        isSolar: true,
        todayLocal: DateTime(2026, 12, 31),
        segments: const [],
        completedDatesUtc: const [],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StudyDashboardSection(
              today: emptyToday,
              month: emptyMonth,
              settings: const StudySettings(),
              fa: true,
              onOpenHistory: () {},
              onOpenStory: () {},
              onStartReading: () {},
            ),
          ),
        ),
      );
      expect(find.text('هنوز زمان مطالعه‌ای ثبت نشده.'), findsOneWidget);

      const activeToday = DailyStudySummary(
        localDate: '2026-12-31',
        label: 'پ',
        totalMs: 90 * 60000,
        focusMs: 25 * 60000,
        sessionCount: 2,
        hasRecordedData: true,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StudyDashboardSection(
              today: activeToday,
              month: emptyMonth,
              settings: const StudySettings(
                goal: StudyGoal(dailyTargetMinutes: 60, enabled: true),
              ),
              fa: true,
              onOpenHistory: () {},
              onOpenStory: () {},
            ),
          ),
        ),
      );
      expect(find.text('۱۵۰٪'), findsOneWidget);
    },
  );

  testWidgets('MonthlyStoryCard renders to exact 1080x1920 PNG bytes', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1200, 2100);
    addTearDown(tester.view.reset);

    final boundaryKey = GlobalKey();
    final month = aggregateMonth(
      year: 1405,
      month: 9,
      isSolar: true,
      todayLocal: DateTime(2026, 12, 31),
      segments: const [
        StudySegment(
          id: 's1',
          sessionId: 'ss1',
          documentId: 'secret-doc-id',
          checkpointSequence: 1,
          localDate: '2026-12-01',
          utcOffsetMinutes: 210,
          activeDurationMs: 14 * 3600000 + 20 * 60000,
          isFocus: true,
        ),
      ],
      completedDatesUtc: const [],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: RepaintBoundary(
              key: boundaryKey,
              child: MonthlyStoryCard(summary: month, fa: true),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('ماهِ مطالعه من'), findsOneWidget);
    expect(find.text('secret-doc-id'), findsNothing);

    final boundary =
        boundaryKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final ui.Image image = await tester.runAsync(
      () => boundary.toImage(pixelRatio: 1.0),
    ) as ui.Image;
    expect(image.width, 1080);
    expect(image.height, 1920);
    image.dispose();
  });

  testWidgets('FocusSessionBar displays live timer and inactivity prompt', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FocusSessionBar(
            snapshot: const StudyTrackerSnapshot(
              phase: TrackerPhase.reading,
              documentId: 'd1',
              mode: StudyMode.focus,
              elapsedMs: 125000,
              focusGoalMinutes: 25,
            ),
            palette: ReaderPalette.of(ReaderThemeId.dark),
            fa: true,
            onPauseResume: () {},
            onEndFocus: () {},
            onConfirmContinue: () {},
          ),
        ),
      ),
    );
    expect(find.text('۰۲:۰۵ / ۲۵:۰۰'), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FocusSessionBar(
            snapshot: const StudyTrackerSnapshot(
              phase: TrackerPhase.paused,
              documentId: 'd1',
              mode: StudyMode.regular,
              inactivityPromptVisible: true,
            ),
            palette: ReaderPalette.of(ReaderThemeId.dark),
            fa: true,
            onPauseResume: () {},
            onEndFocus: () {},
            onConfirmContinue: () {},
          ),
        ),
      ),
    );
    expect(find.text('ادامه مطالعه'), findsOneWidget);
  });
}
