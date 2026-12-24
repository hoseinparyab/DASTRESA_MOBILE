// Standalone device probe for PDF text highlighting (not part of the app).
//
// Run/build outside `lib/`:
//   flutter build apk --debug --target tool/highlight_probe.dart
//
// It validates, on a real device with pdfrx 3.7.0 and the bundled OCR engine:
//  * text-layer selection -> normalized per-line rects -> pagePaintCallbacks;
//  * hOCR word boxes for a scanned Persian page, long-press selection, handle
//    dragging and multi-line selection;
//  * repaint after adding a highlight, zoom and reopen.
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:tesseract_ocr/src/io_helper.dart' as io_helper;
import 'package:tesseract_ocr/tesseract_ocr.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ProbeApp());
}

const _presetColors = <Color>[
  Color(0xFFFFD54F), // yellow
  Color(0xFF81C784), // green
  Color(0xFF64B5F6), // blue
  Color(0xFFF48FB1), // pink
];

class ProbeApp extends StatelessWidget {
  const ProbeApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(useMaterial3: true, brightness: Brightness.light),
    home: const ProbeScreen(),
  );
}

class ProbeHighlight {
  ProbeHighlight({
    required this.id,
    required this.pageNumber,
    required this.rects,
    required this.text,
    required this.color,
  });

  final String id;
  final int pageNumber;
  final List<Rect> rects; // normalized (0..1) to the displayed page
  final String text;
  Color color;
}

enum ProbeMode { text, scanned }

class ProbeScreen extends StatefulWidget {
  const ProbeScreen({super.key});

  @override
  State<ProbeScreen> createState() => _ProbeScreenState();
}

class _ProbeScreenState extends State<ProbeScreen> {
  final PdfViewerController _controller = PdfViewerController();
  final List<ProbeHighlight> _highlights = [];

  PdfDocument? _document;
  ProbeMode _mode = ProbeMode.text;
  Color _color = _presetColors.first;
  int _serial = 0;
  int _highlightSeq = 0;
  String _status = 'starting';
  bool _loading = true;

  // Scanned-page OCR state.
  int _ocrPage = 0;
  List<OcrLine> _ocrLines = [];
  final List<OcrWord> _ocrWords = [];
  OcrSelection? _ocrSelection;
  Offset _dragAccum = Offset.zero;
  Rect? _dragBaseRect;


  File? _logFile;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  @override
  void dispose() {
    _document?.dispose();
    _controller.removeListener(_onPageChanged);
    super.dispose();
  }

  Future<void> _log(String message) async {
    debugPrint('[probe] $message');
    try {
      _logFile ??= File(
        '${(await getExternalStorageDirectory())?.path ?? Directory.systemTemp.path}/probe.log',
      );
      await _logFile!.writeAsString(
        '${DateTime.now().toIso8601String()} $message\n',
        mode: FileMode.append,
        flush: true,
      );
    } catch (_) {}
  }

  Future<String> _filePath(String name) async {
    final ext = await getExternalStorageDirectory();
    final candidates = [
      if (ext != null) '${ext.path}/$name',
      '/sdcard/Android/data/ir.dastresa.dastresa_mobile/files/$name',
    ];
    for (final c in candidates) {
      if (File(c).existsSync()) return c;
    }
    return candidates.first;
  }

  Future<void> _init() async {
    _controller.addListener(_onPageChanged);
    await _open(ProbeMode.text);
  }

  void _onPageChanged() {
    final page = _controller.pageNumber;
    if (page != null && page != _ocrPage && _mode == ProbeMode.scanned) {
      unawaited(_runOcrForPage(page));
    }
  }

