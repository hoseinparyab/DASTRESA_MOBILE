import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/contracts/saved_quote_repository.dart';
import '../../core/models/app_settings.dart';
import '../annotations/data/repositories/shared_prefs_hub_loader.dart';
import '../annotations/domain/entities/hub_item.dart';
import '../annotations/domain/repositories/annotation_repository.dart';
import '../pdf_reader/pdf_highlights.dart';
import '../pdf_reader/region_ocr.dart';
import '../reading_progress/domain/repositories/reading_progress_repository.dart';

/// SharedPreferences-backed implementation of [SavedQuoteRepository].
///
/// When [progressRepository] and [annotationRepository] are supplied, delegates
/// to [UnifiedNotesHubService] so document titles resolve accurately across
/// content hashes and paths, and all highlights/OCR quotes/notes/bookmarks are
/// returned with exact page numbers and normalized anchor coordinates.
class SharedPrefsSavedQuoteRepository implements SavedQuoteRepository {
  SharedPrefsSavedQuoteRepository(
    this._prefs, {
    ReadingProgressRepository? progressRepository,
    AnnotationRepository? annotationRepository,
  }) : _progressRepository = progressRepository,
       _annotationRepository = annotationRepository {
    PdfHighlightStore.revision.addListener(_notifyChanged);
    RegionQuoteStore.revision.addListener(_notifyChanged);
    _annotationSubscription = _annotationRepository?.changes.listen(
      (_) => _notifyChanged(),
    );
  }

  static const List<int> _defaultRegionPalette = [0xFFFDE047, 0xFFBBF7D0];
  static const int _defaultNoteBadge = 0xFFBFDBFE;
  static const int _defaultBookmarkBadge = 0xFFFDE68A;

  final SharedPreferences _prefs;
  final ReadingProgressRepository? _progressRepository;
  final AnnotationRepository? _annotationRepository;
  StreamSubscription<String>? _annotationSubscription;
  final StreamController<void> _changes = StreamController<void>.broadcast();
  bool _disposed = false;

  @override
  Stream<void> get changes => _changes.stream;

  void _notifyChanged() {
    if (!_disposed && !_changes.isClosed) {
      _changes.add(null);
    }
  }

