import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart' show PdfDocument, PdfImageExt;

import '../../../app/localization/app_strings.dart';
import '../../../app/theme/app_theme.dart';
import '../../../core/contracts/speech_engine.dart';
import '../../../core/models/app_settings.dart';
import '../../../core/utils/persian_text.dart';
import '../../../core/utils/text_chunker.dart';
import '../../../core/widgets/adaptive_content.dart';
import '../pdf_highlights.dart';
import '../reader_pdf_appearance.dart';
import '../reading_settings_sheet.dart';
import 'adaptive_document.dart';
import 'adaptive_extractor.dart';
import 'adaptive_paginator.dart';

/// Settings mutations the adaptive reader can request. The reader screen wires
/// these to the persisted settings controller.
class AdaptiveSettingsActions {
  const AdaptiveSettingsActions({
    this.updateTypography,
    this.setTheme,
    this.setWidthFactor,
    this.setSpeechRate,
    this.openPresets,
    this.resetSettings,
  });

  final void Function({
    double? fontScale,
    double? lineHeight,
    double? paragraphSpacing,
    double? readerMargin,
    String? fontFamily,
  })? updateTypography;
  final ValueChanged<ReaderThemeId>? setTheme;
  final ValueChanged<double>? setWidthFactor;
  final ValueChanged<double>? setSpeechRate;
  final VoidCallback? openPresets;
  final VoidCallback? resetSettings;
}

typedef AdaptivePageLoader = Future<AdaptivePageData> Function(
  int pageNumber,
  bool Function() isCancelled,
);

typedef AdaptiveSelectionCallback = void Function(
  AdaptiveReflowItem item,
  int start,
  int end,
);

/// Full Adaptive Reading Mode surface: progressive extraction -> real text
/// reflow pagination -> PageView.builder of lazily built pages.
///
/// Every persisted anchor (reading position, highlight, bookmark, note) points
/// at the original page and text range, never at a reflowed page number.
class AdaptiveReaderView extends StatefulWidget {
  const AdaptiveReaderView({
    super.key,
    this.document,
    this.pageLoader,
    this.sourcePageCount,
    this.documentId,
    required this.title,
    required this.initialPage,
    this.initialSourcePosition,
    this.initialAnchor,
    required this.settings,
    required this.palette,
    this.highlights = const [],
    this.actions = const AdaptiveSettingsActions(),
    this.onSourcePageChanged,
    this.onHighlightSelection,
    this.onLookupWord,
    this.onCreateQuote,
    this.onOpenOriginalPage,
    this.onAnchorChanged,
    this.onReadFromAnchor,
    this.speechState,
    this.speechSourcePage,
    this.speechBaseOffset = 0,
    this.sharedPageCache,
    this.sharedPaginationCache,
    this.extractor,
    this.onVirtualPageChanged,
    this.showStandaloneNavControls = false,
  }) : assert(document != null || (pageLoader != null && sourcePageCount != null));

  final PdfDocument? document;
  final AdaptivePageLoader? pageLoader;
  final int? sourcePageCount;
  final String? documentId;
  final String title;

  /// Original PDF page to open at when entering adaptive mode.
  final int initialPage;
  /// Normalized position in the original page when entering reflow.
  final Offset? initialSourcePosition;
  final AdaptiveAnchor? initialAnchor;
  final AppSettings settings;
  final ReaderPalette palette;
  final List<PdfHighlight> highlights;
  final AdaptiveSettingsActions actions;
  final ValueChanged<int>? onSourcePageChanged;
  final Future<void> Function(AdaptiveTextSelection selection)?
      onHighlightSelection;
  final void Function(String word, Offset globalAnchor, String contextText)?
      onLookupWord;
  final void Function(String selectedText, int sourcePage)? onCreateQuote;
  final ValueChanged<int>? onOpenOriginalPage;
  final ValueChanged<AdaptiveAnchor?>? onAnchorChanged;
  final ValueChanged<AdaptiveAnchor>? onReadFromAnchor;
  final SpeechState? speechState;
  final int? speechSourcePage;
  final int speechBaseOffset;
  final Map<int, AdaptivePageData>? sharedPageCache;
  final LinkedHashMap<String, AdaptivePaginationResult>? sharedPaginationCache;
  final AdaptiveExtractor? extractor;
  final void Function(int currentIndex, int totalPages)? onVirtualPageChanged;
  final bool showStandaloneNavControls;

  @override
  State<AdaptiveReaderView> createState() => AdaptiveReaderViewState();
}

class AdaptiveReaderViewState extends State<AdaptiveReaderView> {
  final PageController _pageController = PageController();
  late AdaptiveExtractor _extractor;

  final Map<int, AdaptivePageData> _pages = {};
  int _totalSourcePages = 0;
  int _extractionToken = 0;
  int _extractedCount = 0;
  bool _extractionDone = false;

  AdaptiveLayout? _activeLayout;
  AdaptivePaginationResult? _result;
  int _paginationToken = 0;
  bool _paginating = false;
  Timer? _layoutDebounce;

  // Pagination results are cached by extracted-content version + layout, so
  // toggling font size or rotating back and forth reuses the previous
  // pagination instead of re-measuring every block. Bounded LRU.
  late LinkedHashMap<String, AdaptivePaginationResult> _paginationCache;
  static const int _maxPaginationCacheEntries = 6;
  int _contentVersion = 0;

  Set<String> _hiddenHeaderFooterIds = const {};
  bool _showHeadersFooters = false;

  AdaptiveAnchor? _anchor;
  int _currentIndex = 0;
  int? _programmaticTarget;
  int _jumpRequest = 0;
  bool _userNavigated = false;

  // Page-turn swipe tracking. SelectableText claims horizontal drags with a
  // TapAndHorizontalDragGestureRecognizer that eagerly wins the gesture arena
  // on Android/iOS, which would otherwise block PageView swiping whenever the
  // gesture starts on text. A translucent gesture surface above the PageView
  // enters the arena first, drives the page drag itself, and rejects taps/long
  // presses so selection and buttons underneath keep working.
  double? _swipeStartPixels;
  double? _swipeStartGlobalX;
  int? _swipeStartPage;
  int? _swipeTargetPage;
  int _swipeGeneration = 0;
  bool _swipeActive = false;

  int get currentVirtualIndex => _currentIndex;
  int get totalVirtualPages => _result?.pages.length ?? 0;
  bool get canGoPreviousVirtual => totalVirtualPages > 0 && _currentIndex > 0;
  bool get canGoNextVirtual =>
      totalVirtualPages > 0 && _currentIndex + 1 < totalVirtualPages;

  /// Turns Reflow virtual pages without slide animation in Paper Mode / Reduce
  /// Motion, or smoothly otherwise. Returns true if the page moved.
  bool stepVirtualPage(int delta) {
    final result = _result;
    if (result == null || result.pages.isEmpty) return false;
    final target = (_currentIndex + delta).clamp(0, result.pages.length - 1);
    if (target == _currentIndex) return false;
    _swipeGeneration++;
    _swipeActive = false;
    _swipeTargetPage = null;
    if (_pageController.hasClients) {
      _pageController.jumpToPage(target);
    }
    _applyUserPage(target);
    return true;
  }

  String? _persistedDocumentId;
  AdaptiveAnchor? _savedAnchor;
  List<AdaptiveAnnotation> _annotations = [];
  Timer? _savePositionTimer;
  bool _disposed = false;
  final LinkedHashMap<String, ui.Image> _cropCache =
      LinkedHashMap<String, ui.Image>();
  final Map<String, Future<ui.Image?>> _cropJobs = {};
  static const int _maxCropCacheEntries = 10;

  @override
  void initState() {
    super.initState();
    _paginationCache = widget.sharedPaginationCache ??
        LinkedHashMap<String, AdaptivePaginationResult>();
    _extractor = widget.extractor ?? AdaptiveExtractor();
    _totalSourcePages = widget.sourcePageCount ??
        widget.document?.pages.length ??
        0;
    if (widget.sharedPageCache != null && widget.sharedPageCache!.isNotEmpty) {
      _pages.addAll(widget.sharedPageCache!);
      _extractedCount = _pages.length;
      _contentVersion = _pages.length;
      _hiddenHeaderFooterIds = detectRunningHeaderFooterBlockIds(_pages.values);
    }
    _persistedDocumentId = widget.documentId;
    if (widget.documentId != null) {
      unawaited(_loadPersistedState(widget.documentId!));
    }
    unawaited(_runExtraction());
  }

  @override
  void didUpdateWidget(covariant AdaptiveReaderView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final documentChanged = !identical(oldWidget.document, widget.document) ||
        oldWidget.pageLoader != widget.pageLoader;
    if (documentChanged) {
      _restartForDocument();
      return;
    }
    if (widget.documentId != _persistedDocumentId) {
      _persistedDocumentId = widget.documentId;
      _savedAnchor = null;
      _annotations = [];
      if (widget.documentId != null) {
        unawaited(_loadPersistedState(widget.documentId!));
      }
    }
    final nextSpeech = widget.speechState;
    final speechPage = widget.speechSourcePage;
    if (nextSpeech != null &&
        nextSpeech.isBusy &&
        speechPage != null &&
        nextSpeech.activeChunk != null &&
        oldWidget.speechState?.activeChunk != nextSpeech.activeChunk) {
      _followSpokenChunk(speechPage, nextSpeech.activeChunk!);
    }
  }

