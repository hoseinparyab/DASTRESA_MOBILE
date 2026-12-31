import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';
// The hOCR channel shares the engine and tessdata loader bundled with the
// existing tesseract_ocr integration.
// ignore: implementation_imports
import 'package:tesseract_ocr/src/io_helper.dart' as io_helper;
import 'package:tesseract_ocr/tesseract_ocr.dart';

import '../../core/security/ocr_bounds.dart';
import 'pdf_highlights.dart';

const _ocrChannel = MethodChannel('tesseract_ocr');
const _ocrTimeout = Duration(seconds: 45);

/// Renders [page] at OCR resolution, asks the existing bundled Tesseract engine
/// for hOCR word boxes and returns them normalized to the displayed page.
///
/// Returns null when [shouldContinue] reports that the page is no longer
/// needed (for example the reader moved to another page) so background work is
/// not wasted on stale pages.
Future<ParsedOcr?> extractPageOcr(
  PdfPage page, {
  bool Function()? shouldContinue,
}) async {
  final safeSize = computeSafeOcrRenderSize(
    pageWidth: page.width,
    pageHeight: page.height,
  );
  if (safeSize == null) {
    throw StateError('Invalid page dimensions for OCR');
  }
  final width = safeSize.width;
  final height = safeSize.height;
  final image = await page.render(
    fullWidth: width.toDouble(),
    fullHeight: height.toDouble(),
  );
  if (image == null) throw StateError('Could not render page for OCR');
  final png = await _encodePng(image);
  if (shouldContinue != null && !shouldContinue()) return null;

  Directory? tempDir;
  try {
    final temp = await getTemporaryDirectory();
    tempDir = await temp.createTemp('dastresa_highlight_ocr_');
    final file = File('${tempDir.path}/page_${page.pageNumber}.png');
    await file.writeAsBytes(png, flush: true);

    final tessData = await io_helper.loadTessDataToAppDocuments(
      TesseractOcr.TESS_DATA_CONFIG,
      TesseractOcr.TESS_DATA_PATH,
    );
    final hocr = await _ocrChannel
        .invokeMethod<String>('extractHocr', {
          'imagePath': file.path,
          'tessData': tessData,
          'language': 'fas',
          'engine': 'tesseract',
          'options': const {'tessedit_pageseg_mode': '6'},
        })
        .timeout(_ocrTimeout);
    if (shouldContinue != null && !shouldContinue()) return null;
    if (hocr == null || hocr.isEmpty) {
      throw StateError('OCR returned no hOCR output');
    }
    return await compute(
      _parseHocrWorker,
      (hocr: hocr, width: width, height: height),
    );
  } finally {
    if (tempDir != null) {
      try {
        await tempDir.delete(recursive: true);
      } catch (_) {
        // Best-effort cleanup of the temporary page bitmap.
      }
    }
  }
}

ParsedOcr _parseHocrWorker(({String hocr, int width, int height}) args) =>
    parseHocr(args.hocr, args.width, args.height);

Future<Uint8List> _encodePng(PdfImage image) async {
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
          if (data == null) throw StateError('Image encoding failed');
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
