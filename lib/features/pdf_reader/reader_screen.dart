import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show compute;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../app/localization/app_strings.dart';
import '../../core/widgets/dastresa_loading.dart';
import '../../app/providers.dart';
import '../../app/theme/app_theme.dart';
import '../../core/contracts/speech_engine.dart';
import '../../core/contracts/summary_provider.dart';
import '../../core/models/app_settings.dart';
import '../../core/utils/hash_utils.dart';
import '../../core/utils/persian_text.dart';
import '../highlight/highlight_card_sheet.dart';
import '../summary/summary_sheet.dart';
import 'pdf_highlight_ocr.dart';
import 'pdf_highlight_sheet.dart';
import 'pdf_highlights.dart';
import 'reading_ruler.dart';
import 'page_text_detection.dart';
import 'region_ocr.dart';
import 'reflow_view.dart';

class ReaderScreen extends ConsumerStatefulWidget {
  const ReaderScreen({
    super.key,
    required this.path,
    required this.title,
    this.initialPage = 1,
  });

  final String path;
  final String title;
  final int initialPage;

  @override
  ConsumerState<ReaderScreen> createState() => _ReaderScreenState();
}

enum _ReaderMenuAction {
  regionOcr,
  regionQuotes,
  toc,
  jump,
  highlight,
  ruler,
  invert,
  contrast,
  summarize,
  summarizeRest,
  focusMode,
}

class _ReaderScreenState extends ConsumerState<ReaderScreen> {
  final PdfViewerController _pdfController = PdfViewerController();
  final Map<int, String> _pageTexts = {};
  final Map<int, PdfPageRawText> _rawPageTexts = {};
  final Set<int> _extracting = {};

  PdfDocument? _document;
  PdfDocumentRefDirect? _documentRef;
  late final SpeechEngine _speechEngine;
  StreamSubscription<SpeechState>? _speechSubscription;
  Timer? _saveTimer;
  Timer? _pageTextTimer;
  Timer? _inspectTimer;

  int _page = 1;
  int _pageCount = 0;
  bool _loading = true;
  bool _reflow = false;
  bool _chromeVisible = true;
  bool _autoContinue = false;
  bool _advancing = false;
  String? _error;
  String? _lastNotice;
  final ValueNotifier<double> _rulerFraction = ValueNotifier<double>(0.32);
  SpeechState _speech = const SpeechState();
  final Map<int, PageTextKind> _pageKinds = {};
  final Set<int> _dismissedHints = {};
  final Set<int> _checkingKinds = {};

  String? _documentId;
  Future<String>? _documentIdFuture;
  final List<PdfHighlight> _highlights = [];
  final Map<int, List<PdfHighlight>> _highlightsByPage = {};
  Color _highlightColor = pdfHighlightDefaultColor;

  // Scanned-page OCR state shared by the current page only.
  final Map<int, ParsedOcr> _ocrCache = {};
  final Map<int, Future<ParsedOcr?>> _ocrJobs = {};
  final Set<int> _ocrFailedPages = {};
  OcrSelection? _ocrSelection;
  int _ocrSelectionPage = 0;
  Offset _ocrDragAccum = Offset.zero;
  Rect? _ocrDragBaseRect;

  void _rebuildHighlightIndex() {
    _highlightsByPage.clear();
    for (final highlight in _highlights) {
      _highlightsByPage
          .putIfAbsent(highlight.pageNumber, () => [])
          .add(highlight);
    }
  }

  void _scheduleInspectPage(int number) {
    _inspectTimer?.cancel();
    if (_reflow || _pageKinds.containsKey(number)) return;
    _inspectTimer = Timer(const Duration(milliseconds: 220), () {
      if (!mounted || _reflow || number != _page) return;
      unawaited(_inspectPage(number));
    });
  }

  Future<void> _inspectPage(int number) async {
    final document = _document;
    if (document == null || number < 1 || number > document.pages.length) {
      return;
    }
    if (_pageKinds.containsKey(number)) return;
    if (!_checkingKinds.add(number)) return;
    PageTextKind kind;
    try {
      kind = await inspectPageText(document.pages[number - 1]);
    } catch (_) {
      kind = PageTextKind.uncertain;
    }
    if (!mounted || !identical(document, _document)) return;
    setState(() {
      _checkingKinds.remove(number);
      _pageKinds[number] = kind;
    });
  }

  Future<ParsedOcr?> _ensurePageOcr(
    int page, {
    Offset? selectAt,
    bool retry = false,
  }) async {
    final document = _document;
    if (document == null || page < 1 || page > document.pages.length) {
      return null;
    }
    final cached = _ocrCache[page];
    if (cached != null) {
      if (selectAt != null) _applyOcrWordSelection(page, selectAt, cached);
      return cached;
    }
    var future = _ocrJobs[page];
    if (future == null) {
      if (_ocrFailedPages.contains(page)) {
        if (!retry) {
          if (selectAt != null && mounted) {
            _showMessage(context.strings['pdf_highlight_ocr_failed']);
          }
          return null;
        }
        _ocrFailedPages.remove(page);
      }
      future = _runPageOcr(document, page);
      _ocrJobs[page] = future;
      if (mounted) setState(() {});
    }
    final parsed = await future;
    if (selectAt != null &&
        mounted &&
        identical(document, _document) &&
        _page == page) {
      final ready = parsed ?? _ocrCache[page];
      if (ready != null) {
        _applyOcrWordSelection(page, selectAt, ready);
      } else if (_ocrFailedPages.contains(page)) {
        _showMessage(context.strings['pdf_highlight_ocr_failed']);
      }
    }
    return parsed;
  }

  Future<ParsedOcr?> _runPageOcr(PdfDocument document, int page) async {
    try {
      final parsed = await extractPageOcr(
        document.pages[page - 1],
        shouldContinue: () =>
            mounted && identical(document, _document) && _page == page,
      );
      if (parsed == null || !mounted || !identical(document, _document)) {
        return null;
      }
      _ocrCache[page] = parsed;
      while (_ocrCache.length > 6) {
        _ocrCache.remove(_ocrCache.keys.first);
      }
      _ocrFailedPages.remove(page);
      return parsed;
    } catch (_) {
      if (mounted && identical(document, _document)) {
        _ocrFailedPages.add(page);
      }
      return null;
    } finally {
      if (identical(document, _document)) {
        _ocrJobs.remove(page);
        if (mounted) setState(() {});
      }
    }
  }

  void _applyOcrWordSelection(int page, Offset normalized, ParsedOcr parsed) {
    if (!mounted || page != _page) return;
    final word = nearestOcrWord(parsed, normalized);
    if (word == null) {
      _showMessage(context.strings['pdf_highlight_ocr_no_word']);
      return;
    }
    setState(() {
      _ocrSelection = OcrSelection(word.index, word.index);
      _ocrSelectionPage = page;
      _ocrDragBaseRect = null;
      _ocrDragAccum = Offset.zero;
    });
  }

  void _clearOcrSelection() {
    if (_ocrSelection == null && _ocrSelectionPage == 0) return;
    setState(() {
      _ocrSelection = null;
      _ocrSelectionPage = 0;
      _ocrDragBaseRect = null;
      _ocrDragAccum = Offset.zero;
    });
  }

