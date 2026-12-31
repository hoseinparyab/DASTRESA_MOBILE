import 'dart:math' as math;

/// Completion status of a document.
///
/// Reaching the last page NEVER flips [status] to [completed]; only an explicit
/// user action marks a document completed.
enum ReadingStatus { notStarted, inProgress, completed }

/// Inclusive 1-based range of source PDF pages settled in view.
class PageRange {
  const PageRange(this.start, this.end);

  final int start;
  final int end;

  int get count => end >= start ? (end - start + 1) : 0;

  Map<String, dynamic> toJson() => {'start': start, 'end': end};

  static PageRange? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final s = raw['start'];
    final e = raw['end'];
    if (s is! int || e is! int || s < 1 || e < s) return null;
    return PageRange(s, e);
  }

  @override
  bool operator ==(Object other) =>
      other is PageRange && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);
}

/// Inserts [page] (1-based) into sorted, coalesced [ranges].
List<PageRange> addViewedPage(List<PageRange> ranges, int page) {
  if (page < 1) return ranges;
  final next = <PageRange>[...ranges, PageRange(page, page)]
    ..sort((a, b) => a.start.compareTo(b.start));
  final merged = <PageRange>[];
  for (final r in next) {
    if (merged.isEmpty) {
      merged.add(r);
    } else {
      final prev = merged.last;
      if (r.start <= prev.end + 1) {
        merged[merged.length - 1] = PageRange(
          prev.start,
          math.max(prev.end, r.end),
        );
      } else {
        merged.add(r);
      }
    }
  }
  return merged;
}

/// Clamps viewed ranges to `1..maxPage` when a PDF is replaced/shortened.
List<PageRange> clampViewedRanges(List<PageRange> ranges, int maxPage) {
  if (maxPage < 1) return const [];
  final clamped = <PageRange>[];
  for (final r in ranges) {
    if (r.start > maxPage) continue;
    clamped.add(PageRange(r.start < 1 ? 1 : r.start, math.min(r.end, maxPage)));
  }
  return clamped;
}

int countViewedPages(List<PageRange> ranges) {
  var total = 0;
  for (final r in ranges) {
    total += r.count;
  }
  return total;
}

/// Durable reading progress for a document, keyed by stable [documentId]
/// (SHA-256 content hash when resolved, never title/filename alone).
///
/// Tracks source PDF page position (1-based) in BOTH original and reflow modes
/// so adaptive typography changes never distort reading progress.
class ReadingProgress {
  const ReadingProgress({
    required this.documentId,
    required this.lastPath,
    this.lastSourcePage,
    this.sourcePageCount,
    this.normalizedViewportOffset,
    this.sourceBlockId,
    this.sourceCharOffset,
    this.furthestSourcePage,
    this.viewedRanges = const [],
    this.status = ReadingStatus.notStarted,
    this.isFavorite = false,
    this.inReadingQueue = false,
    required this.updatedAtUtc,
    this.completedAtUtc,
  });

  final String documentId;
  final String lastPath;

  /// 1-based current source PDF page (`null` until opened at least once).
  final int? lastSourcePage;

  /// Total source PDF pages (`null` when metadata is not yet known).
  final int? sourcePageCount;

  /// Normalized vertical position (0..1) inside [lastSourcePage].
  final double? normalizedViewportOffset;

  /// Optional reflow block/character anchor for exact restoration.
  final String? sourceBlockId;
  final int? sourceCharOffset;

  /// Farthest 1-based source page visited (never used as resume target).
  final int? furthestSourcePage;

  /// Coalesced 1-based ranges of pages settled in view (dwell heuristic).
  final List<PageRange> viewedRanges;

  final ReadingStatus status;
  final bool isFavorite;
  final bool inReadingQueue;
  final DateTime updatedAtUtc;
  final DateTime? completedAtUtc;

  bool get hasKnownPageCount => sourcePageCount != null && sourcePageCount! > 0;

  bool get isOpened => lastSourcePage != null && lastSourcePage! >= 1;

  int? get safeCurrentPage {
    final page = lastSourcePage;
    if (page == null) return null;
    if (hasKnownPageCount) {
      return page.clamp(1, sourcePageCount!);
    }
    return page < 1 ? 1 : page;
  }

  /// Pages remaining strictly after the current page (`0` on the final page).
  int? get remainingAfterCurrent {
    final current = safeCurrentPage;
    if (!hasKnownPageCount || current == null) return null;
    return math.max(sourcePageCount! - current, 0);
  }

