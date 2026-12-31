import '../models/app_settings.dart';

/// Unified read model representing a saved highlight, OCR region quote, note,
/// or bookmark with exact document and page location metadata.
class SavedQuoteEntry {
  const SavedQuoteEntry({
    required this.text,
    required this.documentTitle,
    required this.pageNumber,
    required this.badgeColorValue,
    this.documentId,
    this.documentPath,
    this.kind = 'highlight',
    this.noteText,
    this.totalPages,
    this.createdAt,
    this.targetRects = const [],
  });

  final String text;
  final String documentTitle;
  final int pageNumber;
  final int badgeColorValue;
  final String? documentId;
  final String? documentPath;

  /// One of `'highlight'`, `'ocrQuote'`, `'note'`, or `'bookmark'`.
  final String kind;
  final String? noteText;
  final int? totalPages;
  final DateTime? createdAt;

  /// Normalized `0..1` source PDF rectangles for exact line location & jump.
  final List<({double left, double top, double right, double bottom})>
  targetRects;

  /// Vertical region on the source page derived from the first normalized rect:
  /// `'top'`, `'middle'`, `'bottom'`, or `null` when unavailable.
  String? get pageRegionKey {
    if (targetRects.isEmpty) return null;
    final top = targetRects.first.top.clamp(0.0, 1.0);
    if (top < 0.33) return 'top';
    if (top < 0.66) return 'middle';
    return 'bottom';
  }
}

/// Pure domain port for loading merged study quotes across local annotation stores.
abstract class SavedQuoteRepository {
  /// Broadcasts whenever underlying highlights or OCR quotes change.
  Stream<void> get changes;

  /// Loads and merges saved highlights and region quotes, resolving titles
  /// against [recentDocuments].
  Future<List<SavedQuoteEntry>> loadAll({
    required List<RecentDocument> recentDocuments,
  });

  void dispose();
}
