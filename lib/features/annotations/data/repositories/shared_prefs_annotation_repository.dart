import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/entities/document_anchor.dart';
import '../../domain/repositories/annotation_repository.dart';

/// SharedPreferences adapter for [AnnotationRepository].
///
/// Reuses the exact legacy key prefix (`dastresa.adaptiveAnnotations.v1.`) and
/// JSON schema so existing bookmarks and notes remain intact with zero migration
/// risk.
class SharedPrefsAnnotationRepository implements AnnotationRepository {
  SharedPrefsAnnotationRepository(this._prefs);

  static const String keyPrefix = 'dastresa.adaptiveAnnotations.v1.';

  final SharedPreferences _prefs;
  final StreamController<DocumentId> _changes =
      StreamController<DocumentId>.broadcast();

  static String storageKey(DocumentId documentId) => '$keyPrefix$documentId';

  @override
  Stream<DocumentId> get changes => _changes.stream;

  @override
  Future<List<DocumentAnnotation>> loadForDocument(
    DocumentId documentId,
  ) async {
    final raw = _prefs.getString(storageKey(documentId));
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      final result = <DocumentAnnotation>[];
      for (final entry in decoded) {
        final parsed = DocumentAnnotation.fromJson(entry);
        if (parsed != null) result.add(parsed);
      }
      result.sort((a, b) => a.createdAt.compareTo(b.createdAt));
      return result;
    } catch (_) {
      return [];
    }
  }

  @override
  Future<void> save(
    DocumentId documentId,
    DocumentAnnotation annotation,
  ) async {
    final list = await loadForDocument(documentId);
    final index = list.indexWhere((item) => item.id == annotation.id);
    if (index >= 0) {
      list[index] = annotation;
    } else {
      list.add(annotation);
    }
    await _write(documentId, list);
  }

  @override
  Future<void> remove(DocumentId documentId, String annotationId) async {
    final list = await loadForDocument(documentId);
    final before = list.length;
    list.removeWhere((item) => item.id == annotationId);
    if (list.length == before) return;
    await _write(documentId, list);
  }

  Future<void> _write(
    DocumentId documentId,
    List<DocumentAnnotation> list,
  ) async {
    final ok = await _prefs.setString(
      storageKey(documentId),
      jsonEncode([for (final item in list) item.toJson()]),
    );
    if (!ok) {
      throw StateError('Could not save document annotations');
    }
    if (!_changes.isClosed) {
      _changes.add(documentId);
    }
  }

  @override
  void dispose() {
    unawaited(_changes.close());
  }
}

/// SharedPreferences adapter for [ReadingPositionRepository].
///
/// Reuses the exact legacy key prefix (`dastresa.adaptivePosition.v1.`) and
/// JSON schema so saved reading positions survive seamlessly.
class SharedPrefsReadingPositionRepository
    implements ReadingPositionRepository {
  SharedPrefsReadingPositionRepository(this._prefs);

  static const String keyPrefix = 'dastresa.adaptivePosition.v1.';

  final SharedPreferences _prefs;

  static String storageKey(DocumentId documentId) => '$keyPrefix$documentId';

  @override
  Future<DocumentAnchor?> load(DocumentId documentId) async {
    final raw = _prefs.getString(storageKey(documentId));
    if (raw == null || raw.isEmpty) return null;
    try {
      return DocumentAnchor.fromJson(jsonDecode(raw));
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> save(DocumentId documentId, DocumentAnchor anchor) async {
    final ok = await _prefs.setString(
      storageKey(documentId),
      jsonEncode(anchor.toJson()),
    );
    if (!ok) {
      throw StateError('Could not save reading position');
    }
  }

  @override
  Future<void> clear(DocumentId documentId) async {
    await _prefs.remove(storageKey(documentId));
  }
}