  /// Location percentage `100 * currentPage / totalPages` clamped to `0..100`.
  ///
  /// Represents *location*, NOT proof that all earlier pages were read.
  double get positionPercent {
    final current = safeCurrentPage;
    if (!hasKnownPageCount || current == null) return 0.0;
    return (100.0 * current / sourcePageCount!).clamp(0.0, 100.0);
  }

  double get positionFraction => (positionPercent / 100.0).clamp(0.0, 1.0);

  int get viewedPageCount => countViewedPages(viewedRanges);

  /// Records a settled page update without ever auto-completing the book.
  ReadingProgress recordSettledPage({
    required int sourcePage,
    int? pageCount,
    String? path,
    double? viewportOffset,
    String? blockId,
    int? charOffset,
    bool countAsViewed = true,
    required DateTime nowUtc,
  }) {
    final nextCount = (pageCount != null && pageCount > 0)
        ? pageCount
        : sourcePageCount;
    final clampedPage = nextCount != null && nextCount > 0
        ? sourcePage.clamp(1, nextCount)
        : math.max(sourcePage, 1);
    final safeOffset = viewportOffset?.clamp(0.0, 1.0).toDouble();
    final clampedRanges = nextCount != null && nextCount > 0
        ? clampViewedRanges(viewedRanges, nextCount)
        : viewedRanges;
    final nextViewed = countAsViewed
        ? addViewedPage(clampedRanges, clampedPage)
        : clampedRanges;
    final prevFurthest = furthestSourcePage ?? 0;
    final nextFurthest = nextCount != null && nextCount > 0
        ? math.max(prevFurthest, clampedPage).clamp(1, nextCount)
        : math.max(prevFurthest, clampedPage);

    return ReadingProgress(
      documentId: documentId,
      lastPath: path ?? lastPath,
      lastSourcePage: clampedPage,
      sourcePageCount: nextCount,
      normalizedViewportOffset: safeOffset ?? normalizedViewportOffset,
      sourceBlockId: blockId ?? sourceBlockId,
      sourceCharOffset: charOffset ?? sourceCharOffset,
      furthestSourcePage: nextFurthest,
      viewedRanges: nextViewed,
      status: status == ReadingStatus.completed
          ? ReadingStatus.completed
          : ReadingStatus.inProgress,
      isFavorite: isFavorite,
      inReadingQueue: inReadingQueue,
      updatedAtUtc: nowUtc.toUtc(),
      completedAtUtc: completedAtUtc,
    );
  }

  ReadingProgress markCompleted(DateTime nowUtc) => ReadingProgress(
    documentId: documentId,
    lastPath: lastPath,
    lastSourcePage: lastSourcePage,
    sourcePageCount: sourcePageCount,
    normalizedViewportOffset: normalizedViewportOffset,
    sourceBlockId: sourceBlockId,
    sourceCharOffset: sourceCharOffset,
    furthestSourcePage: furthestSourcePage,
    viewedRanges: viewedRanges,
    status: ReadingStatus.completed,
    isFavorite: isFavorite,
    inReadingQueue: false,
    updatedAtUtc: nowUtc.toUtc(),
    completedAtUtc: nowUtc.toUtc(),
  );

  ReadingProgress reopen(DateTime nowUtc) => ReadingProgress(
    documentId: documentId,
    lastPath: lastPath,
    lastSourcePage: lastSourcePage,
    sourcePageCount: sourcePageCount,
    normalizedViewportOffset: normalizedViewportOffset,
    sourceBlockId: sourceBlockId,
    sourceCharOffset: sourceCharOffset,
    furthestSourcePage: furthestSourcePage,
    viewedRanges: viewedRanges,
    status: isOpened ? ReadingStatus.inProgress : ReadingStatus.notStarted,
    isFavorite: isFavorite,
    inReadingQueue: inReadingQueue,
    updatedAtUtc: nowUtc.toUtc(),
    completedAtUtc: null,
  );

  ReadingProgress toggleFavorite(DateTime nowUtc) => ReadingProgress(
    documentId: documentId,
    lastPath: lastPath,
    lastSourcePage: lastSourcePage,
    sourcePageCount: sourcePageCount,
    normalizedViewportOffset: normalizedViewportOffset,
    sourceBlockId: sourceBlockId,
    sourceCharOffset: sourceCharOffset,
    furthestSourcePage: furthestSourcePage,
    viewedRanges: viewedRanges,
    status: status,
    isFavorite: !isFavorite,
    inReadingQueue: inReadingQueue,
    updatedAtUtc: nowUtc.toUtc(),
    completedAtUtc: completedAtUtc,
  );

