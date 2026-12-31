enum HubItemKind { note, highlight, bookmark, ocrQuote }

enum HubSortOrder { recent, oldest, sourceOrder }

class HubFilter {
  const HubFilter({
    this.searchQuery = '',
    this.kind,
    this.documentId,
    this.colorValue,
    this.sort = HubSortOrder.recent,
  });

  final String searchQuery;
  final HubItemKind? kind;
  final String? documentId;
  final int? colorValue;
  final HubSortOrder sort;

  bool get hasActiveFilters =>
      searchQuery.trim().isNotEmpty ||
      kind != null ||
      documentId != null ||
      colorValue != null;

  HubFilter copyWith({
    String? searchQuery,
    Object? kind = _sentinel,
    Object? documentId = _sentinel,
    Object? colorValue = _sentinel,
    HubSortOrder? sort,
  }) => HubFilter(
    searchQuery: searchQuery ?? this.searchQuery,
    kind: identical(kind, _sentinel) ? this.kind : kind as HubItemKind?,
    documentId: identical(documentId, _sentinel)
        ? this.documentId
        : documentId as String?,
    colorValue: identical(colorValue, _sentinel)
        ? this.colorValue
        : colorValue as int?,
    sort: sort ?? this.sort,
  );
}

const Object _sentinel = Object();

/// Unified read/view model across existing highlights, OCR quotes, notes, and
/// bookmarks without duplicating any underlying storage table.
class HubItem {
  const HubItem({
    required this.id,
    required this.kind,
    required this.documentId,
    required this.documentTitle,
    required this.documentPath,
    required this.sourcePage,
    required this.originalQuote,
    this.userText = '',
    this.colorValue,
    this.createdAt,
    this.blockId,
    this.sourceStart,
    this.sourceEnd,
    this.regionRectIndex,
    this.targetRects = const [],
  });

  final String id;
  final HubItemKind kind;
  final String documentId;
  final String documentTitle;
  final String documentPath;
  final int sourcePage;

  /// Original extracted quote (never overwritten when editing [userText]).
  final String originalQuote;

  /// Optional user-written note attached to this anchor.
  final String userText;

  /// ARGB highlight color value (when applicable).
  final int? colorValue;
  final DateTime? createdAt;
  final String? blockId;
  final int? sourceStart;
  final int? sourceEnd;
  final int? regionRectIndex;

  /// Normalized `0..1` source PDF rectangles for exact line navigation.
  final List<({double left, double top, double right, double bottom})>
      targetRects;

  String get displayPrimary =>
      originalQuote.trim().isNotEmpty ? originalQuote.trim() : userText.trim();

  bool get isLong => originalQuote.length > 160 || userText.length > 160;
}

String _normalizeForHubSearch(String raw) {
  return raw
      .replaceAll('\u064A', '\u06CC') // Arabic Yeh -> Persian Yeh
      .replaceAll('\u0649', '\u06CC')
      .replaceAll('\u0643', '\u06A9') // Arabic Kaf -> Persian Kaf
      .replaceAll('\u200C', ' ') // ZWNJ -> space for flexible lookup
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim()
      .toLowerCase();
}

/// Applies combined filters (kind, document, color, text search) and sort order.
List<HubItem> applyHubFilterAndSort(List<HubItem> source, HubFilter filter) {
  final q = _normalizeForHubSearch(filter.searchQuery);
  final filtered = <HubItem>[];

  for (final item in source) {
    if (filter.kind != null) {
      if (filter.kind == HubItemKind.highlight) {
        if (item.kind != HubItemKind.highlight &&
            item.kind != HubItemKind.ocrQuote) {
          continue;
        }
      } else if (item.kind != filter.kind) {
        continue;
      }
    }
    if (filter.documentId != null && item.documentId != filter.documentId) {
      continue;
    }
    if (filter.colorValue != null && item.colorValue != filter.colorValue) {
      continue;
    }
    if (q.isNotEmpty) {
      final haystack = _normalizeForHubSearch(
        '${item.documentTitle} ${item.originalQuote} ${item.userText}',
      );
      final qCompact = q.replaceAll(' ', '');
      final hCompact = haystack.replaceAll(' ', '');
      if (!haystack.contains(q) && !hCompact.contains(qCompact)) continue;
    }
    filtered.add(item);
  }

  final fallbackEpoch = DateTime.fromMillisecondsSinceEpoch(0);
  filtered.sort((a, b) {
    switch (filter.sort) {
      case HubSortOrder.recent:
        return (b.createdAt ?? fallbackEpoch).compareTo(
          a.createdAt ?? fallbackEpoch,
        );
      case HubSortOrder.oldest:
        return (a.createdAt ?? fallbackEpoch).compareTo(
          b.createdAt ?? fallbackEpoch,
        );
      case HubSortOrder.sourceOrder:
        final titleCmp = a.documentTitle.compareTo(b.documentTitle);
        if (titleCmp != 0) return titleCmp;
        return a.sourcePage.compareTo(b.sourcePage);
    }
  });
  return filtered;
}