  Future<void> _open(ProbeMode mode) async {
    setState(() {
      _loading = true;
      _mode = mode;
      _status = 'opening ${mode.name}';
      _ocrLines = [];
      _ocrWords.clear();
      _ocrSelection = null;
      _ocrPage = 0;

    });
    final previous = _document;
    try {
      final name = mode == ProbeMode.text ? 'fa_text.pdf' : 'fa_scanned.pdf';
      final path = await _filePath(name);
      await _log('open $mode -> $path exists=${File(path).existsSync()}');
      final doc = await PdfDocument.openFile(path);
      if (!mounted) {
        doc.dispose();
        return;
      }
      setState(() {
        _document = doc;
        _loading = false;
        _serial++;
        _status = 'opened ${mode.name}: ${doc.pages.length} pages';
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        // Keep the old document alive until the replacement viewer attaches.
        if (previous != null && !identical(previous, doc)) {
          Future<void>.delayed(const Duration(seconds: 2), previous.dispose);
        }
      });
    } catch (error) {
      await _log('open failed: $error');
      if (mounted) {
        setState(() {
          _loading = false;
          _status = 'open failed: $error';
        });
      }
    }
  }

  Rect _normalizePdfRect(PdfRect rect, PdfPage page) {
    final r = rect.toRect(page: page);
    return Rect.fromLTRB(
      (r.left / page.width).clamp(0.0, 1.0),
      (r.top / page.height).clamp(0.0, 1.0),
      (r.right / page.width).clamp(0.0, 1.0),
      (r.bottom / page.height).clamp(0.0, 1.0),
    );
  }

  List<Rect> _rangesToLineRects(
    List<PdfPageTextRange> ranges,
    PdfDocument document,
  ) {
    final raw = <Rect>[];
    for (final range in ranges) {
      final page = document.pages[range.pageNumber - 1];
      final fragments = range.enumerateFragmentBoundingRects().toList();
      if (fragments.isEmpty) {
        final r = _normalizePdfRect(range.bounds, page);
        if (r.width > 0.0005 && r.height > 0.0002) raw.add(r);
      } else {
        for (final fragment in fragments) {
          final r = _normalizePdfRect(fragment.bounds, page);
          if (r.width > 0.0005 && r.height > 0.0002) raw.add(r);
        }
      }
    }
    return mergeNormalizedLineRects(raw);
  }

  Future<void> _highlightTextSelection(
    PdfViewerContextMenuBuilderParams params,
  ) async {
    final doc = _document;
    if (doc == null) return;
    final delegate = params.textSelectionDelegate;
    final ranges = await delegate.getSelectedTextRanges();
    final text = await delegate.getSelectedText();
    final rects = _rangesToLineRects(ranges, doc);
    await _log(
      'selection ranges=${ranges.length} textLen=${text.length} '
      'rects=${rects.length} ${_fmtRects(rects)}',
    );
    params.dismissContextMenu();
    if (rects.isEmpty) return;
    setState(() {
      _highlights.add(
        ProbeHighlight(
          id: 'h${++_highlightSeq}',
          pageNumber: ranges.first.pageNumber,
          rects: rects,
          text: text,
          color: _color,
        ),
      );
      _status = 'highlighted ${rects.length} line(s), page ${ranges.first.pageNumber}';
    });
    unawaited(delegate.clearTextSelection());
  }

  String _fmtRects(List<Rect> rects) => rects
      .map(
        (r) =>
            '[${r.left.toStringAsFixed(3)},${r.top.toStringAsFixed(3)},'
            '${r.right.toStringAsFixed(3)},${r.bottom.toStringAsFixed(3)}]',
      )
      .join('');

  // ---------------------------------------------------------------------------
  // OCR (scanned page)
  // ---------------------------------------------------------------------------

