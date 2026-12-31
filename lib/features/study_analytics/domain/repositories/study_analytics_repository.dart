import '../entities/study_models.dart';

/// Pure domain port for study settings, sessions, and non-overlapping segments.
abstract class StudyAnalyticsRepository {
  Stream<void> get changes;

  StudySettings loadSettingsSync();

  Future<void> saveSettings(StudySettings settings);

  List<StudySession> loadSessionsSync();

  List<StudySegment> loadSegmentsSync();

  /// Atomically upserts [session] and idempotently appends [newSegments]
  /// deduplicated by `(sessionId, checkpointSequence)`.
  Future<void> upsertCheckpoint({
    required StudySession session,
    required List<StudySegment> newSegments,
  });

  /// Marks any session left `active`/`paused` from a previous process as
  /// `recovered`, keeping only its last durable checkpoint duration.
  Future<void> recoverOpenSessions();

  /// Deletes history for [documentId] if [deleteHistory] is true; otherwise
  /// anonymizes the `documentId` reference so aggregate totals remain intact.
  Future<void> handleDocumentDeleted(
    String documentId, {
    required bool deleteHistory,
  });

  /// Clears all study sessions and segments without touching documents or notes.
  Future<void> clearAllHistory();

  void dispose();
}
