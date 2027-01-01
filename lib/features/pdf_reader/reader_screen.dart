import 'dart:async';
import 'dart:collection' show LinkedHashMap;
import 'dart:developer' show TimelineTask;
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart'
    show LogicalKeyboardKey, SystemChrome, SystemUiMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../app/localization/app_strings.dart';
import '../../core/widgets/dastresa_loading.dart';
import '../../app/providers.dart';
import '../../app/theme/app_theme.dart';
import '../../core/config/app_config.dart';
import '../../core/contracts/speech_engine.dart';
import '../../core/contracts/summary_provider.dart';
import '../../core/contracts/word_meaning_provider.dart';
import '../../core/models/app_settings.dart';
import '../../core/platform/focus_dnd_service.dart';
import '../../core/security/pdf_file_guard.dart';
import '../../core/settings/accessibility_resolver.dart';
import '../../core/utils/hash_utils.dart';
import '../../core/utils/persian_text.dart';
import '../accessibility/preset_selector_sheet.dart';
import '../annotations/data/mappers/adaptive_annotation_mapper.dart';
import '../annotations/domain/entities/document_anchor.dart';
import '../annotations/domain/use_cases/toggle_page_bookmark.dart';
import '../dictionary/word_meaning_overlay.dart';
import '../reading_profiles/domain/entities/book_reading_profile.dart';
import '../reading_progress/domain/entities/reading_progress.dart';
import '../search/domain/persian_search_normalizer.dart';
import '../study_analytics/domain/entities/study_models.dart';
import '../study_analytics/domain/services/study_session_tracker.dart';
import '../study_analytics/presentation/widgets/focus_session_bar.dart';
import '../highlight/highlight_card_sheet.dart';
import '../summary/summary_sheet.dart';
import 'pdf_focus_card.dart';
import 'pdf_highlight_ocr.dart';
import 'pdf_highlight_sheet.dart';
import 'pdf_highlights.dart';
import 'pdf_speech_sync.dart';
import 'reader_pdf_appearance.dart';
import 'reading_ruler.dart';
import 'reading_session_controller.dart';
import 'reading_settings_sheet.dart';
import 'page_text_detection.dart';
import 'region_ocr.dart';
import 'adaptive_reading/adaptive_document.dart';
import 'adaptive_reading/adaptive_extractor.dart';
import 'adaptive_reading/adaptive_paginator.dart';
import 'adaptive_reading/adaptive_reader_view.dart';

class ReaderScreen extends ConsumerStatefulWidget {
  const ReaderScreen({
    super.key,
    required this.path,
    required this.title,
    this.initialPage = 1,
    this.initialAnchorRects,
    this.initialAnchorText,
  });

  final String path;
  final String title;
  final int initialPage;
  final List<Rect>? initialAnchorRects;
  final String? initialAnchorText;

  @override
  ConsumerState<ReaderScreen> createState() => _ReaderScreenState();
}

enum _ReaderMenuAction {
  regionOcr,
  regionQuotes,
  toc,
  jump,
  bookmark,
  annotations,
  highlight,
  paperMode,
  ruler,
  invert,
  contrast,
  fitWidth,
  resetView,
  summarize,
  summarizeRest,
  focusSession,
  bookProfile,
  focusMode,
}