  void _followSpokenChunk(int sourcePage, TtsChunk chunk) {
    final result = _result;
    final data = _pages[sourcePage];
    if (result == null || data == null) return;
    final targetSourceOffset = (widget.speechBaseOffset + chunk.start).clamp(
      0,
      math.max(0, data.sourceText.length - 1),
    );
    for (var i = 0; i < result.pages.length; i++) {
      for (final item in result.pages[i].items) {
        if (item.sourcePage != sourcePage) continue;
        if (targetSourceOffset >= item.sourceStart &&
            targetSourceOffset < item.sourceEnd) {
          if (i != _currentIndex && !_swipeActive) {
            setState(() {
              _currentIndex = i;
              _anchor = item.anchorAt(
                (targetSourceOffset - item.sourceStart)
                    .clamp(0, item.text.length)
                    .toInt(),
              );
            });
            _jumpToIndex(i, programmatic: true);
            _notifyAnchor();
          }
          return;
        }
      }
    }
  }

  void _notifyAnchor() {
    widget.onAnchorChanged?.call(_anchor);
  }

  @override
  void dispose() {
    _disposed = true;
    _extractionToken++;
    _paginationToken++;
    _layoutDebounce?.cancel();
    _savePositionTimer?.cancel();
    _persistPositionNow();
    _clearCropCache();
    _pageController.dispose();
    _pages.clear();
    super.dispose();
  }

  void _clearCropCache() {
    for (final image in _cropCache.values) {
      image.dispose();
    }
    _cropCache.clear();
    _cropJobs.clear();
  }

  Future<ui.Image?> _loadRegionCrop(int sourcePage, Rect rect) {
    final document = widget.document;
    if (document == null ||
        _disposed ||
        sourcePage < 1 ||
        sourcePage > document.pages.length ||
        rect.width <= 0.01 ||
        rect.height <= 0.01) {
      return Future<ui.Image?>.value(null);
    }
    final key =
        '$sourcePage:${rect.left.toStringAsFixed(3)},${rect.top.toStringAsFixed(3)},'
        '${rect.right.toStringAsFixed(3)},${rect.bottom.toStringAsFixed(3)}';
    final existing = _cropCache.remove(key);
    if (existing != null) {
      _cropCache[key] = existing;
      return Future<ui.Image?>.value(existing);
    }
    return _cropJobs.putIfAbsent(key, () async {
      try {
        final page = document.pages[sourcePage - 1];
        if (_disposed || !identical(document, widget.document)) return null;
        final fullWidth = math.min(960.0, math.max(520.0, page.width * 1.4));
        final scale = page.width > 0 ? fullWidth / page.width : 1.0;
        final fullHeight = math.max(1.0, page.height * scale);
        final left = rect.left.clamp(0.0, 0.98);
        final top = rect.top.clamp(0.0, 0.98);
        final right = rect.right.clamp(left + 0.02, 1.0);
        final bottom = rect.bottom.clamp(top + 0.02, 1.0);
        final cropX = (left * fullWidth).floor().clamp(0, fullWidth.toInt() - 1);
        final cropY = (top * fullHeight).floor().clamp(0, fullHeight.toInt() - 1);
        final maxCropWidth = math.max(24, fullWidth.toInt() - cropX);
        final maxCropHeight = math.max(24, fullHeight.toInt() - cropY);
        final cropWidth = ((right - left) * fullWidth)
            .ceil()
            .clamp(24, maxCropWidth)
            .toInt();
        final cropHeight = ((bottom - top) * fullHeight)
            .ceil()
            .clamp(24, maxCropHeight)
            .toInt();
        final rendered = await page.render(
          x: cropX,
          y: cropY,
          width: cropWidth,
          height: cropHeight,
          fullWidth: fullWidth,
          fullHeight: fullHeight,
        );
        if (rendered == null) return null;
        try {
          if (_disposed || !identical(document, widget.document)) return null;
          final uiImage = await rendered.createImage();
          if (_disposed || !identical(document, widget.document)) {
            uiImage.dispose();
            return null;
          }
          _cropCache[key] = uiImage;
          while (_cropCache.length > _maxCropCacheEntries) {
            final oldestKey = _cropCache.keys.first;
            _cropCache.remove(oldestKey)?.dispose();
          }
          return uiImage;
        } finally {
          rendered.dispose();
        }
      } catch (_) {
        return null;
      } finally {
        _cropJobs.remove(key);
      }
    });
  }

  void _restartForDocument() {
    _extractionToken++;
    _paginationToken++;
    _layoutDebounce?.cancel();
    _savePositionTimer?.cancel();
    _pages.clear();
    _paginationCache.clear();
    _contentVersion++;
    _result = null;
    _paginating = false;
    _extractionDone = false;
    _extractedCount = 0;
    _anchor = null;
    _currentIndex = 0;
    _programmaticTarget = null;
    _jumpRequest++;
    _userNavigated = false;
    _cancelSwipe();
    _savedAnchor = null;
    _annotations = [];
    _clearCropCache();
    _persistedDocumentId = widget.documentId;
    _extractor = widget.extractor ?? AdaptiveExtractor();
    _totalSourcePages = widget.sourcePageCount ??
        widget.document?.pages.length ??
        0;
    if (_pageController.hasClients) {
      _pageController.jumpToPage(0);
    }
    if (widget.documentId != null) {
      unawaited(_loadPersistedState(widget.documentId!));
    }
    unawaited(_runExtraction());
  }

  // ---------------------------------------------------------------------------
  // Persistence
  // ---------------------------------------------------------------------------

  Future<void> _loadPersistedState(String documentId) async {
    AdaptiveAnchor? anchor;
    List<AdaptiveAnnotation> annotations = [];
    try {
      anchor = await AdaptivePositionStore.load(documentId);
    } catch (_) {
      anchor = null;
    }
    try {
      annotations = await AdaptiveAnnotationStore.loadForDocument(documentId);
    } catch (_) {
      annotations = [];
    }
    if (!mounted || _disposed || widget.documentId != documentId) return;
    setState(() {
      _savedAnchor = anchor;
      _annotations = annotations;
    });
    final saved = anchor;
    if (saved != null &&
        !_userNavigated &&
        _anchor == null &&
        _result != null &&
        saved.sourcePage == widget.initialPage) {
      _jumpToAnchor(saved);
    }
  }

  void _scheduleSavePosition() {
    _savePositionTimer?.cancel();
    _savePositionTimer = Timer(const Duration(milliseconds: 450), () {
      _persistPositionNow();
    });
  }

  void _persistPositionNow() {
    final documentId = widget.documentId;
    final anchor = _anchor;
    if (documentId == null || anchor == null) return;
    unawaited(AdaptivePositionStore.save(documentId, anchor).catchError((_) {}));
  }

  // ---------------------------------------------------------------------------
  // Progressive extraction
  // ---------------------------------------------------------------------------

  Future<void> _runExtraction() async {
    final token = ++_extractionToken;
    bool cancelled() => _disposed || !mounted || token != _extractionToken;
    final total = _totalSourcePages;
    if (total <= 0) {
      if (mounted && !cancelled()) {
        setState(() => _extractionDone = true);
      }
      return;
    }
    final start = widget.initialPage.clamp(1, total);
    // Extract the page the reader came from first, continue forward, and fill
    // earlier pages afterwards so the whole document becomes available while
    // the first page is shown as soon as possible.
    final order = <int>[
      for (var page = start; page <= total; page++) page,
      for (var page = start - 1; page >= 1; page--) page,
    ];

    var extracted = _pages.length;
    if (extracted > 0 && _result == null && _activeLayout != null) {
      await _repaginateWithActiveLayout();
    }
    var nextPaginateAt = math.max(1, extracted + 1);
    for (final pageNumber in order) {
      if (cancelled()) return;
      if (_pages.containsKey(pageNumber)) continue;
      AdaptivePageData data;
      try {
        data = await _loadPage(pageNumber, cancelled);
      } on AdaptiveExtractionCancelled {
        return;
      } catch (_) {
        if (cancelled()) return;
        data = _failedPage(pageNumber);
      }
      if (cancelled()) return;
      _pages[pageNumber] = data;
      final shared = widget.sharedPageCache;
      if (shared != null) {
        shared.remove(pageNumber);
        shared[pageNumber] = data;
        while (shared.length > 24) {
          shared.remove(shared.keys.first);
        }
      }
      _contentVersion++;
      _paginationCache.clear();
      _hiddenHeaderFooterIds = detectRunningHeaderFooterBlockIds(_pages.values);
      extracted++;
      if (mounted) {
        setState(() => _extractedCount = extracted);
      }
      final isLast = extracted >= total;
      if (extracted >= nextPaginateAt || isLast) {
        nextPaginateAt = extracted + math.max(1, extracted ~/ 2);
        await _repaginateWithActiveLayout();
        if (cancelled()) return;
        await Future<void>.delayed(Duration.zero);
      }
      if (isLast) break;
    }
    if (cancelled()) return;
    if (mounted) {
      _hiddenHeaderFooterIds = detectRunningHeaderFooterBlockIds(_pages.values);
      setState(() {
        _extractionDone = true;
        _extractedCount = math.max(_extractedCount, total);
      });
    }
  }

  Future<AdaptivePageData> _loadPage(
    int pageNumber,
    bool Function() cancelled,
  ) async {
    if (widget.pageLoader != null) {
      return widget.pageLoader!(pageNumber, cancelled);
    }
    final document = widget.document!;
    try {
      return await _extractor.extractPage(
        document,
        pageNumber,
        isCancelled: cancelled,
      );
    } on AdaptiveExtractionCancelled {
      rethrow;
    } catch (_) {
      if (cancelled()) throw const AdaptiveExtractionCancelled();
      return _failedPage(pageNumber);
    }
  }

