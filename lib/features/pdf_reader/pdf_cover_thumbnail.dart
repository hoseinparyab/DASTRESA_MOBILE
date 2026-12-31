import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../core/security/ocr_bounds.dart';
import '../../core/security/pdf_file_guard.dart';
import '../../core/utils/hash_utils.dart';

/// Manages lightweight, app-private, disk-cached page-1 cover thumbnails for
/// PDFs with bounded concurrency and `PdfFileGuard` validation.
class PdfCoverCache {
  PdfCoverCache._();

  static const int _maxConcurrentRenders = 2;
  static const int _targetWidth = 420;
  static const int _maxDimension = 680;
  static const int _maxPixels = 480000;

  static int _activeRenders = 0;
  static final List<Completer<void>> _waiters = [];
  static final Map<String, Future<File?>> _inFlight = {};
  static final Set<String> _failedPaths = {};
  static Directory? _coverDir;

  static Future<Directory?> _resolveDir() async {
    if (kIsWeb) return null;
    if (_coverDir != null && _coverDir!.existsSync()) return _coverDir;
    try {
      final support = await getApplicationSupportDirectory();
      final dir = Directory(
        '${support.path}${Platform.pathSeparator}pdf_covers',
      );
      if (!dir.existsSync()) {
        await dir.create(recursive: true);
      }
      _coverDir = dir;
      return dir;
    } catch (_) {
      return null;
    }
  }

  static Future<File?> coverFileFor(String path) async {
    if (kIsWeb || path.isEmpty || _failedPaths.contains(path)) return null;
    final dir = await _resolveDir();
    if (dir == null) return null;

    final fileName = '${sha256Hex(path)}_v2.png';
    final target = File('${dir.path}${Platform.pathSeparator}$fileName');
    if (target.existsSync() && target.lengthSync() > 100) {
      return target;
    }

    final existingJob = _inFlight[path];
    if (existingJob != null) return existingJob;

    final job = _renderAndCache(path, target);
    _inFlight[path] = job;
    try {
      return await job;
    } finally {
      _inFlight.remove(path);
    }
  }

  static Future<void> _acquireSlot() async {
    if (_activeRenders < _maxConcurrentRenders) {
      _activeRenders++;
      return;
    }
    final completer = Completer<void>();
    _waiters.add(completer);
    await completer.future;
  }

  static void _releaseSlot() {
    if (_waiters.isNotEmpty) {
      _waiters.removeAt(0).complete();
    } else if (_activeRenders > 0) {
      _activeRenders--;
    }
  }

  static Future<File?> _renderAndCache(String path, File target) async {
    await _acquireSlot();
    PdfDocument? document;
    try {
      final validation = await PdfFileGuard.validateLocalFile(path);
      if (!validation.isValid) {
        _failedPaths.add(path);
        return null;
      }

      document = await PdfDocument.openFile(path);
      if (document.pages.isEmpty) {
        _failedPaths.add(path);
        return null;
      }
      final page = document.pages.first;
      final safeSize = computeSafeOcrRenderSize(
        pageWidth: page.width,
        pageHeight: page.height,
        targetWidth: _targetWidth.toDouble(),
        maxScale: 2.5,
        maxDimension: _maxDimension,
        maxPixels: _maxPixels,
      );
      if (safeSize == null) {
        _failedPaths.add(path);
        return null;
      }

      final image = await page.render(
        fullWidth: safeSize.width.toDouble(),
        fullHeight: safeSize.height.toDouble(),
      );
      if (image == null) {
        _failedPaths.add(path);
        return null;
      }

      final pngBytes = await _encodePng(image);
      final tempFile = File('${target.path}.part');
      await tempFile.writeAsBytes(pngBytes, flush: true);
      if (target.existsSync()) {
        await target.delete();
      }
      return await tempFile.rename(target.path);
    } catch (_) {
      _failedPaths.add(path);
      return null;
    } finally {
      document?.dispose();
      _releaseSlot();
    }
  }

  static Future<List<int>> _encodePng(PdfImage image) async {
    try {
      final buffer = await ui.ImmutableBuffer.fromUint8List(image.pixels);
      final descriptor = ui.ImageDescriptor.raw(
        buffer,
        width: image.width,
        height: image.height,
        pixelFormat: ui.PixelFormat.bgra8888,
      );
      try {
        final codec = await descriptor.instantiateCodec();
        try {
          final frame = await codec.getNextFrame();
          try {
            final data = await frame.image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            if (data == null) throw StateError('Cover PNG encode failed');
            return data.buffer.asUint8List(
              data.offsetInBytes,
              data.lengthInBytes,
            );
          } finally {
            frame.image.dispose();
          }
        } finally {
          codec.dispose();
        }
      } finally {
        descriptor.dispose();
        buffer.dispose();
      }
    } finally {
      image.dispose();
    }
  }

  static Future<void> deleteForPath(String path) async {
    _failedPaths.remove(path);
    final dir = await _resolveDir();
    if (dir == null) return;
    final hash = sha256Hex(path);
    for (final suffix in const ['_v2.png', '.png']) {
      final target = File('${dir.path}${Platform.pathSeparator}$hash$suffix');
      try {
        if (target.existsSync()) await target.delete();
      } catch (_) {}
    }
  }
}

/// Displays a cached page-1 cover thumbnail for a PDF document, falling back
/// gracefully to an accessible icon while loading or if unavailable.
class PdfCoverThumbnail extends StatefulWidget {
  const PdfCoverThumbnail({
    super.key,
    required this.path,
    this.width = 56,
    this.height = 76,
    this.borderRadius = 10,
    this.completed = false,
  });

  final String path;
  final double width;
  final double height;
  final double borderRadius;
  final bool completed;

  @override
  State<PdfCoverThumbnail> createState() => _PdfCoverThumbnailState();
}

class _PdfCoverThumbnailState extends State<PdfCoverThumbnail> {
  File? _coverFile;
  int _requestToken = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant PdfCoverThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) {
      _coverFile = null;
      _load();
    }
  }

  Future<void> _load() async {
    final token = ++_requestToken;
    final file = await PdfCoverCache.coverFileFor(widget.path);
    if (!mounted || token != _requestToken || file == null) return;
    setState(() => _coverFile = file);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final radius = BorderRadius.circular(widget.borderRadius);
    final file = _coverFile;

    return Container(
      width: widget.width,
      height: widget.height,
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: radius,
        border: Border.all(
          color: widget.completed
              ? theme.colorScheme.primary
              : theme.dividerColor,
          width: widget.completed ? 1.5 : 1.0,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: file != null
          ? Stack(
              fit: StackFit.expand,
              children: [
                Image.file(
                  file,
                  fit: BoxFit.cover,
                  cacheWidth: (widget.width * 3).round(),
                  cacheHeight: (widget.height * 3).round(),
                  errorBuilder: (_, _, _) => _fallback(theme),
                ),
                if (widget.completed)
                  Positioned(
                    bottom: 4,
                    right: 4,
                    child: Container(
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.check_rounded,
                        size: 13,
                        color: theme.colorScheme.onPrimary,
                      ),
                    ),
                  ),
              ],
            )
          : _fallback(theme),
    );
  }

  Widget _fallback(ThemeData theme) => Center(
    child: Icon(
      widget.completed
          ? Icons.check_circle_outline_rounded
          : Icons.menu_book_outlined,
      size: widget.width * 0.48,
      color: theme.colorScheme.primary,
    ),
  );
}