  (int pageNumber, Offset normalized)? _hitPage(Offset docPosition) {
    final controller = _pdfController;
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

  Future<void> _handleOcrLongPress(
    int page,
    Offset normalized, {
    required Offset documentPosition,
  }) async {
    var kind = _pageKinds[page];
    if (kind == null) {
      unawaited(_inspectPage(page));
      for (var i = 0; i < 100; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 30));
        if (!mounted || page != _page) return;
        kind = _pageKinds[page];
        if (kind != null) break;
      }
    }
    if (!mounted || page != _page || kind == null) return;
    if (kind == PageTextKind.text || kind == PageTextKind.mixed) {
      await _selectTextWordAt(_pdfController, documentPosition);
      return;
    }
    if (kind != PageTextKind.image && kind != PageTextKind.uncertain) return;
    final hasCache = _ocrCache.containsKey(page);
    final failed = _ocrFailedPages.contains(page);
    if (!hasCache) {
      _showMessage(context.strings['pdf_highlight_ocr_busy']);
    }
    await _ensurePageOcr(page, selectAt: normalized, retry: failed);
  }

  /// pdfrx's long-press selects one text fragment; expand that fragment to
  /// the whole word so Persian glyph clusters select as words too.
  Future<void> _selectTextWordAt(
    PdfViewerController controller,
    Offset documentPosition,
  ) async {
    final delegate = controller.textSelectionDelegate;
    try {
      await delegate.selectWord(documentPosition);
    } catch (_) {
      return;
    }
    if (!mounted) return;
    final range = delegate.textSelectionPointRange;
    if (range == null) return;
    final pageText = range.start.text;
    final start = range.start.index;
    final end = range.end.index + 1;
    final expanded = nearestWordTextRange(pageText.fullText, start, end);
    if (expanded.start == start && expanded.end == end) return;
    try {
      await delegate.setTextSelectionPointRange(
        PdfTextSelectionRange.fromPoints(
          PdfTextSelectionPoint(pageText, expanded.start),
          PdfTextSelectionPoint(pageText, expanded.end - 1),
        ),
      );
    } catch (_) {
      // Keep pdfrx's original fragment selection if expansion fails.
    }
  }

  bool _onGeneralTap(
    BuildContext context,
    PdfViewerController controller,
    PdfViewerGeneralTapHandlerDetails details,
  ) {
    if (_reflow || _document == null) return false;
    final hit = _hitPage(details.documentPosition);
    if (hit == null) return false;
    final pageNumber = hit.$1;
    final normalized = hit.$2;

    if (details.type == PdfViewerGeneralTapType.tap) {
      if (_ocrSelection != null) {
        _clearOcrSelection();
        return true;
      }
      final existing = findPdfHighlightAt(
        _highlightsByPage[pageNumber] ?? const [],
        pageNumber,
        normalized,
      );
      if (existing != null) {
        unawaited(_editPdfHighlight(existing));
        return true;
      }
      return false;
    }

    if (details.type == PdfViewerGeneralTapType.longPress) {
      unawaited(
        _handleOcrLongPress(
          pageNumber,
          normalized,
          documentPosition: details.documentPosition,
        ),
      );
      return true;
    }
    return false;
  }

  void _upsertHighlightInMemory(PdfHighlight highlight) {
    final index = _highlights.indexWhere((item) => item.id == highlight.id);
    if (index >= 0) {
      _highlights[index] = highlight;
    } else {
      _highlights.add(highlight);
    }
    _rebuildHighlightIndex();
  }

  Future<void> _loadHighlights(PdfDocument document, String documentId) async {
    List<PdfHighlight> loaded;
    try {
      loaded = await PdfHighlightStore.loadForDocument(documentId);
    } catch (_) {
      return;
    }
    if (!mounted || !identical(document, _document)) return;
    setState(() {
      final merged = <String, PdfHighlight>{
        for (final highlight in loaded) highlight.id: highlight,
      };
      // Keep any highlight created while the store was still loading.
      for (final highlight in _highlights) {
        merged.putIfAbsent(highlight.id, () => highlight);
      }
      _highlights
        ..clear()
        ..addAll(merged.values);
      _rebuildHighlightIndex();
    });
  }

  Future<String?> _resolveDocumentId() async {
    if (_documentId != null) return _documentId;
    final future = _documentIdFuture;
    if (future == null) return null;
    try {
      final resolved = await future;
      if (mounted &&
          _documentId == null &&
          identical(_documentIdFuture, future)) {
        _documentId = resolved;
      }
      return resolved;
    } catch (_) {
      return null;
    }
  }

  Future<bool> _saveNewHighlight({
    required int pageNumber,
    required List<Rect> rects,
    required String text,
    required Color color,
  }) async {
    final documentId = await _resolveDocumentId();
    if (documentId == null) return false;
    final highlight = PdfHighlight(
      id: createPdfHighlightId(documentId),
      documentId: documentId,
      pageNumber: pageNumber,
      rects: rects,
      text: text,
      color: color.toARGB32(),
      createdAt: DateTime.now(),
    );
    try {
      await PdfHighlightStore.save(highlight);
    } catch (_) {
      return false;
    }
    if (!mounted) return true;
    setState(() => _upsertHighlightInMemory(highlight));
    return true;
  }

  Future<void> _highlightTextSelection(
    PdfViewerContextMenuBuilderParams params,
  ) async {
    final document = _document;
    if (document == null) return;
    final strings = context.strings;
    final delegate = params.textSelectionDelegate;
    final ranges = await delegate.getSelectedTextRanges();
    final rawSelected = await delegate.getSelectedText();
    params.dismissContextMenu();
    unawaited(delegate.clearTextSelection());
    if (!mounted) return;

    final byPage = <int, List<PdfPageTextRange>>{};
    for (final range in ranges) {
      if (range.start == range.end) continue;
      byPage.putIfAbsent(range.pageNumber, () => []).add(range);
    }
    final selections = <({int pageNumber, List<Rect> rects, String text})>[];
    for (final entry in byPage.entries) {
      final pageNumber = entry.key;
      if (pageNumber < 1 || pageNumber > document.pages.length) continue;
      final rects = normalizedLineRectsForRanges(
        entry.value,
        document,
        onlyPage: pageNumber,
      );
      if (rects.isEmpty) continue;
      var text = await _normalizeSelectedRanges(
        entry.value,
        document,
        _rawPageTexts,
      );
      if (text.trim().isEmpty) text = rawSelected;
      if (text.trim().isEmpty) continue;
      selections.add((pageNumber: pageNumber, rects: rects, text: text.trim()));
    }
    if (!mounted) return;
    if (selections.isEmpty) {
      _showMessage(strings['pdf_highlight_no_text']);
      return;
    }

    final preview = selections.map((item) => item.text).join('\n');
    final color = await showPdfHighlightColorSheet(
      context: context,
      strings: strings,
      initialColor: _highlightColor,
      previewText: preview,
    );
    if (color == null || !mounted) return;

    var allSaved = true;
    for (final selection in selections) {
      final saved = await _saveNewHighlight(
        pageNumber: selection.pageNumber,
        rects: selection.rects,
        text: selection.text,
        color: color,
      );
      if (!saved) allSaved = false;
    }
    if (!mounted) return;
    if (allSaved) {
      setState(() => _highlightColor = color);
      _showMessage(strings['pdf_highlight_saved']);
    } else {
      _showMessage(strings['pdf_highlight_save_failed']);
    }
  }

  Future<void> _editPdfHighlight(PdfHighlight highlight) async {
    final documentId = await _resolveDocumentId();
    if (documentId == null || !mounted) return;
    final strings = context.strings;
    final result = await showPdfHighlightEditSheet(
      context: context,
      strings: strings,
      highlight: highlight,
    );
    if (result == null || !mounted) return;

    if (result.action == PdfHighlightEditAction.delete) {
      try {
        await PdfHighlightStore.delete(documentId, highlight.id);
      } catch (_) {
        if (mounted) _showMessage(strings['pdf_highlight_save_failed']);
        return;
      }
      if (!mounted) return;
      setState(() {
        _highlights.removeWhere((item) => item.id == highlight.id);
        _rebuildHighlightIndex();
      });
      _showMessage(strings['pdf_highlight_deleted']);
      return;
    }

    final color = result.color;
    if (color == null) return;
    final updated = highlight.copyWith(color: color.toARGB32());
    try {
      await PdfHighlightStore.save(updated);
    } catch (_) {
      if (mounted) _showMessage(strings['pdf_highlight_save_failed']);
      return;
    }
    if (!mounted) return;
    setState(() {
      _upsertHighlightInMemory(updated);
      _highlightColor = color;
    });
    _showMessage(strings['pdf_highlight_updated']);
  }

  Future<void> _pickOcrHighlightColor() async {
    final strings = context.strings;
    final picked = await showCustomPdfHighlightColorDialog(
      context: context,
      initialColor: _highlightColor,
      strings: strings,
    );
    if (picked == null || !mounted) return;
    setState(() => _highlightColor = picked);
  }

  bool _savingOcrSelection = false;

  Future<void> _commitOcrSelection() async {
    final selection = _ocrSelection;
    final pageNumber = _ocrSelectionPage;
    final parsed = _ocrCache[pageNumber];
    if (selection == null || parsed == null || _savingOcrSelection) return;
    final data = buildOcrSelection(parsed, selection);
    if (data.rects.isEmpty || data.text.trim().isEmpty) {
      _showMessage(context.strings['pdf_highlight_no_text']);
      return;
    }
    final strings = context.strings;
    final color = _highlightColor;
    _savingOcrSelection = true;
    try {
      final saved = await _saveNewHighlight(
        pageNumber: pageNumber,
        rects: data.rects,
        text: data.text.trim(),
        color: color,
      );
      if (!mounted) return;
      if (saved) {
        _clearOcrSelection();
        _showMessage(strings['pdf_highlight_saved']);
      } else {
        _showMessage(strings['pdf_highlight_save_failed']);
      }
    } finally {
      _savingOcrSelection = false;
    }
  }

  void _paintPageHighlights(Canvas canvas, Rect pageRect, PdfPage page) {
    final highlights = _highlightsByPage[page.pageNumber];
    if (highlights != null) {
      for (final highlight in highlights) {
        final paint = Paint()
          ..color = Color(highlight.color)
              .withValues(alpha: pdfHighlightPaintAlpha);
        for (final rect in highlight.rects) {
          canvas.drawRect(denormalizePdfRect(pageRect, rect), paint);
        }
      }
    }
    final selection = _ocrSelection;
    if (selection != null && _ocrSelectionPage == page.pageNumber) {
      final parsed = _ocrCache[page.pageNumber];
      if (parsed != null) {
        final data = buildOcrSelection(parsed, selection);
        final paint = Paint()
          ..color = _highlightColor.withValues(
            alpha: pdfHighlightPaintAlpha * 0.78,
          );
        for (final rect in data.rects) {
          canvas.drawRect(denormalizePdfRect(pageRect, rect), paint);
        }
      }
    }
  }

  List<Widget> _buildPageOverlays(
    BuildContext context,
    Rect pageRect,
    PdfPage page,
  ) {
    final selection = _ocrSelection;
    if (selection == null || page.pageNumber != _ocrSelectionPage) {
      return const [];
    }
    final parsed = _ocrCache[_ocrSelectionPage];
    if (parsed == null || parsed.words.isEmpty) return const [];
    final strings = context.strings;
    final size = pageRect.size;
    final widgets = <Widget>[];
    for (final handle in [
      (isStart: true, wordIndex: selection.a),
      (isStart: false, wordIndex: selection.b),
    ]) {
      final word =
          parsed.words[handle.wordIndex.clamp(0, parsed.words.length - 1)];
      final bounds = word.bounds;
      final x = ((bounds.left + bounds.right) / 2) * size.width;
      final y = bounds.bottom * size.height;
      final isStart = handle.isStart;
      widgets.add(
        Positioned(
          left: x - 20,
          top: y - 10,
          width: 40,
          height: 40,
          child: Semantics(
            button: true,
            label:
                strings[isStart
                    ? 'pdf_highlight_handle_start'
                    : 'pdf_highlight_handle_end'],
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanStart: (_) {
                final current = _ocrSelection;
                if (current == null) {
                  _ocrDragBaseRect = null;
                  return;
                }
                final index = (isStart ? current.a : current.b).clamp(
                  0,
                  parsed.words.length - 1,
                );
                _ocrDragBaseRect = parsed.words[index].bounds;
                _ocrDragAccum = Offset.zero;
              },
              onPanUpdate: (details) {
                final base = _ocrDragBaseRect;
                final current = _ocrSelection;
                if (base == null || current == null) return;
                _ocrDragAccum += details.delta;
                final center = Offset(
                  (base.left + base.right) / 2 + _ocrDragAccum.dx / size.width,
                  (base.top + base.bottom) / 2 + _ocrDragAccum.dy / size.height,
                );
                final word = nearestOcrWord(parsed, center);
                if (word == null) return;
                setState(() {
                  _ocrSelection = isStart
                      ? OcrSelection(word.index, current.b)
                      : OcrSelection(current.a, word.index);
                });
              },
              onPanEnd: (_) {
                _ocrDragBaseRect = null;
                _ocrDragAccum = Offset.zero;
              },
              onPanCancel: () {
                _ocrDragBaseRect = null;
                _ocrDragAccum = Offset.zero;
              },
              child: Center(
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: isStart
                        ? const Color(0xFF00897B)
                        : const Color(0xFFEF6C00),
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2),
                    boxShadow: const [
                      BoxShadow(
                        color: Colors.black26,
                        blurRadius: 4,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.drag_indicator_rounded,
                    size: 20,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }
    return widgets;
  }

  Widget _pageHint(bool fa) {
    final kind = _pageKinds[_page]!;
    final message = switch (kind) {
      PageTextKind.text =>
        fa
            ? 'متن این صفحه قابل انتخاب است.'
            : 'Text on this page can be selected.',
      PageTextKind.image =>
        fa
            ? 'این صفحه احتمالاً تصویری است. برای انتخاب متن از استخراج استفاده کنید.'
            : 'This page appears to be an image. Extract text to select a quote.',
      PageTextKind.mixed =>
        fa
            ? 'این صفحه متن و تصویر دارد. متن را انتخاب کنید یا از تصویر استخراج کنید.'
            : 'This page contains text and images. Select text or extract from an image.',
      PageTextKind.uncertain =>
        fa
            ? 'وضعیت متن این صفحه مشخص نیست. انتخاب متن یا استخراج را امتحان کنید.'
            : 'Text availability is unclear. Try selection or extraction.',
    };
    return Material(
      elevation: 2,
      borderRadius: BorderRadius.circular(12),
      color: Theme.of(context).colorScheme.surface,
      child: Padding(
        padding: const EdgeInsetsDirectional.only(
          start: 12,
          end: 4,
          top: 4,
          bottom: 4,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(child: Text(message)),
                IconButton(
                  tooltip: fa ? 'بستن راهنما' : 'Dismiss hint',
                  onPressed: () => setState(() => _dismissedHints.add(_page)),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            if (kind != PageTextKind.text)
              TextButton.icon(
                onPressed: () => _openRegionOcr(_page),
                icon: const Icon(Icons.document_scanner_outlined),
                label: Text(
                  fa ? 'استخراج متن از این بخش' : 'Extract text from this area',
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _page = widget.initialPage < 1 ? 1 : widget.initialPage;
    _pdfController.addListener(_handleViewerPageChanged);

    _speechEngine = ref.read(speechEngineProvider);
    _speech = _speechEngine.state;
    _speechSubscription = _speechEngine.states.listen(_handleSpeechState);

    _openDocument();
  }

  Future<void> _openDocument() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    if (!File(widget.path).existsSync()) {
      setState(() {
        _loading = false;
        _error = context.strings['home_file_missing'];
      });
      return;
    }

    try {
      final document = await PdfDocument.openFile(widget.path);
      if (!mounted) {
        document.dispose();
        return;
      }
      // File pickers hand the app a fresh cache copy on each open, so key the
      // highlight store by the PDF's bytes rather than its temporary path.
      final idFuture = compute(sha256FileHex, widget.path);
      final previous = _document;
      final documentRef = PdfDocumentRefDirect(document, autoDispose: false);
      setState(() {
        _document = document;
        _documentRef = documentRef;
        _documentId = null;
        _documentIdFuture = idFuture;
        _pageCount = document.pages.length;
        _page = widget.initialPage.clamp(1, _pageCount);
        _loading = false;
        _pageKinds.clear();
        _dismissedHints.clear();
        _checkingKinds.clear();
        _pageTexts.clear();
        _rawPageTexts.clear();
        _extracting.clear();
        _highlights.clear();
        _highlightsByPage.clear();
        _ocrCache.clear();
        _ocrJobs.clear();
        _ocrFailedPages.clear();
        _ocrSelection = null;
        _ocrSelectionPage = 0;
        _ocrDragBaseRect = null;
        _ocrDragAccum = Offset.zero;
      });
      if (previous != null && !identical(previous, document)) {
        previous.dispose();
      }
      unawaited(_initHighlights(document, idFuture));
      _scheduleInspectPage(_page);
      _rememberPosition(immediate: true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _jumpToPage(_page, announce: false);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = context.strings['reader_open_failed'];
      });
    }
  }

  Future<void> _initHighlights(
    PdfDocument document,
    Future<String> idFuture,
  ) async {
    try {
      final documentId = await idFuture;
      if (!mounted || !identical(document, _document)) return;
      _documentId = documentId;
      await _loadHighlights(document, documentId);
    } catch (_) {
      // Leave highlights unavailable if the document hash could not be read.
    }
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    _pageTextTimer?.cancel();
    _inspectTimer?.cancel();
    _rulerFraction.dispose();
    _speechSubscription?.cancel();
    _pdfController.removeListener(_handleViewerPageChanged);
    _document?.dispose();
    _speechEngine.stop();
    super.dispose();
  }

  void _handleViewerPageChanged() {
    if (!mounted || _pageCount == 0) return;
    final number = _pdfController.pageNumber;
    if (number == null || number < 1 || number > _pageCount) return;
    if (number == _page) return;

    setState(() {
      _page = number;
      if (!_advancing) _autoContinue = false;
      _ocrSelection = null;
      _ocrSelectionPage = 0;
      _ocrDragBaseRect = null;
      _ocrDragAccum = Offset.zero;
    });
    _rememberPosition();
    _scheduleInspectPage(number);
    if (_reflow) _ensurePageText(number);
  }

  void _handleSpeechState(SpeechState next) {
    if (!mounted) return;
    final wasBusy = _speech.isBusy;
    final chromeChanged =
        _speech.isBusy != next.isBusy ||
        _speech.isPaused != next.isPaused ||
        _speech.message != next.message ||
        _speech.error != next.error;
    if (_reflow || chromeChanged) {
      setState(() => _speech = next);
    } else {
      _speech = next;
    }

    if (next.message != null && next.message != _lastNotice) {
      _lastNotice = next.message;
      _showMessage(context.strings[next.message!]);
    }
    if (next.error != null) {
      _showMessage(context.strings['reader_tts_fallback']);
      return;
    }

    if (wasBusy && !next.isBusy && _autoContinue) {
      if (_page < _pageCount) {
        unawaited(_continueToNextPage());
      } else {
        _autoContinue = false;
      }
    }
  }

  Future<void> _continueToNextPage() async {
    if (!_autoContinue || !mounted) return;
    final next = _page + 1;
    if (next > _pageCount) {
      _autoContinue = false;
      return;
    }

    _advancing = true;
    await _jumpToPage(next, announce: false);
    final text = await _ensurePageText(next);
    _advancing = false;
    if (!mounted || !_autoContinue) return;

    if (text.trim().isEmpty) {
      unawaited(_continueToNextPage());
      return;
    }
    await ref
        .read(speechEngineProvider)
        .speak(
          text,
          prefetch: ref.read(settingsControllerProvider).ttsPreload,
          title: widget.title,
          subtitle: '${context.strings['page']} ${toPersianDigits('$next')}',
        );
  }

  Future<void> _jumpToPage(int page, {bool announce = true}) async {
    final target = page.clamp(1, _pageCount == 0 ? 1 : _pageCount);
    try {
      await _pdfController.goToPage(pageNumber: target);
    } catch (_) {
      // The viewer may not be attached yet; the page text still loads below.
    }
    if (!mounted) return;
    setState(() {
      _page = target;
      _ocrSelection = null;
      _ocrSelectionPage = 0;
      _ocrDragBaseRect = null;
      _ocrDragAccum = Offset.zero;
    });
    _scheduleInspectPage(target);
    _rememberPosition();
    if (_reflow) await _ensurePageText(target);
    if (announce && mounted) {
      await SemanticsService.sendAnnouncement(
        View.of(context),
        '${context.strings['page']} ${toPersianDigits('$target')}',
        TextDirection.rtl,
      );
    }
  }

  Future<String> _ensurePageText(int page) async {
    final cached = _pageTexts[page];
    if (cached != null) return cached;
    final document = _document;
    if (document == null || page < 1 || page > _pageCount) return '';

    if (_extracting.contains(page)) {
      // Wait for the in-flight extraction.
      while (_extracting.contains(page)) {
        await Future<void>.delayed(const Duration(milliseconds: 80));
      }
      return _pageTexts[page] ?? '';
    }

    setState(() => _extracting.add(page));
    try {
      final raw = await _loadRawPageText(document, _rawPageTexts, page);
      final String text;
      if (raw != null && containsRtlScript(raw.fullText)) {
        text = _normalizeRawPageText(raw);
      } else {
        // Keep pdfrx's flow analysis for non-RTL documents unchanged.
        final pageText = await document.pages[page - 1].loadStructuredText(
          ensureLoaded: true,
        );
        text = pageText.fullText.trim();
      }
      if (!mounted) return text;
      setState(() {
        _pageTexts[page] = text;
        _extracting.remove(page);
        if (_pageTexts.length > 12) {
          _pageTexts.remove(_pageTexts.keys.first);
        }
      });
      return text;
    } catch (_) {
      if (mounted) {
        setState(() => _extracting.remove(page));
        _showMessage(context.strings['reader_extract_failed']);
      }
      return '';
    }
  }

  Future<String> _collectText({required bool rest}) async {
    final last = rest ? _pageCount : _page;
    final buffer = StringBuffer();
    var pages = 0;
    for (var page = _page; page <= last; page++) {
      final text = await _ensurePageText(page);
      if (text.isNotEmpty) buffer.writeln(text);
      pages++;
      if (pages >= 12 || buffer.length >= 30000) break;
    }
    return buffer.toString().trim();
  }

  Future<void> _toggleSpeech() async {
    final engine = ref.read(speechEngineProvider);
    if (_speech.isBusy) {
      _autoContinue = false;
      await engine.stop();
      return;
    }

    final text = await _ensurePageText(_page);
    if (!mounted) return;
    if (text.trim().isEmpty) {
      _showMessage(context.strings['reader_no_text']);
      return;
    }

    final settings = ref.read(settingsControllerProvider);
    _autoContinue = settings.autoAdvancePages;
    unawaited(
      engine.speak(
        text,
        prefetch: settings.ttsPreload,
        title: widget.title,
        subtitle: '${context.strings['page']} ${toPersianDigits('$_page')}',
      ),
    );
  }

  Future<void> _togglePause() async {
    final engine = ref.read(speechEngineProvider);
    if (_speech.isPaused) {
      await engine.resume();
    } else {
      await engine.pause();
    }
  }

  Future<void> _showSummary({required bool rest}) async {
    final settings = ref.read(settingsControllerProvider);
    final scope = rest
        ? context.strings['summary_scope_rest']
        : context.strings['summary_scope_page'];
    _autoContinue = false;
    await ref.read(speechEngineProvider).stop();
    if (!mounted) return;

    await showSummarySheet(
      context,
      title: '${widget.title} · $scope',
      summarize: () async {
        final text = await _collectText(rest: rest);
        if (text.trim().isEmpty) {
          throw const SummaryException('text_too_short');
        }
        return ref
            .read(summaryProvider)
            .summarize(
              title: widget.title,
              text: text,
              locale: settings.localeCode,
            );
      },
    );
  }

  int? _parsePageNumber(String raw) {
    final buffer = StringBuffer();
    for (final rune in raw.runes) {
      if (rune >= 0x30 && rune <= 0x39) {
        buffer.writeCharCode(rune);
      } else if (rune >= 0x06F0 && rune <= 0x06F9) {
        buffer.writeCharCode(0x30 + (rune - 0x06F0));
      } else if (rune >= 0x0660 && rune <= 0x0669) {
        buffer.writeCharCode(0x30 + (rune - 0x0660));
      }
    }
    return int.tryParse(buffer.toString());
  }

  Future<void> _askJump() async {
    final strings = context.strings;
    final fa = ref.read(settingsControllerProvider).language == AppLanguage.fa;
    final controller = TextEditingController(text: '$_page');
    final result = await showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(strings['reader_jump']),
        content: SingleChildScrollView(
          child: TextField(
            controller: controller,
            autofocus: true,
            keyboardType: TextInputType.number,
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(
              labelText: strings['reader_jump_hint'],
              helperText: fa
                  ? '${toPersianDigits('1')} – ${toPersianDigits('$_pageCount')}'
                  : '1 – $_pageCount',
            ),
            onSubmitted: (value) =>
                Navigator.pop(context, _parsePageNumber(value)),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(strings['cancel']),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(context, _parsePageNumber(controller.text)),
            child: Text(strings['reader_go']),
          ),
        ],
      ),
    );
    controller.dispose();
    if (result == null || !mounted) return;
    if (result < 1 || result > _pageCount) {
      _showMessage(strings['reader_page_out_of_range']);
      return;
    }
    await _jumpToPage(result);
  }

  void _rememberPosition({bool immediate = false}) {
    _saveTimer?.cancel();
    void save() {
      if (!mounted) return;
      ref
          .read(settingsControllerProvider.notifier)
          .rememberDocument(
            path: widget.path,
            title: widget.title,
            page: _page,
          );
    }

    if (immediate) {
      save();
    } else {
      _saveTimer = Timer(const Duration(milliseconds: 800), save);
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _showToc() async {
    final document = _document;
    if (document == null) return;
    final outline = await document.loadOutline();
    if (!mounted) return;
    final strings = context.strings;
    final fa = ref.read(settingsControllerProvider).language == AppLanguage.fa;

    final entries = <({PdfOutlineNode node, int depth})>[];
    void collect(List<PdfOutlineNode> nodes, int depth) {
      for (final node in nodes) {
        entries.add((node: node, depth: depth));
        if (node.children.isNotEmpty) {
          collect(node.children, depth + 1);
        }
      }
    }

    collect(outline, 0);

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (context) => SafeArea(
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.6,
          minChildSize: 0.35,
          maxChildSize: 0.9,
          builder: (context, scrollController) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                child: Text(
                  strings['reader_toc'],
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: entries.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            strings['reader_toc_empty'],
                            textAlign: TextAlign.center,
                          ),
                        ),
                      )
                    : ListView.separated(
                        controller: scrollController,
                        itemCount: entries.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (context, index) {
                          final entry = entries[index];
                          final page = entry.node.dest?.pageNumber;
                          final pageLabel = page == null
                              ? ''
                              : (fa ? toPersianDigits('$page') : '$page');
                          return ListTile(
                            minVerticalPadding: 14,
                            contentPadding: EdgeInsetsDirectional.only(
                              start: 20.0 + (entry.depth.clamp(0, 4) * 16.0),
                              end: 20,
                            ),
                            title: Text(
                              entry.node.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: page == null
                                ? null
                                : Text(
                                    pageLabel,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyMedium,
                                  ),
                            onTap: page == null
                                ? null
                                : () {
                                    Navigator.pop(context);
                                    _jumpToPage(page);
                                  },
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openRegionOcr(int page, {Rect? rect}) async {
    final document = _document;
    if (document == null || !mounted) return;
    await ref.read(speechEngineProvider).stop();
    _autoContinue = false;
    if (!mounted) return;
    await _jumpToPage(page, announce: false);
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => RegionOcrScreen(
          document: document,
          path: widget.path,
          page: page,
          language: ref.read(settingsControllerProvider).language,
          initialRect: rect,
        ),
      ),
    );
  }

  Future<void> _showRegionQuotes() async {
    final quotes = await RegionQuoteStore.load(widget.path);
    if (!mounted) return;
    final fa = ref.read(settingsControllerProvider).language == AppLanguage.fa;
    bool shareQuote = false;
    final selected = await showModalBottomSheet<RegionQuote>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              title: Text(fa ? 'نقل‌قول‌های ذخیره‌شده' : 'Saved quotes'),
            ),
            if (quotes.isEmpty)
              ListTile(
                title: Text(fa ? 'نقل‌قولی ذخیره نشده است' : 'No saved quotes'),
              ),
            for (final quote in quotes.reversed)
              ListTile(
                title: Text(
                  quote.text,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  fa
                      ? 'صفحه ${toPersianDigits("${quote.page}")}'
                      : 'Page ${quote.page}',
                ),
                trailing: IconButton(
                  tooltip: fa
                      ? 'ساخت و اشتراک تصویر'
                      : 'Create and share image',
                  icon: const Icon(Icons.share_rounded),
                  onPressed: () {
                    shareQuote = true;
                    Navigator.pop(ctx, quote);
                  },
                ),
                onTap: () => Navigator.pop(ctx, quote),
              ),
          ],
        ),
      ),
    );
    if (selected != null && mounted) {
      if (shareQuote) {
        await showHighlightCardSheet(
          context: context,
          initialText: selected.text,
          documentTitle: widget.title,
          pageNumber: selected.page,
        );
      } else {
        await _openRegionOcr(selected.page, rect: selected.rect);
      }
    }
  }

  Future<void> _handleMenu(_ReaderMenuAction action) async {
    final controller = ref.read(settingsControllerProvider.notifier);
    switch (action) {
      case _ReaderMenuAction.regionOcr:
        await _openRegionOcr(_page);
        return;
      case _ReaderMenuAction.regionQuotes:
        await _showRegionQuotes();
        return;
      case _ReaderMenuAction.toc:
        await _showToc();
        return;
      case _ReaderMenuAction.jump:
        await _askJump();
        return;
      case _ReaderMenuAction.highlight:
        final text = await _ensurePageText(_page);
        if (!mounted) return;
        await showHighlightCardSheet(
          context: context,
          initialText: text,
          documentTitle: widget.title,
          pageNumber: _page,
        );
        return;
      case _ReaderMenuAction.ruler:
        await controller.toggleRuler();
        return;
      case _ReaderMenuAction.invert:
        await controller.toggleInvertPdf();
        return;
      case _ReaderMenuAction.contrast:
        await controller.toggleHighContrastPdf();
        return;
      case _ReaderMenuAction.summarize:
        await _showSummary(rest: false);
        return;
      case _ReaderMenuAction.summarizeRest:
        await _showSummary(rest: true);
        return;
      case _ReaderMenuAction.focusMode:
        setState(() => _chromeVisible = false);
        return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final settings = ref.watch(settingsControllerProvider);
    final palette = ReaderPalette.of(settings.themeId);
    final fa = settings.language == AppLanguage.fa;

    return Scaffold(
      backgroundColor: palette.background,
      appBar: _chromeVisible
          ? AppBar(
              leading: IconButton(
                onPressed: () => Navigator.of(context).maybePop(),
                tooltip: strings['close'],
                icon: const Icon(Icons.close_rounded),
              ),
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 19),
                  ),
                  if (_pageCount > 0)
                    Text(
                      '${strings['page']} ${fa ? toPersianDigits('$_page') : _page}'
                      ' ${strings['of']} '
                      '${fa ? toPersianDigits('$_pageCount') : _pageCount}',
                      style: TextStyle(
                        fontSize: 13,
                        color: palette.mutedText,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                ],
              ),
              actions: [
                IconButton(
                  onPressed: _loading
                      ? null
                      : () {
                          setState(() => _reflow = !_reflow);
                          if (_reflow) _ensurePageText(_page);
                        },
                  tooltip: _reflow
                      ? strings['reader_original']
                      : strings['reader_reflow'],
                  icon: Icon(
                    _reflow
                        ? Icons.picture_as_pdf_outlined
                        : Icons.format_align_right_rounded,
                    size: 27,
                  ),
                ),
                IconButton(
                  onPressed: _loading ? null : _toggleSpeech,
                  tooltip: _speech.isBusy
                      ? strings['reader_tts_stop']
                      : strings['reader_tts_play'],
                  icon: Icon(
                    _speech.isBusy
                        ? Icons.stop_circle_outlined
                        : Icons.record_voice_over_rounded,
                    size: 27,
                  ),
                ),
                PopupMenuButton<_ReaderMenuAction>(
                  tooltip: strings['reader_menu'],
                  icon: const Icon(Icons.more_vert_rounded),
                  onSelected: _handleMenu,
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: _ReaderMenuAction.regionOcr,
                      child: Text(
                        fa
                            ? 'استخراج متن از این بخش'
                            : 'Extract text from this area',
                      ),
                    ),
                    PopupMenuItem(
                      value: _ReaderMenuAction.regionQuotes,
                      child: Text(
                        fa ? 'نقل‌قول‌های ذخیره‌شده' : 'Saved quotes',
                      ),
                    ),
                    PopupMenuItem(
                      value: _ReaderMenuAction.toc,
                      child: ListTile(
                        leading: const Icon(Icons.toc_rounded),
                        title: Text(strings['reader_toc']),
                      ),
                    ),
                    PopupMenuItem(
                      value: _ReaderMenuAction.jump,
                      child: ListTile(
                        leading: const Icon(Icons.pin_rounded),
                        title: Text(strings['reader_jump']),
                      ),
                    ),
                    PopupMenuItem(
                      value: _ReaderMenuAction.highlight,
                      child: ListTile(
                        leading: const Icon(Icons.format_quote_rounded),
                        title: Text(strings['highlight_create']),
                      ),
                    ),
                    CheckedPopupMenuItem(
                      value: _ReaderMenuAction.ruler,
                      checked: settings.showReadingRuler,
                      child: Text(strings['reader_ruler']),
                    ),
                    CheckedPopupMenuItem(
                      value: _ReaderMenuAction.invert,
                      checked: settings.invertPdf,
                      child: Text(strings['reader_invert']),
                    ),
                    CheckedPopupMenuItem(
                      value: _ReaderMenuAction.contrast,
                      checked: settings.highContrastPdf,
                      child: Text(strings['reader_high_contrast']),
                    ),
                    const PopupMenuDivider(),
                    PopupMenuItem(
                      value: _ReaderMenuAction.summarize,
                      child: ListTile(
                        leading: const Icon(Icons.summarize_rounded),
                        title: Text(strings['reader_summary']),
                      ),
                    ),
                    PopupMenuItem(
                      value: _ReaderMenuAction.summarizeRest,
                      child: ListTile(
                        leading: const Icon(Icons.notes_rounded),
                        title: Text(strings['reader_summary_document']),
                      ),
                    ),
                    const PopupMenuDivider(),
                    PopupMenuItem(
                      value: _ReaderMenuAction.focusMode,
                      child: ListTile(
                        leading: const Icon(Icons.fullscreen_rounded),
                        title: Text(strings['reader_menu']),
                      ),
                    ),
                  ],
                ),
              ],
            )
          : null,
      body: Stack(
        children: [
          Positioned.fill(child: _buildContent(settings, palette, strings)),
          if (!_chromeVisible)
            Positioned(
              top: MediaQuery.paddingOf(context).top + 8,
              right: 12,
              child: SafeArea(
                child: IconButton.filledTonal(
                  onPressed: () => setState(() => _chromeVisible = true),
                  tooltip: strings['reader_menu'],
                  icon: const Icon(Icons.visibility_rounded),
                ),
              ),
            ),
        ],
      ),
      bottomNavigationBar: _chromeVisible && !_loading && _error == null
          ? _buildBottomBar(settings, palette, strings, fa)
          : null,
    );
  }

  Widget _buildContent(
    AppSettings settings,
    ReaderPalette palette,
    AppStrings strings,
  ) {
    if (_loading) {
      return DastresaLoading(label: strings['reader_loading']);
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.error_outline_rounded,
                size: 56,
                color: palette.mutedText,
              ),
              const SizedBox(height: 16),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 18,
                  height: 1.7,
                  color: palette.text,
                ),
              ),
              const SizedBox(height: 22),
              FilledButton.icon(
                onPressed: _openDocument,
                icon: const Icon(Icons.refresh_rounded),
                label: Text(strings['retry']),
              ),
            ],
          ),
        ),
      );
    }

    return Stack(
      children: [
        Positioned.fill(
          child: _reflow
              ? _buildReflow(settings, palette, strings)
              : _buildPdf(settings, palette),
        ),
        if (_chromeVisible &&
            !_reflow &&
            _pageKinds.containsKey(_page) &&
            !_dismissedHints.contains(_page))
          Positioned(
            top: 8,
            left: 12,
            right: 12,
            child: _pageHint(settings.isRtl),
          ),
        if (settings.showReadingRuler)
          Positioned.fill(
            child: RepaintBoundary(
              child: ValueListenableBuilder<double>(
                valueListenable: _rulerFraction,
                builder: (context, fraction, _) => ReadingRulerOverlay(
                  fraction: fraction,
                  heightFraction: settings.rulerHeightFraction,
                  onChanged: (value) => _rulerFraction.value = value,
                  color: palette.isDark ? Colors.black : Colors.black87,
                ),
              ),
            ),
          ),
        if (!_chromeVisible && _pageCount > 1)
          Positioned(
            left: 16,
            right: 16,
            bottom: 20,
            child: SafeArea(
              top: false,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton.filledTonal(
                    onPressed: _page > 1 ? () => _jumpToPage(_page - 1) : null,
                    tooltip: strings['reader_prev'],
                    style: IconButton.styleFrom(
                      minimumSize: const Size(52, 52),
                      backgroundColor: palette.surface.withValues(alpha: 0.88),
                      side: BorderSide(color: palette.divider, width: 1.2),
                    ),
                    icon: const Icon(Icons.navigate_before_rounded, size: 30),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: palette.surface.withValues(alpha: 0.88),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: palette.divider, width: 1.2),
                    ),
                    child: Text(
                      settings.language == AppLanguage.fa
                          ? '${toPersianDigits('$_page')} / ${toPersianDigits('$_pageCount')}'
                          : '$_page / $_pageCount',
                      style: TextStyle(
                        color: palette.text,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton.filledTonal(
                    onPressed: _page < _pageCount
                        ? () => _jumpToPage(_page + 1)
                        : null,
                    tooltip: strings['reader_next'],
                    style: IconButton.styleFrom(
                      minimumSize: const Size(52, 52),
                      backgroundColor: palette.surface.withValues(alpha: 0.88),
                      side: BorderSide(color: palette.divider, width: 1.2),
                    ),
                    icon: const Icon(Icons.navigate_next_rounded, size: 30),
                  ),
                ],
              ),
            ),
          ),
        if (!_reflow &&
            _ocrSelection != null &&
            _ocrSelectionPage == _page &&
            _ocrCache[_ocrSelectionPage] != null)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              child: Builder(
                builder: (context) {
                  final parsed = _ocrCache[_ocrSelectionPage]!;
                  final preview = buildOcrSelection(
                    parsed,
                    _ocrSelection!,
                  ).text;
                  return PdfOcrSelectionBar(
                    strings: strings,
                    color: _highlightColor,
                    previewText: preview,
                    onColorChanged: (color) =>
                        setState(() => _highlightColor = color),
                    onCustomColor: _pickOcrHighlightColor,
                    onSave: () => unawaited(_commitOcrSelection()),
                    onCancel: _clearOcrSelection,
                  );
                },
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildPdf(AppSettings settings, ReaderPalette palette) {
    final document = _document;
    if (document == null) {
      return Center(
        child: Text(
          context.strings['reader_loading'],
          style: TextStyle(color: palette.mutedText, fontSize: 17),
        ),
      );
    }

    Widget viewer = PdfViewer(
      _documentRef ?? PdfDocumentRefDirect(document, autoDispose: false),
      controller: _pdfController,
      params: PdfViewerParams(
        backgroundColor: palette.background,
        layoutStrategy: const SequentialPagesLayout(margin: 10),
        panEnabled: _ocrSelection == null,
        // Word expansion selects through the public delegate, which does not
        // pass a pointer kind; keep the mobile context menu automatic.
        textSelectionParams: const PdfTextSelectionParams(
          showContextMenuAutomatically: true,
        ),
        pagePaintCallbacks: [
          (canvas, pageRect, page) =>
              _paintPageHighlights(canvas, pageRect, page),
        ],
        onGeneralTap: _onGeneralTap,
        pageOverlaysBuilder: _buildPageOverlays,
        customizeContextMenuItems: (params, items) {
          if (!params.textSelectionDelegate.hasSelectedText) return;
          final strings = context.strings;
          items.insert(
            0,
            ContextMenuButtonItem(
              label: strings['highlight_create'],
              onPressed: () async {
                final ranges = await params.textSelectionDelegate
                    .getSelectedTextRanges();
                final selected = await _normalizeSelectedRanges(
                  ranges,
                  _document,
                  _rawPageTexts,
                );
                params.dismissContextMenu();
                if (!mounted || selected.trim().isEmpty) return;
                await showHighlightCardSheet(
                  context: context,
                  initialText: selected,
                  documentTitle: widget.title,
                  pageNumber: _page,
                );
              },
            ),
          );
          items.insert(
            0,
            ContextMenuButtonItem(
              label: strings['pdf_highlight_action'],
              onPressed: () => _highlightTextSelection(params),
            ),
          );
        },
        onViewerReady: (document, controller) {
          if (!mounted || !identical(document, _document)) return;
          final target = _page.clamp(1, _pageCount == 0 ? 1 : _pageCount);
          Future<void>.delayed(const Duration(milliseconds: 120), () async {
            if (!mounted ||
                !identical(document, _document) ||
                !controller.isReady) {
              return;
            }
            try {
              await controller.goToPage(pageNumber: target);
            } catch (_) {
              // The viewer was detached or replaced while navigating.
            }
          });
        },
      ),
    );

    if (settings.highContrastPdf) {
      viewer = ColorFiltered(
        colorFilter: const ColorFilter.matrix(highContrastColorMatrix),
        child: viewer,
      );
    }
    if (settings.invertPdf) {
      viewer = ColorFiltered(
        colorFilter: const ColorFilter.matrix(invertColorMatrix),
        child: viewer,
      );
    }
    return RepaintBoundary(child: viewer);
  }

  Widget _buildReflow(
    AppSettings settings,
    ReaderPalette palette,
    AppStrings strings,
  ) {
    final text = _pageTexts[_page];
    final extracting = _extracting.contains(_page);

    if (text == null) {
      if (!extracting) {
        _pageTextTimer ??= Timer(Duration.zero, () {
          _pageTextTimer = null;
          _ensurePageText(_page);
        });
      }
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 14),
            Text(strings['loading']),
          ],
        ),
      );
    }

    return Stack(
      children: [
        Positioned.fill(
          child: ReflowView(
            text: text,
            settings: settings,
            palette: palette,
            activeChunkStart: _speech.activeChunk?.start,
            topPadding: 18,
            onCreateHighlight: (selected) => showHighlightCardSheet(
              context: context,
              initialText: selected,
              documentTitle: widget.title,
              pageNumber: _page,
            ),
          ),
        ),
        if (extracting)
          const Positioned(
            top: 12,
            left: 0,
            right: 0,
            child: Center(
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.4),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildBottomBar(
    AppSettings settings,
    ReaderPalette palette,
    AppStrings strings,
    bool fa,
  ) {
    final pageLabel = fa
        ? '${strings['page']} ${toPersianDigits('$_page')} ${strings['of']} ${toPersianDigits('$_pageCount')}'
        : '${strings['page']} $_page ${strings['of']} $_pageCount';

    return SafeArea(
      top: false,
      child: Container(
        decoration: BoxDecoration(
          color: palette.surface,
          border: Border(top: BorderSide(color: palette.divider)),
        ),
        padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    IconButton.filledTonal(
                      onPressed: _page > 1
                          ? () => _jumpToPage(_page - 1)
                          : null,
                      tooltip: strings['reader_prev'],
                      icon: const Icon(Icons.navigate_before_rounded, size: 28),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Center(
                        child: ActionChip(
                          avatar: const Icon(Icons.menu_book_rounded, size: 18),
                          label: Text(
                            pageLabel,
                            style: TextStyle(
                              fontSize: 15,
                              color: palette.text,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          onPressed: _askJump,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filledTonal(
                      onPressed: _page < _pageCount
                          ? () => _jumpToPage(_page + 1)
                          : null,
                      tooltip: strings['reader_next'],
                      icon: const Icon(Icons.navigate_next_rounded, size: 28),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      SegmentedButton<bool>(
                        showSelectedIcon: false,
                        segments: [
                          ButtonSegment<bool>(
                            value: false,
                            label: Text(strings['reader_original']),
                            icon: const Icon(
                              Icons.picture_as_pdf_outlined,
                              size: 18,
                            ),
                          ),
                          ButtonSegment<bool>(
                            value: true,
                            label: Text(strings['reader_reflow']),
                            icon: const Icon(
                              Icons.format_align_right_rounded,
                              size: 18,
                            ),
                          ),
                        ],
                        selected: {_reflow},
                        onSelectionChanged: _loading
                            ? null
                            : (selection) {
                                final next = selection.first;
                                setState(() => _reflow = next);
                                if (next) _ensurePageText(_page);
                              },
                      ),
                      const SizedBox(width: 8),
                      if (_reflow) ...[
                        IconButton.outlined(
                          onPressed: () => ref
                              .read(settingsControllerProvider.notifier)
                              .setReaderTypography(
                                fontScale: (settings.fontScale - 0.1).clamp(
                                  1.0,
                                  2.6,
                                ),
                              ),
                          tooltip: strings['reader_font_smaller'],
                          icon: const Icon(Icons.text_decrease_rounded),
                        ),
                        const SizedBox(width: 4),
                        IconButton.outlined(
                          onPressed: () => ref
                              .read(settingsControllerProvider.notifier)
                              .setReaderTypography(
                                fontScale: (settings.fontScale + 0.1).clamp(
                                  1.0,
                                  2.6,
                                ),
                              ),
                          tooltip: strings['reader_font_larger'],
                          icon: const Icon(Icons.text_increase_rounded),
                        ),
                      ] else
                        IconButton.outlined(
                          onPressed: () => ref
                              .read(settingsControllerProvider.notifier)
                              .toggleRuler(),
                          tooltip: strings['reader_ruler'],
                          icon: Icon(
                            settings.showReadingRuler
                                ? Icons.linear_scale_rounded
                                : Icons.linear_scale_outlined,
                          ),
                        ),
                      const SizedBox(width: 8),
                      if (_speech.isPlaying) ...[
                        IconButton.filledTonal(
                          onPressed: _togglePause,
                          tooltip: _speech.isPaused
                              ? strings['reader_tts_resume']
                              : strings['reader_tts_pause'],
                          icon: Icon(
                            _speech.isPaused
                                ? Icons.play_arrow_rounded
                                : Icons.pause_rounded,
                          ),
                        ),
                        const SizedBox(width: 6),
                      ],
                      FilledButton.tonalIcon(
                        onPressed: _toggleSpeech,
                        icon: _speech.isPreparing
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.2,
                                ),
                              )
                            : Icon(
                                _speech.isBusy
                                    ? Icons.stop_rounded
                                    : Icons.record_voice_over_rounded,
                              ),
                        label: Text(
                          _speech.isPreparing
                              ? strings['reader_tts_preparing']
                              : _speech.isBusy
                              ? strings['reader_tts_stop']
                              : strings['reader_tts_play'],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String _normalizeRawPageText(PdfPageRawText raw) {
  final text = raw.fullText;
  if (text.trim().isEmpty) return '';
  return normalizeExtractedPdfText(text, _glyphBoxes(raw.charRects)).trim();
}

List<GlyphBox> _glyphBoxes(List<PdfRect> rects) => [
  for (final rect in rects)
    (left: rect.left, bottom: rect.bottom, right: rect.right, top: rect.top),
];

Future<String> _normalizeSelectedRanges(
  List<PdfPageTextRange> ranges,
  PdfDocument? document,
  Map<int, PdfPageRawText> rawCache,
) async {
  final parts = <String>[];
  for (final range in ranges) {
    final pageText = range.pageText;
    final fullText = pageText.fullText;
    final start = range.start.clamp(0, fullText.length);
    final end = range.end.clamp(start, fullText.length);
    if (start == end) continue;
    PdfPageRawText? raw;
    try {
      raw = await _loadRawPageText(document, rawCache, range.pageNumber);
    } catch (_) {
      raw = null;
    }
    final normalized = raw != null && containsRtlScript(raw.fullText)
        ? normalizeExtractedPdfRange(
            rawText: raw.fullText,
            rawBoxes: _glyphBoxes(raw.charRects),
            formattedText: fullText,
            start: start,
            end: end,
          )
        : _normalizeTextSlice(fullText, pageText.charRects, start, end);
    if (normalized.isNotEmpty) parts.add(normalized);
  }
  return parts.join('\n');
}

Future<PdfPageRawText?> _loadRawPageText(
  PdfDocument? document,
  Map<int, PdfPageRawText> rawCache,
  int pageNumber,
) async {
  final cached = rawCache[pageNumber];
  if (cached != null) return cached;
  if (document == null ||
      pageNumber < 1 ||
      pageNumber > document.pages.length) {
    return null;
  }
  final page = await document.pages[pageNumber - 1].ensureLoaded();
  final raw = await page.loadText();
  if (raw != null) rawCache[pageNumber] = raw;
  return raw;
}

String _normalizeTextSlice(
  String fullText,
  List<PdfRect> charRects,
  int start,
  int end,
) {
  final slice = fullText.substring(start, end);
  if (slice.trim().isEmpty) return '';
  // Keep non-RTL documents byte-for-byte as extracted; the geometry pass is
  // only needed to recover RTL visual order from PDF glyph positions. Use the
  // whole page text for this check so a Latin-only selection (for example
  // "(Force)") on a Persian page still gets visual-to-logical reconstruction.
  if (!containsRtlScript(fullText)) return slice.trim();
  if (charRects.length == fullText.length &&
      start >= 0 &&
      end <= charRects.length) {
    final boxes = <GlyphBox>[
      for (var i = start; i < end; i++)
        (
          left: charRects[i].left,
          bottom: charRects[i].bottom,
          right: charRects[i].right,
          top: charRects[i].top,
        ),
    ];
    final normalized = normalizeExtractedPdfText(slice, boxes).trim();
    if (normalized.isNotEmpty) return normalized;
  }
  return repairExtractedPersianText(slice).trim();
}