class _ReaderScreenState extends ConsumerState<ReaderScreen>
    with WidgetsBindingObserver {
  final PdfViewerController _pdfController = PdfViewerController();
  final GlobalKey _pdfViewerKey = GlobalKey();
  final GlobalKey<AdaptiveReaderViewState> _adaptiveViewKey =
      GlobalKey<AdaptiveReaderViewState>();
  final ReadingSessionController _sessionController =
      ReadingSessionController();
  final FocusDndService _focusDnd = FocusDndService();
  bool _dndSilenced = false;
  bool _waitingForDndPermission = false;
  final PdfImageCacheBudget _pdfImageBudget = PdfImageCacheBudget(
    maximumBytes: 40 * 1024 * 1024,
  );
  bool _paperFreeZoom = false;
  final Map<int, String> _pageTexts = {};
  final Map<int, PdfPageRawText> _rawPageTexts = {};
  final Set<int> _extracting = {};

  PdfDocument? _document;
  PdfDocumentRefDirect? _documentRef;
  late final SpeechEngine _speechEngine;
  late final StudySessionTracker _studyTracker;
  StreamSubscription<SpeechState>? _speechSubscription;
  StreamSubscription<StudyTrackerSnapshot>? _studySubscription;
  StudyTrackerSnapshot _studySnapshot = const StudyTrackerSnapshot();
  bool _hasStartedStudyForDoc = false;
  Timer? _saveTimer;
  Timer? _inspectTimer;
  Timer? _hintDismissTimer;
  Timer? _breakReminderTimer;
  int _breakReminderMinutesScheduled = 0;
  bool _showBreakBanner = false;
  int? _hintTimerPage;

  int _page = 1;
  int _pageCount = 0;
  bool _loading = true;
  bool _reflow = false;
  bool _reflowOnPdfTypography = true;
  bool _chromeVisible = true;
  bool _autoContinue = false;
  bool _advancing = false;
  int _speechPage = 0;
  int _speechBaseOffset = 0;
  double _pdfVisualZoomFactor = 1.0;
  String? _error;
  String? _lastNotice;
  final ValueNotifier<double> _rulerFraction = ValueNotifier<double>(0.32);
  SpeechState _speech = const SpeechState();
  final Map<int, PageTextKind> _pageKinds = {};
  final Set<int> _dismissedHints = {};
  final Set<int> _checkingKinds = {};

  final Map<int, PdfSpokenPageMap> _spokenMaps = {};
  final AdaptiveExtractor _speechExtractor = AdaptiveExtractor(
    enableOcr: false,
  );

  // Extracted adaptive pages shared by TTS and the reflow view so switching
  // between the fixed PDF and virtual pages (or starting TTS) does not
  // re-extract the same source page. Bounded; cleared when the document
  // changes or under memory pressure.
  final AdaptiveExtractor _adaptiveExtractor = AdaptiveExtractor();
  final Map<int, AdaptivePageData> _adaptivePageCache = {};
  final LinkedHashMap<String, AdaptivePaginationResult> _sharedPaginationCache =
      LinkedHashMap<String, AdaptivePaginationResult>();
  AdaptiveAnchor? _activeReflowAnchor;
  Offset? _reflowEntryPosition;
  AdaptiveAnchor? _reflowEntryAnchor;
  AdaptiveAnchor? _lastFixedAnchor;
  ({int page, Rect? rect})? _pendingPdfPosition;
  List<Rect> _pendingAnchorRects = const [];
  String? _pendingAnchorText;
  int _pulseHighlightPage = 0;
  List<Rect> _pulseHighlightRects = const [];
  Timer? _pulseHighlightTimer;
  static const int _maxAdaptivePageCache = 24;

  String? _focusText;
  int _focusPage = 0;
  List<Rect> _focusNormRects = const [];
  double _focusAnchorY = 0.5;

  String? _documentId;
  Future<String>? _documentIdFuture;
  final List<PdfHighlight> _highlights = [];
  final Map<int, List<PdfHighlight>> _highlightsByPage = {};
  Color _highlightColor = pdfHighlightDefaultColor;

  final GlobalKey _contentStackKey = GlobalKey();
  int _meaningRequestSeq = 0;
  String? _meaningWord;
  String _meaningContext = '';
  Offset? _meaningAnchor;
  bool _meaningLoading = false;
  bool _meaningUsesSharedKey = false;
  bool _hasActivePdfSelection = false;
  String? _meaningText;
  String? _meaningErrorCode;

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

  void _scheduleHintDismiss(int page) {
    if (_dismissedHints.contains(page) || !_pageKinds.containsKey(page)) return;
    if (_hintTimerPage == page && _hintDismissTimer?.isActive == true) return;
    _hintDismissTimer?.cancel();
    _hintTimerPage = page;
    _hintDismissTimer = Timer(const Duration(seconds: 10), () {
      if (!mounted) return;
      if (_dismissedHints.contains(page)) return;
      setState(() => _dismissedHints.add(page));
    });
  }

  void _setChromeVisible(bool visible) {
    if (_chromeVisible == visible) return;
    setState(() => _chromeVisible = visible);
    if (visible) {
      _scheduleHintDismiss(_page);
    } else {
      _hintDismissTimer?.cancel();
    }
    unawaited(
      SystemChrome.setEnabledSystemUIMode(
        visible ? SystemUiMode.edgeToEdge : SystemUiMode.immersiveSticky,
      ),
    );
  }

  void _scheduleInspectPage(int number) {
    _inspectTimer?.cancel();
    if (_reflow) return;
    if (_pageKinds.containsKey(number)) {
      _scheduleHintDismiss(number);
      return;
    }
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
    if (number == _page) {
      _scheduleHintDismiss(number);
    }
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
    final cached = _ocrCache.remove(page);
    if (cached != null) {
      _ocrCache[page] = cached;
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
    final task = TimelineTask()..start('Dastresa.pageOcr');
    try {
      final parsed = await extractPageOcr(
        document.pages[page - 1],
        shouldContinue: () =>
            mounted && identical(document, _document) && _page == page,
      );
      if (parsed == null || !mounted || !identical(document, _document)) {
        return null;
      }
      _ocrCache.remove(page);
      _ocrCache[page] = parsed;
      while (_ocrCache.length > 4) {
        _ocrCache.remove(_ocrCache.keys.first);
      }
      _ocrFailedPages.remove(page);
      final ocrText = parsed.words.map((w) => w.text).join(' ').trim();
      if (ocrText.isNotEmpty) {
        unawaited(
          ref
              .read(searchIndexRepositoryProvider)
              .upsertPage(
                documentId: _documentId ?? sha256Hex(widget.path),
                sourcePage: page,
                text: ocrText,
                source: 'ocr',
              ),
        );
      }
      return parsed;
    } catch (_) {
      if (mounted && identical(document, _document)) {
        _ocrFailedPages.add(page);
      }
      return null;
    } finally {
      task.finish();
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
      if (_meaningWord != null) {
        _dismissWordMeaning();
        return true;
      }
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
    int? charStart,
    int? charEnd,
  }) async {
    final documentId = await _resolveDocumentId();
    if (documentId == null) return false;
    var resolvedStart = charStart;
    var resolvedEnd = charEnd;
    if (resolvedStart == null ||
        resolvedEnd == null ||
        resolvedEnd <= resolvedStart) {
      var pageData = _adaptivePageCache[pageNumber];
      final document = _document;
      if (pageData == null && document != null) {
        try {
          pageData = await _speechExtractor.extractPage(
            document,
            pageNumber,
            isCancelled: () => !mounted || !identical(document, _document),
          );
          if (mounted && identical(document, _document)) {
            _cacheAdaptivePage(pageNumber, pageData);
          }
        } catch (_) {}
      }
      if (pageData != null) {
        final mapped = resolveAdaptiveRangeForHighlight(pageData, text, rects);
        if (mapped != null) {
          resolvedStart = mapped.start;
          resolvedEnd = mapped.end;
        }
      }
    }
    final highlight = PdfHighlight(
      id: createPdfHighlightId(documentId),
      documentId: documentId,
      pageNumber: pageNumber,
      rects: rects,
      text: text,
      color: color.toARGB32(),
      createdAt: DateTime.now(),
      charStart:
          resolvedStart != null &&
              resolvedEnd != null &&
              resolvedEnd > resolvedStart
          ? resolvedStart
          : null,
      charEnd:
          resolvedStart != null &&
              resolvedEnd != null &&
              resolvedEnd > resolvedStart
          ? resolvedEnd
          : null,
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

  Future<String> _extractSelectedTextFromDelegate(
    PdfTextSelectionDelegate delegate,
  ) async {
    final ranges = await delegate.getSelectedTextRanges();
    final raw = await delegate.getSelectedText();
    final selected = await _normalizeSelectedRanges(
      ranges,
      _document,
      _rawPageTexts,
    );
    return selected.trim().isEmpty ? raw.trim() : selected.trim();
  }

  Future<void> _openFocusCardFromSelection(
    PdfTextSelectionDelegate delegate, {
    double anchorY = 0.5,
    VoidCallback? dismissMenu,
  }) async {
    final document = _document;
    if (document == null) return;
    final ranges = await delegate.getSelectedTextRanges();
    final rawSelected = await delegate.getSelectedText();
    var selected = await _normalizeSelectedRanges(
      ranges,
      document,
      _rawPageTexts,
    );
    if (selected.trim().isEmpty) selected = rawSelected;
    final trimmed = selected.trim();
    var targetPage = _page;
    var normRects = const <Rect>[];
    for (final range in ranges) {
      if (range.start == range.end) continue;
      targetPage = range.pageNumber;
      normRects = normalizedLineRectsForRanges(
        ranges,
        document,
        onlyPage: targetPage,
      );
      break;
    }
    dismissMenu?.call();
    if (!mounted || trimmed.isEmpty) return;
    if (_hasActivePdfSelection) {
      setState(() => _hasActivePdfSelection = false);
    }
    unawaited(delegate.clearTextSelection());
    setState(() {
      _focusText = trimmed;
      _focusPage = targetPage;
      _focusNormRects = normRects;
      _focusAnchorY = anchorY.clamp(0.0, 1.0).toDouble();
    });
  }

  Future<void> _openFocusCardForOcr({
    required int pageNumber,
    required String text,
    required List<Rect> rects,
  }) async {
    final trimmed = text.trim();
    if (!mounted || trimmed.isEmpty) return;
    var anchorY = 0.5;
    if (rects.isNotEmpty) {
      final box = unionRects(rects);
      anchorY = ((box.top + box.bottom) / 2).clamp(0.0, 1.0);
    }
    _clearOcrSelection();
    setState(() {
      _focusText = trimmed;
      _focusPage = pageNumber;
      _focusNormRects = rects;
      _focusAnchorY = anchorY;
    });
  }

  void _clearFocusCard() {
    if (_focusText == null && _focusNormRects.isEmpty) return;
    setState(() {
      _focusText = null;
      _focusPage = 0;
      _focusNormRects = const [];
      _focusAnchorY = 0.5;
    });
  }

  Future<void> _addNoteFromSelectionDelegate(
    PdfTextSelectionDelegate delegate, {
    VoidCallback? dismissMenu,
  }) async {
    final ranges = await delegate.getSelectedTextRanges();
    final selected = await _extractSelectedTextFromDelegate(delegate);
    var targetPage = _page;
    for (final range in ranges) {
      if (range.start != range.end) {
        targetPage = range.pageNumber;
        break;
      }
    }
    dismissMenu?.call();
    if (!mounted || selected.isEmpty) return;
    if (_hasActivePdfSelection) {
      setState(() => _hasActivePdfSelection = false);
    }
    unawaited(delegate.clearTextSelection());
    await _addNoteFromText(page: targetPage, text: selected);
  }

  Future<void> _addNoteFromText({
    required int page,
    required String text,
  }) async {
    final documentId = await _resolveDocumentId();
    if (!mounted || documentId == null) return;
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    final strings = context.strings;
    final controller = TextEditingController();
    final note = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(strings['adaptive_note_title']),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '«${excerptForText(trimmed, maxCharacters: 140)}»',
                style: TextStyle(
                  fontSize: 14,
                  height: 1.6,
                  color: ReaderPalette.of(
                    ref.read(settingsControllerProvider).themeId,
                  ).mutedText,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                autofocus: true,
                maxLines: 3,
                minLines: 2,
                decoration: InputDecoration(
                  hintText: strings['adaptive_note_hint'],
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(strings['cancel']),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text),
            child: Text(strings['save']),
          ),
        ],
      ),
    );
    controller.dispose();
    if (!mounted || note == null || note.trim().isEmpty) return;
    final pageText = _pageTexts[page] ?? '';
    final idx = pageText.isEmpty ? -1 : pageText.indexOf(trimmed);
    final sourceStart = idx >= 0 ? idx : 0;
    final sourceEnd = sourceStart + trimmed.length;
    final annotation = DocumentAnnotation(
      id: createDocumentAnnotationId(AnnotationKind.note),
      kind: AnnotationKind.note,
      anchor: DocumentAnchor(
        blockId: 'pdf-page-$page',
        blockOffset: 0,
        sourcePage: page,
        sourceStart: sourceStart,
        sourceEnd: sourceEnd,
        quote: excerptForText(trimmed),
      ),
      createdAt: DateTime.now(),
      note: note.trim(),
    );
    try {
      await ref.read(annotationRepositoryProvider).save(documentId, annotation);
      if (mounted) _showMessage(strings['adaptive_note_saved']);
    } catch (_) {
      if (mounted) _showMessage(strings['adaptive_annotation_save_failed']);
    }
  }

  Future<void> _speakCustomSelection(String text, int pageNumber) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    final settings = ref.read(settingsControllerProvider);
    final engine = ref.read(speechEngineProvider);
    _autoContinue = false;
    setState(() => _speechPage = pageNumber);
    await engine.speak(
      trimmed,
      prefetch: settings.ttsPreload,
      title: widget.title,
      subtitle: '${context.strings['page']} ${toPersianDigits('$pageNumber')}',
      rate: settings.speechRate,
    );
  }

  Future<void> _createQuoteCardFromSelection(
    PdfTextSelectionDelegate delegate, {
    VoidCallback? dismissMenu,
  }) async {
    final selected = await _extractSelectedTextFromDelegate(delegate);
    dismissMenu?.call();
    if (!mounted || selected.isEmpty) return;
    if (_hasActivePdfSelection) {
      setState(() => _hasActivePdfSelection = false);
    }
    unawaited(delegate.clearTextSelection());
    await showHighlightCardSheet(
      context: context,
      initialText: selected,
      documentTitle: widget.title,
      pageNumber: _page,
    );
  }

  Future<void> _lookupMeaningFromSelection(
    PdfTextSelectionDelegate delegate, {
    required Offset anchor,
    bool anchorIsGlobal = false,
    VoidCallback? dismissMenu,
  }) async {
    final lookupText = await _extractSelectedTextFromDelegate(delegate);
    dismissMenu?.call();
    if (!mounted || lookupText.isEmpty) return;
    final pageText =
        _pageTexts[_page] ??
        (_rawPageTexts[_page] != null
            ? _normalizeRawPageText(_rawPageTexts[_page]!)
            : null);
    await _lookupWordMeaning(
      rawSelection: lookupText,
      anchor: anchor,
      contextText: pageText,
      anchorIsGlobal: anchorIsGlobal,
    );
  }

  Future<void> _highlightFromSelectionDelegate(
    PdfTextSelectionDelegate delegate, {
    VoidCallback? dismissMenu,
  }) async {
    final document = _document;
    if (document == null) return;
    final strings = context.strings;
    final ranges = await delegate.getSelectedTextRanges();
    final rawSelected = await delegate.getSelectedText();
    dismissMenu?.call();
    if (mounted && _hasActivePdfSelection) {
      setState(() => _hasActivePdfSelection = false);
    }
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
    final colorDistinction = ref
        .read(settingsControllerProvider)
        .colorDistinctionMode;
    final highlights = _highlightsByPage[page.pageNumber];
    if (highlights != null) {
      for (final highlight in highlights) {
        final fillColor = Color(highlight.color);
        final paint = Paint()
          ..color = fillColor.withValues(alpha: pdfHighlightPaintAlpha);
        final borderPaint = colorDistinction
            ? (Paint()
                ..color = Colors.black87
                ..style = PaintingStyle.stroke
                ..strokeWidth = 1.6)
            : null;
        for (final rect in highlight.rects) {
          final box = denormalizePdfRect(pageRect, rect);
          canvas.drawRect(box, paint);
          if (borderPaint != null) {
            canvas.drawRect(box, borderPaint);
          }
        }
      }
    }
    if (_pulseHighlightPage == page.pageNumber &&
        _pulseHighlightRects.isNotEmpty) {
      final pulseFill = Paint()
        ..color = const Color(0xFF38BDF8).withValues(alpha: 0.28);
      final pulseStroke = Paint()
        ..color = const Color(0xFF0EA5E9)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6;
      for (final rect in _pulseHighlightRects) {
        final box = denormalizePdfRect(pageRect, rect).inflate(3);
        canvas.drawRRect(
          RRect.fromRectAndRadius(box, const Radius.circular(4)),
          pulseFill,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(box, const Radius.circular(4)),
          pulseStroke,
        );
      }
    }
    if (_focusText != null &&
        _focusPage == page.pageNumber &&
        _focusNormRects.isNotEmpty) {
      final fill = Paint()
        ..color = const Color(0xFF38BDF8).withValues(alpha: 0.24);
      final stroke = Paint()
        ..color = const Color(0xFF0284C7).withValues(alpha: 0.85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6;
      for (final rect in _focusNormRects) {
        final box = denormalizePdfRect(pageRect, rect);
        canvas.drawRect(box, fill);
        canvas.drawRect(box, stroke);
      }
    }
    if (_speech.isBusy && _speechPage == page.pageNumber) {
      final spoken = _spokenMaps[page.pageNumber];
      if (spoken != null) {
        final chunkRects = spoken.rectsForChunk(_speech.activeChunk);
        if (chunkRects.isNotEmpty) {
          final chunkPaint = Paint()
            ..color = const Color(0xFF38BDF8).withValues(alpha: 0.20);
          for (final rect in chunkRects) {
            canvas.drawRect(denormalizePdfRect(pageRect, rect), chunkPaint);
          }
        }
        final wordRects = spoken.rectsForWordRange(
          _speech.activeWordStart,
          _speech.activeWordEnd,
        );
        if (wordRects.isNotEmpty) {
          final wordFill = Paint()
            ..color = const Color(0xFFFACC15).withValues(alpha: 0.44);
          final wordStroke = Paint()
            ..color = const Color(0xFFEAB308).withValues(alpha: 0.90)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5;
          for (final rect in wordRects) {
            final box = denormalizePdfRect(pageRect, rect);
            canvas.drawRect(box, wordFill);
            canvas.drawRect(box, wordStroke);
          }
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
    WidgetsBinding.instance.addObserver(this);
    _updateMemoryBudgetForDisplay();
    _page = widget.initialPage < 1 ? 1 : widget.initialPage;
    _sessionController.sync(
      currentSourcePage: _page,
      isPaperMode: ref.read(settingsControllerProvider).paperMode,
    );
    _pdfController.addListener(_handleViewerPageChanged);

    _speechEngine = ref.read(speechEngineProvider);
    _speech = _speechEngine.state;
    _speechSubscription = _speechEngine.states.listen(_handleSpeechState);

    _studyTracker = ref.read(studyTrackerProvider);
    _studySnapshot = _studyTracker.snapshot;
    _studySubscription = _studyTracker.snapshots.listen((snap) {
      if (mounted) setState(() => _studySnapshot = snap);
    });

    _openDocument();
  }

  Future<void> _syncFocusDnd(bool enable) async {
    if (enable) {
      final applied = await _focusDnd.setEnabled(true);
      if (mounted && _dndSilenced != applied) {
        setState(() => _dndSilenced = applied);
      }
    } else {
      await _focusDnd.restoreIfActive();
      if (mounted && _dndSilenced) {
        setState(() => _dndSilenced = false);
      }
    }
  }

  Future<void> _startFocusSessionWithDnd(String docId, bool fa) async {
    await _studyTracker.startFocus(documentId: docId, goalMinutes: 25);
    final granted = await _focusDnd.isAccessGranted();
    if (granted) {
      await _syncFocusDnd(true);
      if (mounted) {
        _showMessage(
          fa
              ? 'جلسه تمرکز شروع شد و اعلان‌ها بی‌صدا شدند.'
              : 'Focus session started and notifications silenced.',
          essential: true,
        );
      }
      return;
    }

    if (!mounted) return;
    if (_focusDnd.isSupported) {
      final openSettings = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(
            fa ? 'خاموش‌کردن اعلان‌ها در تمرکز' : 'Silence notifications',
          ),
          content: Text(
            fa
                ? 'برای اینکه در طول جلسه تمرکز حواستان پرت نشود، دسترسی «مزاحم نشوید» (Do Not Disturb) را فعال کنید. اعلان‌ها بلافاصله پس از پایان یا توقف مطالعه به حالت قبل برمی‌گردند و دسترسا هیچ اعلانی را نمی‌خواند.'
                : 'Enable Do Not Disturb access to silence notifications during Focus sessions. Your previous setting is restored automatically when Focus pauses or ends.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(fa ? 'فعلاً بدون بی‌صدا' : 'Continue without DND'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(fa ? 'فعال‌سازی مزاحم نشوید' : 'Enable DND access'),
            ),
          ],
        ),
      );
      if (openSettings == true && mounted) {
        _waitingForDndPermission = true;
        await _focusDnd.openAccessSettings();
        return;
      }
    }

    if (mounted) {
      _showMessage(
        fa
            ? 'جلسه تمرکز ۲۵ دقیقه‌ای شروع شد.'
            : '25-minute focus session started.',
        essential: true,
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (!_loading && _error == null && _document != null) {
        if (_hasStartedStudyForDoc) {
          unawaited(_studyTracker.resume());
        }
      }
      if (_waitingForDndPermission) {
        _waitingForDndPermission = false;
        unawaited(() async {
          if (await _focusDnd.isAccessGranted() &&
              _studySnapshot.isFocusActive &&
              !_studySnapshot.isPaused) {
            await _syncFocusDnd(true);
            if (mounted) {
              final fa =
                  ref.read(settingsControllerProvider).language ==
                  AppLanguage.fa;
              _showMessage(
                fa
                    ? 'اعلان‌ها برای جلسه تمرکز بی‌صدا شدند.'
                    : 'Notifications silenced for this focus session.',
                essential: true,
              );
            }
          }
        }());
      } else if (_studySnapshot.isFocusActive && !_studySnapshot.isPaused) {
        unawaited(_syncFocusDnd(true));
      }
    } else if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      unawaited(_studyTracker.pause());
      unawaited(_syncFocusDnd(false));
    }
  }

  void _updateMemoryBudgetForDisplay() {
    final views = WidgetsBinding.instance.platformDispatcher.views;
    if (views.isEmpty) return;
    final size = views.first.physicalSize;
    final frameBytes = (size.width * size.height * 4).round();
    if (frameBytes > 0) {
      // Hold roughly four viewport frames cleanly capped between 24 MB and 48 MB.
      final budget = (frameBytes * 4).clamp(24 * 1024 * 1024, 48 * 1024 * 1024);
      _pdfImageBudget.maximumBytes = budget;
    }
  }

  @override
  void didHaveMemoryPressure() {
    _pdfImageBudget.clear();
    PaintingBinding.instance.imageCache.clear();
    _pageTexts.removeWhere((page, _) => page != _page);
    _rawPageTexts.removeWhere((page, _) => page != _page);
    _ocrCache.removeWhere((page, _) => page != _page);
    _spokenMaps.removeWhere((page, _) => page != _page);
    _adaptivePageCache.removeWhere((page, _) => page != _page);
    _sharedPaginationCache.clear();
  }

  Future<void> _openDocument() async {
    final task = TimelineTask()..start('Dastresa.openPdfDocument');
    setState(() {
      _loading = true;
      _error = null;
    });

    final validation = await PdfFileGuard.validateLocalFile(widget.path);
    if (!mounted) {
      task.finish();
      return;
    }
    if (!validation.isValid) {
      task.finish();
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
        _spokenMaps.clear();
        _adaptivePageCache.clear();
        _sharedPaginationCache.clear();
        _activeReflowAnchor = null;
        _reflowEntryPosition = null;
        _reflowEntryAnchor = null;
        _lastFixedAnchor = null;
        _pendingAnchorRects = widget.initialAnchorRects ?? const [];
        _pendingAnchorText = widget.initialAnchorText;
        final seedRect = _unionNormalizedRects(_pendingAnchorRects);
        // Preserve the requested target page/rect before PdfViewer fires its
        // initial layout callback so page 1 cannot clobber `_page`.
        _pendingPdfPosition =
            (widget.initialPage > 1 ||
                seedRect != null ||
                (_pendingAnchorText?.trim().isNotEmpty ?? false))
            ? (page: _page, rect: seedRect)
            : null;
        _pdfVisualZoomFactor = 1.0;
        _speechPage = 0;
        _speechBaseOffset = 0;
        _focusText = null;
        _focusPage = 0;
        _focusNormRects = const [];
      });
      if (previous != null && !identical(previous, document)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          previous.dispose();
        });
      }
      _sessionController.sync(
        currentSourcePage: _page,
        totalSourcePages: _pageCount,
        isReflow: _reflow,
      );
      unawaited(_initHighlights(document, idFuture));
      _hasStartedStudyForDoc = true;
      unawaited(
        _studyTracker.start(
          documentId: sha256Hex(widget.path),
          mode: StudyMode.regular,
        ),
      );
      _scheduleInspectPage(_page);
      _rememberPosition(immediate: true);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = context.strings['reader_open_failed'];
      });
    } finally {
      task.finish();
    }
  }

  String get _activeDocId => _documentId ?? sha256Hex(widget.path);

  BookReadingProfile? get _activeBookProfile {
    final raw = ref.read(settingsControllerProvider);
    final profile = ref
        .read(bookProfileRepositoryProvider)
        .loadSync(_activeDocId);
    if (profile == null || !profile.hasMeaningfulDiffFrom(raw)) {
      return null;
    }
    return profile;
  }

  AppSettings _effectiveReaderSettings() {
    final raw = ref.read(settingsControllerProvider);
    final profile = _activeBookProfile;
    return profile != null ? profile.applyTo(raw) : raw;
  }

  Future<void> _saveBookOverride(
    BookReadingProfile Function(BookReadingProfile current) updater,
  ) async {
    final repo = ref.read(bookProfileRepositoryProvider);
    final docId = _activeDocId;
    final current =
        repo.loadSync(docId) ??
        BookReadingProfile(
          documentId: docId,
          updatedAtUtc: DateTime.now().toUtc(),
        );
    final next = updater(current)
        .copyWith(updatedAtUtc: DateTime.now().toUtc());
    await repo.save(next);
  }

  Future<void> _updateReaderTypography({
    double? fontScale,
    double? lineHeight,
    double? paragraphSpacing,
    double? readerMargin,
    double? readerWidthFactor,
    String? fontFamily,
  }) async {
    if (_activeBookProfile != null) {
      await _saveBookOverride(
        (p) => p.copyWith(
          fontScale: fontScale,
          lineHeight: lineHeight,
          paragraphSpacing: paragraphSpacing,
          readerMargin: readerMargin,
          readerWidthFactor: readerWidthFactor,
          readerFontFamily: fontFamily,
        ),
      );
      return;
    }
    await ref
        .read(settingsControllerProvider.notifier)
        .setReaderTypography(
          fontScale: fontScale,
          lineHeight: lineHeight,
          paragraphSpacing: paragraphSpacing,
          readerMargin: readerMargin,
          readerWidthFactor: readerWidthFactor,
          fontFamily: fontFamily,
        );
  }

  Future<void> _updateReaderTheme(ReaderThemeId theme) async {
    final invert =
        theme == ReaderThemeId.dark || theme == ReaderThemeId.amberDark;
    final highContrast =
        theme == ReaderThemeId.highContrast || theme == ReaderThemeId.pureHigh;
    if (_activeBookProfile != null) {
      await _saveBookOverride(
        (p) => p.copyWith(
          themeId: theme,
          invertPdf: invert,
          highContrastPdf: highContrast,
        ),
      );
      return;
    }
    await ref.read(settingsControllerProvider.notifier).setTheme(theme);
  }

  Future<void> _updateReaderPdfVisuals({
    double? brightness,
    double? contrast,
    double? rulerHeightFraction,
  }) async {
    if (_activeBookProfile != null &&
        (brightness != null || contrast != null)) {
      await _saveBookOverride(
        (p) => p.copyWith(pdfBrightness: brightness, pdfContrast: contrast),
      );
    }
    if (rulerHeightFraction != null || _activeBookProfile == null) {
      await ref
          .read(settingsControllerProvider.notifier)
          .setPdfVisuals(
            brightness: _activeBookProfile == null ? brightness : null,
            contrast: _activeBookProfile == null ? contrast : null,
            rulerHeightFraction: rulerHeightFraction,
          );
    }
  }

  Future<void> _persistBookZoomIfActive(double zoom) async {
    if (_activeBookProfile == null) return;
    await _saveBookOverride((p) => p.copyWith(pdfZoomFactor: zoom));
  }

  Future<void> _initHighlights(
    PdfDocument document,
    Future<String> idFuture,
  ) async {
    try {
      final pathId = sha256Hex(widget.path);
      final documentId = await idFuture;
      if (!mounted || !identical(document, _document)) return;
      _documentId = documentId;
      final profileRepo = ref.read(bookProfileRepositoryProvider);
      if (pathId != documentId &&
          profileRepo.loadSync(documentId) == null &&
          profileRepo.loadSync(pathId) != null) {
        final tempProfile = profileRepo.loadSync(pathId)!;
        await profileRepo.save(
          BookReadingProfile(
            documentId: documentId,
            fontScale: tempProfile.fontScale,
            lineHeight: tempProfile.lineHeight,
            paragraphSpacing: tempProfile.paragraphSpacing,
            readerMargin: tempProfile.readerMargin,
            readerWidthFactor: tempProfile.readerWidthFactor,
            readerFontFamily: tempProfile.readerFontFamily,
            themeId: tempProfile.themeId,
            invertPdf: tempProfile.invertPdf,
            highContrastPdf: tempProfile.highContrastPdf,
            pdfBrightness: tempProfile.pdfBrightness,
            pdfContrast: tempProfile.pdfContrast,
            showReadingRuler: tempProfile.showReadingRuler,
            paperMode: tempProfile.paperMode,
            pdfZoomFactor: tempProfile.pdfZoomFactor,
            updatedAtUtc: DateTime.now().toUtc(),
          ),
        );
        await profileRepo.reset(pathId);
      }
      final savedProfile = profileRepo.loadSync(documentId);
      if (savedProfile != null && savedProfile.hasOverrides && mounted) {
        final savedZoom = savedProfile.pdfZoomFactor;
        if (savedZoom != null &&
            (savedZoom - _pdfVisualZoomFactor).abs() > 0.01) {
          setState(() => _pdfVisualZoomFactor = savedZoom);
          if (!_reflow &&
              _pdfController.isReady &&
              !(savedProfile.paperMode ?? _effectivePaperMode)) {
            unawaited(
              _applyPdfZoom(
                zoomFactorOverride: savedZoom,
                duration: Duration.zero,
              ),
            );
          }
        } else {
          setState(() {});
        }
      }
      await _loadHighlights(document, documentId);
      if (_hasStartedStudyForDoc &&
          mounted &&
          identical(document, _document) &&
          _studyTracker.snapshot.documentId != documentId) {
        final currentMode = _studyTracker.snapshot.mode;
        final currentGoal = _studyTracker.snapshot.focusGoalMinutes;
        unawaited(
          _studyTracker.start(
            documentId: documentId,
            mode: currentMode,
            focusGoalMinutes: currentGoal,
          ),
        );
      }
    } catch (_) {
      // Leave highlights unavailable if the document hash could not be read.
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _saveTimer?.cancel();
    _inspectTimer?.cancel();
    _hintDismissTimer?.cancel();
    _breakReminderTimer?.cancel();
    _pulseHighlightTimer?.cancel();
    _sessionController.dispose();
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    _rulerFraction.dispose();
    _speechSubscription?.cancel();
    _studySubscription?.cancel();
    unawaited(_focusDnd.restoreIfActive());
    unawaited(_studyTracker.finish());
    _pdfController.removeListener(_handleViewerPageChanged);
    _pdfImageBudget.dispose();
    _pageTexts.clear();
    _rawPageTexts.clear();
    _ocrCache.clear();
    _spokenMaps.clear();
    _adaptivePageCache.clear();
    _sharedPaginationCache.clear();
    _document?.dispose();
    _speechEngine.stop();
    super.dispose();
  }

  void _handleViewerPageChanged() {
    if (!mounted || _pageCount == 0) return;
    if (_pendingPdfPosition != null) return;
    final number = _pdfController.pageNumber;
    if (number == null || number < 1 || number > _pageCount) return;
    if (number == _page) return;
    _studyTracker.recordInteraction();

    setState(() {
      _page = number;
      if (!_advancing) _autoContinue = false;
      _ocrSelection = null;
      _ocrSelectionPage = 0;
      _ocrDragBaseRect = null;
      _ocrDragAccum = Offset.zero;
      _clearWordMeaningState();
    });
    _sessionController.sync(
      currentSourcePage: number,
      totalSourcePages: _pageCount,
    );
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
        _speech.activeChunk != next.activeChunk ||
        _speech.chunkIndex != next.chunkIndex ||
        _speech.activeWordStart != next.activeWordStart ||
        _speech.activeWordEnd != next.activeWordEnd ||
        _speech.rate != next.rate ||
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
    final spoken = await _ensureSpokenPage(next);
    _advancing = false;
    if (!mounted || !_autoContinue) return;

    if (spoken.isEmpty) {
      unawaited(_continueToNextPage());
      return;
    }
    final settings = ref.read(settingsControllerProvider);
    setState(() {
      _speechPage = next;
      _speechBaseOffset = 0;
    });
    await ref
        .read(speechEngineProvider)
        .speak(
          spoken.text,
          prefetch: settings.ttsPreload,
          title: widget.title,
          subtitle: '${context.strings['page']} ${toPersianDigits('$next')}',
          rate: settings.speechRate,
        );
  }

  Rect? _unionNormalizedRects(List<Rect> rects) {
    if (rects.isEmpty) return null;
    var union = rects.first;
    for (var i = 1; i < rects.length; i++) {
      union = union.expandToInclude(rects[i]);
    }
    return union;
  }

  void _flashAnchorHighlight(int pageNumber, List<Rect> rects) {
    if (!mounted || rects.isEmpty) return;
    _pulseHighlightTimer?.cancel();
    setState(() {
      _pulseHighlightPage = pageNumber;
      _pulseHighlightRects = rects;
    });
    _pulseHighlightTimer = Timer(const Duration(seconds: 4), () {
      if (!mounted) return;
      setState(() {
        _pulseHighlightPage = 0;
        _pulseHighlightRects = const [];
      });
    });
  }

  Future<List<Rect>> _resolveAnchorRectsOnPage(
    PdfDocument document,
    int pageNumber,
    String anchorText,
  ) async {
    if (pageNumber < 1 || pageNumber > document.pages.length) return const [];
    final cleaned = anchorText.replaceAll('…', '').trim();
    if (cleaned.isEmpty) return const [];
    try {
      final raw = await _loadRawPageText(document, _rawPageTexts, pageNumber);
      if (raw == null || raw.charRects.isEmpty || raw.fullText.isEmpty) {
        return const [];
      }
      var hits = findNormalizedMatches(raw.fullText, cleaned, maxMatches: 1);
      if (hits.isEmpty && cleaned.length > 40) {
        hits = findNormalizedMatches(
          raw.fullText,
          cleaned.substring(0, 40).trim(),
          maxMatches: 1,
        );
      }
      if (hits.isEmpty && cleaned.length > 18) {
        final words = cleaned.split(RegExp(r'\s+')).take(4).join(' ');
        if (words.isNotEmpty) {
          hits = findNormalizedMatches(raw.fullText, words, maxMatches: 1);
        }
      }
      if (hits.isEmpty) return const [];
      final pdfPage = document.pages[pageNumber - 1];
      final hit = hits.first;
      final end = hit.end.clamp(hit.start, raw.charRects.length);
      final lines = <Rect>[];
      Rect? current;
      for (var i = hit.start; i < end; i++) {
        final r = normalizePdfRect(raw.charRects[i], pdfPage);
        if (r.width <= 0 || r.height <= 0) continue;
        if (current == null) {
          current = r;
        } else if ((r.center.dy - current.center.dy).abs() <=
            math.max(r.height, current.height) * 0.7) {
          current = current.expandToInclude(r);
        } else {
          lines.add(current);
          current = r;
        }
      }
      if (current != null) lines.add(current);
      return lines;
    } catch (_) {
      return const [];
    }
  }

  Future<void> _jumpToPageAndFocusAnchor(
    int page, {
    List<Rect>? anchorRects,
    String? anchorText,
  }) async {
    await _jumpToPage(page);
    final document = _document;
    if (!mounted || document == null || _reflow || !_pdfController.isReady) {
      return;
    }
    var rects = anchorRects ?? const <Rect>[];
    if (rects.isEmpty && anchorText != null && anchorText.trim().isNotEmpty) {
      rects = await _resolveAnchorRectsOnPage(document, page, anchorText);
    }
    if (rects.isEmpty || !mounted || !_pdfController.isReady) return;
    final focusRect = _unionNormalizedRects(rects);
    final layouts = _pdfController.layout.pageLayouts;
    if (focusRect != null && page >= 1 && page <= layouts.length) {
      final pageRect = layouts[page - 1];
      final center = denormalizePdfRect(pageRect, focusRect).center;
      final zoom = _pdfController.currentZoom;
      if (zoom > 0) {
        await _pdfController.goToPosition(
          documentOffset: Offset(
            center.dx - _pdfController.viewSize.width / (2 * zoom),
            center.dy - _pdfController.viewSize.height / (2 * zoom),
          ),
        );
      }
    }
    _flashAnchorHighlight(page, rects);
  }

  Future<void> _jumpToPage(int page, {bool announce = true}) async {
    final target = page.clamp(1, _pageCount == 0 ? 1 : _pageCount);
    final navToken = _sessionController.beginNavigation();
    final settings = ref.read(settingsControllerProvider);
    final noAnim =
        settings.paperMode ||
        settings.reduceMotion ||
        (MediaQuery.maybeDisableAnimationsOf(context) ?? false);
    try {
      await _pdfController.goToPage(
        pageNumber: target,
        duration: noAnim ? Duration.zero : const Duration(milliseconds: 200),
      );
    } catch (_) {
      // The viewer may not be attached yet; the page text still loads below.
    }
    if (!mounted || !_sessionController.isCurrentNavigation(navToken)) return;
    _sessionController.completeNavigation(navToken);
    _sessionController.sync(
      currentSourcePage: target,
      totalSourcePages: _pageCount,
    );
    setState(() {
      _page = target;
      _ocrSelection = null;
      _ocrSelectionPage = 0;
      _ocrDragBaseRect = null;
      _ocrDragAccum = Offset.zero;
      _clearWordMeaningState();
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

  void _stepReaderPage(int delta) {
    if (_reflow) {
      _adaptiveViewKey.currentState?.stepVirtualPage(delta);
      return;
    }
    final target = _page + delta;
    if (target >= 1 && target <= _pageCount) {
      unawaited(_jumpToPage(target));
    }
  }

  Future<void> _stepFixedPdfViewport(double dyFraction) async {
    if (!_pdfController.isReady) return;
    final layout = _pdfController.layout;
    final index = _page - 1;
    if (index < 0 || index >= layout.pageLayouts.length) return;
    final pageRect = layout.pageLayouts[index];
    final zoom = _pdfController.currentZoom;
    final viewH = _pdfController.viewSize.height;
    if (zoom <= 0 || viewH <= 0) return;
    final stepDocY = (viewH * 0.72 / zoom) * dyFraction;
    final currentCenter = _pdfController.centerPosition;
    final halfViewH = (viewH / 2) / zoom;
    final minY = (pageRect.top + halfViewH).clamp(
      pageRect.top,
      pageRect.bottom,
    );
    final maxY = (pageRect.bottom - halfViewH).clamp(
      pageRect.top,
      pageRect.bottom,
    );
    final nextY = (currentCenter.dy + stepDocY).clamp(minY, maxY).toDouble();
    final matrix = _pdfController.calcMatrixFor(
      Offset(currentCenter.dx, nextY),
      zoom: zoom,
    );
    await _pdfController.goTo(matrix, duration: Duration.zero);
  }

  Future<void> _fitPdfPageToViewport({
    Duration duration = Duration.zero,
  }) async {
    if (!mounted || _reflow || !_pdfController.isReady) return;
    final layout = _pdfController.layout;
    final layouts = layout.pageLayouts;
    if (_page < 1 || _page > layouts.length) return;
    final pageRect = layouts[_page - 1];
    final viewSize = _pdfController.viewSize;
    if (viewSize.width <= 0 ||
        viewSize.height <= 0 ||
        pageRect.width <= 0 ||
        pageRect.height <= 0) {
      return;
    }
    final margin = layout.margin;
    final fitZoom = math
        .min(
          viewSize.width / (pageRect.width + margin * 2),
          viewSize.height / (pageRect.height + margin * 2),
        )
        .clamp(_pdfController.minScale, _pdfController.maxScale)
        .toDouble();
    final matrix = _pdfController.calcMatrixFor(pageRect.center, zoom: fitZoom);
    await _pdfController.goTo(matrix, duration: duration);
  }

  Future<void> _togglePaperMode() async {
    final docId = _documentId ?? sha256Hex(widget.path);
    final bookRepo = ref.read(bookProfileRepositoryProvider);
    final bookProfile = bookRepo.loadSync(docId);
    final globalSettings = ref.read(settingsControllerProvider);
    final before = bookProfile?.paperMode ?? globalSettings.paperMode;
    final after = !before;
    if (bookProfile?.paperMode != null) {
      await bookRepo.save(
        bookProfile!.copyWith(
          paperMode: after,
          updatedAtUtc: DateTime.now().toUtc(),
        ),
      );
    } else {
      await ref.read(settingsControllerProvider.notifier).setPaperMode(after);
    }
    if (!mounted) return;
    setState(() {
      _paperFreeZoom = false;
      _pdfVisualZoomFactor = 1.0;
    });
    _sessionController.sync(isPaperMode: after, paperFreeZoom: false);
    final message = context.strings[after ? 'paper_mode_on' : 'paper_mode_off'];
    if (!after ||
        !ref
            .read(settingsControllerProvider)
            .suppressNonessentialInterruptions) {
      _showMessage(message);
    }
    unawaited(
      SemanticsService.sendAnnouncement(
        View.of(context),
        message,
        Directionality.of(context),
      ),
    );
    if (!_reflow) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _reflow || !_pdfController.isReady) return;
        if (after) {
          unawaited(_fitPdfPageToViewport(duration: Duration.zero));
        } else {
          unawaited(
            _applyPdfZoom(
              zoomFactorOverride: 1.0,
              jumpToPage: _page,
              duration: Duration.zero,
            ),
          );
        }
      });
    }
  }

  Future<String> _ensurePageText(int page) async {
    final cached = _pageTexts.remove(page);
    if (cached != null) {
      _pageTexts[page] = cached;
      return cached;
    }
    final document = _document;
    if (document == null || page < 1 || page > _pageCount) return '';

    if (_extracting.contains(page)) {
      // Wait for the in-flight extraction.
      while (_extracting.contains(page)) {
        await Future<void>.delayed(const Duration(milliseconds: 80));
      }
      return _pageTexts[page] ?? '';
    }

    final task = TimelineTask()..start('Dastresa.extractPageText');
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
      if (text.trim().isNotEmpty) {
        unawaited(
          ref
              .read(searchIndexRepositoryProvider)
              .upsertPage(
                documentId: _documentId ?? sha256Hex(widget.path),
                sourcePage: page,
                text: text,
                source: 'text',
              ),
        );
      }
      setState(() {
        _pageTexts.remove(page);
        _pageTexts[page] = text;
        _extracting.remove(page);
        while (_pageTexts.length > 8) {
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
    } finally {
      task.finish();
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

  void _cacheAdaptivePage(int pageNumber, AdaptivePageData data) {
    _adaptivePageCache.remove(pageNumber);
    _adaptivePageCache[pageNumber] = data;
    while (_adaptivePageCache.length > _maxAdaptivePageCache) {
      _adaptivePageCache.remove(_adaptivePageCache.keys.first);
    }
  }

  /// Loads one source page in adaptive reading order, reusing the bounded
  /// per-document cache shared with TTS. Used as the reflow view's page loader.
  Future<AdaptivePageData> _loadAdaptivePage(
    int pageNumber,
    bool Function() isCancelled,
  ) async {
    final document = _document;
    if (document == null || pageNumber < 1 || pageNumber > _pageCount) {
      throw const AdaptiveExtractionCancelled();
    }
    final cached = _adaptivePageCache.remove(pageNumber);
    if (cached != null) {
      _adaptivePageCache[pageNumber] = cached;
      return cached;
    }
    final data = await _adaptiveExtractor.extractPage(
      document,
      pageNumber,
      isCancelled: isCancelled,
    );
    if (isCancelled() || !identical(document, _document)) {
      throw const AdaptiveExtractionCancelled();
    }
    _cacheAdaptivePage(pageNumber, data);
    return data;
  }

  Future<PdfSpokenPageMap> _ensureSpokenPage(int page) async {
    final cached = _spokenMaps.remove(page);
    if (cached != null && !cached.isEmpty) {
      _spokenMaps[page] = cached;
      return cached;
    }
    final document = _document;
    if (document == null || page < 1 || page > _pageCount) {
      return PdfSpokenPageMap(
        pageNumber: page,
        text: '',
        source: AdaptivePageSource.fallback,
        lineSpans: const [],
      );
    }

    PdfSpokenPageMap? built;
    // Reflow pages already extracted (with OCR when needed) are reused so TTS
    // reads exactly the same content model and reading order.
    final cachedPage = _adaptivePageCache.remove(page);
    if (cachedPage != null) {
      _adaptivePageCache[page] = cachedPage;
      if (cachedPage.hasText) {
        built = buildSpokenPageFromAdaptive(cachedPage);
      }
    }
    if (built == null || built.isEmpty) {
      try {
        final data = await _speechExtractor.extractPage(
          document,
          page,
          isCancelled: () => !mounted || !identical(document, _document),
        );
        if (data.hasText) {
          built = buildSpokenPageFromAdaptive(data);
          if (mounted && identical(document, _document)) {
            _cacheAdaptivePage(page, data);
          }
        }
      } catch (_) {}
    }

    if ((built == null || built.isEmpty) && mounted) {
      final ocr = _ocrCache[page] ?? await _ensurePageOcr(page);
      if (ocr != null && ocr.words.isNotEmpty) {
        built = buildSpokenPageFromOcr(page, ocr);
      }
    }

    if (built == null || built.isEmpty) {
      final fallbackText = normalizeForSpeech(await _ensurePageText(page));
      built = PdfSpokenPageMap(
        pageNumber: page,
        text: fallbackText,
        source: AdaptivePageSource.text,
        lineSpans: const [],
      );
    }

    if (mounted && identical(document, _document)) {
      if (!built.isEmpty && !_pageTexts.containsKey(page)) {
        _pageTexts[page] = built.text;
        while (_pageTexts.length > 8) {
          _pageTexts.remove(_pageTexts.keys.first);
        }
      }
      _spokenMaps.remove(page);
      _spokenMaps[page] = built;
      while (_spokenMaps.length > 6) {
        _spokenMaps.remove(_spokenMaps.keys.first);
      }
    }
    return built;
  }

  Future<void> _speakFromReflowAnchor(AdaptiveAnchor anchor) async {
    if (!AppConfig.ttsEnabledInBeta) {
      _showMessage(context.strings['tts_beta_disabled']);
      return;
    }
    final page = anchor.sourcePage;
    AdaptivePageData? pageData = _adaptivePageCache[page];
    if (pageData == null) {
      try {
        pageData = await _loadAdaptivePage(page, () => !mounted);
      } catch (_) {
        pageData = null;
      }
    }
    if (!mounted) return;
    if (pageData == null || pageData.sourceText.trim().isEmpty) {
      await _toggleSpeech();
      return;
    }
    final source = pageData.sourceText;
    var offset = anchor.sourceStart.clamp(0, source.length);
    while (offset < source.length && source[offset].trim().isEmpty) {
      offset++;
    }
    final slice = source.substring(offset).trim();
    if (slice.isEmpty) {
      _showMessage(context.strings['reader_no_text']);
      return;
    }
    final settings = ref.read(settingsControllerProvider);
    _autoContinue = settings.paperMode ? false : settings.autoAdvancePages;
    setState(() {
      _speechPage = page;
      _speechBaseOffset = offset;
    });
    await ref
        .read(speechEngineProvider)
        .speak(
          slice,
          prefetch: settings.ttsPreload,
          title: widget.title,
          subtitle: '${context.strings['page']} ${toPersianDigits('$page')}',
          rate: settings.speechRate,
        );
  }

  Future<void> _toggleSpeech() async {
    if (!AppConfig.ttsEnabledInBeta) {
      _showMessage(context.strings['tts_beta_disabled']);
      return;
    }
    final engine = ref.read(speechEngineProvider);
    if (_speech.isBusy) {
      _autoContinue = false;
      await engine.stop();
      return;
    }

    if (_reflow && _activeReflowAnchor != null) {
      await _speakFromReflowAnchor(_activeReflowAnchor!);
      return;
    }

    final spoken = await _ensureSpokenPage(_page);
    if (!mounted) return;
    if (spoken.isEmpty) {
      _showMessage(context.strings['reader_no_text']);
      return;
    }

    final settings = ref.read(settingsControllerProvider);
    _autoContinue = settings.paperMode ? false : settings.autoAdvancePages;
    setState(() {
      _speechPage = _page;
      _speechBaseOffset = 0;
    });
    unawaited(
      engine.speak(
        spoken.text,
        prefetch: settings.ttsPreload,
        title: widget.title,
        subtitle: '${context.strings['page']} ${toPersianDigits('$_page')}',
        rate: settings.speechRate,
      ),
    );
  }

  Future<void> _cycleSpeechRate() async {
    const speeds = [0.75, 1.0, 1.25, 1.5];
    final current = ref.read(settingsControllerProvider).speechRate;
    var next = speeds.first;
    for (var i = 0; i < speeds.length; i++) {
      if ((current - speeds[i]).abs() < 0.06) {
        next = speeds[(i + 1) % speeds.length];
        break;
      }
    }
    await ref.read(settingsControllerProvider.notifier).setSpeechRate(next);
    await ref.read(speechEngineProvider).setRate(next);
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
      _studyTracker.recordInteraction();
      ref
          .read(settingsControllerProvider.notifier)
          .rememberDocument(
            path: widget.path,
            title: PdfFileGuard.sanitizeDisplayTitle(widget.title),
            page: _page,
          );
      if (_pageCount > 0) {
        final progressRepo = ref.read(readingProgressRepositoryProvider);
        final stableId = _documentId ?? sha256Hex(widget.path);
        final existing =
            progressRepo.findByIdSync(stableId) ??
            progressRepo.findByPathSync(widget.path);
        final base =
            existing ??
            ReadingProgress(
              documentId: stableId,
              lastPath: widget.path,
              updatedAtUtc: DateTime.now().toUtc(),
            );
        final next =
            (base.documentId == stableId
                    ? base
                    : ReadingProgress(
                        documentId: stableId,
                        lastPath: widget.path,
                        lastSourcePage: base.lastSourcePage,
                        sourcePageCount: base.sourcePageCount,
                        normalizedViewportOffset: base.normalizedViewportOffset,
                        sourceBlockId: base.sourceBlockId,
                        sourceCharOffset: base.sourceCharOffset,
                        furthestSourcePage: base.furthestSourcePage,
                        viewedRanges: base.viewedRanges,
                        status: base.status,
                        updatedAtUtc: base.updatedAtUtc,
                        completedAtUtc: base.completedAtUtc,
                      ))
                .recordSettledPage(
                  sourcePage: _page,
                  pageCount: _pageCount,
                  path: widget.path,
                  blockId: _activeReflowAnchor?.blockId,
                  charOffset: _activeReflowAnchor?.blockOffset,
                  nowUtc: DateTime.now().toUtc(),
                );
        unawaited(progressRepo.save(next));
      }
    }

    if (immediate) {
      save();
    } else {
      _saveTimer = Timer(const Duration(milliseconds: 800), save);
    }
  }

  void _showMessage(String message, {bool essential = false}) {
    if (!mounted) return;
    if (!essential &&
        _studySnapshot.isFocusActive &&
        !_studySnapshot.isPaused) {
      return;
    }
    if (!essential &&
        _studySnapshot.isFocusActive &&
        !_studySnapshot.isPaused) {
      return;
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _showToc() async {
    final document = _document;
    if (document == null) return;
    List<PdfOutlineNode> outline;
    try {
      outline = await document.loadOutline();
    } catch (_) {
      outline = const [];
    }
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
    var quotes = (await RegionQuoteStore.load(widget.path)).reversed
        .toList(growable: false);
    if (!mounted) return;
    final fa = ref.read(settingsControllerProvider).language == AppLanguage.fa;
    String action = 'jump';
    final selected = await showModalBottomSheet<RegionQuote>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setSheetState) => SafeArea(
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: quotes.isEmpty ? 2 : quotes.length + 1,
            itemBuilder: (context, index) {
              if (index == 0) {
                return ListTile(
                  title: Text(fa ? 'نقل‌قول‌های ذخیره‌شده' : 'Saved quotes'),
                );
              }
              if (quotes.isEmpty) {
                return ListTile(
                  title: Text(
                    fa ? 'نقل‌قولی ذخیره نشده است' : 'No saved quotes',
                  ),
                );
              }
              final quote = quotes[index - 1];
              return ListTile(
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
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: fa
                          ? 'ساخت و اشتراک تصویر'
                          : 'Create and share image',
                      icon: const Icon(Icons.share_rounded),
                      onPressed: () {
                        action = 'share';
                        Navigator.pop(ctx, quote);
                      },
                    ),
                    IconButton(
                      tooltip: fa ? 'حذف نقل‌قول' : 'Delete quote',
                      icon: const Icon(Icons.delete_outline_rounded),
                      onPressed: () async {
                        await RegionQuoteStore.deleteMatch(
                          path: widget.path,
                          page: quote.page,
                          text: quote.text,
                        );
                        setSheetState(() {
                          quotes = quotes
                              .where((q) => q != quote)
                              .toList(growable: false);
                        });
                      },
                    ),
                  ],
                ),
                onTap: () {
                  action = 'jump';
                  Navigator.pop(ctx, quote);
                },
              );
            },
          ),
        ),
      ),
    );
    if (selected != null && mounted) {
      if (action == 'share') {
        await showHighlightCardSheet(
          context: context,
          initialText: selected.text,
          documentTitle: widget.title,
          pageNumber: selected.page,
        );
      } else {
        await _jumpToPageAndFocusAnchor(
          selected.page,
          anchorRects: [selected.rect],
          anchorText: selected.text,
        );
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
      case _ReaderMenuAction.bookmark:
        await _togglePdfPageBookmark();
        return;
      case _ReaderMenuAction.annotations:
        await _openPdfAnnotationsSheet();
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
      case _ReaderMenuAction.paperMode:
        await _togglePaperMode();
        return;
      case _ReaderMenuAction.ruler:
        final docId = _documentId ?? sha256Hex(widget.path);
        final bookRepo = ref.read(bookProfileRepositoryProvider);
        final bookProfile = bookRepo.loadSync(docId);
        final globalSettings = ref.read(settingsControllerProvider);
        final currentEffective =
            bookProfile?.showReadingRuler ?? globalSettings.showReadingRuler;
        final nextRuler = !currentEffective;
        if (bookProfile?.showReadingRuler != null) {
          await bookRepo.save(
            bookProfile!.copyWith(
              showReadingRuler: nextRuler,
              updatedAtUtc: DateTime.now().toUtc(),
            ),
          );
        } else {
          await controller.patch(
            (s) => s.copyWith(showReadingRuler: nextRuler),
            recordUndo: true,
          );
        }
        if (mounted) {
          final fa = globalSettings.language == AppLanguage.fa;
          _showMessage(
            nextRuler
                ? (fa
                      ? 'خط‌کش مطالعه روشن شد؛ با دستگیره یا فلش‌ها جابه‌جا کنید.'
                      : 'Reading ruler on. Drag the handle or use arrows.')
                : (fa ? 'خط‌کش مطالعه خاموش شد.' : 'Reading ruler turned off.'),
          );
        }
        return;
      case _ReaderMenuAction.invert:
        final effectiveInvert = _effectiveReaderSettings();
        final nextInvert = !effectiveInvert.invertPdf;
        if (nextInvert && effectiveInvert.preserveOriginalImagesInPdf) {
          await controller.setPreserveOriginalImagesInPdf(false);
        }
        if (_activeBookProfile != null) {
          await _saveBookOverride((p) => p.copyWith(invertPdf: nextInvert));
        } else {
          await controller.patch(
            (s) => s.copyWith(
              invertPdf: nextInvert,
              preserveOriginalImagesInPdf: nextInvert
                  ? false
                  : s.preserveOriginalImagesInPdf,
              profileId: 'custom',
            ),
            recordUndo: true,
          );
        }
        return;
      case _ReaderMenuAction.contrast:
        final effectiveContrast = _effectiveReaderSettings();
        final fa = effectiveContrast.language == AppLanguage.fa;
        final nextContrast = !effectiveContrast.highContrastPdf;
        final wasBlockingImages =
            nextContrast && effectiveContrast.preserveOriginalImagesInPdf;
        if (wasBlockingImages) {
          await controller.setPreserveOriginalImagesInPdf(false);
        }
        final nextTheme = nextContrast
            ? ReaderThemeId.pureHigh
            : (effectiveContrast.themeId == ReaderThemeId.pureHigh ||
                      effectiveContrast.themeId == ReaderThemeId.highContrast
                  ? ReaderThemeId.paper
                  : effectiveContrast.themeId);
        if (_activeBookProfile != null) {
          await _saveBookOverride(
            (p) => p.copyWith(
              highContrastPdf: nextContrast,
              invertPdf: nextContrast,
              themeId: nextTheme,
            ),
          );
        } else {
          await controller.patch(
            (s) => s.copyWith(
              highContrastPdf: nextContrast,
              invertPdf: nextContrast,
              themeId: nextTheme,
              preserveOriginalImagesInPdf: nextContrast
                  ? false
                  : s.preserveOriginalImagesInPdf,
              profileId: 'custom',
            ),
            recordUndo: true,
          );
        }
        if (mounted) {
          _showMessage(
            nextContrast
                ? (wasBlockingImages
                      ? (fa
                            ? 'کنتراست بالا فعال شد (فیلتر رنگ تصاویر هم روشن شد).'
                            : 'High contrast on (image color filter enabled).')
                      : (fa ? 'کنتراست بالا فعال شد.' : 'High contrast on.'))
                : (fa ? 'کنتراست بالا خاموش شد.' : 'High contrast off.'),
          );
        }
        return;
      case _ReaderMenuAction.fitWidth:
        await _applyPdfFitWidth();
        return;
      case _ReaderMenuAction.resetView:
        await _resetPdfToNormalView();
        return;
      case _ReaderMenuAction.summarize:
        await _showSummary(rest: false);
        return;
      case _ReaderMenuAction.summarizeRest:
        await _showSummary(rest: true);
        return;
      case _ReaderMenuAction.focusSession:
        final fa =
            ref.read(settingsControllerProvider).language == AppLanguage.fa;
        final docId = _activeDocId;
        if (_studySnapshot.isFocusActive) {
          await _studyTracker.endFocus(continueRegular: true);
          await _syncFocusDnd(false);
          if (mounted) {
            _showMessage(
              fa
                  ? 'جلسه تمرکز پایان یافت و اعلان‌ها به حالت قبل برگشت.'
                  : 'Focus session ended and notifications restored.',
              essential: true,
            );
          }
        } else {
          final trackingEnabled = ref
              .read(studyAnalyticsRepositoryProvider)
              .loadSettingsSync()
              .trackingEnabled;
          if (!trackingEnabled) {
            if (mounted) {
              _showMessage(
                fa
                    ? 'ثبت زمان مطالعه غیرفعال است؛ از بخش آمار مطالعه آن را فعال کنید.'
                    : 'Study tracking is paused. Enable it in Study Analytics first.',
                essential: true,
              );
            }
            return;
          }
          await _startFocusSessionWithDnd(docId, fa);
        }
        return;
      case _ReaderMenuAction.bookProfile:
        await _openBookProfileDialog();
        return;
      case _ReaderMenuAction.focusMode:
        _setChromeVisible(false);
        return;
    }
  }

  void _syncBreakTimer(int minutes) {
    if (_breakReminderMinutesScheduled == minutes) return;
    _breakReminderTimer?.cancel();
    _breakReminderMinutesScheduled = minutes;
    if (minutes <= 0) {
      if (_showBreakBanner && mounted) {
        setState(() => _showBreakBanner = false);
      }
      return;
    }
    _breakReminderTimer = Timer(Duration(minutes: minutes), () {
      if (!mounted) return;
      setState(() => _showBreakBanner = true);
    });
  }

  Future<void> _openPresetsFromReader() async {
    if (!mounted) return;
    final settings = _effectiveReaderSettings();
    final global = ref.read(settingsControllerProvider);
    final controller = ref.read(settingsControllerProvider.notifier);
    final hasBookProfile = _activeBookProfile != null;
    await showPresetSelectorSheet(
      context: context,
      initialSettings: settings,
      strings: context.strings,
      canUndo: !hasBookProfile && controller.canUndo,
      onApply: (primaryId, combinedIds, previewSettings) async {
        if (hasBookProfile) {
          final sparse = BookReadingProfile.fromDiff(
            documentId: _activeDocId,
            baseline: global,
            effective: previewSettings,
            pdfZoomFactor: _pdfVisualZoomFactor,
            updatedAtUtc: DateTime.now().toUtc(),
          );
          await ref.read(bookProfileRepositoryProvider).save(sparse);
        } else {
          await controller.update(
            previewSettings.copyWith(
              profileId: primaryId,
              combinedProfileIds: combinedIds,
            ),
            recordUndo: true,
          );
        }
        if (previewSettings.focusMode && mounted && _chromeVisible) {
          _setChromeVisible(false);
        }
      },
      onUndo: controller.undoLastChange,
      onReset: hasBookProfile
          ? () async {
              await ref.read(bookProfileRepositoryProvider).reset(_activeDocId);
              if (mounted) setState(() => _pdfVisualZoomFactor = 1.0);
            }
          : controller.resetReadingSettings,
    );
  }

  Future<void> _openBookProfileDialog() async {
    final global = ref.read(settingsControllerProvider);
    final fa = global.language == AppLanguage.fa;
    final repo = ref.read(bookProfileRepositoryProvider);
    final docId = _activeDocId;
    final current = repo.loadSync(docId);
    final effective = _effectiveReaderSettings();
    final diffProfile = BookReadingProfile.fromDiff(
      documentId: docId,
      baseline: global,
      effective: effective,
      pdfZoomFactor: _pdfVisualZoomFactor,
      updatedAtUtc: DateTime.now().toUtc(),
    );
    final hasCustomDiff = diffProfile.hasOverrides;
    final hasStoredProfile =
        current != null && current.hasMeaningfulDiffFrom(global);
    final strings = context.strings;

    final themeLabel = switch (effective.themeId) {
      ReaderThemeId.light => strings['theme_light'],
      ReaderThemeId.paper => strings['theme_paper'],
      ReaderThemeId.sepia => strings['theme_sepia'],
      ReaderThemeId.cool => strings['theme_cool'],
      ReaderThemeId.warmGray => strings['theme_warm_gray'],
      ReaderThemeId.dark => strings['theme_dark'],
      ReaderThemeId.amberDark => strings['theme_amber_dark'],
      ReaderThemeId.highContrast => strings['theme_high_contrast'],
      ReaderThemeId.pureHigh => strings['theme_pure_high'],
    };
    final fontPx = (effective.fontScale * 18).round();
    final zoomPct = (_pdfVisualZoomFactor * 100).round();
    final summaryItems = <String>[
      if (diffProfile.themeId != null)
        fa ? 'تم: $themeLabel' : 'Theme: $themeLabel',
      if (diffProfile.fontScale != null)
        fa ? 'اندازه متن: ${toPersianDigits('$fontPx')}' : 'Text size: $fontPx',
      if (diffProfile.lineHeight != null)
        fa
            ? 'فاصله خطوط: ${toPersianDigits(effective.lineHeight.toStringAsFixed(1))}'
            : 'Line height: ${effective.lineHeight.toStringAsFixed(1)}',
      if (diffProfile.readerMargin != null)
        fa
            ? 'حاشیه: ${toPersianDigits('${effective.readerMargin.round()}')}'
            : 'Margin: ${effective.readerMargin.round()}',
      if (diffProfile.readerWidthFactor != null)
        fa
            ? 'عرض متن: ${toPersianDigits('${(effective.readerWidthFactor * 100).round()}')}٪'
            : 'Width: ${(effective.readerWidthFactor * 100).round()}%',
      if (diffProfile.readerFontFamily != null)
        fa
            ? 'فونت: ${effective.readerFontFamily}'
            : 'Font: ${effective.readerFontFamily}',
      if (diffProfile.pdfZoomFactor != null)
        fa ? 'بزرگ‌نمایی: ${toPersianDigits('$zoomPct')}٪' : 'Zoom: $zoomPct%',
      if (diffProfile.pdfBrightness != null)
        fa
            ? 'روشنایی: ${toPersianDigits('${(effective.pdfBrightness * 100).round()}')}٪'
            : 'Brightness: ${(effective.pdfBrightness * 100).round()}%',
      if (diffProfile.pdfContrast != null)
        fa
            ? 'کنتراست صفحه: ${toPersianDigits('${(effective.pdfContrast * 100).round()}')}٪'
            : 'Page contrast: ${(effective.pdfContrast * 100).round()}%',
      if (diffProfile.paperMode != null)
        fa
            ? (effective.paperMode
                  ? 'مطالعه کاغذی: روشن'
                  : 'مطالعه کاغذی: خاموش')
            : (effective.paperMode ? 'Paper mode: On' : 'Paper mode: Off'),
      if (diffProfile.showReadingRuler != null)
        fa
            ? (effective.showReadingRuler
                  ? 'خط‌کش مطالعه: روشن'
                  : 'خط‌کش مطالعه: خاموش')
            : (effective.showReadingRuler ? 'Ruler: On' : 'Ruler: Off'),
      if (diffProfile.highContrastPdf != null)
        fa
            ? (effective.highContrastPdf
                  ? 'کنتراست بالا: روشن'
                  : 'کنتراست بالا: خاموش')
            : (effective.highContrastPdf
                  ? 'High contrast: On'
                  : 'High contrast: Off'),
      if (diffProfile.invertPdf != null)
        fa
            ? (effective.invertPdf ? 'معکوس رنگ: روشن' : 'معکوس رنگ: خاموش')
            : (effective.invertPdf
                  ? 'Invert colors: On'
                  : 'Invert colors: Off'),
    ];

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        final scheme = Theme.of(dialogContext).colorScheme;
        return AlertDialog(
          title: Text(fa ? 'تنظیمات این کتاب' : 'Book reading profile'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                !hasCustomDiff
                    ? (fa
                          ? 'هنوز تغییری فراتر از حالت معمول (تنظیمات پیش‌فرض) برای این کتاب انجام نشده است. فقط زمانی که حداقل یک مورد مثل اندازه متن، تم، کنتراست، روشنایی، خط‌کش، مطالعه کاغذی یا بزرگ‌نمایی را شخصی‌سازی کنید، پروفایل اختصاصی برای این کتاب فعال می‌شود.'
                          : 'No customizations beyond normal defaults yet. Customize at least one setting (size, theme, contrast, brightness, ruler, paper mode, or zoom) before saving a per-book profile.')
                    : hasStoredProfile
                    ? (fa
                          ? 'پروفایل اختصاصی فقط برای تنظیمات شخصی‌سازی‌شدهٔ زیر فعال است؛ سایر گزینه‌ها از پیش‌فرض کلی پیروی می‌کنند.'
                          : 'Only the customized overrides below are saved for this book; all other settings follow global defaults.')
                    : (fa
                          ? 'این تغییرهای شخصی‌سازی‌شده فقط برای همین کتاب ذخیره می‌شوند و سایر گزینه‌ها همچنان از پیش‌فرض پیروی می‌کنند.'
                          : 'Only these customized overrides will be saved for this book; unchanged options stay synced with defaults.'),
                style: TextStyle(
                  fontFamily: 'Vazirmatn',
                  fontSize: 14,
                  height: 1.6,
                  color: scheme.onSurface,
                ),
              ),
              if (summaryItems.isNotEmpty) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final label in summaryItems)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.primaryContainer,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          label,
                          style: TextStyle(
                            fontFamily: 'Vazirmatn',
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: scheme.onPrimaryContainer,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
          actions: [
            if (current != null && current.hasOverrides)
              TextButton(
                onPressed: () async {
                  await repo.reset(docId);
                  if (dialogContext.mounted) Navigator.pop(dialogContext);
                  if (mounted) {
                    setState(() => _pdfVisualZoomFactor = 1.0);
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (!mounted || _reflow) return;
                      if (_effectivePaperMode) {
                        unawaited(
                          _fitPdfPageToViewport(duration: Duration.zero),
                        );
                      } else {
                        unawaited(_applyPdfZoom(zoomFactorOverride: 1.0));
                      }
                    });
                    _showMessage(
                      fa
                          ? 'تنظیمات این کتاب به پیش‌فرض برگشت.'
                          : 'Book profile reset to defaults.',
                    );
                  }
                },
                child: Text(fa ? 'بازگشت به پیش‌فرض' : 'Reset to default'),
              ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(fa ? 'بستن' : 'Close'),
            ),
            FilledButton(
              onPressed: !hasCustomDiff
                  ? null
                  : () async {
                      await repo.save(diffProfile);
                      if (dialogContext.mounted) Navigator.pop(dialogContext);
                      if (mounted) {
                        setState(() {});
                        _showMessage(
                          fa
                              ? (hasStoredProfile
                                    ? 'تنظیمات اختصاصی این کتاب به‌روزرسانی شد.'
                                    : 'فقط تغییرهای شخصی‌سازی‌شده برای این کتاب ذخیره شد.')
                              : (hasStoredProfile
                                    ? 'Updated this book profile.'
                                    : 'Saved customized overrides for this book.'),
                        );
                      }
                    },
              child: Text(
                fa
                    ? (hasStoredProfile
                          ? 'به‌روزرسانی پروفایل'
                          : 'فقط این کتاب')
                    : (hasStoredProfile
                          ? 'Update profile'
                          : 'Save for this book'),
              ),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final rawSettings = ref.watch(settingsControllerProvider);
    ref.watch(bookProfileRevisionProvider);
    final activeDocId = _documentId ?? sha256Hex(widget.path);
    final bookProfile = ref
        .watch(bookProfileRepositoryProvider)
        .loadSync(activeDocId);
    final settingsWithBookOverrides =
        (bookProfile != null && bookProfile.hasMeaningfulDiffFrom(rawSettings))
        ? bookProfile.applyTo(rawSettings)
        : rawSettings;
    final resolved = AccessibilityResolver.resolve(
      settingsWithBookOverrides,
      system: SystemAccessibilitySnapshot.maybeOf(context),
    );
    final settings = resolved.effectiveSettings;
    if (_sessionController.isPaperMode != settings.paperMode) {
      final effectivePaperMode = settings.paperMode;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _sessionController.sync(
          isPaperMode: effectivePaperMode,
          paperFreeZoom: effectivePaperMode ? _paperFreeZoom : false,
        );
        if (!effectivePaperMode && _paperFreeZoom) {
          setState(() => _paperFreeZoom = false);
        }
      });
    }
    _syncBreakTimer(settings.studyBreakMinutes);
    final palette = ReaderPalette.of(settings.themeId);
    final fa = settings.language == AppLanguage.fa;
    final reduceMotion =
        settings.paperMode ||
        resolved.reduceMotion ||
        MediaQuery.disableAnimationsOf(context);
    final isRtl = Directionality.of(context) == TextDirection.rtl;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (_focusText != null) {
            _clearFocusCard();
          } else if (!_chromeVisible) {
            _setChromeVisible(true);
          }
        },
        const SingleActivator(LogicalKeyboardKey.pageDown): () {
          _stepReaderPage(1);
        },
        const SingleActivator(LogicalKeyboardKey.pageUp): () {
          _stepReaderPage(-1);
        },
        const SingleActivator(LogicalKeyboardKey.arrowRight): () {
          _stepReaderPage(isRtl ? -1 : 1);
        },
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () {
          _stepReaderPage(isRtl ? 1 : -1);
        },
        const SingleActivator(LogicalKeyboardKey.equal): () {
          if (_reflow) {
            ref
                .read(settingsControllerProvider.notifier)
                .setReaderTypography(
                  fontScale: (settings.fontScale + 0.12).clamp(0.65, 3.0),
                );
          } else {
            unawaited(_stepPdfVisualZoom(0.2));
          }
        },
        const SingleActivator(LogicalKeyboardKey.minus): () {
          if (_reflow) {
            ref
                .read(settingsControllerProvider.notifier)
                .setReaderTypography(
                  fontScale: (settings.fontScale - 0.12).clamp(0.65, 3.0),
                );
          } else {
            unawaited(_stepPdfVisualZoom(-0.2));
          }
        },
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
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
                      key: const ValueKey('reader_paper_mode_toggle'),
                      onPressed: _loading
                          ? null
                          : () => unawaited(_togglePaperMode()),
                      tooltip: strings['paper_mode'],
                      style: settings.paperMode
                          ? IconButton.styleFrom(
                              backgroundColor: palette.accent.withValues(
                                alpha: 0.2,
                              ),
                              foregroundColor: palette.accent,
                            )
                          : null,
                      icon: Icon(
                        settings.paperMode
                            ? Icons.menu_book_rounded
                            : Icons.menu_book_outlined,
                        size: 26,
                      ),
                    ),
                    if (!_reflow)
                      IconButton(
                        key: const ValueKey('pdf_settings_button'),
                        onPressed: _loading ? null : _openPdfSettingsSheet,
                        tooltip: strings['adaptive_settings'],
                        icon: const Icon(Icons.tune_rounded, size: 26),
                      ),
                    IconButton(
                      onPressed: _loading
                          ? null
                          : () {
                              _setReaderReflow(!_reflow);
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
                      tooltip: !AppConfig.ttsEnabledInBeta
                          ? strings['tts_beta_disabled']
                          : _speech.isBusy
                          ? strings['reader_tts_stop']
                          : strings['reader_tts_play'],
                      icon: Icon(
                        !AppConfig.ttsEnabledInBeta
                            ? Icons.voice_over_off_outlined
                            : _speech.isBusy
                            ? Icons.stop_circle_outlined
                            : Icons.record_voice_over_rounded,
                        size: 27,
                      ),
                    ),
                    PopupMenuButton<_ReaderMenuAction>(
                      tooltip: strings['reader_menu'],
                      icon: const Icon(Icons.more_vert_rounded),
                      position: PopupMenuPosition.under,
                      onSelected: _handleMenu,
                      itemBuilder: (context) {
                        final scheme = Theme.of(context).colorScheme;
                        PopupMenuItem<_ReaderMenuAction> item(
                          _ReaderMenuAction value,
                          IconData icon,
                          String label, {
                          bool selected = false,
                        }) => PopupMenuItem(
                          value: value,
                          height: 42,
                          child: Row(
                            children: [
                              Icon(
                                icon,
                                size: 20,
                                color: selected
                                    ? scheme.primary
                                    : scheme.onSurfaceVariant,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontWeight: selected
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: selected ? scheme.primary : null,
                                  ),
                                ),
                              ),
                              if (selected)
                                Icon(
                                  Icons.check_rounded,
                                  size: 18,
                                  color: scheme.primary,
                                ),
                            ],
                          ),
                        );

                        return [
                          item(
                            _ReaderMenuAction.toc,
                            Icons.toc_rounded,
                            fa ? 'فهرست مطالب' : 'Contents',
                          ),
                          item(
                            _ReaderMenuAction.jump,
                            Icons.pin_outlined,
                            fa ? 'پرش به صفحه' : 'Go to page',
                          ),
                          item(
                            _ReaderMenuAction.bookmark,
                            Icons.bookmark_add_outlined,
                            fa ? 'نشان‌گذاری صفحه' : 'Bookmark page',
                          ),
                          item(
                            _ReaderMenuAction.annotations,
                            Icons.bookmarks_outlined,
                            fa ? 'نشان‌ها و یادداشت‌ها' : 'Notes & bookmarks',
                          ),
                          if (_pageKinds[_page] != PageTextKind.text)
                            item(
                              _ReaderMenuAction.regionOcr,
                              Icons.document_scanner_outlined,
                              fa ? 'استخراج متن (OCR)' : 'Extract text (OCR)',
                            ),
                          item(
                            _ReaderMenuAction.regionQuotes,
                            Icons.format_quote_rounded,
                            fa ? 'نقل‌قول‌ها' : 'Saved quotes',
                          ),
                          const PopupMenuDivider(height: 8),
                          if (!_reflow)
                            item(
                              _ReaderMenuAction.fitWidth,
                              Icons.fit_screen_rounded,
                              fa ? 'عرض صفحه' : 'Fit width',
                            ),
                          item(
                            _ReaderMenuAction.paperMode,
                            Icons.article_outlined,
                            fa ? 'نمای کاغذی' : 'Paper mode',
                            selected: settings.paperMode,
                          ),
                          item(
                            _ReaderMenuAction.ruler,
                            Icons.horizontal_rule_rounded,
                            fa ? 'خط‌کش مطالعه' : 'Reading ruler',
                            selected: settings.showReadingRuler,
                          ),
                          item(
                            _ReaderMenuAction.contrast,
                            Icons.contrast_rounded,
                            fa ? 'کنتراست بالا' : 'High contrast',
                            selected: settings.highContrastPdf,
                          ),
                          item(
                            _ReaderMenuAction.resetView,
                            Icons.refresh_rounded,
                            fa ? 'بازنشانی نما' : 'Reset view',
                          ),
                          const PopupMenuDivider(height: 8),
                          item(
                            _ReaderMenuAction.summarize,
                            Icons.summarize_outlined,
                            fa ? 'خلاصهٔ صفحه' : 'Summarize page',
                          ),
                          item(
                            _ReaderMenuAction.focusSession,
                            _studySnapshot.isFocusActive
                                ? Icons.timer_off_outlined
                                : Icons.timer_outlined,
                            _studySnapshot.isFocusActive
                                ? (fa ? 'پایان تمرکز' : 'End focus')
                                : (fa ? 'جلسه تمرکز' : 'Focus session'),
                            selected: _studySnapshot.isFocusActive,
                          ),
                          item(
                            _ReaderMenuAction.bookProfile,
                            Icons.tune_rounded,
                            fa ? 'تنظیمات این کتاب' : 'Book profile',
                          ),
                        ];
                      },
                    ),
                    IconButton(
                      onPressed: () => _setChromeVisible(false),
                      tooltip: strings['reader_fullscreen'],
                      icon: const Icon(Icons.fullscreen_rounded),
                    ),
                  ],
                )
              : null,
          body: Stack(
            children: [
              Positioned.fill(
                child: _buildContent(settings, palette, strings, reduceMotion),
              ),
              if (_studySnapshot.isFocusActive ||
                  _studySnapshot.inactivityPromptVisible)
                Positioned(
                  top: 10,
                  left: 14,
                  right: 14,
                  child: SafeArea(
                    child: Align(
                      alignment: AlignmentDirectional.topStart,
                      child: FocusSessionBar(
                        snapshot: _studySnapshot,
                        palette: palette,
                        fa: fa,
                        dndSilenced: _dndSilenced,
                        onPauseResume: () {
                          if (_studySnapshot.isPaused) {
                            unawaited(_studyTracker.resume());
                            unawaited(_syncFocusDnd(true));
                          } else {
                            unawaited(_studyTracker.pause());
                            unawaited(_syncFocusDnd(false));
                          }
                        },
                        onEndFocus: () {
                          unawaited(
                            _studyTracker.endFocus(continueRegular: true),
                          );
                          unawaited(_syncFocusDnd(false));
                        },
                        onConfirmContinue: () {
                          unawaited(_studyTracker.confirmStillReading());
                          if (_studySnapshot.isFocusActive) {
                            unawaited(_syncFocusDnd(true));
                          }
                        },
                      ),
                    ),
                  ),
                ),
              if (_showBreakBanner && !_studySnapshot.isFocusActive)
                Positioned(
                  top: 12,
                  left: 16,
                  right: 16,
                  child: SafeArea(
                    child: Material(
                      color: palette.surface,
                      elevation: 4,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(color: palette.accent, width: 1.5),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.spa_outlined, color: palette.accent),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                strings['a11y_break_banner'],
                                style: TextStyle(
                                  color: palette.text,
                                  fontSize: 14,
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: () {
                                setState(() => _showBreakBanner = false);
                              },
                              child: Text(strings['ok']),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              Positioned(
                top: 10,
                right: 12,
                child: AnimatedSwitcher(
                  duration: reduceMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 180),
                  child: !_chromeVisible
                      ? SafeArea(
                          key: const ValueKey('restore_chrome'),
                          child: Wrap(
                            spacing: 8,
                            children: [
                              if (settings.paperMode)
                                FilledButton.tonalIcon(
                                  key: const ValueKey('paper_mode_exit_pill'),
                                  onPressed: () =>
                                      unawaited(_togglePaperMode()),
                                  style: FilledButton.styleFrom(
                                    backgroundColor: palette.surface.withValues(
                                      alpha: 0.92,
                                    ),
                                  ),
                                  icon: const Icon(
                                    Icons.menu_book_rounded,
                                    size: 18,
                                  ),
                                  label: Text(strings['paper_mode_exit']),
                                ),
                              IconButton.filledTonal(
                                onPressed: () => _setChromeVisible(true),
                                tooltip: strings['reader_exit_fullscreen'],
                                style: IconButton.styleFrom(
                                  backgroundColor: palette.surface.withValues(
                                    alpha: 0.88,
                                  ),
                                  side: BorderSide(
                                    color: palette.divider,
                                    width: 1.1,
                                  ),
                                ),
                                icon: const Icon(Icons.fullscreen_exit_rounded),
                              ),
                            ],
                          ),
                        )
                      : const SizedBox.shrink(key: ValueKey('chrome_shown')),
                ),
              ),
            ],
          ),
          bottomNavigationBar: AnimatedSwitcher(
            duration: reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 180),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            child: _chromeVisible && !_loading && _error == null
                ? KeyedSubtree(
                    key: const ValueKey('bottom_bar'),
                    child: _buildBottomBar(settings, palette, strings, fa),
                  )
                : const SizedBox.shrink(key: ValueKey('no_bottom_bar')),
          ),
        ),
      ),
    );
  }

  Widget _buildContent(
    AppSettings settings,
    ReaderPalette palette,
    AppStrings strings,
    bool reduceMotion,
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
      key: _contentStackKey,
      children: [
        Positioned.fill(
          child: _reflow
              ? _buildReflow(settings, palette, strings)
              : _buildPdf(settings, palette),
        ),
        Positioned(
          top: 8,
          left: 12,
          right: 12,
          child: AnimatedSwitcher(
            duration: reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 180),
            child:
                (_chromeVisible &&
                    !_reflow &&
                    !settings.suppressNonessentialInterruptions &&
                    _pageKinds.containsKey(_page) &&
                    !_dismissedHints.contains(_page))
                ? KeyedSubtree(
                    key: ValueKey('page_hint_$_page'),
                    child: _pageHint(settings.isRtl),
                  )
                : const SizedBox.shrink(key: ValueKey('page_hint_hidden')),
          ),
        ),
        if (settings.showReadingRuler)
          Positioned.fill(
            child: RepaintBoundary(
              child: ValueListenableBuilder<double>(
                valueListenable: _rulerFraction,
                builder: (context, fraction, _) => ReadingRulerOverlay(
                  fraction: fraction,
                  heightFraction: settings.rulerHeightFraction,
                  dimAmount: settings.rulerDimAmount,
                  showStepControls: true,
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
            bottom: 14,
            child: SafeArea(
              top: false,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton.filledTonal(
                    onPressed: _sessionController.canGoPrevious
                        ? () => _stepReaderPage(-1)
                        : null,
                    tooltip: strings['reader_prev'],
                    style: IconButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      backgroundColor: palette.surface.withValues(alpha: 0.85),
                      side: BorderSide(color: palette.divider, width: 1.1),
                    ),
                    icon: const Icon(Icons.navigate_before_rounded, size: 28),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: palette.surface.withValues(alpha: 0.85),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: palette.divider, width: 1.1),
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
                    onPressed: _sessionController.canGoNext
                        ? () => _stepReaderPage(1)
                        : null,
                    tooltip: strings['reader_next'],
                    style: IconButton.styleFrom(
                      minimumSize: const Size(52, 52),
                      backgroundColor: palette.surface.withValues(alpha: 0.90),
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
                  final ocrData = buildOcrSelection(parsed, _ocrSelection!);
                  final preview = ocrData.text;
                  return PdfOcrSelectionBar(
                    strings: strings,
                    color: _highlightColor,
                    previewText: preview,
                    onColorChanged: (color) =>
                        setState(() => _highlightColor = color),
                    onCustomColor: _pickOcrHighlightColor,
                    onSave: () => unawaited(_commitOcrSelection()),
                    onCancel: _clearOcrSelection,
                    onMagnify: () => unawaited(
                      _openFocusCardForOcr(
                        pageNumber: _ocrSelectionPage,
                        text: preview,
                        rects: ocrData.rects,
                      ),
                    ),
                    onReadAloud: () => unawaited(
                      _speakCustomSelection(preview, _ocrSelectionPage),
                    ),
                    onAddNote: () => unawaited(
                      _addNoteFromText(page: _ocrSelectionPage, text: preview),
                    ),
                    onLookupMeaning: () {
                      final box =
                          _contentStackKey.currentContext?.findRenderObject()
                              as RenderBox?;
                      final size = box?.size ?? MediaQuery.sizeOf(context);
                      final pageContext = parsed.words
                          .map((w) => w.text)
                          .join(' ');
                      unawaited(
                        _lookupWordMeaning(
                          rawSelection: preview,
                          anchor: Offset(size.width / 2, size.height * 0.62),
                          contextText: pageContext,
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ),
        Positioned(
          left: 16,
          right: 16,
          bottom: _chromeVisible ? 10 : 80,
          child: IgnorePointer(
            ignoring: _reflow || !_hasActivePdfSelection,
            child: SafeArea(
              top: false,
              child: Center(
                child: AnimatedSwitcher(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 160),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  child: (!_reflow && _hasActivePdfSelection)
                      ? _SelectionToolbarPill(
                          key: const ValueKey('selection_toolbar_pill'),
                          palette: palette,
                          magnifyLabel: strings['pdf_focus_card_action'],
                          meaningLabel: strings['word_meaning_action'],
                          noteLabel: strings['adaptive_note_add'],
                          quoteLabel: strings['highlight_create_short'],
                          highlightLabel: strings['pdf_highlight_short'],
                          closeTooltip: strings['close'],
                          onMagnify: () => unawaited(
                            _openFocusCardFromSelection(
                              _pdfController.textSelectionDelegate,
                            ),
                          ),
                          onLookupMeaning: () {
                            final size = MediaQuery.sizeOf(context);
                            unawaited(
                              _lookupMeaningFromSelection(
                                _pdfController.textSelectionDelegate,
                                anchor: Offset(
                                  size.width / 2,
                                  size.height * 0.52,
                                ),
                                anchorIsGlobal: true,
                              ),
                            );
                          },
                          onAddNote: () => unawaited(
                            _addNoteFromSelectionDelegate(
                              _pdfController.textSelectionDelegate,
                            ),
                          ),
                          onQuoteCard: () => unawaited(
                            _createQuoteCardFromSelection(
                              _pdfController.textSelectionDelegate,
                            ),
                          ),
                          onHighlight: () => unawaited(
                            _highlightFromSelectionDelegate(
                              _pdfController.textSelectionDelegate,
                            ),
                          ),
                          onClear: () {
                            setState(() => _hasActivePdfSelection = false);
                            unawaited(
                              _pdfController.textSelectionDelegate
                                  .clearTextSelection(),
                            );
                          },
                        )
                      : const SizedBox.shrink(
                          key: ValueKey('selection_toolbar_empty'),
                        ),
                ),
              ),
            ),
          ),
        ),
        if (!_reflow && _focusText != null)
          Positioned.fill(
            child: PdfFocusCard(
              text: _focusText!,
              pageNumber: _focusPage,
              palette: palette,
              strings: strings,
              fa: settings.language == AppLanguage.fa,
              fontFamily: settings.readerFontFamily,
              initialFontSize: (settings.fontScale * 18.0).clamp(22.0, 36.0),
              normalizedSelectionY: _focusAnchorY,
              onClose: _clearFocusCard,
              onReadAloud: () =>
                  unawaited(_speakCustomSelection(_focusText!, _focusPage)),
              onAddNote: () => unawaited(
                _addNoteFromText(page: _focusPage, text: _focusText!),
              ),
              onHighlight: _focusNormRects.isEmpty
                  ? null
                  : () async {
                      final text = _focusText;
                      final pageNum = _focusPage;
                      final rects = _focusNormRects;
                      if (text == null) return;
                      final color = await showPdfHighlightColorSheet(
                        context: context,
                        strings: strings,
                        initialColor: _highlightColor,
                        previewText: text,
                      );
                      if (color == null || !mounted) return;
                      final saved = await _saveNewHighlight(
                        pageNumber: pageNum,
                        rects: rects,
                        text: text,
                        color: color,
                      );
                      if (!mounted) return;
                      if (saved) {
                        setState(() => _highlightColor = color);
                        _showMessage(strings['pdf_highlight_saved']);
                      } else {
                        _showMessage(strings['pdf_highlight_save_failed']);
                      }
                    },
              onLookupMeaning: () {
                final size = MediaQuery.sizeOf(context);
                unawaited(
                  _lookupWordMeaning(
                    rawSelection: _focusText!,
                    anchor: Offset(size.width / 2, size.height * 0.5),
                    contextText: _pageTexts[_focusPage],
                  ),
                );
              },
            ),
          ),
        if (_meaningWord != null && _meaningAnchor != null)
          Positioned.fill(
            child: WordMeaningOverlay(
              word: _meaningWord!,
              anchor: _meaningAnchor!,
              palette: palette,
              loading: _meaningLoading,
              meaning: _meaningText,
              errorCode: _meaningErrorCode,
              usingSharedKey: _meaningUsesSharedKey,
              onClose: _dismissWordMeaning,
              onRetry: () {
                final word = _meaningWord;
                final anchor = _meaningAnchor;
                if (word == null || anchor == null) return;
                unawaited(
                  _lookupWordMeaning(
                    rawSelection: word,
                    anchor: anchor,
                    contextText: _meaningContext,
                  ),
                );
              },
              onConfigureKey: () => unawaited(_configureGeminiKeyAndRetry()),
            ),
          ),
      ],
    );
  }

  void _clearWordMeaningState() {
    _meaningRequestSeq++;
    _meaningWord = null;
    _meaningContext = '';
    _meaningAnchor = null;
    _meaningLoading = false;
    _meaningUsesSharedKey = false;
    _meaningText = null;
    _meaningErrorCode = null;
  }

  void _dismissWordMeaning() {
    if (_meaningWord == null) return;
    setState(_clearWordMeaningState);
  }

  Future<void> _lookupWordMeaning({
    required String rawSelection,
    required Offset anchor,
    String? contextText,
    bool anchorIsGlobal = false,
  }) async {
    final cleanedWord = rawSelection.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (cleanedWord.isEmpty) return;

    final store = ref.read(secureConfigStoreProvider);
    var hasUserKey = await store.hasUserGeminiApiKey();
    final hasSharedKey = store.hasSharedGeminiApiKey();
    if (!mounted) return;

    final settings = ref.read(settingsControllerProvider);
    if (!hasUserKey && !settings.acknowledgedDictionaryNotice) {
      final choice = await showFreeDictionaryNoticeDialog(
        context,
        hasSharedKey: hasSharedKey,
      );
      if (!mounted) return;
      if (choice == FreeDictionaryNoticeChoice.cancel) return;
      if (choice == FreeDictionaryNoticeChoice.usePersonalKey) {
        final saved = await showGeminiApiKeyDialog(context, store: store);
        if (!mounted || !saved) return;
        hasUserKey = await store.hasUserGeminiApiKey();
        if (!mounted) return;
      } else {
        await ref
            .read(settingsControllerProvider.notifier)
            .patch((s) => s.copyWith(acknowledgedDictionaryNotice: true));
        if (!mounted) return;
      }
    }

    var localAnchor = anchor;
    if (anchorIsGlobal) {
      final box =
          _contentStackKey.currentContext?.findRenderObject() as RenderBox?;
      if (box != null) {
        localAnchor = box.globalToLocal(anchor);
      }
    }

    final snippet = extractContextSnippet(
      contextText ?? _pageTexts[_page],
      cleanedWord,
    );
    final seq = ++_meaningRequestSeq;
    setState(() {
      _meaningWord = cleanedWord;
      _meaningContext = snippet;
      _meaningAnchor = localAnchor;
      _meaningLoading = true;
      _meaningUsesSharedKey = !hasUserKey && hasSharedKey;
      _meaningText = null;
      _meaningErrorCode = null;
    });

    final targetLanguage = ref.read(settingsControllerProvider).language.code;
    try {
      final result = await ref
          .read(wordMeaningProvider)
          .lookup(
            WordMeaningRequest(
              word: cleanedWord,
              contextSentence: snippet,
              targetLanguage: targetLanguage,
            ),
          );
      if (!mounted || seq != _meaningRequestSeq) return;
      setState(() {
        _meaningLoading = false;
        _meaningText = result.meaning;
        _meaningErrorCode = null;
      });
    } catch (error) {
      if (!mounted || seq != _meaningRequestSeq) return;
      setState(() {
        _meaningLoading = false;
        _meaningText = null;
        _meaningErrorCode = wordMeaningErrorCode(error);
      });
    }
  }

  Future<void> _configureGeminiKeyAndRetry() async {
    final saved = await showGeminiApiKeyDialog(
      context,
      store: ref.read(secureConfigStoreProvider),
    );
    if (!saved || !mounted) return;
    final word = _meaningWord;
    final anchor = _meaningAnchor;
    if (word == null || anchor == null) return;
    await _lookupWordMeaning(
      rawSelection: word,
      anchor: anchor,
      contextText: _meaningContext,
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

    final pdfMargin = _chromeVisible
        ? settings.readerMargin.clamp(8.0, 48.0).toDouble()
        : 0.0;
    final pdfBackground =
        settings.paperMode &&
            !palette.isDark &&
            !settings.invertPdf &&
            !settings.highContrastPdf
        ? const Color(0xFFEAE4D9)
        : palette.background;
    Widget viewer = PdfViewer(
      _documentRef ?? PdfDocumentRefDirect(document, autoDispose: false),
      key: _pdfViewerKey,
      controller: _pdfController,
      params: PdfViewerParams(
        backgroundColor: pdfBackground,
        layoutStrategy: (settings.paperMode && !_paperFreeZoom)
            ? SequentialPagesLayout(fitMode: PdfFitMode.fit, margin: pdfMargin)
            : SequentialPagesLayout(margin: pdfMargin),
        paging: (settings.paperMode && !_paperFreeZoom)
            ? const PdfPaging(duration: Duration.zero)
            : null,
        pageDropShadow: settings.paperMode
            ? null
            : const BoxShadow(
                color: Colors.black54,
                blurRadius: 4,
                spreadRadius: 0,
                offset: Offset(2, 2),
              ),
        imageCacheBudget: _pdfImageBudget,
        maxImageBytesCachedOnMemory: _pdfImageBudget.maximumBytes,
        limitRenderingCache: true,
        horizontalCacheExtent: 0.5,
        verticalCacheExtent: 0.65,
        behaviorControlParams: const PdfViewerBehaviorControlParams(
          trailingPageLoadingDelay: Duration(milliseconds: 140),
          pageImageCachingDelay: Duration(milliseconds: 40),
        ),
        panEnabled: _ocrSelection == null,
        // Word expansion selects through the public delegate, which does not
        // pass a pointer kind; keep the mobile context menu automatic.
        textSelectionParams: PdfTextSelectionParams(
          showContextMenuAutomatically: true,
          onTextSelectionChange: (selection) {
            final copyBlocked = _document?.permissions?.allowsCopying == false;
            final showFallbackBar = copyBlocked && selection.hasSelectedText;
            if (!mounted || showFallbackBar == _hasActivePdfSelection) return;
            setState(() => _hasActivePdfSelection = showFallbackBar);
          },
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
          final box =
              _contentStackKey.currentContext?.findRenderObject() as RenderBox?;
          final viewH = box?.size.height ?? MediaQuery.sizeOf(context).height;
          final anchorY = box != null && viewH > 0
              ? (box.globalToLocal(params.anchorA).dy / viewH).clamp(0.0, 1.0)
              : 0.5;
          items.insert(
            0,
            ContextMenuButtonItem(
              label: strings['highlight_create'],
              onPressed: () => _createQuoteCardFromSelection(
                params.textSelectionDelegate,
                dismissMenu: params.dismissContextMenu,
              ),
            ),
          );
          items.insert(
            0,
            ContextMenuButtonItem(
              label: strings['adaptive_note_add'],
              onPressed: () => _addNoteFromSelectionDelegate(
                params.textSelectionDelegate,
                dismissMenu: params.dismissContextMenu,
              ),
            ),
          );
          items.insert(
            0,
            ContextMenuButtonItem(
              label: strings['pdf_highlight_action'],
              onPressed: () => _highlightFromSelectionDelegate(
                params.textSelectionDelegate,
                dismissMenu: params.dismissContextMenu,
              ),
            ),
          );
          items.insert(
            0,
            ContextMenuButtonItem(
              label: strings['word_meaning_action'],
              onPressed: () {
                final topY = params.anchorB == null
                    ? params.anchorA.dy
                    : math.min(params.anchorA.dy, params.anchorB!.dy);
                final midX = params.anchorB == null
                    ? params.anchorA.dx
                    : (params.anchorA.dx + params.anchorB!.dx) / 2;
                unawaited(
                  _lookupMeaningFromSelection(
                    params.textSelectionDelegate,
                    anchor: Offset(midX, topY),
                    dismissMenu: params.dismissContextMenu,
                  ),
                );
              },
            ),
          );
          items.insert(
            0,
            ContextMenuButtonItem(
              label: strings['pdf_focus_card_action'],
              onPressed: () => _openFocusCardFromSelection(
                params.textSelectionDelegate,
                anchorY: anchorY,
                dismissMenu: params.dismissContextMenu,
              ),
            ),
          );
        },
        onViewerReady: (document, controller) {
          if (!mounted || !identical(document, _document)) return;
          final pending = _pendingPdfPosition;
          final target = (pending?.page ?? _page).clamp(
            1,
            _pageCount == 0 ? 1 : _pageCount,
          );
          final anchorRects = _pendingAnchorRects;
          final anchorText = _pendingAnchorText;
          _pendingAnchorRects = const [];
          _pendingAnchorText = null;
          Future<void>.delayed(const Duration(milliseconds: 120), () async {
            if (!mounted ||
                !identical(document, _document) ||
                !controller.isReady) {
              return;
            }
            try {
              // Apply the persisted reading font size as zoom before landing
              // on the target page so returning to the original view keeps the
              // user's chosen text size and page.
              await _applyPdfZoom(
                controller: controller,
                duration: Duration.zero,
                jumpToPage: target,
              );
              if (!mounted || _reflow || !controller.isReady) return;
              // Ensure layout settled on target page.
              await controller.goToPage(
                pageNumber: target,
                duration: Duration.zero,
              );
              if (!mounted || _reflow || !controller.isReady) return;

              var resolvedRects = anchorRects;
              if (resolvedRects.isEmpty &&
                  anchorText != null &&
                  anchorText.trim().isNotEmpty) {
                resolvedRects = await _resolveAnchorRectsOnPage(
                  document,
                  target,
                  anchorText,
                );
              }
              final focusRect =
                  pending?.rect ?? _unionNormalizedRects(resolvedRects);
              final layouts = controller.layout.pageLayouts;
              if (focusRect != null && target <= layouts.length) {
                final pageRect = layouts[target - 1];
                final center = denormalizePdfRect(pageRect, focusRect).center;
                final zoom = controller.currentZoom;
                if (zoom > 0) {
                  await controller.goToPosition(
                    documentOffset: Offset(
                      center.dx - controller.viewSize.width / (2 * zoom),
                      center.dy - controller.viewSize.height / (2 * zoom),
                    ),
                  );
                }
              }
              if (resolvedRects.isNotEmpty) {
                _flashAnchorHighlight(target, resolvedRects);
              }
              if (mounted) {
                setState(() => _page = target);
                _sessionController.sync(
                  currentSourcePage: target,
                  totalSourcePages: _pageCount,
                );
              }
              if (_pendingPdfPosition == pending) {
                _pendingPdfPosition = null;
              }
            } catch (_) {
              // The viewer was detached or replaced while navigating.
              if (_pendingPdfPosition == pending) {
                _pendingPdfPosition = null;
              }
            }
          });
        },
      ),
    );

    for (final matrix in pdfPageColorMatrices(settings)) {
      viewer = ColorFiltered(
        colorFilter: ColorFilter.matrix(matrix),
        child: viewer,
      );
    }
    return RepaintBoundary(child: viewer);
  }

  Future<void> _applyPdfZoom({
    PdfViewerController? controller,
    double? fontScale,
    double? zoomFactorOverride,
    int? jumpToPage,
    Duration duration = const Duration(milliseconds: 180),
  }) async {
    final pdf = controller ?? _pdfController;
    if (!mounted || !pdf.isReady) return;
    final settings = ref.read(settingsControllerProvider);
    try {
      final isPaperMode = _effectivePaperMode;
      final effectiveDuration = (isPaperMode || settings.reduceMotion)
          ? Duration.zero
          : duration;
      if (shouldApplyFitWidthZoom(
        paperMode: isPaperMode,
        paperFreeZoom: _paperFreeZoom,
        zoomFactorOverride: zoomFactorOverride,
      )) {
        final layout = pdf.layout;
        final viewWidth = pdf.viewSize.width;
        final layouts = layout.pageLayouts;
        final pageRect =
            (layouts.isNotEmpty && _page >= 1 && _page <= layouts.length)
            ? layouts[_page - 1]
            : null;
        final targetWidth = pageRect?.width ?? layout.documentSize.width;
        if (viewWidth <= 0 || targetWidth <= 0) return;
        final fitWidthZoom = viewWidth / targetWidth;
        final factor =
            zoomFactorOverride ??
            (_reflowOnPdfTypography
                ? _pdfVisualZoomFactor
                : pdfZoomFactorForFontScale(fontScale ?? settings.fontScale));
        final targetZoom = (fitWidthZoom * factor)
            .clamp(pdf.minScale, pdf.maxScale)
            .toDouble();
        final focal = pageRect != null
            ? Offset(pageRect.center.dx, pdf.centerPosition.dy)
            : pdf.centerPosition;
        if (targetZoom > 0 &&
            ((targetZoom - pdf.currentZoom).abs() > 0.001 ||
                (focal.dx - pdf.centerPosition.dx).abs() > 1.0)) {
          await pdf.setZoom(focal, targetZoom, duration: effectiveDuration);
        }
      }
      if (jumpToPage != null) {
        await pdf.goToPage(pageNumber: jumpToPage, duration: effectiveDuration);
      }
    } catch (_) {
      // The viewer may have been detached or its layout may not be ready yet.
    }
  }

  bool get _effectivePaperMode {
    final docId = _documentId ?? sha256Hex(widget.path);
    final bookProfile = ref.read(bookProfileRepositoryProvider).loadSync(docId);
    return bookProfile?.paperMode ??
        ref.read(settingsControllerProvider).paperMode;
  }

  Future<void> _stepPdfVisualZoom(double delta) async {
    final next = (_pdfVisualZoomFactor + delta).clamp(0.7, 3.0).toDouble();
    final unlockPaperFreeZoom =
        _effectivePaperMode && !_paperFreeZoom && next > 1.05;
    setState(() {
      _pdfVisualZoomFactor = next;
      if (unlockPaperFreeZoom) {
        _paperFreeZoom = true;
      }
    });
    if (unlockPaperFreeZoom) {
      _sessionController.sync(paperFreeZoom: true);
    }
    unawaited(_persistBookZoomIfActive(next));
    await _applyPdfZoom(zoomFactorOverride: next);
  }

  Future<void> _applyPdfFitWidth() async {
    final settings = _effectiveReaderSettings();
    final fa = settings.language == AppLanguage.fa;
    if (_reflow) {
      _showMessage(
        fa
            ? 'در حالت متن تطبیقی، عرض صفحه از قبل تنظیم شده است.'
            : 'Width is already fit in Adaptive Reading Mode.',
      );
      return;
    }
    final unlockPaperFreeZoom = _effectivePaperMode && !_paperFreeZoom;
    setState(() {
      _pdfVisualZoomFactor = 1.0;
      if (unlockPaperFreeZoom) {
        _paperFreeZoom = true;
      }
    });
    if (unlockPaperFreeZoom) {
      _sessionController.sync(paperFreeZoom: true);
    }
    unawaited(_persistBookZoomIfActive(1.0));
    if (!_reflowOnPdfTypography) {
      const fitWidthScale = 24 / 18;
      await _updateReaderTypography(fontScale: fitWidthScale);
    }
    await Future<void>.delayed(Duration.zero);
    if (!mounted) return;
    await _applyPdfZoom(zoomFactorOverride: 1.0);
    if (mounted) {
      _showMessage(
        fa
            ? 'صفحه به عرض نمایشگر تنظیم شد.'
            : 'Adjusted page to fit screen width.',
      );
    }
  }

  Future<void> _resetPdfToNormalView() async {
    _clearFocusCard();
    if (_activeBookProfile != null) {
      await _saveBookOverride(
        (p) => p.copyWith(
          invertPdf: false,
          highContrastPdf: false,
          pdfBrightness: 0.0,
          pdfContrast: 1.0,
          showReadingRuler: false,
          paperMode: false,
          pdfZoomFactor: 1.0,
        ),
      );
    } else {
      await ref.read(settingsControllerProvider.notifier).resetPdfAppearance();
    }
    if (!mounted) return;
    if (_reflow) _setReaderReflow(false);
    setState(() {
      _reflowOnPdfTypography = true;
      _pdfVisualZoomFactor = 1.0;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_reflow) {
        unawaited(_applyPdfZoom(zoomFactorOverride: 1.0));
      }
    });
  }

  Future<void> _openPdfSettingsSheet() async {
    if (!mounted) return;
    final settings = _effectiveReaderSettings();
    final strings = context.strings;
    await showReadingSettingsPanel(
      context: context,
      fixedLayout: true,
      reflowOnPdfTypography: _reflowOnPdfTypography,
      onReflowOnPdfTypographyChanged: (enabled) {
        if (mounted) setState(() => _reflowOnPdfTypography = enabled);
      },
      settings: settings,
      strings: strings,
      fa: settings.language == AppLanguage.fa,
      effectiveTheme: _reflowOnPdfTypography
          ? settings.themeId
          : effectivePdfTheme(settings),
      onFontScale: _onPdfFontScaleChanged,
      onLineHeight: _onPdfLineHeightChanged,
      onMargin: _onPdfMarginChanged,
      onWidthFactor: (value) {
        unawaited(_updateReaderTypography(readerWidthFactor: value));
      },
      onFontFamily: _onPdfFontFamilyChanged,
      onTheme: _onPdfThemeChanged,
      onBrightness: (value) {
        unawaited(_updateReaderPdfVisuals(brightness: value));
      },
      onContrast: (value) {
        unawaited(_updateReaderPdfVisuals(contrast: value));
      },
      onPreserveOriginalImages: (value) {
        unawaited(
          ref
              .read(settingsControllerProvider.notifier)
              .setPreserveOriginalImagesInPdf(value),
        );
      },
      onOpenPresets: () => unawaited(_openPresetsFromReader()),
      onRulerHeight: (value) {
        unawaited(_updateReaderPdfVisuals(rulerHeightFraction: value));
      },
      onSpeechRate: (value) {
        unawaited(
          ref.read(settingsControllerProvider.notifier).setSpeechRate(value),
        );
        unawaited(ref.read(speechEngineProvider).setRate(value));
      },
      onResetPdfView: () => unawaited(_resetPdfToNormalView()),
      onResetSettings: () {
        _clearFocusCard();
        if (_activeBookProfile != null) {
          unawaited(
            ref.read(bookProfileRepositoryProvider).reset(_activeDocId),
          );
        } else {
          unawaited(
            ref
                .read(settingsControllerProvider.notifier)
                .resetReadingSettings(),
          );
        }
        unawaited(ref.read(speechEngineProvider).setRate(1.0));
        if (mounted) {
          setState(() {
            _reflowOnPdfTypography = true;
            _pdfVisualZoomFactor = 1.0;
          });
        }
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !_reflow) {
            unawaited(_applyPdfZoom(zoomFactorOverride: 1.0));
          }
        });
      },
    );
  }

  Rect? _sourceRectForAnchor(AdaptiveAnchor anchor) {
    final data = _adaptivePageCache[anchor.sourcePage];
    if (data == null) return null;
    for (final block in data.blocks) {
      if (block.id != anchor.blockId) continue;
      for (final line in block.lines) {
        if (anchor.blockOffset >= line.start && anchor.blockOffset < line.end) {
          return line.rect;
        }
      }
      return block.rect;
    }
    return null;
  }

  Offset? _fixedSourcePosition() {
    if (!_pdfController.isReady) return null;
    final layouts = _pdfController.layout.pageLayouts;
    if (_page < 1 || _page > layouts.length) return null;
    final rect = layouts[_page - 1];
    if (rect.width <= 0 || rect.height <= 0) return null;
    final center = _pdfController.centerPosition;
    return Offset(
      ((center.dx - rect.left) / rect.width).clamp(0.0, 1.0),
      ((center.dy - rect.top) / rect.height).clamp(0.0, 1.0),
    );
  }

  void _setReaderReflow(bool enabled, {int? originalPage}) {
    if (!mounted || enabled == _reflow) return;
    if (enabled) {
      _reflowEntryPosition = _fixedSourcePosition();
      final last = _lastFixedAnchor;
      final rect = last == null ? null : _sourceRectForAnchor(last);
      final point = _reflowEntryPosition;
      _reflowEntryAnchor =
          last != null &&
              last.sourcePage == _page &&
              rect != null &&
              point != null &&
              rect.inflate(0.03).contains(point)
          ? last
          : null;
      _pendingPdfPosition = null;
      _activeReflowAnchor = null;
    } else {
      final anchor = _activeReflowAnchor;
      final page = originalPage ?? anchor?.sourcePage ?? _page;
      _lastFixedAnchor = anchor?.sourcePage == page ? anchor : null;
      _pendingPdfPosition = (
        page: page,
        rect: anchor != null && anchor.sourcePage == page
            ? _sourceRectForAnchor(anchor)
            : null,
      );
    }
    setState(() {
      _reflow = enabled;
      if (!enabled) _page = _pendingPdfPosition!.page;
      _hasActivePdfSelection = false;
      _clearWordMeaningState();
    });
    _sessionController.sync(
      isReflow: enabled,
      currentSourcePage: _page,
      totalSourcePages: _pageCount,
    );
  }

  void _activateReflowFromPdfTypography() {
    if (!_reflowOnPdfTypography || _reflow || _loading) return;
    _setReaderReflow(true);
  }

  void _onPdfFontScaleChanged(double value) {
    unawaited(_updateReaderTypography(fontScale: value));
    if (_reflowOnPdfTypography) {
      _activateReflowFromPdfTypography();
    } else {
      unawaited(_applyPdfZoom(fontScale: value));
    }
  }

  void _onPdfLineHeightChanged(double value) {
    unawaited(_updateReaderTypography(lineHeight: value));
    _activateReflowFromPdfTypography();
  }

  void _onPdfFontFamilyChanged(String value) {
    unawaited(_updateReaderTypography(fontFamily: value));
    _activateReflowFromPdfTypography();
  }

  void _onPdfMarginChanged(double value) {
    unawaited(_updateReaderTypography(readerMargin: value));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _reflow) return;
      unawaited(_applyPdfZoom());
    });
  }

  void _onPdfThemeChanged(ReaderThemeId theme) {
    unawaited(_updateReaderTheme(theme));
  }

  Future<void> _togglePdfPageBookmark() async {
    final documentId = await _resolveDocumentId();
    if (!mounted || documentId == null) return;
    final strings = context.strings;
    final pageText = (await _ensurePageText(_page)).trim();
    if (!mounted) return;
    try {
      final result = await ref.read(togglePageBookmarkProvider)(
        documentId: documentId,
        sourcePage: _page,
        pageText: pageText,
        fallbackLabel: '${strings['page']} $_page',
      );
      if (!mounted) return;
      _showMessage(
        result.status == BookmarkToggleStatus.removed
            ? strings['adaptive_annotation_removed']
            : strings['adaptive_bookmark_saved'],
      );
    } catch (_) {
      if (mounted) _showMessage(strings['adaptive_annotation_save_failed']);
    }
  }

  Future<void> _openPdfAnnotationsSheet() async {
    final documentId = await _resolveDocumentId();
    if (!mounted || documentId == null) return;
    final strings = context.strings;
    final settings = ref.read(settingsControllerProvider);
    final palette = ReaderPalette.of(settings.themeId);
    final repository = ref.read(annotationRepositoryProvider);
    final annotations = (await repository.loadForDocument(documentId))
        .map(toLegacyAnnotation)
        .toList(growable: false);
    if (!mounted) return;
    await showAdaptiveAnnotationsModal(
      context: context,
      annotations: annotations,
      palette: palette,
      strings: strings,
      fa: settings.language == AppLanguage.fa,
      onJump: (anchor) => unawaited(
        _jumpToPageAndFocusAnchor(anchor.sourcePage, anchorText: anchor.quote),
      ),
      onDelete: (annotation) async {
        try {
          await repository.remove(documentId, annotation.id);
        } catch (_) {
          if (mounted) {
            _showMessage(strings['adaptive_annotation_save_failed']);
          }
          return false;
        }
        if (mounted) _showMessage(strings['adaptive_annotation_removed']);
        return true;
      },
    );
  }

  Future<void> _saveAdaptiveHighlight(AdaptiveTextSelection selection) async {
    if (!mounted) return;
    final strings = context.strings;
    final color = await showPdfHighlightColorSheet(
      context: context,
      strings: strings,
      initialColor: _highlightColor,
      previewText: selection.text,
    );
    if (color == null || !mounted) return;
    final saved = await _saveNewHighlight(
      pageNumber: selection.sourcePage,
      rects: selection.rects,
      text: selection.text,
      color: color,
      charStart: selection.pageStart,
      charEnd: selection.pageEnd,
    );
    if (!mounted) return;
    if (saved) {
      setState(() => _highlightColor = color);
      _showMessage(strings['pdf_highlight_saved']);
    } else {
      _showMessage(strings['pdf_highlight_save_failed']);
    }
  }

  Future<void> _openOriginalFromAdaptive(int page) async {
    if (!mounted) return;
    _setReaderReflow(false, originalPage: page);
    _scheduleInspectPage(page);
    _rememberPosition();
  }

  Widget _buildReflow(
    AppSettings settings,
    ReaderPalette palette,
    AppStrings strings,
  ) {
    final document = _document;
    if (document == null) {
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

    final actions = AdaptiveSettingsActions(
      updateTypography:
          ({
            fontScale,
            lineHeight,
            paragraphSpacing,
            readerMargin,
            fontFamily,
          }) {
            unawaited(
              _updateReaderTypography(
                fontScale: fontScale,
                lineHeight: lineHeight,
                paragraphSpacing: paragraphSpacing,
                readerMargin: readerMargin,
                fontFamily: fontFamily,
              ),
            );
          },
      setTheme: (theme) {
        unawaited(_updateReaderTheme(theme));
      },
      setWidthFactor: (factor) {
        unawaited(_updateReaderTypography(readerWidthFactor: factor));
      },
      setSpeechRate: (rate) {
        unawaited(
          ref.read(settingsControllerProvider.notifier).setSpeechRate(rate),
        );
        unawaited(ref.read(speechEngineProvider).setRate(rate));
      },
      openPresets: () => unawaited(_openPresetsFromReader()),
      resetSettings: () {
        if (_activeBookProfile != null) {
          unawaited(
            ref.read(bookProfileRepositoryProvider).reset(_activeDocId),
          );
        } else {
          unawaited(
            ref
                .read(settingsControllerProvider.notifier)
                .resetReadingSettings(),
          );
        }
        unawaited(ref.read(speechEngineProvider).setRate(1.0));
      },
    );

    return AdaptiveReaderView(
      key: _adaptiveViewKey,
      document: document,
      pageLoader: _loadAdaptivePage,
      documentId: _documentId,
      title: widget.title,
      initialPage: _page,
      initialSourcePosition: _reflowEntryPosition,
      initialAnchor: _reflowEntryAnchor,
      settings: settings,
      palette: palette,
      highlights: _highlights,
      actions: actions,
      sharedPageCache: _adaptivePageCache,
      sharedPaginationCache: _sharedPaginationCache,
      speechState: _speech,
      speechSourcePage: _speechPage,
      speechBaseOffset: _speechBaseOffset,
      onVirtualPageChanged: (index, total) {
        _sessionController.sync(
          currentReflowIndex: index,
          totalReflowPages: total,
          isReflow: true,
        );
        if (mounted) setState(() {});
      },
      onAnchorChanged: (anchor) => _activeReflowAnchor = anchor,
      onReadFromAnchor: (anchor) => unawaited(_speakFromReflowAnchor(anchor)),
      onSourcePageChanged: (page) {
        if (!mounted || page == _page) return;
        setState(() => _page = page);
        _rememberPosition();
      },
      onHighlightSelection: _saveAdaptiveHighlight,
      onLookupWord: (word, globalAnchor, contextText) => unawaited(
        _lookupWordMeaning(
          rawSelection: word,
          anchor: globalAnchor,
          contextText: contextText,
          anchorIsGlobal: true,
        ),
      ),
      onCreateQuote: (selected, pageNumber) => unawaited(
        showHighlightCardSheet(
          context: context,
          initialText: selected,
          documentTitle: widget.title,
          pageNumber: pageNumber,
        ),
      ),
      onOpenOriginalPage: (page) => unawaited(_openOriginalFromAdaptive(page)),
    );
  }

  Widget _buildAudioStrip(
    AppSettings settings,
    ReaderPalette palette,
    AppStrings strings,
    bool fa,
  ) {
    final engine = ref.read(speechEngineProvider);
    final total = _speech.totalChunks;
    final current = total > 0 ? (_speech.chunkIndex + 1).clamp(1, total) : 0;
    String numStr(num value) {
      final text = value is int || value == value.roundToDouble()
          ? value.round().toString()
          : value.toStringAsFixed(value == 0.75 || value == 1.25 ? 2 : 1);
      return fa ? toPersianDigits(text) : text;
    }

    final partText = total > 1
        ? '${strings['reader_tts_chunk']} ${numStr(current)} ${strings['of']} ${numStr(total)} · '
        : '';
    final syncNote = _speech.source == SpeechSource.device
        ? strings['pdf_tts_device_word_note']
        : strings['pdf_tts_neural_sentence_note'];
    final hasPrev = _speech.chunkIndex > 0;
    final hasNext = total > 0 && _speech.chunkIndex + 1 < total;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: palette.background,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: palette.divider),
      ),
      child: Row(
        children: [
          Icon(Icons.graphic_eq_rounded, size: 18, color: palette.accent),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '$partText$syncNote',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'Vazirmatn',
                fontSize: 12.5,
                color: palette.mutedText,
              ),
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: strings['pdf_tts_prev_part'],
            onPressed: hasPrev ? () => unawaited(engine.skipPrevious()) : null,
            icon: const Icon(Icons.skip_previous_rounded, size: 22),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: _speech.isPaused
                ? strings['reader_tts_resume']
                : strings['reader_tts_pause'],
            onPressed: _speech.isPreparing ? null : _togglePause,
            icon: Icon(
              _speech.isPaused ? Icons.play_arrow_rounded : Icons.pause_rounded,
              size: 24,
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: strings['pdf_tts_next_part'],
            onPressed: hasNext ? () => unawaited(engine.skipNext()) : null,
            icon: const Icon(Icons.skip_next_rounded, size: 22),
          ),
          ActionChip(
            visualDensity: VisualDensity.compact,
            label: Text(
              '${numStr(settings.speechRate)}x',
              style: const TextStyle(
                fontFamily: 'Vazirmatn',
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            tooltip: strings['pdf_tts_speed'],
            onPressed: _cycleSpeechRate,
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: strings['reader_tts_stop'],
            onPressed: _toggleSpeech,
            icon: const Icon(Icons.stop_rounded, size: 22),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomBar(
    AppSettings settings,
    ReaderPalette palette,
    AppStrings strings,
    bool fa,
  ) {
    final virtualCount = _sessionController.totalReflowPages;
    final virtualCurrent = virtualCount > 0
        ? (_sessionController.currentReflowIndex.clamp(0, virtualCount - 1) + 1)
        : 0;
    final pageLabel = (_reflow && virtualCount > 0)
        ? (fa
              ? '${strings['page']} ${toPersianDigits('$virtualCurrent')} ${strings['of']} ${toPersianDigits('$virtualCount')} • ${strings['adaptive_original_page_chip']} ${toPersianDigits('$_page')}'
              : '${strings['page']} $virtualCurrent ${strings['of']} $virtualCount • ${strings['adaptive_original_page_chip']} $_page')
        : (fa
              ? '${strings['page']} ${toPersianDigits('$_page')} ${strings['of']} ${toPersianDigits('$_pageCount')}'
              : '${strings['page']} $_page ${strings['of']} $_pageCount');
    final canGoPrev = _sessionController.canGoPrevious;
    final canGoNext = _sessionController.canGoNext;
    final hasVisualFilters =
        settings.invertPdf ||
        settings.highContrastPdf ||
        settings.pdfBrightness.abs() > 0.01 ||
        (settings.pdfContrast - 1.0).abs() > 0.01 ||
        settings.showReadingRuler;

    final targetSize = Size(settings.minTargetDp, settings.minTargetDp);
    final controlGap = settings.minTargetDp >= 56 ? 8.0 : 4.0;
    return SafeArea(
      top: false,
      child: Container(
        decoration: BoxDecoration(
          color: palette.surface,
          border: Border(top: BorderSide(color: palette.divider)),
        ),
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
        child: SizedBox(
          width: double.infinity,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_speech.isBusy)
                _buildAudioStrip(settings, palette, strings, fa),
              Row(
                children: [
                  IconButton.filledTonal(
                    key: const ValueKey('reader_prev_page'),
                    style: IconButton.styleFrom(minimumSize: targetSize),
                    onPressed: canGoPrev ? () => _stepReaderPage(-1) : null,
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
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14.5,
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
                    key: const ValueKey('reader_next_page'),
                    style: IconButton.styleFrom(minimumSize: targetSize),
                    onPressed: canGoNext ? () => _stepReaderPage(1) : null,
                    tooltip: strings['reader_next'],
                    icon: const Icon(Icons.navigate_next_rounded, size: 28),
                  ),
                ],
              ),
              if (settings.paperMode &&
                  !_reflow &&
                  (_paperFreeZoom || _pdfVisualZoomFactor > 1.05)) ...[
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  alignment: WrapAlignment.center,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => unawaited(_stepFixedPdfViewport(-0.7)),
                      icon: const Icon(Icons.arrow_upward_rounded, size: 18),
                      label: Text(strings['paper_mode_viewport_prev']),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => unawaited(_stepFixedPdfViewport(0.7)),
                      icon: const Icon(Icons.arrow_downward_rounded, size: 18),
                      label: Text(strings['paper_mode_viewport_next']),
                    ),
                  ],
                ),
              ],
              SizedBox(height: math.max(6.0, controlGap)),
              LayoutBuilder(
                builder: (context, constraints) {
                  final controls = <Widget>[
                    SegmentedButton<bool>(
                      showSelectedIcon: false,
                      style: ButtonStyle(
                        visualDensity: VisualDensity.compact,
                        padding: WidgetStateProperty.all(
                          const EdgeInsets.symmetric(horizontal: 12),
                        ),
                      ),
                      segments: [
                        ButtonSegment<bool>(
                          value: false,
                          label: Text(strings['reader_original']),
                          icon: const Icon(
                            Icons.picture_as_pdf_outlined,
                            size: 16,
                          ),
                        ),
                        ButtonSegment<bool>(
                          value: true,
                          label: Text(strings['reader_reflow']),
                          icon: const Icon(
                            Icons.format_align_right_rounded,
                            size: 16,
                          ),
                        ),
                      ],
                      selected: {_reflow},
                      onSelectionChanged: _loading
                          ? null
                          : (selection) => _setReaderReflow(selection.first),
                    ),
                    if (constraints.maxWidth >= 520) const Spacer(),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_reflow) ...[
                          IconButton(
                            key: const ValueKey('reflow_font_decrease_bottom'),
                            onPressed: () => unawaited(
                              _updateReaderTypography(
                                fontScale: (settings.fontScale - 0.12).clamp(
                                  0.65,
                                  3.0,
                                ),
                              ),
                            ),
                            tooltip: strings['reader_font_smaller'],
                            icon: const Icon(Icons.text_decrease_rounded),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Text(
                              fa
                                  ? toPersianDigits(
                                      '${(settings.fontScale * 18).round()}',
                                    )
                                  : '${(settings.fontScale * 18).round()}',
                              style: TextStyle(
                                fontFamily: 'Vazirmatn',
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: palette.accent,
                              ),
                            ),
                          ),
                          IconButton(
                            key: const ValueKey('reflow_font_increase_bottom'),
                            onPressed: () => unawaited(
                              _updateReaderTypography(
                                fontScale: (settings.fontScale + 0.12).clamp(
                                  0.65,
                                  3.0,
                                ),
                              ),
                            ),
                            tooltip: strings['reader_font_larger'],
                            icon: const Icon(Icons.text_increase_rounded),
                          ),
                          IconButton(
                            key: const ValueKey(
                              'reflow_settings_button_bottom',
                            ),
                            onPressed: _openPdfSettingsSheet,
                            tooltip: strings['adaptive_settings'],
                            icon: const Icon(Icons.tune_rounded),
                          ),
                        ] else ...[
                          if (settings.paperMode)
                            IconButton(
                              key: const ValueKey('paper_free_zoom_chip'),
                              isSelected: _paperFreeZoom,
                              tooltip: _paperFreeZoom
                                  ? strings['paper_mode_fit_page']
                                  : strings['paper_mode_free_zoom'],
                              onPressed: () {
                                final next = !_paperFreeZoom;
                                setState(() {
                                  _paperFreeZoom = next;
                                  if (!next) _pdfVisualZoomFactor = 1.0;
                                });
                                _sessionController.sync(paperFreeZoom: next);
                                if (!next) {
                                  WidgetsBinding.instance.addPostFrameCallback((
                                    _,
                                  ) {
                                    if (mounted &&
                                        !_reflow &&
                                        _pdfController.isReady) {
                                      unawaited(
                                        _fitPdfPageToViewport(
                                          duration: Duration.zero,
                                        ),
                                      );
                                    }
                                  });
                                }
                              },
                              icon: Icon(
                                _paperFreeZoom
                                    ? Icons.pan_tool_rounded
                                    : Icons.pan_tool_outlined,
                                color: _paperFreeZoom ? palette.accent : null,
                              ),
                            ),
                          IconButton(
                            key: const ValueKey('pdf_zoom_out_bottom'),
                            onPressed: () =>
                                unawaited(_stepPdfVisualZoom(-0.2)),
                            tooltip: strings['pdf_zoom_out'],
                            icon: const Icon(Icons.zoom_out_rounded),
                          ),
                          IconButton(
                            key: const ValueKey('pdf_fit_width_bottom'),
                            onPressed: _applyPdfFitWidth,
                            tooltip: strings['pdf_fit_width'],
                            icon: const Icon(Icons.fit_screen_rounded),
                          ),
                          IconButton(
                            key: const ValueKey('pdf_zoom_in_bottom'),
                            onPressed: () => unawaited(_stepPdfVisualZoom(0.2)),
                            tooltip: strings['pdf_zoom_in'],
                            icon: const Icon(Icons.zoom_in_rounded),
                          ),
                          IconButton(
                            onPressed: _togglePdfPageBookmark,
                            tooltip: strings['adaptive_bookmark_add'],
                            icon: const Icon(Icons.bookmark_add_outlined),
                          ),
                          IconButton(
                            key: const ValueKey('pdf_settings_button_bottom'),
                            onPressed: _openPdfSettingsSheet,
                            tooltip: strings['adaptive_settings'],
                            icon: const Icon(Icons.tune_rounded),
                          ),
                          if (hasVisualFilters ||
                              (_pdfVisualZoomFactor - 1.0).abs() > 0.05)
                            IconButton(
                              key: const ValueKey('pdf_reset_view_bottom'),
                              onPressed: _resetPdfToNormalView,
                              tooltip: strings['pdf_reset_view'],
                              icon: const Icon(Icons.refresh_rounded),
                            ),
                        ],
                        if (AppConfig.ttsEnabledInBeta) ...[
                          if (_speech.isPlaying)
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
                          IconButton.filledTonal(
                            onPressed: _toggleSpeech,
                            tooltip: _speech.isPreparing
                                ? strings['reader_tts_preparing']
                                : _speech.isBusy
                                ? strings['reader_tts_stop']
                                : strings['reader_tts_play'],
                            icon: _speech.isPreparing
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.2,
                                    ),
                                  )
                                : Icon(
                                    _speech.isBusy
                                        ? Icons.stop_rounded
                                        : Icons.record_voice_over_rounded,
                                  ),
                          ),
                        ],
                      ],
                    ),
                  ];

                  if (constraints.maxWidth >= 520) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: controls,
                    );
                  }
                  return SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        controls.first,
                        const SizedBox(width: 8),
                        controls.last,
                      ],
                    ),
                  );
                },
              ),
            ],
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
  final cached = rawCache.remove(pageNumber);
  if (cached != null) {
    rawCache[pageNumber] = cached;
    return cached;
  }
  if (document == null ||
      pageNumber < 1 ||
      pageNumber > document.pages.length) {
    return null;
  }
  final page = await document.pages[pageNumber - 1].ensureLoaded();
  final raw = await page.loadText();
  if (raw != null) {
    rawCache[pageNumber] = raw;
    while (rawCache.length > 6) {
      rawCache.remove(rawCache.keys.first);
    }
  }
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