  AdaptivePageData _failedPage(int pageNumber) => buildAdaptivePageFromGeometry(
        pageNumber: pageNumber,
        pageWidth: 612,
        pageHeight: 792,
        pageRtl: true,
        lines: const [],
        forcedFallback: AdaptiveFallbackKind.failedPage,
      );

  // ---------------------------------------------------------------------------
  // Layout + pagination
  // ---------------------------------------------------------------------------

  AdaptiveLayout _computeLayout(Size size) {
    final settings = widget.settings;
    final margin = settings.readerMargin.clamp(8.0, 72.0);
    final verticalPadding = (margin * 0.5).clamp(6.0, 28.0);
    final maxWidth = math.min(kReadingMaxWidth, 720.0);
    // The horizontal gutter is derived from the margin below, so the usable
    // width must never exceed what is left after that gutter on narrow screens.
    final available = math.max(
      80.0,
      size.width - math.max(margin, verticalPadding) * 2,
    );
    final scaledMaxWidth = math.max(
      180.0,
      maxWidth * settings.readerWidthFactor.clamp(0.55, 1.0),
    );
    final width = math.min(available, scaledMaxWidth);
    final height = math.max(80.0, size.height - verticalPadding * 2);
    return AdaptiveLayout(
      fontSize: MediaQuery.textScalerOf(context)
          .scale((18.0 * settings.fontScale).clamp(12.0, 88.0)),
      lineHeight: settings.lineHeight.clamp(1.2, 3.2),
      paragraphSpacing: settings.paragraphSpacing.clamp(4.0, 64.0),
      fontFamily: settings.readerFontFamily,
      contentWidth: width,
      contentHeight: height,
      verticalPadding: verticalPadding,
    );
  }

  void _syncLayout(AdaptiveLayout layout) {
    if (_activeLayout == layout) return;
    _activeLayout = layout;
    _layoutDebounce?.cancel();
    // First layout paginates immediately; later changes (sliders, rotation)
    // are coalesced briefly so intermediate layouts never pile up.
    final delay = _result == null
        ? Duration.zero
        : const Duration(milliseconds: 140);
    _layoutDebounce = Timer(delay, () {
      if (!mounted || _disposed) return;
      final current = _activeLayout;
      if (current == null) return;
      unawaited(_startPagination(current));
    });
  }

  Future<void> _repaginateWithActiveLayout() async {
    final layout = _activeLayout;
    if (layout == null) return;
    await _startPagination(layout);
  }

  String _paginationCacheKey(AdaptiveLayout layout) =>
      'v$_contentVersion|dir=${widget.settings.language.code}|'
      'hf=$_showHeadersFooters:${_hiddenHeaderFooterIds.length}|'
      '${layout.fontSize}|${layout.lineHeight}|'
      '${layout.paragraphSpacing}|${layout.fontFamily}|'
      '${layout.contentWidth}|${layout.contentHeight}|'
      '${layout.verticalPadding}';

  Future<void> _startPagination(AdaptiveLayout layout) async {
    if (_pages.isEmpty) return;
    final token = ++_paginationToken;
    final cacheKey = _paginationCacheKey(layout);
    final cached = _paginationCache.remove(cacheKey);
    if (cached != null) {
      _paginationCache[cacheKey] = cached;
      if (mounted && !_disposed && token == _paginationToken) {
        _applyPagination(cached);
      }
      return;
    }
    final sourcePages = _pages.values.toList()
      ..sort((a, b) => a.pageNumber.compareTo(b.pageNumber));
    if (mounted && !_paginating) {
      setState(() => _paginating = true);
    }
    AdaptivePaginationResult? next;
    final hiddenIds =
        _showHeadersFooters ? const <String>{} : _hiddenHeaderFooterIds;
    try {
      next = await paginateAdaptiveDocumentAsync(
        sourcePages: sourcePages,
        layout: layout,
        hiddenBlockIds: hiddenIds,
        isCancelled: () => _disposed || token != _paginationToken,
      );
    } catch (_) {
      next = null;
    }
    if (!mounted || _disposed || token != _paginationToken) return;
    if (next == null) {
      setState(() => _paginating = false);
      return;
    }
    _paginationCache.remove(cacheKey);
    _paginationCache[cacheKey] = next;
    while (_paginationCache.length > _maxPaginationCacheEntries) {
      _paginationCache.remove(_paginationCache.keys.first);
    }
    _applyPagination(next);
  }

  void _applyPagination(AdaptivePaginationResult result) {
    if (result.pages.isEmpty) {
      setState(() {
        _result = result;
        _paginating = false;
      });
      return;
    }

    AdaptiveAnchor? desired = _anchor ?? widget.initialAnchor;
    final point = widget.initialSourcePosition;
    if (desired == null && point != null) {
      final page = _pages[widget.initialPage];
      if (page == null) return;
      desired = adaptiveAnchorForSourcePosition(page, point);
    }
    if (desired == null &&
        _savedAnchor != null &&
        _savedAnchor!.sourcePage == widget.initialPage) {
      desired = _savedAnchor;
    }
    desired ??= adaptiveAnchorForSourcePage(result, widget.initialPage);
    int target;
    if (desired != null) {
      target = adaptivePageIndexForAnchor(result, desired) ??
          adaptivePageIndexForSourcePage(result, desired.sourcePage);
    } else {
      target = adaptivePageIndexForSourcePage(result, widget.initialPage);
    }
    target = target.clamp(0, result.pages.length - 1);

    final previousAnchor = _anchor;
    AdaptiveAnchor? resolvedAnchor = previousAnchor;
    if (resolvedAnchor == null) {
      final exact = desired == null
          ? null
          : adaptivePageIndexForAnchor(result, desired);
      resolvedAnchor = (desired != null && exact != null)
          ? desired
          : adaptiveAnchorForPageIndex(result, target) ??
              result.pages[target].startAnchor;
    }

    var pageChanged = false;
    setState(() {
      _result = result;
      _paginating = false;
      _currentIndex = target;
      _anchor = resolvedAnchor;
      pageChanged = resolvedAnchor != null &&
          resolvedAnchor.sourcePage != widget.initialPage;
    });
    _jumpToIndex(target, programmatic: true);
    _notifyAnchor();
    widget.onVirtualPageChanged?.call(target, result.pages.length);
    if (pageChanged && resolvedAnchor != null) {
      widget.onSourcePageChanged?.call(resolvedAnchor.sourcePage);
    }
    _scheduleSavePosition();
  }

  void _cancelSwipe() {
    _swipeGeneration++;
    _swipeActive = false;
    _swipeStartPixels = null;
    _swipeStartPage = null;
    _swipeTargetPage = null;
  }