  Future<void> _runOcrForPage(int pageNumber) async {
    if (_loading) return;
    final document = _document;
    if (document == null ||
        pageNumber == _ocrPage ||
        pageNumber < 1 ||
        pageNumber > document.pages.length ||
        _mode != ProbeMode.scanned) {
      return;
    }
    setState(() {
      _ocrPage = pageNumber;
      _ocrLines = [];
      _ocrWords.clear();
      _ocrSelection = null;
      _status = 'OCR page $pageNumber...';
    });
    File? file;
    try {
      final page = document.pages[pageNumber - 1];
      final scale = (2200 / page.width).clamp(1.0, 5.0);
      final w = (page.width * scale).ceil();
      final h = (page.height * scale).ceil();
      final image = await page.render(
        fullWidth: w.toDouble(),
        fullHeight: h.toDouble(),
      );
      if (image == null) throw StateError('render failed');
      final png = await _png(image);
      if (!mounted || !identical(document, _document) || _ocrPage != pageNumber) {
        return;
      }
      final temp = await getTemporaryDirectory();
      final dir = await temp.createTemp('dastresa_probe_ocr_');
      file = File('${dir.path}/page_$pageNumber.png');
      await file.writeAsBytes(png, flush: true);

      final tessData = await io_helper.loadTessDataToAppDocuments(
        TesseractOcr.TESS_DATA_CONFIG,
        TesseractOcr.TESS_DATA_PATH,
      );
      const channel = MethodChannel('tesseract_ocr');
      final started = DateTime.now();
      final hocr = await channel.invokeMethod<String>('extractHocr', {
        'imagePath': file.path,
        'tessData': tessData,
        'language': 'fas',
        'engine': 'tesseract',
        'options': const {'tessedit_pageseg_mode': '6'},
      });
      final elapsed = DateTime.now().difference(started).inMilliseconds;
      await _writeDebugHocr(pageNumber, hocr ?? '');
      final parsed = parseHocr(hocr ?? '', w, h);
      await _log(
        'hOCR page=$pageNumber w=$w h=$h elapsed=${elapsed}ms '
        'xmlLen=${hocr?.length ?? 0} lines=${parsed.lines.length} '
        'words=${parsed.words.length}',
      );
      for (final line in parsed.lines.take(4)) {
        await _log(
          '  line bbox=${_normStr(line.bounds)} text="${line.text}" '
          'words=${line.words.length}',
        );
      }
      if (!mounted || !identical(document, _document) || _ocrPage != pageNumber) {
        return;
      }
      setState(() {
        _ocrLines = parsed.lines;
        _ocrWords
          ..clear()
          ..addAll(parsed.words);
  
        _status = 'OCR page $pageNumber ready: ${parsed.lines.length} lines, '
            '${parsed.words.length} words (${elapsed}ms)';
      });
    } catch (error, stack) {
      await _log('hOCR failed page=$pageNumber: $error\n$stack');
      if (mounted && _ocrPage == pageNumber) {
        setState(() {
    
          _status = 'OCR failed: $error';
        });
      }
    } finally {
      if (file != null) {
        try {
          await file.parent.delete(recursive: true);
        } catch (_) {}
      }
    }
  }

  Future<void> _writeDebugHocr(int pageNumber, String hocr) async {
    try {
      final ext = await getExternalStorageDirectory();
      if (ext == null) return;
      await File('${ext.path}/probe_hocr_p$pageNumber.xml')
          .writeAsString(hocr, flush: true);
    } catch (_) {}
  }

