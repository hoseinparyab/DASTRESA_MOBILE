import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/entities/book_reading_profile.dart';

/// Persists per-book reading overrides offline under `dastresa.bookProfiles.v1`.
/// Clearing a book's overrides NEVER deletes progress, highlights, or analytics.
class BookReadingProfileRepository {
  BookReadingProfileRepository(this._prefs) {
    _hydrate();
  }

  static const String storageKey = 'dastresa.bookProfiles.v1';

  final SharedPreferences _prefs;
  final Map<String, BookReadingProfile> _cache = {};
  final StreamController<void> _changes = StreamController<void>.broadcast();

  Stream<void> get changes => _changes.stream;

  void _hydrate() {
    _cache.clear();
    final raw = _prefs.getString(storageKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      decoded.forEach((key, value) {
        final parsed = BookReadingProfile.fromJson(value);
        if (parsed != null && key is String) {
          _cache[key] = parsed;
        }
      });
    } catch (_) {}
  }

  BookReadingProfile? loadSync(String documentId) => _cache[documentId];

  Future<void> save(BookReadingProfile profile) async {
    if (!profile.hasOverrides) {
      await reset(profile.documentId);
      return;
    }
    _cache[profile.documentId] = profile;
    await _persist();
  }

  Future<void> reset(String documentId) async {
    if (_cache.remove(documentId) != null) {
      await _persist();
    }
  }

  Future<void> _persist() async {
    final map = <String, dynamic>{
      for (final e in _cache.entries) e.key: e.value.toJson(),
    };
    final ok = await _prefs.setString(storageKey, jsonEncode(map));
    if (!ok) throw StateError('Could not save book reading profiles');
    if (!_changes.isClosed) _changes.add(null);
  }

  void dispose() {
    unawaited(_changes.close());
  }
}
