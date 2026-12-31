import 'dart:math' as math;

import '../entities/document_anchor.dart';
import '../repositories/annotation_repository.dart';

enum BookmarkToggleStatus { added, removed }

class BookmarkToggleResult {
  const BookmarkToggleResult({
    required this.status,
    this.annotation,
    this.removedCount = 0,
  });

  final BookmarkToggleStatus status;
  final DocumentAnnotation? annotation;
  final int removedCount;
}

/// Toggles page-level bookmarks for a document while leaving notes and
/// bookmarks on other pages untouched.
class TogglePageBookmark {
  const TogglePageBookmark(this._repository);

  final AnnotationRepository _repository;

  Future<BookmarkToggleResult> call({
    required DocumentId documentId,
    required int sourcePage,
    required String pageText,
    required String fallbackLabel,
    DateTime? now,
  }) async {
    final safePage = sourcePage < 1 ? 1 : sourcePage;
    final all = await _repository.loadForDocument(documentId);
    final existing = all.where(
      (item) =>
          item.kind == AnnotationKind.bookmark &&
          item.anchor.sourcePage == safePage,
    );
    if (existing.isNotEmpty) {
      var removed = 0;
      for (final item in existing) {
        await _repository.remove(documentId, item.id);
        removed++;
      }
      return BookmarkToggleResult(
        status: BookmarkToggleStatus.removed,
        removedCount: removed,
      );
    }

    final trimmed = pageText.trim();
    final quote = trimmed.isEmpty ? fallbackLabel : buildAnchorExcerpt(trimmed);
    final timestamp = now ?? DateTime.now();
    final annotation = DocumentAnnotation(
      id: createDocumentAnnotationId(AnnotationKind.bookmark, now: timestamp),
      kind: AnnotationKind.bookmark,
      anchor: DocumentAnchor(
        blockId: 'pdf-page-$safePage',
        blockOffset: 0,
        sourcePage: safePage,
        sourceStart: 0,
        sourceEnd: trimmed.isEmpty ? 1 : math.min(200, trimmed.length),
        quote: quote,
      ),
      createdAt: timestamp,
    );
    await _repository.save(documentId, annotation);
    return BookmarkToggleResult(
      status: BookmarkToggleStatus.added,
      annotation: annotation,
    );
  }
}