  Future<Uint8List> _png(PdfImage image) async {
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
            if (data == null) throw StateError('png encode failed');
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

  OcrWord? _nearestWord(Offset normalized) {
    OcrWord? best;
    var bestDistance = double.infinity;
    for (final word in _ocrWords) {
      final b = word.bounds;
      // Small vertical tolerance makes long-press near the glyphs forgiving.
      final hit = Rect.fromLTRB(
        b.left - 0.012,
        b.top - 0.012,
        b.right + 0.012,
        b.bottom + 0.012,
      );
      final dx = normalized.dx < hit.left
          ? hit.left - normalized.dx
          : normalized.dx > hit.right
          ? normalized.dx - hit.right
          : 0.0;
      final dy = normalized.dy < hit.top
          ? hit.top - normalized.dy
          : normalized.dy > hit.bottom
          ? normalized.dy - hit.bottom
          : 0.0;
      final distance = dx * 1.3 + dy;
      if (distance < bestDistance) {
        bestDistance = distance;
        best = word;
      }
    }
    return bestDistance <= 0.045 ? best : null;
  }

  (int pageNumber, Offset normalized)? _hitPage(Offset docPosition) {
    final controller = _controller;
    if (!controller.isReady) return null;
    final layouts = controller.layout.pageLayouts;
    for (var i = 0; i < layouts.length; i++) {
      final rect = layouts[i];
      if (!rect.contains(docPosition)) continue;
      return (
        i + 1,
        Offset(
          (docPosition.dx - rect.left) / rect.width,
          (docPosition.dy - rect.top) / rect.height,
        ),
      );
    }
    return null;
  }

  bool _onGeneralTap(
    BuildContext context,
    PdfViewerController controller,
    PdfViewerGeneralTapHandlerDetails details,
  ) {
    if (_mode != ProbeMode.scanned || _ocrWords.isEmpty) return false;
    final hit = _hitPage(details.documentPosition);
    if (hit == null || hit.$1 != _ocrPage) return false;

    if (details.type == PdfViewerGeneralTapType.longPress) {
      final word = _nearestWord(hit.$2);
      if (word == null) return false;
      setState(() {
        _ocrSelection = OcrSelection(word.index, word.index);
        _status = 'long-press word #${word.index} ${word.text}';
      });
      unawaited(_log('ocr longPress word=${word.index} text="${word.text}"'));
      return true;
    }
    if (details.type == PdfViewerGeneralTapType.tap &&
        _ocrSelection != null) {
      setState(() {
        _ocrSelection = null;
        _status = 'selection cleared';
      });
      return true;
    }
    if (details.type == PdfViewerGeneralTapType.tap) {
      // Editing an existing highlight by tapping it is probed too.
      final existing = _hitHighlight(hit.$1, hit.$2);
      if (existing != null) {
        setState(() {
          existing.color = _presetColors[
              (_presetColors.indexOf(existing.color) + 1) %
                  _presetColors.length];
          _status = 'recolored ${existing.id}';
        });
        return true;
      }
    }
    return false;
  }

  ProbeHighlight? _hitHighlight(int pageNumber, Offset normalized) {
    for (final highlight in _highlights.reversed) {
      if (highlight.pageNumber != pageNumber) continue;
      for (final rect in highlight.rects) {
        if (rect.inflate(0.008).contains(normalized)) return highlight;
      }
    }
    return null;
  }

  void _dragHandle({
    required bool start,
    required Offset deltaNorm,
    required Rect baseRect,
  }) {
    final selection = _ocrSelection;
    if (selection == null || _ocrWords.isEmpty) return;
    final center = Offset(
      (baseRect.left + baseRect.right) / 2 + deltaNorm.dx,
      (baseRect.top + baseRect.bottom) / 2 + deltaNorm.dy,
    );
    final word = _nearestWord(center);
    if (word == null) return;
    setState(() {
      if (start) {
        _ocrSelection = OcrSelection(word.index, selection.b);
      } else {
        _ocrSelection = OcrSelection(selection.a, word.index);
      }
      _status = 'dragging ${start ? 'start' : 'end'} -> word ${word.index}';
    });
  }

  Rect? _handleWordRect(int wordIndex) {
    if (wordIndex < 0 || wordIndex >= _ocrWords.length) return null;
    return _ocrWords[wordIndex].bounds;
  }

  void _highlightOcrSelection() {
    final selection = _ocrSelection;
    if (selection == null || _ocrWords.isEmpty) return;
    final a = selection.a.clamp(0, _ocrWords.length - 1);
    final b = selection.b.clamp(0, _ocrWords.length - 1);
    final lo = a < b ? a : b;
    final hi = a < b ? b : a;
    final byLine = <int, List<OcrWord>>{};
    for (var i = lo; i <= hi; i++) {
      final word = _ocrWords[i];
      byLine.putIfAbsent(word.lineIndex, () => []).add(word);
    }
    final lineIds = byLine.keys.toList()
      ..sort((x, y) => _ocrLines[x].bounds.top.compareTo(_ocrLines[y].bounds.top));
    final rects = <Rect>[];
    final buffer = StringBuffer();
    for (final lineId in lineIds) {
      final words = byLine[lineId]!;
      var rect = words.first.bounds;
      for (final word in words.skip(1)) {
        rect = rect.expandToInclude(word.bounds);
      }
      // Small vertical breathing room like a highlighter pen.
      rects.add(
        Rect.fromLTRB(
          (rect.left - 0.004).clamp(0.0, 1.0),
          (rect.top - 0.004).clamp(0.0, 1.0),
          (rect.right + 0.004).clamp(0.0, 1.0),
          (rect.bottom + 0.004).clamp(0.0, 1.0),
        ),
      );
      if (buffer.isNotEmpty) buffer.write('\n');
      buffer.write(words.map((w) => w.text).join(' '));
    }
    final text = buffer.toString();
    setState(() {
      _highlights.add(
        ProbeHighlight(
          id: 'h${++_highlightSeq}',
          pageNumber: _ocrPage,
          rects: rects,
          text: text,
          color: _color,
        ),
      );
      _ocrSelection = null;
      _status = 'OCR highlight ${rects.length} line(s)';
    });
    unawaited(
      _log(
        'ocr highlight page=$_ocrPage lines=${rects.length} '
        'words=${hi - lo + 1} text="$text" rects=${_fmtRects(rects)}',
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Painting
  // ---------------------------------------------------------------------------

  void _paintPage(Canvas canvas, Rect pageRect, PdfPage page) {
    for (final highlight in _highlights) {
      if (highlight.pageNumber != page.pageNumber) continue;
      var paint = Paint()
        ..color = highlight.color.withValues(alpha: 0.42)
        ..style = PaintingStyle.fill;
      for (final r in highlight.rects) {
        canvas.drawRect(_denormalize(r, pageRect), paint);
      }
    }
    final selection = _ocrSelection;
    if (selection != null && page.pageNumber == _ocrPage && _ocrWords.isNotEmpty) {
      final lo = selection.a < selection.b ? selection.a : selection.b;
      final hi = selection.a < selection.b ? selection.b : selection.a;
      final byLine = <int, Rect>{};
      for (var i = lo; i <= hi; i++) {
        final word = _ocrWords[i];
        byLine.update(
          word.lineIndex,
          (r) => r.expandToInclude(word.bounds),
          ifAbsent: () => word.bounds,
        );
      }
      final paint = Paint()..color = const Color(0x553F51B5);
      for (final rect in byLine.values) {
        canvas.drawRect(_denormalize(rect, pageRect), paint);
      }
    }
  }

  Rect _denormalize(Rect normalized, Rect pageRect) => Rect.fromLTRB(
    pageRect.left + normalized.left * pageRect.width,
    pageRect.top + normalized.top * pageRect.height,
    pageRect.left + normalized.right * pageRect.width,
    pageRect.top + normalized.bottom * pageRect.height,
  );

  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final doc = _document;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Highlight probe'),
        actions: [
          IconButton(
            tooltip: 'Zoom in',
            icon: const Icon(Icons.zoom_in),
            onPressed: () => _controller.zoomUp(),
          ),
          IconButton(
            tooltip: 'Zoom out',
            icon: const Icon(Icons.zoom_out),
            onPressed: () => _controller.zoomDown(),
          ),
          IconButton(
            tooltip: 'Reopen',
            icon: const Icon(Icons.refresh),
            onPressed: _loading ? null : () => _open(_mode),
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            color: const Color(0xFFE8EAF6),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Text(
              _status,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12),
            ),
          ),
          Expanded(
            child: doc == null || _loading
                ? const Center(child: CircularProgressIndicator())
                : PdfViewer(
                    key: ValueKey('viewer-$_serial'),
                    PdfDocumentRefDirect(doc, autoDispose: false),
                    controller: _controller,
                    params: PdfViewerParams(
                      layoutStrategy: const SequentialPagesLayout(margin: 10),
                      panEnabled: _ocrSelection == null,
                      pagePaintCallbacks: [_paintPage],
                      onGeneralTap: _onGeneralTap,
                      onViewerReady: (document, controller) {
                        if (identical(document, _document) &&
                            _mode == ProbeMode.scanned) {
                          unawaited(_runOcrForPage(1));
                        }
                      },
                      customizeContextMenuItems: (params, items) {
                        if (!params.textSelectionDelegate.hasSelectedText) {
                          return;
                        }
                        items.insert(
                          0,
                          ContextMenuButtonItem(
                            label: 'هایلایت',
                            onPressed: () => _highlightTextSelection(params),
                          ),
                        );
                      },
                      pageOverlaysBuilder: (context, pageRect, page) {
                        final widgets = <Widget>[];
                        final selection = _ocrSelection;
                        if (_mode == ProbeMode.scanned &&
                            selection != null &&
                            page.pageNumber == _ocrPage) {
                          for (final (isStart, wordIndex) in [
                            (true, selection.a),
                            (false, selection.b),
                          ]) {
                            final wordRect = _handleWordRect(
                              wordIndex.clamp(0, _ocrWords.length - 1),
                            );
                            if (wordRect == null) continue;
                            final x = (isStart
                                    ? (wordRect.left + wordRect.right) / 2
                                    : (wordRect.left + wordRect.right) / 2) *
                                pageRect.width;
                            final y = wordRect.bottom * pageRect.height;
                            widgets.add(
                              Positioned(
                                left: x - 16,
                                top: y - 6,
                                width: 32,
                                height: 32,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onPanStart: (_) {
                                    final current = _ocrSelection;
                                    _dragAccum = Offset.zero;
                                    _dragBaseRect = current == null
                                        ? null
                                        : _handleWordRect(
                                            isStart ? current.a : current.b,
                                          );
                                  },
                                  onPanUpdate: (details) {
                                    final base = _dragBaseRect;
                                    if (base == null) return;
                                    final size = pageRect.size;
                                    _dragAccum += details.delta;
                                    _dragHandle(
                                      start: isStart,
                                      baseRect: base,
                                      deltaNorm: Offset(
                                        _dragAccum.dx / size.width,
                                        _dragAccum.dy / size.height,
                                      ),
                                    );
                                  },
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: isStart
                                          ? const Color(0xFF00897B)
                                          : const Color(0xFFEF6C00),
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: Colors.white,
                                        width: 2,
                                      ),
                                    ),
                                    child: const Icon(
                                      Icons.drag_indicator,
                                      size: 16,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }
                        }
                        return widgets;
                      },
                    ),
                  ),
          ),
          _buildControls(),
        ],
      ),
    );
  }

  Widget _buildControls() {
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
        decoration: const BoxDecoration(
          color: Color(0xFFF5F5F5),
          border: Border(top: BorderSide(color: Color(0xFFCCCCCC))),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                FilledButton.tonal(
                  onPressed: _loading ? null : () => _open(ProbeMode.text),
                  child: const Text('Text PDF'),
                ),
                const SizedBox(width: 6),
                FilledButton.tonal(
                  onPressed: _loading ? null : () => _open(ProbeMode.scanned),
                  child: const Text('Scanned PDF'),
                ),
                const Spacer(),
                for (final color in _presetColors)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => setState(() {
                        _color = color;
                        final existing = _ocrSelection == null
                            ? null
                            : _highlights.isEmpty
                            ? null
                            : _highlights.last;
                        if (existing != null && _mode == ProbeMode.scanned) {
                          existing.color = color;
                        }
                      }),
                      child: Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: color,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: _color == color
                                ? Colors.black
                                : Colors.black26,
                            width: _color == color ? 3 : 1,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _ocrSelection == null
                        ? null
                        : _highlightOcrSelection,
                    icon: const Icon(Icons.border_color, size: 18),
                    label: const Text('Highlight selected (OCR)'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Pure helpers (mirrored later in lib/features/pdf_reader/pdf_highlights.dart)
// -----------------------------------------------------------------------------

/// Merge character/fragment boxes that belong to the same visual text line.
/// Produces one rectangle per line, in normalized page coordinates.
List<Rect> mergeNormalizedLineRects(List<Rect> input) {
  if (input.length <= 1) return List.unmodifiable(input);
  final sorted = [...input]..sort((a, b) {
      final byTop = a.top.compareTo(b.top);
      return byTop != 0 ? byTop : a.left.compareTo(b.left);
    });
  final groups = <Rect>[];
  for (final rect in sorted) {
    var merged = false;
    for (var i = 0; i < groups.length; i++) {
      final g = groups[i];
      final overlap = (g.bottom < rect.bottom ? g.bottom : rect.bottom) -
          (g.top > rect.top ? g.top : rect.top);
      final minHeight = g.height < rect.height ? g.height : rect.height;
      final sameLine = overlap >= minHeight * 0.55;
      if (!sameLine) continue;
      final gap = rect.left > g.right
          ? rect.left - g.right
          : g.left > rect.right
          ? g.left - rect.right
          : 0.0;
      final tolerance = (g.height > rect.height ? g.height : rect.height) * 1.8;
      if (gap > tolerance && gap > 0.035) continue;
      groups[i] = g.expandToInclude(rect);
      merged = true;
      break;
    }
    if (!merged) groups.add(rect);
  }
  groups.sort((a, b) {
    final byTop = a.top.compareTo(b.top);
    return byTop != 0 ? byTop : b.right.compareTo(a.right);
  });
  return List.unmodifiable(groups);
}

String _normStr(Rect r) =>
    '[${r.left.toStringAsFixed(3)},${r.top.toStringAsFixed(3)},'
    '${r.right.toStringAsFixed(3)},${r.bottom.toStringAsFixed(3)}]';

class OcrWord {
  OcrWord({
    required this.index,
    required this.lineIndex,
    required this.text,
    required this.bounds,
  });

  final int index;
  final int lineIndex;
  final String text;
  final Rect bounds; // normalized 0..1
}

class OcrLine {
  OcrLine({required this.bounds, required this.words});

  final Rect bounds; // normalized 0..1
  final List<OcrWord> words;
  String get text => words.map((w) => w.text).join(' ');
}

class OcrSelection {
  const OcrSelection(this.a, this.b);
  final int a;
  final int b;
}

class ParsedOcr {
  ParsedOcr(this.lines, this.words);
  final List<OcrLine> lines;
  final List<OcrWord> words; // flattened reading order, index matches word.index
}

final _rtlChars = RegExp(r'[\u0590-\u05FF\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF\uFB50-\uFDFF\uFE70-\uFEFF]');

String _unescapeXml(String input) => input
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAll('&#39;', "'")
    .replaceAll('&amp;', '&')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

Map<String, String> _attrs(String raw) {
  final out = <String, String>{};
  final re = RegExp(r'''([\w:-]+)\s*=\s*(['"])(.*?)\2''', dotAll: true);
  for (final m in re.allMatches(raw)) {
    out[m.group(1)!.toLowerCase()] = m.group(3)!;
  }
  return out;
}

Rect? _bbox(String? title) {
  if (title == null) return null;
  final m = RegExp(r'bbox\s+(-?\d+)\s+(-?\d+)\s+(-?\d+)\s+(-?\d+)')
      .firstMatch(title);
  if (m == null) return null;
  return Rect.fromLTRB(
    double.parse(m.group(1)!),
    double.parse(m.group(2)!),
    double.parse(m.group(3)!),
    double.parse(m.group(4)!),
  );
}

/// Parses Tesseract hOCR output into reading-order lines/words normalized to
/// the rendered bitmap size ([width] x [height]).
ParsedOcr parseHocr(String xml, int width, int height) {
  final token = RegExp(r'<(/?)([a-zA-Z0-9]+)([^>]*)>|([^<]+)');
  final stack = <_SpanFrame>[];
  final rawLines = <int, _RawLine>{};
  final lineOrder = <int>[];
  final rawWords = <_RawWord>[];
  var lineSeq = 0;

  for (final match in token.allMatches(xml)) {
    final closing = match.group(1) == '/';
    final tag = (match.group(2) ?? '').toLowerCase();
    final textToken = match.group(4);
    if (textToken != null) {
      if (stack.isNotEmpty && stack.last.isWord) {
        stack.last.text.write(textToken);
      }
      continue;
    }
    if (closing) {
      if (tag != 'span' || stack.isEmpty) continue;
      final frame = stack.removeLast();
      if (frame.isWord) {
        final text = _unescapeXml(frame.text.toString());
        final box = frame.bbox;
        if (text.isNotEmpty && box != null && !box.isEmpty) {
          final line = stack.lastWhere(
            (f) => f.lineId != null,
            orElse: () => _SpanFrame(tag: 'span', lineId: lineSeq++),
          );
          final lineId = line.lineId!;
          rawLines.putIfAbsent(lineId, () {
            lineOrder.add(lineId);
            return _RawLine(lineId, line.lineBbox ?? box);
          });
          rawWords.add(_RawWord(text, box, lineId));
        }
      }
      continue;
    }
    if (tag != 'span') continue;
    final attrs = _attrs(match.group(3) ?? '');
    final classes = (attrs['class'] ?? '').split(RegExp(r'\s+'));
    final isWord = classes.contains('ocrx_word');
    final isLine = classes.contains('ocr_line');
    final box = _bbox(attrs['title']);
    final parentLine = stack.reversed.where((f) => f.lineId != null).firstOrNull;
    final frame = _SpanFrame(
      tag: tag,
      isWord: isWord,
      text: StringBuffer(),
      bbox: box,
      lineId: isLine ? lineSeq++ : parentLine?.lineId,
      lineBbox: isLine ? box : parentLine?.lineBbox,
    );
    if (isWord) frame.lineId = parentLine?.lineId;
    stack.add(frame);
  }

  // Group words by line, normalize, and sort in reading order.
  final tempLines = <int, List<OcrWord>>{};
  final normalizedLines = <int, Rect>{};
  for (final rw in rawWords) {
    final norm = Rect.fromLTRB(
      (rw.box.left / width).clamp(0.0, 1.0),
      (rw.box.top / height).clamp(0.0, 1.0),
      (rw.box.right / width).clamp(0.0, 1.0),
      (rw.box.bottom / height).clamp(0.0, 1.0),
    );
    if (norm.width <= 0 || norm.height <= 0) continue;
    tempLines.putIfAbsent(rw.lineId, () => []).add(
      OcrWord(index: -1, lineIndex: -1, text: rw.text, bounds: norm),
    );
    final lineBox = rawLines[rw.lineId]?.bbox;
    final normLine = lineBox == null
        ? norm
        : Rect.fromLTRB(
            (lineBox.left / width).clamp(0.0, 1.0),
            (lineBox.top / height).clamp(0.0, 1.0),
            (lineBox.right / width).clamp(0.0, 1.0),
            (lineBox.bottom / height).clamp(0.0, 1.0),
          );
    normalizedLines.update(
      rw.lineId,
      (r) => r.expandToInclude(normLine),
      ifAbsent: () => normLine,
    );
  }

  final orderedLineIds = tempLines.keys.toList()
    ..sort((a, b) {
      final byTop = normalizedLines[a]!.top.compareTo(normalizedLines[b]!.top);
      if (byTop != 0) return byTop;
      return normalizedLines[b]!.right.compareTo(normalizedLines[a]!.right);
    });

  final lines = <OcrLine>[];
  final flatWords = <OcrWord>[];
  for (final lineId in orderedLineIds) {
    final words = tempLines[lineId]!;
    final rtl = words.any((w) => _rtlChars.hasMatch(w.text));
    words.sort((a, b) {
      final byLeft = a.bounds.left.compareTo(b.bounds.left);
      final byRight = b.bounds.right.compareTo(a.bounds.right);
      return rtl ? byRight : byLeft;
    });
    final lineIndex = lines.length;
    final lineWords = <OcrWord>[];
    for (final w in words) {
      final word = OcrWord(
        index: flatWords.length,
        lineIndex: lineIndex,
        text: w.text,
        bounds: w.bounds,
      );
      flatWords.add(word);
      lineWords.add(word);
    }
    lines.add(
      OcrLine(bounds: normalizedLines[lineId]!, words: lineWords),
    );
  }
  return ParsedOcr(lines, flatWords);
}

class _SpanFrame {
  _SpanFrame({
    required this.tag,
    this.isWord = false,
    StringBuffer? text,
    this.bbox,
    this.lineId,
    this.lineBbox,
  }) : text = text ?? StringBuffer();

  final String tag;
  final bool isWord;
  final StringBuffer text;
  final Rect? bbox;
  int? lineId;
  final Rect? lineBbox;
}

class _RawLine {
  _RawLine(this.id, this.bbox);
  final int id;
  final Rect bbox;
}

class _RawWord {
  _RawWord(this.text, this.box, this.lineId);
  final String text;
  final Rect box;
  final int lineId;
}
