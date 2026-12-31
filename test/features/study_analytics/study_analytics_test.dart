import 'package:dastresa_mobile/features/study_analytics/data/repositories/shared_prefs_study_analytics_repository.dart';
import 'package:dastresa_mobile/features/study_analytics/domain/entities/study_models.dart';
import 'package:dastresa_mobile/features/study_analytics/domain/services/study_session_tracker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeMonotonicClock implements MonotonicClock {
  int ms = 0;

  @override
  int get elapsedMilliseconds => ms;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Midnight split & monthly aggregation', () {
    test(
      'splits interval cleanly across local midnight without double counting',
      () {
        final end = DateTime(2026, 12, 31, 0, 15);
        final slices = splitDurationByLocalMidnight(
          endLocal: end,
          durationMs: 25 * 60000,
        );
        expect(slices.length, 2);
        expect(slices[0].localDate, '2026-12-30');
        expect(slices[0].durationMs, 10 * 60000);
        expect(slices[1].localDate, '2026-12-31');
        expect(slices[1].durationMs, 15 * 60000);
      },
    );

    test('handles leap day Gregorian month and partial current month', () {
      final leap = aggregateMonth(
        year: 2028,
        month: 2,
        isSolar: false,
        todayLocal: DateTime(2028, 3, 5),
        segments: const [
          StudySegment(
            id: 's1',
            sessionId: 'ss1',
            documentId: 'd1',
            checkpointSequence: 1,
            localDate: '2028-02-29',
            utcOffsetMinutes: 0,
            activeDurationMs: 60 * 60000,
            isFocus: true,
          ),
        ],
        completedDatesUtc: [DateTime.utc(2028, 2, 29, 12)],
      );
      expect(leap.daysInMonth, 29);
      expect(leap.isPartialMonth, isFalse);
      expect(leap.totalMs, 60 * 60000);
      expect(leap.focusMs, 60 * 60000);
      expect(leap.activeDays, 1);
      expect(leap.completedDocsCount, 1);

      final partial = aggregateMonth(
        year: 2026,
        month: 12,
        isSolar: false,
        todayLocal: DateTime(2026, 12, 10),
        segments: const [
          StudySegment(
            id: 's2',
            sessionId: 'ss2',
            documentId: 'd1',
            checkpointSequence: 1,
            localDate: '2026-12-05',
            utcOffsetMinutes: 0,
            activeDurationMs: 100 * 60000,
            isFocus: false,
          ),
        ],
        completedDatesUtc: const [],
      );
      expect(partial.isPartialMonth, isTrue);
      expect(partial.elapsedDays, 10);
      expect(partial.averagePerDayMs, 10 * 60000);
    });

    test(
      'goal percentage allows >100% and returns null when disabled/zero',
      () {
        expect(
          computeGoalPercent(
            90 * 60000,
            const StudyGoal(dailyTargetMinutes: 60, enabled: true),
          ),
          150,
        );
        expect(
          computeGoalPercent(
            30 * 60000,
            const StudyGoal(dailyTargetMinutes: 0, enabled: true),
          ),
          isNull,
        );
        expect(
          computeGoalPercent(
            30 * 60000,
            const StudyGoal(dailyTargetMinutes: 60, enabled: false),
          ),
          isNull,
        );
      },
    );
  });

  group('StudySessionTracker & persistence policies', () {
    test(
      'uses monotonic clock, guards duplicates, and keeps focus as subset',
      () async {
        final prefs = await SharedPreferences.getInstance();
        final repo = SharedPrefsStudyAnalyticsRepository(prefs);
        addTearDown(repo.dispose);
        final mono = _FakeMonotonicClock();
        var wall = DateTime(2026, 12, 31, 10, 0);
        final tracker = StudySessionTracker(
          repository: repo,
          monotonicClock: mono,
          wallClock: () => wall,
        );
        addTearDown(tracker.dispose);

        await tracker.start(documentId: 'doc-a');
        await tracker.start(documentId: 'doc-a'); // duplicate ignored
        mono.ms += 10 * 60000;
        // Simulate backwards wall-clock jump — monotonic elapsed must stay 10 min!
        wall = DateTime(2026, 12, 31, 8, 0);
        await tracker.pause();
        await tracker.pause(); // duplicate ignored
        mono.ms += 5 * 60000; // paused duration must NOT count
        await tracker.resume();
        mono.ms += 20 * 60000;
        await tracker.finish();

        // Now start a focus session on another doc.
        await tracker.startFocus(documentId: 'doc-b', goalMinutes: 25);
        mono.ms += 15 * 60000;
        await tracker.endFocus(continueRegular: false);

        final today = aggregateDay(
          localDay: DateTime(2026, 12, 31),
          segments: repo.loadSegmentsSync(),
          sessions: repo.loadSessionsSync(),
          fa: true,
        );
        expect(today.totalMs, 45 * 60000);
        expect(today.focusMs, 15 * 60000);
      },
    );

    test('deduplicates checkpoints, respects disabled tracking, and recovers open sessions', () async {
      final prefs = await SharedPreferences.getInstance();
      final repo = SharedPrefsStudyAnalyticsRepository(prefs);
      addTearDown(repo.dispose);

      final session = StudySession(
        id: 'ss-open',
        documentId: 'doc-x',
        mode: StudyMode.regular,
        startedAtUtc: DateTime.utc(2026, 12, 31, 5, 0),
        activeDurationMs: 60000,
        state: StudySessionState.active,
      );
      const seg = StudySegment(
        id: 'ss-open:1',
        sessionId: 'ss-open',
        documentId: 'doc-x',
        checkpointSequence: 1,
        localDate: '2026-12-31',
        utcOffsetMinutes: 0,
        activeDurationMs: 60000,
        isFocus: false,
      );
      await repo.upsertCheckpoint(
        session: session,
        newSegments: const [seg, seg],
      );
      expect(repo.loadSegmentsSync().length, 1);

      await repo.recoverOpenSessions();
      expect(repo.loadSessionsSync().first.state, StudySessionState.recovered);
      expect(repo.loadSessionsSync().first.activeDurationMs, 60000);

      // Delete document with keep-anonymized totals.
      await repo.handleDocumentDeleted('doc-x', deleteHistory: false);
      expect(repo.loadSegmentsSync().first.documentId, 'anonymous');
      expect(repo.loadSegmentsSync().first.activeDurationMs, 60000);

      // Disable tracking prevents new sessions from starting.
      await repo.saveSettings(const StudySettings(trackingEnabled: false));
      final mono = _FakeMonotonicClock();
      final tracker = StudySessionTracker(
        repository: repo,
        monotonicClock: mono,
      );
      addTearDown(tracker.dispose);
      await tracker.start(documentId: 'doc-z');
      expect(tracker.snapshot.phase, TrackerPhase.idle);
    });
  });
}
