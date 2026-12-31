import 'dart:async';

import '../entities/study_models.dart';
import '../repositories/study_analytics_repository.dart';

/// Monotonic millisecond clock interface (injectable for deterministic tests).
abstract class MonotonicClock {
  int get elapsedMilliseconds;
}

class SystemMonotonicClock implements MonotonicClock {
  SystemMonotonicClock() : _sw = Stopwatch()..start();
  final Stopwatch _sw;

  @override
  int get elapsedMilliseconds => _sw.elapsedMilliseconds;
}

typedef WallClock = DateTime Function();

enum TrackerPhase { idle, reading, paused, finished }

/// Snapshot of live active study tracker state exposed to UI widgets.
class StudyTrackerSnapshot {
  const StudyTrackerSnapshot({
    this.phase = TrackerPhase.idle,
    this.documentId,
    this.mode = StudyMode.regular,
    this.elapsedMs = 0,
    this.focusGoalMinutes,
    this.inactivityPromptVisible = false,
  });

  final TrackerPhase phase;
  final String? documentId;
  final StudyMode mode;
  final int elapsedMs;
  final int? focusGoalMinutes;
  final bool inactivityPromptVisible;

  bool get isFocusActive =>
      mode == StudyMode.focus &&
      (phase == TrackerPhase.reading || phase == TrackerPhase.paused);
  bool get isReading => phase == TrackerPhase.reading;
  bool get isPaused => phase == TrackerPhase.paused;
}

/// Process-wide single-active study session state machine:
/// `IDLE -> READING -> PAUSED -> READING -> FINISHED`.
///
/// Computes elapsed qualifying time exclusively with [MonotonicClock] so system
/// wall-clock adjustments cannot invent or subtract reading time. Checkpoints
/// flush disjoint non-overlapping [StudySegment]s split across local midnight.
class StudySessionTracker {
  StudySessionTracker({
    required StudyAnalyticsRepository repository,
    MonotonicClock? monotonicClock,
    WallClock? wallClock,
    this.checkpointInterval = const Duration(seconds: 20),
  }) : _repository = repository,
       _monotonic = monotonicClock ?? SystemMonotonicClock(),
       _wallClock = wallClock ?? DateTime.now;

  final StudyAnalyticsRepository _repository;
  final MonotonicClock _monotonic;
  final WallClock _wallClock;
  final Duration checkpointInterval;

  final StreamController<StudyTrackerSnapshot> _snapshots =
      StreamController<StudyTrackerSnapshot>.broadcast();

  Stream<StudyTrackerSnapshot> get snapshots => _snapshots.stream;

  Timer? _tickTimer;
  int _sessionCounter = 0;

  TrackerPhase _phase = TrackerPhase.idle;
  StudySession? _session;
  int _checkpointSeq = 0;
  int _lastCheckpointedMonotonicMs = 0;
  int _lastInteractionMonotonicMs = 0;
  int _committedMs = 0;
  int? _focusGoalMinutes;
  bool _inactivityPromptVisible = false;

  StudyTrackerSnapshot get snapshot => StudyTrackerSnapshot(
    phase: _phase,
    documentId: _session?.documentId,
    mode: _session?.mode ?? StudyMode.regular,
    elapsedMs: currentElapsedMs,
    focusGoalMinutes: _focusGoalMinutes,
    inactivityPromptVisible: _inactivityPromptVisible,
  );

  int get currentElapsedMs {
    if (_phase == TrackerPhase.reading && _session != null) {
      final delta =
          _monotonic.elapsedMilliseconds - _lastCheckpointedMonotonicMs;
      return _committedMs + (delta > 0 ? delta : 0);
    }
    return _committedMs;
  }

  void _emit() {
    if (!_snapshots.isClosed) _snapshots.add(snapshot);
  }