  String _cleanTitle(String raw) {
    final name = raw.split(RegExp(r'[/\\]')).last;
    return name.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '');
  }

  ({String title, String? path, int? totalPages}) _resolveFallbackDoc(
    String documentId,
    List<RecentDocument> recentDocuments,
  ) {
    final prog = _progressRepository?.findByIdSync(documentId);
    if (prog != null && prog.lastPath.isNotEmpty) {
      for (final doc in recentDocuments) {
        if (doc.path == prog.lastPath) {
          return (
            title: _cleanTitle(doc.title),
            path: doc.path,
            totalPages: prog.hasKnownPageCount ? prog.sourcePageCount : null,
          );
        }
      }
      return (
        title: _cleanTitle(prog.lastPath),
        path: prog.lastPath,
        totalPages: prog.hasKnownPageCount ? prog.sourcePageCount : null,
      );
    }
    for (final doc in recentDocuments) {
      if (doc.path == documentId || doc.title == documentId) {
        final docProg = _progressRepository?.findByPathSync(doc.path);
        return (
          title: _cleanTitle(doc.title),
          path: doc.path,
          totalPages: docProg?.hasKnownPageCount == true
              ? docProg!.sourcePageCount
              : null,
        );
      }
    }
    return (title: _cleanTitle(documentId), path: null, totalPages: null);
  }

  @override
  Future<List<SavedQuoteEntry>> loadAll({
    required List<RecentDocument> recentDocuments,
  }) async {
    final progress = _progressRepository;
    final annotations = _annotationRepository;
    if (progress != null && annotations != null) {
      final hub = UnifiedNotesHubService(
        prefs: _prefs,
        annotations: annotations,
        progress: progress,
      );
      final hubItems = await hub.loadAll(recentDocuments: recentDocuments);
      final fallbackEpoch = DateTime.fromMillisecondsSinceEpoch(0);
      hubItems.sort(
        (a, b) => (b.createdAt ?? fallbackEpoch).compareTo(
          a.createdAt ?? fallbackEpoch,
        ),
      );
      return [
        for (final item in hubItems)
          if (item.displayPrimary.isNotEmpty)
            SavedQuoteEntry(
              text: item.displayPrimary,
              documentTitle: item.documentTitle,
              pageNumber: item.sourcePage,
              badgeColorValue: switch (item.kind) {
                HubItemKind.highlight =>
                  item.colorValue ?? _defaultRegionPalette.first,
                HubItemKind.ocrQuote =>
                  item.colorValue ?? _defaultRegionPalette.first,
                HubItemKind.note => _defaultNoteBadge,
                HubItemKind.bookmark => _defaultBookmarkBadge,
              },
              documentId: item.documentId,
              documentPath: item.documentPath.isEmpty
                  ? null
                  : item.documentPath,
              kind: item.kind.name,
              noteText: item.userText.trim().isEmpty
                  ? null
                  : item.userText.trim(),
              totalPages:
                  (progress.findByIdSync(item.documentId)?.hasKnownPageCount ==
                      true
                  ? progress.findByIdSync(item.documentId)?.sourcePageCount
                  : progress
                            .findByPathSync(item.documentPath)
                            ?.hasKnownPageCount ==
                        true
                  ? progress.findByPathSync(item.documentPath)?.sourcePageCount
                  : null),
              createdAt: item.createdAt,
              targetRects: item.targetRects,
            ),
      ];
    }

    final items = <SavedQuoteEntry>[];

    try {
      final pdfHighlights = await PdfHighlightStore.loadAll(prefs: _prefs);
      for (final highlight in pdfHighlights) {
        final trimmed = highlight.text.trim();
        if (trimmed.isEmpty) continue;
        final resolved = _resolveFallbackDoc(
          highlight.documentId,
          recentDocuments,
        );
        items.add(
          SavedQuoteEntry(
            text: trimmed,
            documentTitle: resolved.title,
            pageNumber: highlight.pageNumber,
            badgeColorValue: highlight.color,
            documentId: highlight.documentId,
            documentPath: resolved.path,
            kind: 'highlight',
            totalPages: resolved.totalPages,
            createdAt: highlight.createdAt,
            targetRects: [
              for (final r in highlight.rects)
                (left: r.left, top: r.top, right: r.right, bottom: r.bottom),
            ],
          ),
        );
      }
    } catch (_) {}

    try {
      final quotes = await RegionQuoteStore.loadAll(prefs: _prefs);
      for (var i = 0; i < quotes.length; i++) {
        final quote = quotes[i];
        final trimmed = quote.text.trim();
        if (trimmed.isEmpty) continue;
        final resolved = _resolveFallbackDoc(quote.path, recentDocuments);
        items.add(
          SavedQuoteEntry(
            text: trimmed,
            documentTitle: resolved.title,
            pageNumber: quote.page,
            badgeColorValue:
                _defaultRegionPalette[i % _defaultRegionPalette.length],
            documentPath: quote.path,
            kind: 'ocrQuote',
            totalPages: resolved.totalPages,
            targetRects: [
              (
                left: quote.rect.left,
                top: quote.rect.top,
                right: quote.rect.right,
                bottom: quote.rect.bottom,
              ),
            ],
          ),
        );
      }
    } catch (_) {}

    final fallbackEpoch = DateTime.fromMillisecondsSinceEpoch(0);
    items.sort(
      (a, b) => (b.createdAt ?? fallbackEpoch).compareTo(
        a.createdAt ?? fallbackEpoch,
      ),
    );
    return items;
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    PdfHighlightStore.revision.removeListener(_notifyChanged);
    RegionQuoteStore.revision.removeListener(_notifyChanged);
    _annotationSubscription?.cancel();
    _changes.close();
  }
}

/// Reactive application controller exposing merged highlights and region quotes
/// across HomeScreen and HighlightsTab without duplicating persistence logic.
class SavedQuotesController
    extends StateNotifier<AsyncValue<List<SavedQuoteEntry>>> {
  SavedQuotesController(this._repository, this._readRecentDocuments)
    : super(const AsyncValue.loading()) {
    _subscription = _repository.changes.listen((_) {
      unawaited(refresh());
    });
    unawaited(refresh());
  }

  final SavedQuoteRepository _repository;
  final List<RecentDocument> Function() _readRecentDocuments;
  StreamSubscription<void>? _subscription;

  Future<void> refresh() async {
    try {
      final entries = await _repository.loadAll(
        recentDocuments: _readRecentDocuments(),
      );
      if (mounted) {
        state = AsyncValue.data(entries);
      }
    } catch (error, stackTrace) {
      if (mounted) {
        state = AsyncValue.error(error, stackTrace);
      }
    }
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }
}
