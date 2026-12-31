import '../../../pdf_reader/adaptive_reading/adaptive_document.dart';
import '../../domain/entities/document_anchor.dart';

/// Bridges pure domain annotation entities with legacy `AdaptiveAnchor` and
/// `AdaptiveAnnotation` models during incremental migration (see ADR-004).
DocumentAnchor toDomainAnchor(AdaptiveAnchor anchor) => DocumentAnchor(
  blockId: anchor.blockId,
  blockOffset: anchor.blockOffset,
  sourcePage: anchor.sourcePage,
  sourceStart: anchor.sourceStart,
  sourceEnd: anchor.sourceEnd,
  quote: anchor.quote,
);

AdaptiveAnchor toLegacyAnchor(DocumentAnchor anchor) => AdaptiveAnchor(
  blockId: anchor.blockId,
  blockOffset: anchor.blockOffset,
  sourcePage: anchor.sourcePage,
  sourceStart: anchor.sourceStart,
  sourceEnd: anchor.sourceEnd,
  quote: anchor.quote,
);

AnnotationKind toDomainAnnotationKind(AdaptiveAnnotationKind kind) =>
    kind == AdaptiveAnnotationKind.bookmark
    ? AnnotationKind.bookmark
    : AnnotationKind.note;

AdaptiveAnnotationKind toLegacyAnnotationKind(AnnotationKind kind) =>
    kind == AnnotationKind.bookmark
    ? AdaptiveAnnotationKind.bookmark
    : AdaptiveAnnotationKind.note;

DocumentAnnotation toDomainAnnotation(AdaptiveAnnotation annotation) =>
    DocumentAnnotation(
      id: annotation.id,
      kind: toDomainAnnotationKind(annotation.kind),
      anchor: toDomainAnchor(annotation.anchor),
      createdAt: annotation.createdAt,
      note: annotation.note,
    );

AdaptiveAnnotation toLegacyAnnotation(DocumentAnnotation annotation) =>
    AdaptiveAnnotation(
      id: annotation.id,
      kind: toLegacyAnnotationKind(annotation.kind),
      anchor: toLegacyAnchor(annotation.anchor),
      createdAt: annotation.createdAt,
      note: annotation.note,
    );