  void _startTickTimer() {
    _tickTimer?.cancel();
    _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_phase != TrackerPhase.reading || _session == null) return;
      final settings = _repository.loadSettingsSync();
      if (!settings.trackingEnabled) {
        unawaited(pause());
        return;
      }
      final nowMono = _monotonic.elapsedMilliseconds;
      if (settings.inactivityCheckEnabled && !_inactivityPromptVisible) {
        final idleMs = nowMono - _lastInteractionMonotonicMs;
        if (idleMs >= settings.inactivityMinutes * 60000) {
          _inactivityPromptVisible = true;
          unawaited(pause());
          return;
        }
      }
      if (nowMono - _lastCheckpointedMonotonicMs >=
          checkpointInterval.inMilliseconds) {
        unawaited(_flushDelta(state: StudySessionState.active));
      }
      _emit();
    });
  }

  void _stopTickTimer() {
    _tickTimer?.cancel();
    _tickTimer = null;
  }

  /// Starts tracking [documentId], cleanly finishing any prior document session.
  Future<void> start({
    required String documentId,
    StudyMode mode = StudyMode.regular,
    int? focusGoalMinutes,
  }) async {
    final settings = _repository.loadSettingsSync();
    if (!settings.trackingEnabled) return;

    // Duplicate start on identical document & mode is a safe no-op.
    if (_phase == TrackerPhase.reading &&
        _session?.documentId == documentId &&
        _session?.mode == mode) {
      return;
    }

    if (_session != null && _phase != TrackerPhase.finished) {
      await finish();
    }

    final nowUtc = _wallClock().toUtc();
    _sessionCounter++;
    final sessionId =
        'ss-${nowUtc.microsecondsSinceEpoch.toRadixString(36)}-$_sessionCounter';
    _session = StudySession(
      id: sessionId,
      documentId: documentId,
      mode: mode,
      startedAtUtc: nowUtc,
      activeDurationMs: 0,
      state: StudySessionState.active,
    );
    _checkpointSeq = 0;
    _committedMs = 0;
    _focusGoalMinutes = focusGoalMinutes;
    _inactivityPromptVisible = false;
    final monoNow = _monotonic.elapsedMilliseconds;
    _lastCheckpointedMonotonicMs = monoNow;
    _lastInteractionMonotonicMs = monoNow;
    _phase = TrackerPhase.reading;

    await _repository.upsertCheckpoint(
      session: _session!,
      newSegments: const [],
    );
    _startTickTimer();
    _emit();
  }

  /// Transitions active reader into user-initiated Focus Mode without double counting.
  Future<void> startFocus({required String documentId, int goalMinutes = 25}) =>
      start(
        documentId: documentId,
        mode: StudyMode.focus,
        focusGoalMinutes: goalMinutes.clamp(1, 240),
      );

  /// Records a gentle reader interaction (page turn, tap, scroll settle) to
  /// reset the optional inactivity check timer.
  void recordInteraction() {
    _lastInteractionMonotonicMs = _monotonic.elapsedMilliseconds;
    if (_inactivityPromptVisible) {
      _inactivityPromptVisible = false;
      _emit();
    }
  }

  /// Confirms the user is still reading after a gentle inactivity check.
  Future<void> confirmStillReading() async {
    _inactivityPromptVisible = false;
    _lastInteractionMonotonicMs = _monotonic.elapsedMilliseconds;
    await resume();
  }

  /// Pauses accrual safely (idempotent if already paused/idle/finished).
  Future<void> pause() async {
    if (_phase != TrackerPhase.reading || _session == null) return;
    _stopTickTimer();
    await _flushDelta(state: StudySessionState.paused);
    _phase = TrackerPhase.paused;
    _emit();
  }

  /// Resumes a paused session without retroactively counting paused duration.
  Future<void> resume() async {
    if (_phase != TrackerPhase.paused || _session == null) return;
    if (!_repository.loadSettingsSync().trackingEnabled) return;
    final monoNow = _monotonic.elapsedMilliseconds;
    _lastCheckpointedMonotonicMs = monoNow;
    _lastInteractionMonotonicMs = monoNow;
    _inactivityPromptVisible = false;
    _session = _session!.copyWith(state: StudySessionState.active);
    _phase = TrackerPhase.reading;
    await _repository.upsertCheckpoint(
      session: _session!,
      newSegments: const [],
    );
    _startTickTimer();
    _emit();
  }

  /// Switches back from Focus Mode to regular reading on the same document.
  Future<void> endFocus({bool continueRegular = true}) async {
    final activeDoc = _session?.documentId;
    await finish();
    if (continueRegular && activeDoc != null) {
      await start(documentId: activeDoc, mode: StudyMode.regular);
    }
  }

  /// Forces an immediate checkpoint flush without ending the session.
  Future<void> checkpoint() async {
    if (_phase != TrackerPhase.reading || _session == null) return;
    await _flushDelta(state: StudySessionState.active);
    _emit();
  }

  /// Finishes the current session and persists final disjoint segments.
  Future<void> finish() async {
    _stopTickTimer();
    if (_session == null || _phase == TrackerPhase.finished) return;
    final endUtc = _wallClock().toUtc();
    if (_phase == TrackerPhase.reading) {
      await _flushDelta(state: StudySessionState.finished, endedAtUtc: endUtc);
    } else {
      _session = _session!.copyWith(
        state: StudySessionState.finished,
        endedAtUtc: endUtc,
        activeDurationMs: _committedMs,
      );
      await _repository.upsertCheckpoint(
        session: _session!,
        newSegments: const [],
      );
    }
    _phase = TrackerPhase.finished;
    _inactivityPromptVisible = false;
    _focusGoalMinutes = null;
    _emit();
  }

  /// Handles global tracking toggle changes cleanly.
  Future<void> onTrackingEnabledChanged(bool enabled) async {
    if (!enabled && _phase == TrackerPhase.reading) {
      await pause();
    }
  }

  Future<void> _flushDelta({
    required StudySessionState state,
    DateTime? endedAtUtc,
  }) async {
    final session = _session;
    if (session == null) return;
    final monoNow = _monotonic.elapsedMilliseconds;
    final rawDelta = monoNow - _lastCheckpointedMonotonicMs;
    _lastCheckpointedMonotonicMs = monoNow;

    final newSegments = <StudySegment>[];
    if (rawDelta > 0) {
      _committedMs += rawDelta;
      final endLocal = (endedAtUtc ?? _wallClock()).toLocal();
      final slices = splitDurationByLocalMidnight(
        endLocal: endLocal,
        durationMs: rawDelta,
      );
      for (final slice in slices) {
        _checkpointSeq++;
        newSegments.add(
          StudySegment(
            id: '${session.id}:$_checkpointSeq',
            sessionId: session.id,
            documentId: session.documentId,
            checkpointSequence: _checkpointSeq,
            localDate: slice.localDate,
            utcOffsetMinutes: slice.utcOffsetMinutes,
            activeDurationMs: slice.durationMs,
            isFocus: session.mode == StudyMode.focus,
          ),
        );
      }
    }

    _session = session.copyWith(
      state: state,
      endedAtUtc: endedAtUtc,
      activeDurationMs: _committedMs,
    );
    await _repository.upsertCheckpoint(
      session: _session!,
      newSegments: newSegments,
    );
  }

  void dispose() {
    _stopTickTimer();
    unawaited(_snapshots.close());
  }
}