  void _jumpToIndex(int index, {bool programmatic = false}) {
    // Each jump gets a generation so a stale post-frame callback from an
    // earlier pagination pass cannot clear a newer programmatic target and make
    // that jump look like a user swipe.
    final request = ++_jumpRequest;
    _cancelSwipe();
    _programmaticTarget = programmatic ? index : null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _disposed || request != _jumpRequest) return;
      if (!_pageController.hasClients) return;
      final result = _result;
      if (result != null && (index < 0 || index >= result.pages.length)) {
        _programmaticTarget = null;
        return;
      }
      final current = _pageController.page?.round();
      if (current == index) {
        _programmaticTarget = null;
        return;
      }
      try {
        _pageController.jumpToPage(index);
      } catch (_) {
        _programmaticTarget = null;
      }
    });
  }

  void _handlePageChanged(int index) {
    // Mid-swipe page changes are reported once the page-turn animation
    // settles, so drags that snap back never look like user navigation.
    if (_swipeActive) return;
    if (_programmaticTarget == index) {
      _programmaticTarget = null;
      _currentIndex = index;
      return;
    }
    _programmaticTarget = null;
    _applyUserPage(index);
  }

  void _applyUserPage(int index) {
    final result = _result;
    if (result == null || index < 0 || index >= result.pages.length) return;
    _userNavigated = true;
    _programmaticTarget = null;
    final anchor = result.pages[index].startAnchor;
    setState(() {
      _currentIndex = index;
      if (anchor != null) _anchor = anchor;
    });
    if (anchor != null) {
      _notifyAnchor();
      widget.onVirtualPageChanged?.call(index, result.pages.length);
      widget.onSourcePageChanged?.call(anchor.sourcePage);
      _scheduleSavePosition();
      final fa = widget.settings.language == AppLanguage.fa;
      unawaited(
        SemanticsService.sendAnnouncement(
          View.of(context),
          '${context.strings['page']} ${fa ? toPersianDigits('${index + 1}') : index + 1}'
          ' ${context.strings['of']} '
          '${fa ? toPersianDigits('${result.pages.length}') : result.pages.length}',
          fa ? TextDirection.rtl : TextDirection.ltr,
        ),
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Page-turn swipes
  // ---------------------------------------------------------------------------

  void _handleSwipeStart(DragStartDetails details) {
    final result = _result;
    if (_paginating ||
        result == null ||
        result.pages.length < 2 ||
        !_pageController.hasClients) {
      _swipeStartPixels = null;
      _swipeStartGlobalX = null;
      _swipeStartPage = null;
      return;
    }
    final position = _pageController.position;
    if (!position.hasViewportDimension || !position.hasPixels) {
      _swipeStartPixels = null;
      _swipeStartGlobalX = null;
      _swipeStartPage = null;
      return;
    }
    _programmaticTarget = null;
    _swipeStartPixels = position.pixels;
    _swipeStartGlobalX = details.globalPosition.dx;
    _swipeStartPage = _pageController.page?.round() ?? _currentIndex;
    _swipeActive = true;
  }

  void _handleSwipeUpdate(DragUpdateDetails details) {
    if (widget.settings.paperMode ||
        widget.settings.reduceMotion ||
        (MediaQuery.maybeDisableAnimationsOf(context) ?? false)) {
      return;
    }
    final start = _swipeStartPixels;
    if (start == null || !_pageController.hasClients) return;
    final position = _pageController.position;
    if (!position.hasPixels || !position.hasViewportDimension) return;
    final delta = details.primaryDelta ?? 0;
    if (delta == 0) return;
    // Same convention as Flutter's ScrollDragController: on a reversed axis
    // (RTL horizontal) dragging toward the start of the line moves the offset
    // backwards.
    final reversed = axisDirectionIsReversed(position.axisDirection);
    final next = (position.pixels + (reversed ? delta : -delta))
        .clamp(position.minScrollExtent, position.maxScrollExtent);
    if (next != position.pixels) {
      _pageController.jumpTo(next);
    }
  }

  void _handleSwipeEnd(DragEndDetails details) {
    final startPixels = _swipeStartPixels;
    final startGlobalX = _swipeStartGlobalX;
    final startPage = _swipeStartPage;
    _swipeStartPixels = null;
    _swipeStartGlobalX = null;
    _swipeStartPage = null;
    final result = _result;
    if (startPixels == null ||
        startPage == null ||
        result == null ||
        result.pages.isEmpty ||
        !_pageController.hasClients) {
      _swipeActive = false;
      return;
    }
    final position = _pageController.position;
    if (!position.hasPixels || !position.hasViewportDimension) {
      _swipeActive = false;
      return;
    }
    final reversed = axisDirectionIsReversed(position.axisDirection);
    final primaryVelocity = details.primaryVelocity ?? 0;
    // Positive logical velocity advances to the next reflow page on both LTR
    // and RTL layouts.
    final logicalVelocity = reversed ? primaryVelocity : -primaryVelocity;
    final isStaticTurn = widget.settings.paperMode ||
        widget.settings.reduceMotion ||
        (MediaQuery.maybeDisableAnimationsOf(context) ?? false);
    final rawDx = startGlobalX == null
        ? 0.0
        : (details.globalPosition.dx - startGlobalX);
    final logicalDx = reversed ? rawDx : -rawDx;
    final distance = isStaticTurn ? 0.0 : (position.pixels - startPixels);
    final viewport = position.viewportDimension;
    const flingVelocity = 280.0;
    var target = startPage;
    if (logicalVelocity > flingVelocity) {
      target = startPage + 1;
    } else if (logicalVelocity < -flingVelocity) {
      target = startPage - 1;
    } else if (isStaticTurn && logicalDx > 48.0) {
      target = startPage + 1;
    } else if (isStaticTurn && logicalDx < -48.0) {
      target = startPage - 1;
    } else if (!isStaticTurn && distance > viewport * 0.22) {
      target = startPage + 1;
    } else if (!isStaticTurn && distance < -viewport * 0.22) {
      target = startPage - 1;
    }
    target = target.clamp(0, result.pages.length - 1);
    _settleSwipe(target, startPage);
  }

  void _handleSwipeCancel() {
    final startPage = _swipeStartPage;
    _swipeStartPixels = null;
    _swipeStartGlobalX = null;
    _swipeStartPage = null;
    final result = _result;
    if (startPage == null ||
        result == null ||
        startPage < 0 ||
        startPage >= result.pages.length ||
        !_pageController.hasClients) {
      _swipeActive = false;
      return;
    }
    _settleSwipe(startPage, startPage);
  }

  void _settleSwipe(int target, int startPage) {
    final noAnimation = widget.settings.paperMode ||
        widget.settings.reduceMotion ||
        (MediaQuery.maybeDisableAnimationsOf(context) ?? false);
    if (noAnimation) {
      _swipeTargetPage = null;
      _swipeActive = false;
      if (_pageController.hasClients) {
        _pageController.jumpToPage(target);
      }
      if (target != _currentIndex) {
        _applyUserPage(target);
      }
      return;
    }
    final generation = _swipeGeneration;
    _swipeTargetPage = target;
    final distance = (target - startPage).abs();
    final duration = Duration(milliseconds: 200 + 80 * distance);
    unawaited(
      _pageController
          .animateToPage(
            target,
            duration: duration,
            curve: Curves.easeOutCubic,
          )
          .then<void>((_) {
            if (_disposed || !mounted) return;
            if (generation != _swipeGeneration ||
                _swipeTargetPage != target) {
              return;
            }
            _swipeTargetPage = null;
            _swipeActive = false;
            if (target != _currentIndex) {
              _applyUserPage(target);
            }
          })
          .catchError((Object _) {}),
    );
  }

  void _jumpToAnchor(AdaptiveAnchor anchor) {
    final result = _result;
    if (result == null || result.pages.isEmpty) return;
    final index = adaptivePageIndexForAnchor(result, anchor);
    if (index == null) return;
    final clamped = index.clamp(0, result.pages.length - 1);
    setState(() {
      _anchor = anchor;
      _currentIndex = clamped;
    });
    _jumpToIndex(clamped, programmatic: true);
    _scheduleSavePosition();
  }

  // ---------------------------------------------------------------------------
  // Settings actions
  // ---------------------------------------------------------------------------

  void _applyTypography({
    double? fontScale,
    double? lineHeight,
    double? paragraphSpacing,
    double? readerMargin,
    String? fontFamily,
  }) {
    widget.actions.updateTypography?.call(
      fontScale: fontScale,
      lineHeight: lineHeight,
      paragraphSpacing: paragraphSpacing,
      readerMargin: readerMargin,
      fontFamily: fontFamily,
    );
  }

  Future<void> _openSettingsSheet() async {
    if (!mounted) return;
    await showReadingSettingsPanel(
      context: context,
      settings: widget.settings,
      strings: context.strings,
      fa: widget.settings.language == AppLanguage.fa,
      onFontScale: (value) => _applyTypography(fontScale: value),
      onLineHeight: (value) => _applyTypography(lineHeight: value),
      onMargin: (value) => _applyTypography(readerMargin: value),
      onWidthFactor: widget.actions.setWidthFactor,
      onFontFamily: (value) => _applyTypography(fontFamily: value),
      onTheme: (value) => widget.actions.setTheme?.call(value),
      onSpeechRate: widget.actions.setSpeechRate,
      onOpenPresets: widget.actions.openPresets,
      onResetSettings: widget.actions.resetSettings,
    );
  }

  // ---------------------------------------------------------------------------
  // Highlights, quotes, word lookup
  // ---------------------------------------------------------------------------

  void _highlightFromSelection(
    AdaptiveReflowItem item,
    int start,
    int end,
  ) {
    final callback = widget.onHighlightSelection;
    if (callback == null) return;
    final text = item.text.substring(start, end).trim();
    if (text.isEmpty) return;
    final rects = item.rectsForRange(start, end);
    if (rects.isEmpty) return;
    unawaited(callback(AdaptiveTextSelection(
      blockId: item.blockId,
      sourcePage: item.sourcePage,
      blockStart: item.blockStart + start,
      blockEnd: item.blockStart + end,
      pageStart: item.sourceStart + start,
      pageEnd: item.sourceStart + end,
      text: text,
      rects: rects,
    )));
  }

  void _createQuoteFromSelection(AdaptiveReflowItem item, int start, int end) {
    final callback = widget.onCreateQuote;
    if (callback == null) return;
    final text = item.text.substring(start, end).trim();
    if (text.isEmpty) return;
    callback(text, item.sourcePage);
  }

  void _lookupFromSelection(
    AdaptiveReflowItem item,
    int start,
    int end,
    Offset anchor,
  ) {
    final callback = widget.onLookupWord;
    if (callback == null) return;
    final text = item.text.substring(start, end).trim();
    if (text.isEmpty) return;
    callback(text, anchor, item.text);
  }

  // ---------------------------------------------------------------------------
  // Bookmarks + notes
  // ---------------------------------------------------------------------------

  AdaptiveAnchor? get _currentAnchor {
    final anchor = _anchor;
    if (anchor != null) return anchor;
    final result = _result;
    if (result == null || result.pages.isEmpty) return null;
    return adaptiveAnchorForPageIndex(
      result,
      _currentIndex.clamp(0, result.pages.length - 1),
    );
  }

  bool _bookmarkCovers(AdaptiveAnchor bookmark, AdaptiveAnchor position) {
    if (bookmark.sourcePage != position.sourcePage) return false;
    final end = math.max(bookmark.sourceEnd, bookmark.sourceStart + 1);
    return position.sourceStart >= bookmark.sourceStart &&
        position.sourceStart < end;
  }

  bool get _isCurrentAnchorBookmarked {
    final anchor = _currentAnchor;
    if (anchor == null) return false;
    return _annotations.any(
      (item) =>
          item.kind == AdaptiveAnnotationKind.bookmark &&
          _bookmarkCovers(item.anchor, anchor),
    );
  }

  Future<void> _toggleBookmark() async {
    final documentId = widget.documentId;
    final anchor = _currentAnchor;
    if (documentId == null || anchor == null) return;
    final strings = context.strings;
    final existing = _annotations.where(
      (item) =>
          item.kind == AdaptiveAnnotationKind.bookmark &&
          _bookmarkCovers(item.anchor, anchor),
    );
    if (existing.isNotEmpty) {
      for (final annotation in existing.toList()) {
        try {
          await AdaptiveAnnotationStore.remove(documentId, annotation.id);
        } catch (_) {
          if (mounted) _showMessage(strings['adaptive_annotation_save_failed']);
          return;
        }
        if (!mounted) return;
        setState(() => _annotations.removeWhere((a) => a.id == annotation.id));
      }
      _showMessage(strings['adaptive_annotation_removed']);
      return;
    }
    final bookmark = AdaptiveAnnotation(
      id: createAdaptiveAnnotationId(AdaptiveAnnotationKind.bookmark),
      kind: AdaptiveAnnotationKind.bookmark,
      anchor: anchor,
      createdAt: DateTime.now(),
    );
    final ok = await _saveAnnotation(documentId, bookmark);
    if (ok && mounted) _showMessage(strings['adaptive_bookmark_saved']);
  }

  Future<bool> _saveAnnotation(
    String documentId,
    AdaptiveAnnotation annotation,
  ) async {
    try {
      await AdaptiveAnnotationStore.save(documentId, annotation);
    } catch (_) {
      if (mounted) {
        _showMessage(context.strings['adaptive_annotation_save_failed']);
      }
      return false;
    }
    if (!mounted) return true;
    setState(() {
      final index = _annotations.indexWhere((item) => item.id == annotation.id);
      if (index >= 0) {
        _annotations[index] = annotation;
      } else {
        _annotations.add(annotation);
      }
    });
    return true;
  }

  Future<void> _addNoteForSelection(
    AdaptiveReflowItem item,
    int start,
    int end,
  ) async {
    final documentId = widget.documentId;
    if (documentId == null) return;
    final selected = item.text.substring(start, end).trim();
    if (selected.isEmpty) return;
    final strings = context.strings;
    final controller = TextEditingController();
    final note = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(strings['adaptive_note_title']),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '«${excerptForText(selected, maxCharacters: 140)}»',
              style: TextStyle(
                fontSize: 14,
                height: 1.6,
                color: widget.palette.mutedText,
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
    if (note == null || note.trim().isEmpty || !mounted) return;
    final annotation = AdaptiveAnnotation(
      id: createAdaptiveAnnotationId(AdaptiveAnnotationKind.note),
      kind: AdaptiveAnnotationKind.note,
      anchor: AdaptiveAnchor(
        blockId: item.blockId,
        blockOffset: item.blockStart + start,
        sourcePage: item.sourcePage,
        sourceStart: item.sourceStart + start,
        sourceEnd: item.sourceStart + end,
        quote: excerptForText(selected),
      ),
      createdAt: DateTime.now(),
      note: note.trim(),
    );
    final ok = await _saveAnnotation(documentId, annotation);
    if (ok && mounted) _showMessage(strings['adaptive_note_saved']);
  }

  Future<void> _openAnnotationsSheet() async {
    if (!mounted) return;
    final strings = context.strings;
    final fa = widget.settings.language == AppLanguage.fa;
    await showAdaptiveAnnotationsModal(
      context: context,
      annotations: List<AdaptiveAnnotation>.of(_annotations),
      palette: widget.palette,
      strings: strings,
      fa: fa,
      onJump: _jumpToAnchor,
      onDelete: (annotation) async {
        final documentId = widget.documentId;
        if (documentId == null) return false;
        try {
          await AdaptiveAnnotationStore.remove(documentId, annotation.id);
        } catch (_) {
          if (mounted) {
            _showMessage(strings['adaptive_annotation_save_failed']);
          }
          return false;
        }
        if (!mounted) return false;
        setState(() {
          _annotations.removeWhere((item) => item.id == annotation.id);
        });
        _showMessage(strings['adaptive_annotation_removed']);
        return true;
      },
    );
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final fa = widget.settings.language == AppLanguage.fa;
    final palette = widget.palette;
    return ColoredBox(
      color: palette.background,
      child: Column(
        children: [
          _buildToolbar(context, strings, fa),
          if (_hiddenHeaderFooterIds.isNotEmpty)
            Container(
              color: palette.surface,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Row(
                children: [
                  Icon(
                    Icons.layers_clear_outlined,
                    size: 16,
                    color: palette.mutedText,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      strings['adaptive_headers_hidden'],
                      style: TextStyle(
                        fontFamily: 'Vazirmatn',
                        fontSize: 12,
                        color: palette.mutedText,
                      ),
                    ),
                  ),
                  TextButton(
                    key: const ValueKey('adaptive_headers_toggle'),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    onPressed: () {
                      setState(() => _showHeadersFooters = !_showHeadersFooters);
                      unawaited(_repaginateWithActiveLayout());
                    },
                    child: Text(
                      _showHeadersFooters
                          ? strings['adaptive_headers_hide']
                          : strings['adaptive_headers_show'],
                    ),
                  ),
                ],
              ),
            ),
          if (!_extractionDone &&
              _totalSourcePages > 0 &&
              !widget.settings.paperMode)
            Semantics(
              label: strings['adaptive_preparing'],
              child: LinearProgressIndicator(
                minHeight: 2.5,
                value: _extractedCount / _totalSourcePages,
                backgroundColor: palette.divider,
                color: palette.accent,
              ),
            ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final layout = _computeLayout(constraints.biggest);
                _syncLayout(layout);
                return _buildBody(context, strings);
              },
            ),
          ),
          if (widget.showStandaloneNavControls)
            _buildStandaloneNavFooter(context, strings, fa),
        ],
      ),
    );
  }

  Widget _buildToolbar(
    BuildContext context,
    AppStrings strings,
    bool fa,
  ) {
    final palette = widget.palette;
    final result = _result;
    final anchor = _currentAnchor;
    final sourcePage = anchor?.sourcePage ?? widget.initialPage;
    final sourceCount = _totalSourcePages > 0
        ? _totalSourcePages
        : (result?.sourcePageCount ?? 0);
    String number(int value) => fa ? toPersianDigits('$value') : '$value';
    final reflowLabel = result == null || result.pages.isEmpty
        ? strings['reader_reflow']
        : '${strings['page']} ${number(_currentIndex.clamp(0, result.pages.length - 1) + 1)}'
            ' ${strings['of']} ${number(result.pages.length)}';
    final sourceLabel = sourceCount > 0
        ? '${strings['adaptive_original_page_chip']} ${number(sourcePage)}'
            ' ${strings['of']} ${number(sourceCount)}'
        : '';
    final currentPage = result == null || result.pages.isEmpty
        ? null
        : result.pages[_currentIndex.clamp(0, result.pages.length - 1)];
    final ocrPage = currentPage != null &&
        currentPage.items.any(
          (item) => item.pageSource == AdaptivePageSource.ocr,
        );
    final ocrConf = _pages[sourcePage]?.averageOcrConfidence(
      excludeBlockIds: _showHeadersFooters ? const {} : _hiddenHeaderFooterIds,
    );
    final lowOcrConfidence = ocrPage && ocrConf != null && ocrConf < 0.65;
    final bookmarked = _isCurrentAnchorBookmarked;

    return Container(
      decoration: BoxDecoration(
        color: palette.surface,
        border: Border(bottom: BorderSide(color: palette.divider)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: Row(
        children: [
          IconButton(
            key: const ValueKey('adaptive_settings_button'),
            tooltip: strings['adaptive_settings'],
            onPressed: _openSettingsSheet,
            icon: const Icon(Icons.tune_rounded),
          ),
          IconButton(
            key: const ValueKey('adaptive_bookmark_button'),
            tooltip: bookmarked
                ? strings['adaptive_bookmark_remove']
                : strings['adaptive_bookmark_add'],
            onPressed: widget.documentId == null
                ? null
                : () => unawaited(_toggleBookmark()),
            icon: Icon(
              bookmarked
                  ? Icons.bookmark_rounded
                  : Icons.bookmark_border_rounded,
            ),
          ),
          IconButton(
            key: const ValueKey('adaptive_annotations_button'),
            tooltip: strings['adaptive_annotations'],
            onPressed: _openAnnotationsSheet,
            icon: Badge(
              isLabelVisible: _annotations.isNotEmpty,
              label: Text(number(_annotations.length)),
              child: const Icon(Icons.format_list_bulleted_rounded),
            ),
          ),
          Expanded(
            child: Semantics(
              liveRegion: true,
              label: '$reflowLabel'
                  '${sourceLabel.isEmpty ? '' : ' • $sourceLabel'}'
                  '${ocrPage ? ' • ${strings['adaptive_ocr_page_notice']}' : ''}',
              excludeSemantics: true,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    reflowLabel,
                    key: const ValueKey('adaptive_page_indicator'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textDirection: fa ? TextDirection.rtl : TextDirection.ltr,
                    style: TextStyle(
                      fontFamily: 'Vazirmatn',
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: palette.text,
                    ),
                  ),
                  if (sourceLabel.isNotEmpty)
                    Tooltip(
                      message: lowOcrConfidence
                          ? strings['adaptive_ocr_low_confidence']
                          : '',
                      child: Text(
                        lowOcrConfidence
                            ? '$sourceLabel • ${strings['adaptive_ocr_low_badge']}'
                            : (ocrPage ? '$sourceLabel • OCR' : sourceLabel),
                        key: const ValueKey('adaptive_source_indicator'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textDirection:
                            fa ? TextDirection.rtl : TextDirection.ltr,
                        style: TextStyle(
                          fontFamily: 'Vazirmatn',
                          fontSize: 11.5,
                          color: lowOcrConfidence
                              ? Theme.of(context).colorScheme.error
                              : (ocrPage ? palette.accent : palette.mutedText),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          IconButton(
            key: const ValueKey('adaptive_original_button'),
            tooltip: strings['adaptive_open_original_page'],
            onPressed: widget.onOpenOriginalPage == null
                ? null
                : () => widget.onOpenOriginalPage!(sourcePage),
            icon: const Icon(Icons.picture_as_pdf_outlined),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(BuildContext context, AppStrings strings) {
    final palette = widget.palette;
    final result = _result;
    if (result == null || result.pages.isEmpty) {
      final busy = !_extractionDone || _paginating;
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (busy) ...[
                if (widget.settings.paperMode)
                  Icon(
                    Icons.menu_book_outlined,
                    size: 48,
                    color: palette.accent,
                  )
                else
                  CircularProgressIndicator(color: palette.accent),
                const SizedBox(height: 16),
              ] else ...[
                Icon(
                  Icons.text_snippet_outlined,
                  size: 52,
                  color: palette.mutedText,
                ),
                const SizedBox(height: 12),
              ],
              Semantics(
                liveRegion: true,
                child: Text(
                  busy
                      ? strings['adaptive_preparing']
                      : strings['adaptive_empty_page'],
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'Vazirmatn',
                    fontSize: 16,
                    height: 1.7,
                    color: palette.mutedText,
                  ),
                ),
              ),
              if (busy && _totalSourcePages > 0) ...[
                const SizedBox(height: 8),
                Text(
                  '${strings['page']} '
                  '${widget.settings.language == AppLanguage.fa ? toPersianDigits('$_extractedCount') : _extractedCount}'
                  ' ${strings['of']} '
                  '${widget.settings.language == AppLanguage.fa ? toPersianDigits('$_totalSourcePages') : _totalSourcePages}',
                  style: TextStyle(
                    fontFamily: 'Vazirmatn',
                    fontSize: 13,
                    color: palette.mutedText,
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    final pageCount = result.pages.length;
    return Stack(
      children: [
        PageView.builder(
          key: const ValueKey('adaptive_page_view'),
          controller: _pageController,
          // Page turns are driven by the swipe surface above so the gesture
          // can start on selectable text without the text selection recognizer
          // swallowing it.
          physics: const NeverScrollableScrollPhysics(),
          itemCount: pageCount,
          onPageChanged: _handlePageChanged,
          itemBuilder: (context, index) {
            final page = result.pages[index];
            return _AdaptiveReflowPageView(
              key: ValueKey('adaptive-page-$index'),
              result: result,
              pageIndex: index,
              page: page,
              palette: palette,
              strings: strings,
              fa: widget.settings.language == AppLanguage.fa,
              settings: widget.settings,
              highlights: widget.highlights,
              speechState: widget.speechState,
              speechSourcePage: widget.speechSourcePage,
              speechBaseOffset: widget.speechBaseOffset,
              loadRegionCrop: widget.document == null ? null : _loadRegionCrop,
              onHighlightRange: widget.onHighlightSelection == null
                  ? null
                  : _highlightFromSelection,
              onCreateQuote: widget.onCreateQuote == null
                  ? null
                  : _createQuoteFromSelection,
              onLookupWord: widget.onLookupWord == null
                  ? null
                  : _lookupFromSelection,
              onReadFromAnchor: widget.onReadFromAnchor,
              onAddNote: widget.documentId == null
                  ? null
                  : (item, start, end) =>
                      unawaited(_addNoteForSelection(item, start, end)),
              onOpenOriginalPage: widget.onOpenOriginalPage,
            );
          },
        ),
        // Translucent gesture surface above the page content. It only claims
        // horizontal drags; taps, long presses and selection handles fall
        // through to the widgets underneath. Disabled during TalkBack/VoiceOver
        // in Paper Mode so touch exploration swipes remain unobstructed.
        Positioned.fill(
          child: ExcludeSemantics(
            child: (widget.settings.paperMode &&
                    (MediaQuery.maybeAccessibleNavigationOf(context) ?? false))
                ? const SizedBox.expand()
                : GestureDetector(
                    key: const ValueKey('adaptive_swipe_surface'),
                    behavior: HitTestBehavior.translucent,
                    onHorizontalDragStart: _handleSwipeStart,
                    onHorizontalDragUpdate: _handleSwipeUpdate,
                    onHorizontalDragEnd: _handleSwipeEnd,
                    onHorizontalDragCancel: _handleSwipeCancel,
                    child: const SizedBox.expand(),
                  ),
          ),
        ),
        if (_paginating && !widget.settings.paperMode)
          Positioned(
            top: 8,
            left: 0,
            right: 0,
            child: Center(
              child: Semantics(
                label: strings['adaptive_preparing'],
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: palette.accent,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildStandaloneNavFooter(
    BuildContext context,
    AppStrings strings,
    bool fa,
  ) {
    final palette = widget.palette;
    final total = totalVirtualPages;
    final current = total > 0 ? (_currentIndex.clamp(0, total - 1) + 1) : 0;
    final targetSize = Size(
      widget.settings.minTargetDp.clamp(48.0, 64.0),
      widget.settings.minTargetDp.clamp(48.0, 64.0),
    );
    final label = total > 0
        ? '${strings['page']} ${fa ? toPersianDigits('$current') : current}'
            ' ${strings['of']} ${fa ? toPersianDigits('$total') : total}'
        : strings['adaptive_preparing'];
    return Container(
      key: const ValueKey('adaptive_paper_nav_footer'),
      decoration: BoxDecoration(
        color: palette.surface,
        border: Border(top: BorderSide(color: palette.divider)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          Flexible(
            child: FilledButton.tonalIcon(
              key: const ValueKey('adaptive_prev_page'),
              style: FilledButton.styleFrom(
                minimumSize: targetSize,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              ),
              onPressed: canGoPreviousVirtual ? () => stepVirtualPage(-1) : null,
              icon: const Icon(Icons.navigate_before_rounded),
              label: Text(
                strings['reader_prev'],
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'Vazirmatn',
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: palette.text,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: FilledButton.tonalIcon(
              key: const ValueKey('adaptive_next_page'),
              style: FilledButton.styleFrom(
                minimumSize: targetSize,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              ),
              onPressed: canGoNextVirtual ? () => stepVirtualPage(1) : null,
              icon: const Icon(Icons.navigate_next_rounded),
              label: Text(
                strings['reader_next'],
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Reflow page + items
// -----------------------------------------------------------------------------

class _AdaptiveReflowPageView extends StatelessWidget {
  const _AdaptiveReflowPageView({
    super.key,
    required this.result,
    required this.pageIndex,
    required this.page,
    required this.palette,
    required this.strings,
    required this.fa,
    required this.settings,
    required this.highlights,
    this.speechState,
    this.speechSourcePage,
    this.speechBaseOffset = 0,
    this.loadRegionCrop,
    required this.onHighlightRange,
    required this.onCreateQuote,
    required this.onLookupWord,
    this.onReadFromAnchor,
    required this.onAddNote,
    required this.onOpenOriginalPage,
  });

  final AdaptivePaginationResult result;
  final int pageIndex;
  final AdaptiveReflowPage page;
  final ReaderPalette palette;
  final AppStrings strings;
  final bool fa;
  final AppSettings settings;
  final List<PdfHighlight> highlights;
  final SpeechState? speechState;
  final int? speechSourcePage;
  final int speechBaseOffset;
  final Future<ui.Image?> Function(int sourcePage, Rect rect)? loadRegionCrop;
  final AdaptiveSelectionCallback? onHighlightRange;
  final AdaptiveSelectionCallback? onCreateQuote;
  final void Function(AdaptiveReflowItem item, int start, int end, Offset anchor)?
      onLookupWord;
  final ValueChanged<AdaptiveAnchor>? onReadFromAnchor;
  final AdaptiveSelectionCallback? onAddNote;
  final ValueChanged<int>? onOpenOriginalPage;

  @override
  Widget build(BuildContext context) {
    final layout = result.layout;
    final number = fa ? toPersianDigits('${pageIndex + 1}') : '${pageIndex + 1}';
    final total =
        fa ? toPersianDigits('${result.pages.length}') : '${result.pages.length}';
    return Semantics(
      container: true,
      label: '${strings['adaptive_page_view_label']} $number ${strings['of']} $total',
      child: LayoutBuilder(
        builder: (context, constraints) {
          final horizontal = math.max(
            layout.verticalPadding,
            (constraints.maxWidth - layout.contentWidth) / 2,
          );
          final estimatedContentHeight = page.items.fold<double>(
            layout.verticalPadding * 2,
            (sum, item) => sum + item.topGap + item.height,
          );
          final needsScroll = estimatedContentHeight > constraints.maxHeight;
          return SingleChildScrollView(
            physics: needsScroll
                ? const ClampingScrollPhysics()
                : const NeverScrollableScrollPhysics(),
            padding: EdgeInsets.symmetric(
              horizontal: horizontal,
              vertical: layout.verticalPadding,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final item in page.items)
                  Padding(
                    padding: EdgeInsets.only(top: item.topGap),
                    child: _buildItem(context, item, layout),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildItem(
    BuildContext context,
    AdaptiveReflowItem item,
    AdaptiveLayout layout,
  ) {
    if (item.isVisualFallback) {
      return _buildFallbackCard(item, layout);
    }
    return _buildTextItem(context, item, layout);
  }

  Widget _buildTextItem(
    BuildContext context,
    AdaptiveReflowItem item,
    AdaptiveLayout layout,
  ) {
    final baseStyle = adaptiveTextStyle(
      layout,
      headingLevel: item.headingLevel,
    ).copyWith(color: palette.text);
    final spans = _buildHighlightSpans(item, baseStyle);
    final text = SelectableText.rich(
      TextSpan(
        style: baseStyle,
        locale: item.rtl ? const Locale('fa') : const Locale('en'),
        children: spans,
      ),
      key: ValueKey('adaptive-text-${item.blockId}-${item.blockStart}'),
      textDirection: item.rtl ? TextDirection.rtl : TextDirection.ltr,
      textAlign: TextAlign.start,
      textScaler: TextScaler.noScaling,
      cursorColor: palette.accent,
      selectionColor: palette.accent.withValues(alpha: 0.32),
      contextMenuBuilder: (context, editableTextState) {
        final items = List<ContextMenuButtonItem>.from(
          editableTextState.contextMenuButtonItems,
        );
        final value = editableTextState.textEditingValue;
        final selection = value.selection;
        if (selection.isValid && !selection.isCollapsed) {
          final start =
              math.min(selection.baseOffset, selection.extentOffset).clamp(0, item.text.length);
          final end =
              math.max(selection.baseOffset, selection.extentOffset).clamp(0, item.text.length);
          final selected = start < end ? item.text.substring(start, end).trim() : '';
          if (selected.isNotEmpty) {
            if (onHighlightRange != null) {
              items.insert(
                0,
                ContextMenuButtonItem(
                  label: strings['pdf_highlight_action'],
                  onPressed: () {
                    ContextMenuController.removeAny();
                    onHighlightRange!(item, start, end);
                  },
                ),
              );
            }
            if (onCreateQuote != null) {
              items.insert(
                0,
                ContextMenuButtonItem(
                  label: strings['highlight_create'],
                  onPressed: () {
                    ContextMenuController.removeAny();
                    onCreateQuote!(item, start, end);
                  },
                ),
              );
            }
            if (onAddNote != null) {
              items.insert(
                0,
                ContextMenuButtonItem(
                  label: strings['adaptive_note_add'],
                  onPressed: () {
                    ContextMenuController.removeAny();
                    onAddNote!(item, start, end);
                  },
                ),
              );
            }
            if (onReadFromAnchor != null) {
              items.insert(
                0,
                ContextMenuButtonItem(
                  label: strings['pdf_read_from_here'],
                  onPressed: () {
                    ContextMenuController.removeAny();
                    onReadFromAnchor!(item.anchorAt(start));
                  },
                ),
              );
            }
            if (onLookupWord != null) {
              final anchor =
                  editableTextState.contextMenuAnchors.primaryAnchor;
              items.insert(
                0,
                ContextMenuButtonItem(
                  label: strings['word_meaning_action'],
                  onPressed: () {
                    ContextMenuController.removeAny();
                    onLookupWord!(item, start, end, anchor);
                  },
                ),
              );
            }
          }
        }
        return AdaptiveTextSelectionToolbar.buttonItems(
          anchors: editableTextState.contextMenuAnchors,
          buttonItems: items,
        );
      },
    );

    final isHeading = item.type == AdaptiveBlockType.heading;
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isHeading)
          Semantics(header: true, child: text)
        else
          text,
        if (item.type == AdaptiveBlockType.table &&
            item.isBlockEnd &&
            onOpenOriginalPage != null) ...[
          const SizedBox(height: 2),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: SizedBox(
              height: kAdaptiveTableFooterHeight - 2,
              child: TextButton.icon(
                key: ValueKey('adaptive-table-original-${item.blockId}'),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  foregroundColor: palette.accent,
                  textStyle: const TextStyle(
                    fontFamily: 'Vazirmatn',
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                onPressed: () => onOpenOriginalPage!(item.sourcePage),
                icon: const Icon(Icons.table_chart_outlined, size: 18),
                label: Text(strings['adaptive_table_open_original']),
              ),
            ),
          ),
        ],
      ],
    );
    return content;
  }

  List<InlineSpan> _buildHighlightSpans(
    AdaptiveReflowItem item,
    TextStyle baseStyle,
  ) {
    final ranges = <({int start, int end, Color color, bool isActiveWord})>[];
    if (highlights.isNotEmpty && item.text.isNotEmpty) {
      for (final highlight in highlights) {
        if (highlight.pageNumber != item.sourcePage) continue;
        final color = Color(highlight.color);
        if (highlight.charStart != null && highlight.charEnd != null) {
          final overlapStart = math.max(highlight.charStart!, item.sourceStart);
          final overlapEnd = math.min(highlight.charEnd!, item.sourceEnd);
          if (overlapEnd > overlapStart) {
            ranges.add((
              start: (overlapStart - item.sourceStart).clamp(0, item.text.length),
              end: (overlapEnd - item.sourceStart).clamp(0, item.text.length),
              color: color,
              isActiveWord: false,
            ));
          }
        } else if (highlight.rects.any((rect) => rect.overlaps(item.rect))) {
          final needle = highlight.text.replaceAll(RegExp(r'\s+'), ' ').trim();
          final idx = needle.isEmpty ? -1 : item.text.indexOf(needle);
          if (idx >= 0) {
            ranges.add((
              start: idx,
              end: (idx + needle.length).clamp(0, item.text.length),
              color: color,
              isActiveWord: false,
            ));
          } else {
            ranges.add((
              start: 0,
              end: item.text.length,
              color: color,
              isActiveWord: false,
            ));
          }
        }
      }
    }

    final activeSpeech = speechState;
    if (activeSpeech != null &&
        activeSpeech.isBusy &&
        speechSourcePage == item.sourcePage &&
        item.text.isNotEmpty) {
      final chunk = activeSpeech.activeChunk;
      if (chunk != null) {
        final chunkGlobalStart = speechBaseOffset + chunk.start;
        final chunkGlobalEnd = speechBaseOffset + chunk.end;
        final oStart = math.max(chunkGlobalStart, item.sourceStart);
        final oEnd = math.min(chunkGlobalEnd, item.sourceEnd);
        if (oEnd > oStart) {
          ranges.add((
            start: (oStart - item.sourceStart).clamp(0, item.text.length),
            end: (oEnd - item.sourceStart).clamp(0, item.text.length),
            color: palette.accent,
            isActiveWord: false,
          ));
        }
      }
      final wStart = activeSpeech.activeWordStart;
      final wEnd = activeSpeech.activeWordEnd;
      if (wStart != null && wEnd != null && wEnd > wStart) {
        final wordGlobalStart = speechBaseOffset + wStart;
        final wordGlobalEnd = speechBaseOffset + wEnd;
        final oStart = math.max(wordGlobalStart, item.sourceStart);
        final oEnd = math.min(wordGlobalEnd, item.sourceEnd);
        if (oEnd > oStart) {
          ranges.add((
            start: (oStart - item.sourceStart).clamp(0, item.text.length),
            end: (oEnd - item.sourceStart).clamp(0, item.text.length),
            color: const Color(0xFFFACC15),
            isActiveWord: true,
          ));
        }
      }
    }

    if (ranges.isEmpty) return [TextSpan(text: item.text)];

    final boundaries = <int>{0, item.text.length};
    for (final range in ranges) {
      boundaries
        ..add(range.start)
        ..add(range.end);
    }
    final sorted = boundaries.toList()..sort();
    final spans = <InlineSpan>[];
    for (var i = 0; i + 1 < sorted.length; i++) {
      final start = sorted[i];
      final end = sorted[i + 1];
      if (end <= start) continue;
      ({Color color, bool isActiveWord})? match;
      for (final range in ranges) {
        if (range.start < end && range.end > start) {
          if (match == null || range.isActiveWord) {
            match = (color: range.color, isActiveWord: range.isActiveWord);
          }
        }
      }
      final piece = item.text.substring(start, end);
      if (match == null) {
        spans.add(TextSpan(text: piece));
      } else {
        final colorDistinction =
            settings.colorDistinctionMode && !match.isActiveWord;
        spans.add(TextSpan(
          text: piece,
          style: baseStyle.copyWith(
            backgroundColor: Color.alphaBlend(
              match.color.withValues(alpha: match.isActiveWord ? 0.55 : 0.34),
              palette.background,
            ),
            color: palette.text,
            decoration:
                colorDistinction ? TextDecoration.underline : null,
            decorationStyle:
                colorDistinction ? TextDecorationStyle.dashed : null,
            decorationThickness: colorDistinction ? 2.0 : null,
            decorationColor: colorDistinction ? palette.text : null,
          ),
        ));
      }
    }
    return spans;
  }

  Widget _buildFallbackCard(
    AdaptiveReflowItem item,
    AdaptiveLayout layout,
  ) {
    final isImage = item.fallback == AdaptiveFallbackKind.image ||
        item.fallback == AdaptiveFallbackKind.figure;
    final IconData icon;
    final String message;
    switch (item.fallback) {
      case AdaptiveFallbackKind.image:
      case AdaptiveFallbackKind.figure:
        icon = Icons.image_outlined;
        message = strings['adaptive_image_fallback'];
      case AdaptiveFallbackKind.scannedPage:
        icon = Icons.document_scanner_outlined;
        message = strings['adaptive_scanned_fallback'];
      case AdaptiveFallbackKind.emptyPage:
        icon = Icons.notes_outlined;
        message = strings['adaptive_empty_page'];
      case AdaptiveFallbackKind.failedPage:
        icon = Icons.error_outline_rounded;
        message = strings['adaptive_failed_page'];
      case AdaptiveFallbackKind.table:
      case AdaptiveFallbackKind.none:
        icon = Icons.article_outlined;
        message = strings['adaptive_empty_page'];
    }
    final description = item.description?.trim() ?? '';
    final bodySize = (layout.fontSize * 0.8).clamp(13.0, 19.0);
    final showImageBadge = isImage && description.isEmpty;
    final canCrop = loadRegionCrop != null &&
        (isImage || item.fallback == AdaptiveFallbackKind.scannedPage) &&
        item.rect.width > 0.02 &&
        item.rect.height > 0.02;
    return SizedBox(
      height: math.max(96, item.height),
      child: Container(
        padding: const EdgeInsetsDirectional.fromSTEB(14, 10, 10, 8),
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: palette.divider),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: canCrop
                  ? _AdaptiveVisualCropPreview(
                      sourcePage: item.sourcePage,
                      rect: item.rect,
                      loadCrop: loadRegionCrop!,
                      matrices: pdfPageColorMatrices(settings),
                      semanticLabel: description.isNotEmpty
                          ? description
                          : '${strings['adaptive_image_crop_label']} — $message',
                      fallbackWidget: _buildFallbackTextRow(
                        icon: showImageBadge
                            ? icon
                            : Icons.accessibility_new_rounded,
                        description: description,
                        message: message,
                        bodySize: bodySize,
                      ),
                    )
                  : _buildFallbackTextRow(
                      icon: showImageBadge
                          ? icon
                          : Icons.accessibility_new_rounded,
                      description: description,
                      message: message,
                      bodySize: bodySize,
                    ),
            ),
            if (onOpenOriginalPage != null)
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: SizedBox(
                  height: 32,
                  child: TextButton.icon(
                    key: ValueKey('adaptive-fallback-original-${item.blockId}'),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      foregroundColor: palette.accent,
                      textStyle: const TextStyle(
                        fontFamily: 'Vazirmatn',
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    onPressed: () => onOpenOriginalPage!(item.sourcePage),
                icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                    label: Text(strings['adaptive_open_original_page']),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildFallbackTextRow({
    required IconData icon,
    required String description,
    required String message,
    required double bodySize,
  }) =>
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(icon, size: 26, color: palette.mutedText),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: SingleChildScrollView(
              physics: const NeverScrollableScrollPhysics(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (description.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        description,
                        style: TextStyle(
                          fontFamily: 'Vazirmatn',
                          fontSize: bodySize,
                          fontWeight: FontWeight.w600,
                          height: 1.5,
                          color: palette.text,
                        ),
                      ),
                    ),
                  Text(
                    message,
                    style: TextStyle(
                      fontFamily: 'Vazirmatn',
                      fontSize: bodySize,
                      height: 1.55,
                      color: palette.mutedText,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
}

class _AdaptiveVisualCropPreview extends StatefulWidget {
  const _AdaptiveVisualCropPreview({
    required this.sourcePage,
    required this.rect,
    required this.loadCrop,
    required this.matrices,
    required this.semanticLabel,
    required this.fallbackWidget,
  });

  final int sourcePage;
  final Rect rect;
  final Future<ui.Image?> Function(int sourcePage, Rect rect) loadCrop;
  final List<List<double>> matrices;
  final String semanticLabel;
  final Widget fallbackWidget;

  @override
  State<_AdaptiveVisualCropPreview> createState() =>
      _AdaptiveVisualCropPreviewState();
}

class _AdaptiveVisualCropPreviewState
    extends State<_AdaptiveVisualCropPreview> {
  late Future<ui.Image?> _future;

  @override
  void initState() {
    super.initState();
    _future = widget.loadCrop(widget.sourcePage, widget.rect);
  }

  @override
  void didUpdateWidget(covariant _AdaptiveVisualCropPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sourcePage != widget.sourcePage ||
        oldWidget.rect != widget.rect) {
      _future = widget.loadCrop(widget.sourcePage, widget.rect);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<ui.Image?>(
      future: _future,
      builder: (context, snapshot) {
        final image = snapshot.data;
        if (image == null) {
          return widget.fallbackWidget;
        }
        Widget rendered = ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: RawImage(image: image, fit: BoxFit.contain),
        );
        for (final matrix in widget.matrices) {
          rendered = ColorFiltered(
            colorFilter: ColorFilter.matrix(matrix),
            child: rendered,
          );
        }
        return Semantics(
          image: true,
          label: widget.semanticLabel,
          child: Center(child: rendered),
        );
      },
    );
  }
}

// -----------------------------------------------------------------------------
// Bookmarks + notes sheet
// -----------------------------------------------------------------------------

/// Shows the shared bookmarks & notes sheet anchored to original source pages.
Future<void> showAdaptiveAnnotationsModal({
  required BuildContext context,
  required List<AdaptiveAnnotation> annotations,
  required ReaderPalette palette,
  required AppStrings strings,
  required bool fa,
  required ValueChanged<AdaptiveAnchor> onJump,
  required Future<bool> Function(AdaptiveAnnotation annotation) onDelete,
}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: palette.surface,
      builder: (sheetContext) => _AdaptiveAnnotationsSheet(
        annotations: annotations,
        palette: palette,
        strings: strings,
        fa: fa,
        onJump: (anchor) {
          Navigator.pop(sheetContext);
          onJump(anchor);
        },
        onDelete: onDelete,
      ),
    );

class _AdaptiveAnnotationsSheet extends StatefulWidget {
  const _AdaptiveAnnotationsSheet({
    required this.annotations,
    required this.palette,
    required this.strings,
    required this.fa,
    required this.onJump,
    required this.onDelete,
  });

  final List<AdaptiveAnnotation> annotations;
  final ReaderPalette palette;
  final AppStrings strings;
  final bool fa;
  final ValueChanged<AdaptiveAnchor> onJump;
  final Future<bool> Function(AdaptiveAnnotation annotation) onDelete;

  @override
  State<_AdaptiveAnnotationsSheet> createState() =>
      _AdaptiveAnnotationsSheetState();
}

class _AdaptiveAnnotationsSheetState extends State<_AdaptiveAnnotationsSheet> {
  late List<AdaptiveAnnotation> _items;

  @override
  void initState() {
    super.initState();
    _items = List<AdaptiveAnnotation>.of(widget.annotations);
  }

  @override
  Widget build(BuildContext context) {
    final strings = widget.strings;
    final palette = widget.palette;
    final fa = widget.fa;
    String number(int value) => fa ? toPersianDigits('$value') : '$value';
    _items.sort((a, b) {
      final byPage = a.anchor.sourcePage.compareTo(b.anchor.sourcePage);
      return byPage != 0
          ? byPage
          : a.anchor.sourceStart.compareTo(b.anchor.sourceStart);
    });
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.72,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
              child: Text(
                strings['adaptive_annotations'],
                style: TextStyle(
                  fontFamily: 'Vazirmatn',
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: palette.text,
                ),
              ),
            ),
            Divider(height: 1, color: palette.divider),
            if (_items.isEmpty)
              Padding(
                padding: const EdgeInsets.all(28),
                child: Text(
                  strings['adaptive_annotations_empty'],
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'Vazirmatn',
                    fontSize: 15,
                    height: 1.7,
                    color: palette.mutedText,
                  ),
                ),
              )
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  itemCount: _items.length,
                  separatorBuilder: (_, _) =>
                      Divider(height: 1, color: palette.divider),
                  itemBuilder: (context, index) {
                    final annotation = _items[index];
                    final isNote = annotation.kind == AdaptiveAnnotationKind.note;
                    final title = isNote
                        ? (annotation.note.isEmpty
                            ? annotation.anchor.quote
                            : annotation.note)
                        : annotation.anchor.quote;
                    final subtitle = isNote
                        ? '${strings['page']} ${number(annotation.anchor.sourcePage)} • «${annotation.anchor.quote}»'
                        : '${strings['page']} ${number(annotation.anchor.sourcePage)}';
                    return ListTile(
                      key: ValueKey('adaptive-annotation-${annotation.id}'),
                      leading: Icon(
                        isNote
                            ? Icons.sticky_note_2_outlined
                            : Icons.bookmark_rounded,
                        color: palette.accent,
                      ),
                      title: Text(
                        title.isEmpty
                            ? (isNote
                                ? strings['adaptive_note_title']
                                : strings['adaptive_bookmark_title'])
                            : title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Vazirmatn',
                          fontSize: 15,
                          height: 1.5,
                          color: palette.text,
                        ),
                      ),
                      subtitle: Text(
                        subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Vazirmatn',
                          fontSize: 12.5,
                          height: 1.5,
                          color: palette.mutedText,
                        ),
                      ),
                      trailing: IconButton(
                        tooltip: strings['adaptive_delete'],
                        icon: const Icon(Icons.delete_outline_rounded),
                        onPressed: () async {
                          final removed = await widget.onDelete(annotation);
                          if (removed && mounted) {
                            setState(() => _items.remove(annotation));
                          }
                        },
                      ),
                      onTap: () => widget.onJump(annotation.anchor),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}
