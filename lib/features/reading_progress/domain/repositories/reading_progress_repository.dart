import '../entities/reading_progress.dart';

/// Pure domain port for durable, content-keyed reading progress & resume state.
abstract class ReadingProgressRepository {
  Stream<void> get changes;

  Map<String, ReadingProgress> loadAllSync();

  ReadingProgress? findByIdSync(String documentId);

  ReadingProgress? findByPathSync(String path);

  Future<void> save(ReadingProgress progress);

  Future<void> deleteForDocument(String documentId, {String? path});

  Future<void> clearAll();

  void dispose();
}