class _SelectionToolbarPill extends StatelessWidget {
  const _SelectionToolbarPill({
    super.key,
    required this.palette,
    required this.magnifyLabel,
    required this.meaningLabel,
    required this.noteLabel,
    required this.quoteLabel,
    required this.highlightLabel,
    required this.closeTooltip,
    required this.onMagnify,
    required this.onLookupMeaning,
    required this.onAddNote,
    required this.onQuoteCard,
    required this.onHighlight,
    required this.onClear,
  });

  final ReaderPalette palette;
  final String magnifyLabel;
  final String meaningLabel;
  final String noteLabel;
  final String quoteLabel;
  final String highlightLabel;
  final String closeTooltip;
  final VoidCallback onMagnify;
  final VoidCallback onLookupMeaning;
  final VoidCallback onAddNote;
  final VoidCallback onQuoteCard;
  final VoidCallback onHighlight;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final divider = SizedBox(
      height: 20,
      child: VerticalDivider(width: 1, thickness: 1, color: palette.divider),
    );
    return Material(
      elevation: 6,
      shadowColor: Colors.black45,
      color: palette.surface.withValues(alpha: 0.96),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(999),
        side: BorderSide(color: palette.divider, width: 1.1),
      ),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _SelectionToolbarAction(
              icon: Icons.zoom_in_rounded,
              label: magnifyLabel,
              color: palette.accent,
              fontWeight: FontWeight.w700,
              onTap: onMagnify,
            ),
            divider,
            _SelectionToolbarAction(
              icon: Icons.auto_awesome_rounded,
              label: meaningLabel,
              color: palette.text,
              onTap: onLookupMeaning,
            ),
            divider,
            _SelectionToolbarAction(
              icon: Icons.border_color_rounded,
              label: highlightLabel,
              color: palette.text,
              onTap: onHighlight,
            ),
            divider,
            _SelectionToolbarAction(
              icon: Icons.note_add_outlined,
              label: noteLabel,
              color: palette.text,
              onTap: onAddNote,
            ),
            divider,
            _SelectionToolbarAction(
              icon: Icons.format_quote_rounded,
              label: quoteLabel,
              color: palette.text,
              onTap: onQuoteCard,
            ),
            divider,
            Semantics(
              button: true,
              label: closeTooltip,
              child: Tooltip(
                message: closeTooltip,
                child: InkWell(
                  onTap: onClear,
                  borderRadius: BorderRadius.circular(999),
                  child: SizedBox(
                    width: 40,
                    height: 44,
                    child: Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: palette.mutedText,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SelectionToolbarAction extends StatelessWidget {
  const _SelectionToolbarAction({
    required this.icon,
    required this.label,
    required this.color,
    this.fontWeight = FontWeight.w600,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final FontWeight fontWeight;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 17, color: color),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontFamily: 'Vazirmatn',
                fontSize: 13.5,
                fontWeight: fontWeight,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
