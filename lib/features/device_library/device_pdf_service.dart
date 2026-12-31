import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';

import '../../core/security/pdf_file_guard.dart';

/// Metadata for a PDF discovered locally on the user's device after explicit
/// storage access permission is granted.
class DevicePdfEntry {
  const DevicePdfEntry({
    required this.path,
    required this.title,
    required this.sizeBytes,
    required this.modifiedMs,
    this.folder = '',
  });

  final String path;
  final String title;
  final int sizeBytes;
  final int modifiedMs;
  final String folder;

  String get displayTitle =>
      title.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '');

  static DevicePdfEntry? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final path = raw['path'];
    final title = raw['title'];
    if (path is! String || path.isEmpty) return null;
    if (PdfFileGuard.isRestrictedInternalPath(path)) return null;
    final sanitizedTitle = PdfFileGuard.sanitizeDisplayTitle(
      title is String && title.isNotEmpty ? title : path,
    );
    final sizeRaw = raw['sizeBytes'];
    final modifiedRaw = raw['modifiedMs'];
    final folderRaw = raw['folder'];
    return DevicePdfEntry(
      path: path,
      title: sanitizedTitle,
      sizeBytes: sizeRaw is num ? sizeRaw.toInt().clamp(0, 1 << 40) : 0,
      modifiedMs: modifiedRaw is num ? modifiedRaw.toInt() : 0,
      folder: folderRaw is String
          ? folderRaw.replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '').trim()
          : '',
    );
  }
}

/// Platform bridge for optional, opt-in local PDF discovery.
///
/// Never uploads paths or metadata off the device. When permission is denied,
/// users keep opening individual PDFs through the system file picker.
class DevicePdfService {
  const DevicePdfService({
    MethodChannel channel = const MethodChannel(
      'ir.dastresa.dastresa_mobile/storage',
    ),
  }) : _channel = channel;

  final MethodChannel _channel;

  bool get isSupportedPlatform => !kIsWeb && Platform.isAndroid;

  Future<bool> hasStoragePermission() async {
    if (!isSupportedPlatform) return false;
    try {
      final result = await _channel.invokeMethod<bool>('hasStoragePermission');
      return result == true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Opens the platform permission dialog (API <= 29) or All Files Access
  /// settings screen (API 30+) and returns whether permission is currently
  /// granted. On API 30+, callers should re-check on app resume.
  Future<bool> requestStoragePermission() async {
    if (!isSupportedPlatform) return false;
    try {
      final result = await _channel.invokeMethod<bool>(
        'requestStoragePermission',
      );
      return result == true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<List<DevicePdfEntry>> scanDevicePdfs() async {
    if (!isSupportedPlatform) return const [];
    try {
      final rawList = await _channel.invokeMethod<List<Object?>>(
        'scanDevicePdfs',
      );
      if (rawList == null) return const [];
      final parsed = <DevicePdfEntry>[];
      for (final raw in rawList) {
        final entry = DevicePdfEntry.fromMap(raw);
        if (entry != null) parsed.add(entry);
      }
      return List.unmodifiable(parsed);
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      return const [];
    }
  }
}
