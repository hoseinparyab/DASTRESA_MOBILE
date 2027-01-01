import 'package:flutter/foundation.dart' show compute;
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/models/app_settings.dart';
import '../../../../core/utils/hash_utils.dart';
import '../../../pdf_reader/pdf_highlights.dart';
import '../../../pdf_reader/region_ocr.dart';
import '../../../reading_progress/domain/repositories/reading_progress_repository.dart';
import '../../domain/entities/document_anchor.dart';
import '../../domain/entities/hub_item.dart';
import '../../domain/repositories/annotation_repository.dart';

/// Unified read/edit/delete adapter over the three existing local annotation
/// stores (`AnnotationRepository`, `PdfHighlightStore`, `RegionQuoteStore`)
/// without creating a duplicate database or migrating away user records.
class UnifiedNotesHubService {
  UnifiedNotesHubService({
    required SharedPreferences prefs,
    required AnnotationRepository annotations,
    required ReadingProgressRepository progress,
  }) : _prefs = prefs,
       _annotations = annotations,
       _progress = progress;

  final SharedPreferences _prefs;
  final AnnotationRepository _annotations;
  final ReadingProgressRepository _progress;

  String _cleanTitle(String raw) {
    final name = raw.split(RegExp(r'[/\\]')).last;
    return name.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '');
  }

  String _titleForPath(String path, List<RecentDocument> recentDocuments) {
    for (final doc in recentDocuments) {
      if (doc.path == path) {
        return _cleanTitle(doc.title);
      }
    }
    return _cleanTitle(path);
  }

  ({String title, String path}) _resolveDocInfo(
    String documentId,
    List<RecentDocument> recentDocuments,
    Map<String, RecentDocument> contentHashIndex,
  ) {
    final prog = _progress.findByIdSync(documentId);
    if (prog != null && prog.lastPath.isNotEmpty) {
      for (final doc in recentDocuments) {
        if (doc.path == prog.lastPath) {
          return (title: _cleanTitle(doc.title), path: doc.path);
        }
      }
      return (title: _cleanTitle(prog.lastPath), path: prog.lastPath);
    }
    final byHash = contentHashIndex[documentId];
    if (byHash != null) {
      return (title: _cleanTitle(byHash.title), path: byHash.path);
    }
    for (final doc in recentDocuments) {
      if (doc.path == documentId || doc.title == documentId) {
        return (title: _cleanTitle(doc.title), path: doc.path);
      }
    }
    return (title: _cleanTitle(documentId), path: documentId);
  }

  Future<Map<String, RecentDocument>> _buildContentHashIndex(
    List<RecentDocument> recentDocuments,
  ) async {
    final map = <String, RecentDocument>{};
    for (final doc in recentDocuments) {
      final cached = _progress.findByPathSync(doc.path);
      if (cached != null) {
        map[cached.documentId] = doc;
        continue;
      }
      try {
        final hash = await compute(sha256FileHex, doc.path);
        map[hash] = doc;
      } catch (_) {}
    }
    return map;
  }

  Future<List<HubItem>> loadAll({
    required List<RecentDocument> recentDocuments,
  }) async {
    final items = <HubItem>[];
    final seenIds = <String>{};
    final contentHashIndex = await _buildContentHashIndex(recentDocuments);

    // 1. Notes & Bookmarks from AnnotationRepository (all known doc IDs).
    final docIds = <String>{};
    for (final p in _progress.loadAllSync().values) {
      docIds.add(p.documentId);
    }
    const prefix = 'dastresa.adaptiveAnnotations.v1.';
    for (final key in _prefs.getKeys()) {
      if (key.startsWith(prefix)) {
        docIds.add(key.substring(prefix.length));
      }
    }
    for (final docId in docIds) {
      final info = _resolveDocInfo(docId, recentDocuments, contentHashIndex);
      final annotations = await _annotations.loadForDocument(docId);
      for (final a in annotations) {
        if (!seenIds.add('ann:${a.id}')) continue;
        items.add(
          HubItem(
            id: a.id,
            kind: a.kind == AnnotationKind.bookmark
                ? HubItemKind.bookmark
                : HubItemKind.note,
            documentId: docId,
            documentTitle: info.title,
            documentPath: info.path,
            sourcePage: a.anchor.sourcePage,
            originalQuote: a.anchor.quote,
            userText: a.note,
            createdAt: a.createdAt,
            blockId: a.anchor.blockId,
            sourceStart: a.anchor.sourceStart,
            sourceEnd: a.anchor.sourceEnd,
          ),
        );
      }
    }

    // 2. PDF highlights from PdfHighlightStore.
    try {
      final highlights = await PdfHighlightStore.loadAll(prefs: _prefs);
      for (final h in highlights) {
        if (!seenIds.add('hl:${h.id}')) continue;
        final info = _resolveDocInfo(
          h.documentId,
          recentDocuments,
          contentHashIndex,
        );
        items.add(
          HubItem(
            id: h.id,
            kind: HubItemKind.highlight,
            documentId: h.documentId,
            documentTitle: info.title,
            documentPath: info.path,
            sourcePage: h.pageNumber,
            originalQuote: h.text,
            colorValue: h.color,
            createdAt: h.createdAt,
            sourceStart: h.charStart,
            sourceEnd: h.charEnd,
            targetRects: [
              for (final r in h.rects)
                (left: r.left, top: r.top, right: r.right, bottom: r.bottom),
            ],
          ),
        );
      }
    } catch (_) {}

    // 3. OCR region quotes from RegionQuoteStore.
    try {
      final quotes = await RegionQuoteStore.loadAll(prefs: _prefs);
      for (var i = 0; i < quotes.length; i++) {
        final q = quotes[i];
        final trimmed = q.text.trim();
        if (trimmed.isEmpty) continue;
        final docId = _progress.findByPathSync(q.path)?.documentId ?? q.path;
        items.add(
          HubItem(
            id: 'ocr:$i:${q.path}:${q.page}',
            kind: HubItemKind.ocrQuote,
            documentId: docId,
            documentTitle: _titleForPath(q.path, recentDocuments),
            documentPath: q.path,
            sourcePage: q.page,
            originalQuote: trimmed,
            colorValue: 0xFFFDE047,
            regionRectIndex: i,
            targetRects: [
              (
                left: q.rect.left,
                top: q.rect.top,
                right: q.rect.right,
                bottom: q.rect.bottom,
              ),
            ],
          ),
        );
      }
    } catch (_) {}

    return items;
  }

  /// Updates only the user note text on an annotation while preserving
  /// `originalQuote` untouched.
  Future<void> updateNoteText(HubItem item, String newNoteText) async {
    if (item.kind != HubItemKind.note && item.kind != HubItemKind.bookmark) {
      return;
    }
    final list = await _annotations.loadForDocument(item.documentId);
    final idx = list.indexWhere((a) => a.id == item.id);
    if (idx < 0) return;
    await _annotations.save(
      item.documentId,
      list[idx].copyWith(note: newNoteText.trim()),
    );
  }

  Future<void> deleteItem(HubItem item) async {
    switch (item.kind) {
      case HubItemKind.note:
      case HubItemKind.bookmark:
        await _annotations.remove(item.documentId, item.id);
      case HubItemKind.highlight:
        await PdfHighlightStore.delete(item.documentId, item.id, prefs: _prefs);
      case HubItemKind.ocrQuote:
        await RegionQuoteStore.deleteMatch(
          path: item.documentPath,
          page: item.sourcePage,
          text: item.originalQuote,
          prefs: _prefs,
        );
    }
  }
}
