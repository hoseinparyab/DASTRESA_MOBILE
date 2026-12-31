import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/entities/study_models.dart';
import '../../domain/repositories/study_analytics_repository.dart';

/// SharedPreferences adapter storing study settings, sessions, and disjoint
/// non-overlapping segments offline in app-private storage.
class SharedPrefsStudyAnalyticsRepository implements StudyAnalyticsRepository {
  SharedPrefsStudyAnalyticsRepository(this._prefs) {
    _hydrate();
  }

  static const String settingsKey = 'dastresa.studySettings.v1';
  static const String sessionsKey = 'dastresa.studySessions.v1';
  static const String segmentsKey = 'dastresa.studySegments.v1';
  static const int _maxSessions = 500;
  static const int _maxSegments = 10000;

  final SharedPreferences _prefs;
  StudySettings _settings = const StudySettings();
  final List<StudySession> _sessions = [];
  final List<StudySegment> _segments = [];
  final Set<String> _segmentKeys = {};
  final StreamController<void> _changes = StreamController<void>.broadcast();

  void _hydrate() {
    _sessions.clear();
    _segments.clear();
    _segmentKeys.clear();

    final rawSettings = _prefs.getString(settingsKey);
    if (rawSettings != null && rawSettings.isNotEmpty) {
      try {
        _settings = StudySettings.fromJson(jsonDecode(rawSettings));
      } catch (_) {}
    }

    final rawSessions = _prefs.getString(sessionsKey);
    if (rawSessions != null && rawSessions.isNotEmpty) {
      try {
        final list = jsonDecode(rawSessions);
        if (list is List) {
          for (final item in list) {
            final parsed = StudySession.fromJson(item);
            if (parsed != null) _sessions.add(parsed);
          }
        }
      } catch (_) {}
    }

    final rawSegments = _prefs.getString(segmentsKey);
    if (rawSegments != null && rawSegments.isNotEmpty) {
      try {
        final list = jsonDecode(rawSegments);
        if (list is List) {
          for (final item in list) {
            final parsed = StudySegment.fromJson(item);
            if (parsed != null) {
              final dedupKey =
                  '${parsed.sessionId}:${parsed.checkpointSequence}';
              if (_segmentKeys.add(dedupKey)) {
                _segments.add(parsed);
              }
            }
          }
        }
      } catch (_) {}
    }
  }

  @override
  Stream<void> get changes => _changes.stream;

  @override
  StudySettings loadSettingsSync() => _settings;

  @override
  Future<void> saveSettings(StudySettings settings) async {
    _settings = settings;
    final ok = await _prefs.setString(
      settingsKey,
      jsonEncode(settings.toJson()),
    );
    if (!ok) throw StateError('Could not save study settings');
    if (!_changes.isClosed) _changes.add(null);
  }

  @override
  List<StudySession> loadSessionsSync() => List.unmodifiable(_sessions);

  @override
  List<StudySegment> loadSegmentsSync() => List.unmodifiable(_segments);

  @override
  Future<void> upsertCheckpoint({
    required StudySession session,
    required List<StudySegment> newSegments,
  }) async {
    final sIdx = _sessions.indexWhere((s) => s.id == session.id);
    if (sIdx >= 0) {
      _sessions[sIdx] = session;
    } else {
      _sessions.add(session);
      if (_sessions.length > _maxSessions) {
        _sessions.removeRange(0, _sessions.length - _maxSessions);
      }
    }

    for (final seg in newSegments) {
      final dedupKey = '${seg.sessionId}:${seg.checkpointSequence}';
      if (_segmentKeys.add(dedupKey)) {
        _segments.add(seg);
      }
    }
    if (_segments.length > _maxSegments) {
      final drop = _segments.length - _maxSegments;
      for (var i = 0; i < drop; i++) {
        final removed = _segments[i];
        _segmentKeys.remove(
          '${removed.sessionId}:${removed.checkpointSequence}',
        );
      }
      _segments.removeRange(0, drop);
    }

    await _persistHistory();
  }

  @override
  Future<void> recoverOpenSessions() async {
    var changed = false;
    for (var i = 0; i < _sessions.length; i++) {
      final s = _sessions[i];
      if (s.state == StudySessionState.active ||
          s.state == StudySessionState.paused) {
        _sessions[i] = s.copyWith(
          state: StudySessionState.recovered,
          endedAtUtc:
              s.endedAtUtc ??
              s.startedAtUtc.add(Duration(milliseconds: s.activeDurationMs)),
        );
        changed = true;
      }
    }
    if (changed) await _persistHistory();
  }

  @override
  Future<void> handleDocumentDeleted(
    String documentId, {
    required bool deleteHistory,
  }) async {
    if (deleteHistory) {
      _sessions.removeWhere((s) => s.documentId == documentId);
      _segments.removeWhere((seg) {
        final match = seg.documentId == documentId;
        if (match) {
          _segmentKeys.remove('${seg.sessionId}:${seg.checkpointSequence}');
        }
        return match;
      });
    } else {
      for (var i = 0; i < _sessions.length; i++) {
        if (_sessions[i].documentId == documentId) {
          final s = _sessions[i];
          _sessions[i] = StudySession(
            id: s.id,
            documentId: 'anonymous',
            mode: s.mode,
            startedAtUtc: s.startedAtUtc,
            endedAtUtc: s.endedAtUtc,
            activeDurationMs: s.activeDurationMs,
            state: s.state,
          );
        }
      }
      for (var i = 0; i < _segments.length; i++) {
        if (_segments[i].documentId == documentId) {
          final seg = _segments[i];
          _segments[i] = StudySegment(
            id: seg.id,
            sessionId: seg.sessionId,
            documentId: 'anonymous',
            checkpointSequence: seg.checkpointSequence,
            localDate: seg.localDate,
            utcOffsetMinutes: seg.utcOffsetMinutes,
            activeDurationMs: seg.activeDurationMs,
            isFocus: seg.isFocus,
          );
        }
      }
    }
    await _persistHistory();
  }

  @override
  Future<void> clearAllHistory() async {
    _sessions.clear();
    _segments.clear();
    _segmentKeys.clear();
    await Future.wait([_prefs.remove(sessionsKey), _prefs.remove(segmentsKey)]);
    if (!_changes.isClosed) _changes.add(null);
  }

  Future<void> _persistHistory() async {
    final okSessions = await _prefs.setString(
      sessionsKey,
      jsonEncode([for (final s in _sessions) s.toJson()]),
    );
    final okSegments = await _prefs.setString(
      segmentsKey,
      jsonEncode([for (final seg in _segments) seg.toJson()]),
    );
    if (!okSessions || !okSegments) {
      throw StateError('Could not save study analytics history');
    }
    if (!_changes.isClosed) _changes.add(null);
  }

  @override
  void dispose() {
    unawaited(_changes.close());
  }
}
