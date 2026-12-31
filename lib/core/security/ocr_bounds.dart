import 'dart:io';
import 'dart:math' as math;

/// Safe render dimensions for OCR page rasterization.
class SafeOcrDimensions {
  const SafeOcrDimensions({required this.width, required this.height});

  final int width;
  final int height;
}

/// Computes bounded OCR bitmap dimensions so pathological/malformed PDF page
/// aspect ratios cannot trigger excessive heap allocations or native OOM.
///
/// Returns null when [pageWidth] or [pageHeight] is non-finite or non-positive.
SafeOcrDimensions? computeSafeOcrRenderSize({
  required double pageWidth,
  required double pageHeight,
  double targetWidth = 2200,
  double maxScale = 5.0,
  int maxDimension = 3200,
  int maxPixels = 8000000,
}) {
  if (!pageWidth.isFinite ||
      !pageHeight.isFinite ||
      pageWidth <= 0 ||
      pageHeight <= 0 ||
      maxDimension < 1 ||
      maxPixels < 1) {
    return null;
  }

  var scale = (targetWidth / pageWidth).clamp(1.0, maxScale).toDouble();
  var width = pageWidth * scale;
  var height = pageHeight * scale;

  final longestSide = math.max(width, height);
  if (longestSide > maxDimension) {
    final factor = maxDimension / longestSide;
    width *= factor;
    height *= factor;
  }

  final pixels = width * height;
  if (pixels > maxPixels) {
    final factor = math.sqrt(maxPixels / pixels);
    width *= factor;
    height *= factor;
  }

  return SafeOcrDimensions(
    width: width.ceil().clamp(1, maxDimension),
    height: height.ceil().clamp(1, maxDimension),
  );
}

const List<String> _ocrTempPrefixes = [
  'dastresa_highlight_ocr_',
  'dastresa_ocr_',
];

/// Deletes orphaned OCR temporary directories left behind after unexpected
/// process termination, without touching unrelated files or fresh jobs.
Future<int> cleanupStaleOcrTempDirs(
  Directory tempRoot, {
  Duration maxAge = const Duration(minutes: 15),
  DateTime? now,
}) async {
  if (!tempRoot.existsSync()) return 0;
  final cutoff = (now ?? DateTime.now()).subtract(maxAge);
  var deleted = 0;

  await for (final entity in tempRoot.list()) {
    if (entity is! Directory) continue;
    final name = entity.path.split(RegExp(r'[/\\]')).last;
    if (!_ocrTempPrefixes.any(name.startsWith)) continue;
    try {
      final stat = await entity.stat();
      if (stat.modified.isBefore(cutoff)) {
        await entity.delete(recursive: true);
        deleted++;
      }
    } catch (_) {
      // Best-effort cleanup; ignore locked or concurrently removed directories.
    }
  }
  return deleted;
}
