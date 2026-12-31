import '../entities/document_anchor.dart';

/// Pure domain port for persisting document bookmarks and notes keyed by
/// content-derived [DocumentId].
abstract class AnnotationRepository {
  /// Emits the affected [DocumentId] whenever annotations for a document change.
  Stream<DocumentId> get changes;

  /// Loads annotations for [documentId], ordered chronologically.
  ///
  /// Malformed legacy entries are skipped rather than discarding valid records.
  Future<List<DocumentAnnotation>> loadForDocument(DocumentId documentId);

  /// Inserts or replaces [annotation] inside [documentId].
  Future<void> save(DocumentId documentId, DocumentAnnotation annotation);

  /// Deletes the annotation matching [annotationId] from [documentId].
  Future<void> remove(DocumentId documentId, String annotationId);

  void dispose();
}

/// Pure domain port for persisting the last stable reading position per
/// document, independent of reflow page count or viewport size.
abstract class ReadingPositionRepository {
  Future<DocumentAnchor?> load(DocumentId documentId);

  Future<void> save(DocumentId documentId, DocumentAnchor anchor);

  Future<void> clear(DocumentId documentId);
}
