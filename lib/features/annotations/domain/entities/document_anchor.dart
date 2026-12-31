/// Stable content-derived identifier for a PDF document (SHA-256 hex).
typedef DocumentId = String;

/// Pure domain anchor pointing to an original PDF page and character range.
///
/// Independent of reflow pagination, viewport size, font scale, or Flutter UI
/// types. Uses the same JSON schema as legacy `AdaptiveAnchor` so persisted
/// bookmarks, notes, and reading positions remain backward-compatible.
class DocumentAnchor {
  const DocumentAnchor({
    required this.blockId,
    required this.blockOffset,
    required this.sourcePage,
    required this.sourceStart,
    required this.sourceEnd,
    required this.quote,
  });

  final String blockId;

  /// Offset inside the block text (0 when the anchor starts at block origin).
  final int blockOffset;

  /// 1-based original PDF page number.
  final int sourcePage;

  /// Character range in the original page text.
  final int sourceStart;
  final int sourceEnd;

  /// Short excerpt for accessibility labels and bookmark lists.
  final String quote;

  DocumentAnchor copyWith({
    int? blockOffset,
    int? sourceStart,
    int? sourceEnd,
    String? quote,
  }) => DocumentAnchor(
    blockId: blockId,
    blockOffset: blockOffset ?? this.blockOffset,
    sourcePage: sourcePage,
    sourceStart: sourceStart ?? this.sourceStart,
    sourceEnd: sourceEnd ?? this.sourceEnd,
    quote: quote ?? this.quote,
  );

  Map<String, dynamic> toJson() => {
    'blockId': blockId,
    'blockOffset': blockOffset,
    'sourcePage': sourcePage,
    'sourceStart': sourceStart,
    'sourceEnd': sourceEnd,
    'quote': quote,
  };

  static DocumentAnchor? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final blockId = raw['blockId'];
    final blockOffset = raw['blockOffset'];
    final sourcePage = raw['sourcePage'];
    final sourceStart = raw['sourceStart'];
    final sourceEnd = raw['sourceEnd'];
    final quote = raw['quote'];
    if (blockId is! String ||
        blockId.isEmpty ||
        blockOffset is! int ||
        sourcePage is! int ||
        sourcePage < 1 ||
        sourceStart is! int ||
        sourceEnd is! int) {
      return null;
    }
    final safeStart = sourceStart < 0 ? 0 : sourceStart;
    return DocumentAnchor(
      blockId: blockId,
      blockOffset: blockOffset < 0 ? 0 : blockOffset,
      sourcePage: sourcePage,
      sourceStart: safeStart,
      sourceEnd: sourceEnd < safeStart ? safeStart : sourceEnd,
      quote: quote is String ? quote : '',
    );
  }
}

enum AnnotationKind { bookmark, note }

/// Pure domain representation of a bookmark or note anchored to original text.
class DocumentAnnotation {
  const DocumentAnnotation({
    required this.id,
    required this.kind,
    required this.anchor,
    required this.createdAt,
    this.note = '',
  });

  final String id;
  final AnnotationKind kind;
  final DocumentAnchor anchor;
  final DateTime createdAt;
  final String note;

  DocumentAnnotation copyWith({String? note, DocumentAnchor? anchor}) =>
      DocumentAnnotation(
        id: id,
        kind: kind,
        anchor: anchor ?? this.anchor,
        createdAt: createdAt,
        note: note ?? this.note,
      );

  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind.name,
    'anchor': anchor.toJson(),
    'createdAt': createdAt.toIso8601String(),
    if (note.isNotEmpty) 'note': note,
  };

  static DocumentAnnotation? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final kind = raw['kind'];
    final anchor = DocumentAnchor.fromJson(raw['anchor']);
    final createdAtRaw = raw['createdAt'];
    final createdAt = createdAtRaw is String
        ? DateTime.tryParse(createdAtRaw)
        : null;
    if (id is! String ||
        id.isEmpty ||
        kind is! String ||
        anchor == null ||
        createdAt == null) {
      return null;
    }
    final parsedKind = switch (kind) {
      'bookmark' => AnnotationKind.bookmark,
      'note' => AnnotationKind.note,
      _ => null,
    };
    if (parsedKind == null) return null;
    final note = raw['note'];
    return DocumentAnnotation(
      id: id,
      kind: parsedKind,
      anchor: anchor,
      createdAt: createdAt,
      note: note is String ? note : '',
    );
  }
}

int _annotationSeq = 0;

/// Creates a unique local identifier compatible with legacy `bm-`/`nt-` IDs.
String createDocumentAnnotationId(AnnotationKind kind, {DateTime? now}) {
  _annotationSeq++;
  final stamp = (now ?? DateTime.now()).microsecondsSinceEpoch.toRadixString(
    36,
  );
  final prefix = kind == AnnotationKind.bookmark ? 'bm' : 'nt';
  return '$prefix-$stamp-${_annotationSeq.toRadixString(36)}';
}

/// Builds a concise whitespace-collapsed excerpt suitable for accessibility
/// labels and bookmark rows without truncating mid-surrogate pair.
String buildAnchorExcerpt(String text, {int maxLength = 96}) {
  final collapsed = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (collapsed.length <= maxLength) return collapsed;
  return '${collapsed.substring(0, maxLength - 1).trimRight()}…';
}
