import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/entities/reading_progress.dart';
import '../../domain/repositories/reading_progress_repository.dart';

/// SharedPreferences adapter storing [ReadingProgress] keyed by durable
/// content hash (`documentId`), while indexing `lastPath` for fast Library UI.
class SharedPrefsReadingProgressRepository
    implements ReadingProgressRepository {
  SharedPrefsReadingProgressRepository(this._prefs) {
    _hydrate();
  }

  static const String storageKey = 'dastresa.readingProgress.v1';

  final SharedPreferences _prefs;
  final Map<String, ReadingProgress> _cache = {};
  final StreamController<void> _changes = StreamController<void>.broadcast();

  void _hydrate() {
    _cache.clear();
    final raw = _prefs.getString(storageKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      decoded.forEach((key, value) {
        final parsed = ReadingProgress.fromJson(value);
        if (parsed != null && key is String) {
          _cache[key] = parsed;
        }
      });
    } catch (_) {
      // Ignore corrupt payload rather than crashing app startup.
    }
  }

  @override
  Stream<void> get changes => _changes.stream;

  @override
  Map<String, ReadingProgress> loadAllSync() => Map.unmodifiable(_cache);

  @override
  ReadingProgress? findByIdSync(String documentId) => _cache[documentId];

  @override
  ReadingProgress? findByPathSync(String path) {
    if (path.isEmpty) return null;
    ReadingProgress? latest;
    for (final item in _cache.values) {
      if (item.lastPath == path) {
        if (latest == null || item.updatedAtUtc.isAfter(latest.updatedAtUtc)) {
          latest = item;
        }
      }
    }
    return latest;
  }

  @override
  Future<void> save(ReadingProgress progress) async {
    _cache[progress.documentId] = progress;
    await _persist();
  }

  @override
  Future<void> deleteForDocument(String documentId, {String? path}) async {
    final before = _cache.length;
    _cache.remove(documentId);
    if (path != null && path.isNotEmpty) {
      _cache.removeWhere((_, value) => value.lastPath == path);
    }
    if (_cache.length != before) {
      await _persist();
    }
  }

  @override
  Future<void> clearAll() async {
    _cache.clear();
    await _prefs.remove(storageKey);
    if (!_changes.isClosed) _changes.add(null);
  }

  Future<void> _persist() async {
    final payload = <String, dynamic>{
      for (final entry in _cache.entries) entry.key: entry.value.toJson(),
    };
    final ok = await _prefs.setString(storageKey, jsonEncode(payload));
    if (!ok) {
      throw StateError('Could not save reading progress');
    }
    if (!_changes.isClosed) _changes.add(null);
  }

  @override
  void dispose() {
    unawaited(_changes.close());
  }
}