  ReadingProgress toggleReadingQueue(DateTime nowUtc) => ReadingProgress(
    documentId: documentId,
    lastPath: lastPath,
    lastSourcePage: lastSourcePage,
    sourcePageCount: sourcePageCount,
    normalizedViewportOffset: normalizedViewportOffset,
    sourceBlockId: sourceBlockId,
    sourceCharOffset: sourceCharOffset,
    furthestSourcePage: furthestSourcePage,
    viewedRanges: viewedRanges,
    status: status,
    isFavorite: isFavorite,
    inReadingQueue: !inReadingQueue,
    updatedAtUtc: nowUtc.toUtc(),
    completedAtUtc: completedAtUtc,
  );

  Map<String, dynamic> toJson() => {
    'documentId': documentId,
    'lastPath': lastPath,
    if (lastSourcePage != null) 'lastSourcePage': lastSourcePage,
    if (sourcePageCount != null) 'sourcePageCount': sourcePageCount,
    if (normalizedViewportOffset != null)
      'normalizedViewportOffset': normalizedViewportOffset,
    if (sourceBlockId != null) 'sourceBlockId': sourceBlockId,
    if (sourceCharOffset != null) 'sourceCharOffset': sourceCharOffset,
    if (furthestSourcePage != null) 'furthestSourcePage': furthestSourcePage,
    if (viewedRanges.isNotEmpty)
      'viewedRanges': [for (final r in viewedRanges) r.toJson()],
    'status': status.name,
    if (isFavorite) 'isFavorite': true,
    if (inReadingQueue) 'inReadingQueue': true,
    'updatedAtUtc': updatedAtUtc.toUtc().toIso8601String(),
    if (completedAtUtc != null)
      'completedAtUtc': completedAtUtc!.toUtc().toIso8601String(),
  };

  static ReadingProgress? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['documentId'];
    final path = raw['lastPath'];
    final updatedRaw = raw['updatedAtUtc'];
    final updated = updatedRaw is String
        ? DateTime.tryParse(updatedRaw)?.toUtc()
        : null;
    if (id is! String || id.isEmpty || updated == null) return null;

    final countRaw = raw['sourcePageCount'];
    final pageCount = countRaw is int && countRaw > 0 ? countRaw : null;
    final pageRaw = raw['lastSourcePage'];
    int? lastPage;
    if (pageRaw is int && pageRaw >= 1) {
      lastPage = pageCount != null ? pageRaw.clamp(1, pageCount) : pageRaw;
    }

    final offsetRaw = raw['normalizedViewportOffset'];
    final offset = offsetRaw is num
        ? offsetRaw.toDouble().clamp(0.0, 1.0).toDouble()
        : null;

    final furthestRaw = raw['furthestSourcePage'];
    final furthest = furthestRaw is int && furthestRaw >= 1
        ? (pageCount != null ? furthestRaw.clamp(1, pageCount) : furthestRaw)
        : null;

    final ranges = <PageRange>[];
    final rangesRaw = raw['viewedRanges'];
    if (rangesRaw is List) {
      for (final item in rangesRaw) {
        final parsed = PageRange.fromJson(item);
        if (parsed != null) ranges.add(parsed);
      }
    }

    final status = switch (raw['status']) {
      'completed' => ReadingStatus.completed,
      'inProgress' => ReadingStatus.inProgress,
      _ => ReadingStatus.notStarted,
    };

    final completedRaw = raw['completedAtUtc'];
    final completed = completedRaw is String
        ? DateTime.tryParse(completedRaw)?.toUtc()
        : null;

    return ReadingProgress(
      documentId: id,
      lastPath: path is String ? path : '',
      lastSourcePage: lastPage,
      sourcePageCount: pageCount,
      normalizedViewportOffset: offset,
      sourceBlockId: raw['sourceBlockId'] is String
          ? raw['sourceBlockId'] as String
          : null,
      sourceCharOffset: raw['sourceCharOffset'] is int
          ? raw['sourceCharOffset'] as int
          : null,
      furthestSourcePage: furthest,
      viewedRanges: pageCount != null
          ? clampViewedRanges(ranges, pageCount)
          : ranges,
      status: status,
      isFavorite: raw['isFavorite'] == true,
      inReadingQueue: raw['inReadingQueue'] == true,
      updatedAtUtc: updated,
      completedAtUtc: completed,
    );
  }
}
