import 'package:flutter/foundation.dart';

import 'adaptive_reading/adaptive_document.dart';

/// Coordinates active reading session state across Fixed PDF and Reflow views:
/// source/virtual page indices, Paper Mode policy flags, zoom-navigation mode,
/// reading anchors, and stale-navigation cancellation tokens.
class ReadingSessionController extends ChangeNotifier {
  ReadingSessionController({
    int currentSourcePage = 1,
    int totalSourcePages = 0,
    int currentReflowIndex = 0,
    int totalReflowPages = 0,
    bool isReflow = false,
    bool isPaperMode = false,
    bool paperFreeZoom = false,
    AdaptiveAnchor? anchor,
  })  : _currentSourcePage = currentSourcePage,
        _totalSourcePages = totalSourcePages,
        _currentReflowIndex = currentReflowIndex,
        _totalReflowPages = totalReflowPages,
        _isReflow = isReflow,
        _isPaperMode = isPaperMode,
        _paperFreeZoom = paperFreeZoom,
        _anchor = anchor;

  int _currentSourcePage;
  int _totalSourcePages;
  int _currentReflowIndex;
  int _totalReflowPages;
  bool _isReflow;
  bool _isPaperMode;
  bool _paperFreeZoom;
  bool _isSwitching = false;
  int _navigationToken = 0;
  AdaptiveAnchor? _anchor;

  int get currentSourcePage => _currentSourcePage;
  int get totalSourcePages => _totalSourcePages;
  int get currentReflowIndex => _currentReflowIndex;
  int get totalReflowPages => _totalReflowPages;
  bool get isReflow => _isReflow;
  bool get isPaperMode => _isPaperMode;
  bool get paperFreeZoom => _paperFreeZoom;
  bool get isSwitching => _isSwitching;
  AdaptiveAnchor? get anchor => _anchor;

  bool get canGoPrevious => _isReflow
      ? (_totalReflowPages > 0 && _currentReflowIndex > 0)
      : (_totalSourcePages > 0 && _currentSourcePage > 1);

  bool get canGoNext => _isReflow
      ? (_totalReflowPages > 0 && _currentReflowIndex + 1 < _totalReflowPages)
      : (_totalSourcePages > 0 && _currentSourcePage < _totalSourcePages);

  int? computeTargetSourcePage(int delta) {
    if (_totalSourcePages <= 0) return null;
    final next = (_currentSourcePage + delta).clamp(1, _totalSourcePages);
    return next == _currentSourcePage ? null : next;
  }

  int? computeTargetReflowIndex(int delta) {
    if (_totalReflowPages <= 0) return null;
    final next = (_currentReflowIndex + delta).clamp(0, _totalReflowPages - 1);
    return next == _currentReflowIndex ? null : next;
  }

  int beginNavigation() {
    _isSwitching = true;
    notifyListeners();
    return ++_navigationToken;
  }

  bool isCurrentNavigation(int token) => token == _navigationToken;

  void completeNavigation(int token) {
    if (token != _navigationToken || !_isSwitching) return;
    _isSwitching = false;
    notifyListeners();
  }

  void cancelNavigation() {
    _navigationToken++;
    if (_isSwitching) {
      _isSwitching = false;
      notifyListeners();
    }
  }

  void sync({
    int? currentSourcePage,
    int? totalSourcePages,
    int? currentReflowIndex,
    int? totalReflowPages,
    bool? isReflow,
    bool? isPaperMode,
    bool? paperFreeZoom,
    AdaptiveAnchor? anchor,
    bool clearAnchor = false,
  }) {
    var changed = false;
    if (currentSourcePage != null && currentSourcePage != _currentSourcePage) {
      _currentSourcePage = currentSourcePage;
      changed = true;
    }
    if (totalSourcePages != null && totalSourcePages != _totalSourcePages) {
      _totalSourcePages = totalSourcePages;
      changed = true;
    }
    if (currentReflowIndex != null &&
        currentReflowIndex != _currentReflowIndex) {
      _currentReflowIndex = currentReflowIndex;
      changed = true;
    }
    if (totalReflowPages != null && totalReflowPages != _totalReflowPages) {
      _totalReflowPages = totalReflowPages;
      changed = true;
    }
    if (isReflow != null && isReflow != _isReflow) {
      _isReflow = isReflow;
      changed = true;
    }
    if (isPaperMode != null && isPaperMode != _isPaperMode) {
      _isPaperMode = isPaperMode;
      if (!isPaperMode) _paperFreeZoom = false;
      changed = true;
    }
    if (paperFreeZoom != null && paperFreeZoom != _paperFreeZoom) {
      _paperFreeZoom = paperFreeZoom;
      changed = true;
    }
    if (clearAnchor && _anchor != null) {
      _anchor = null;
      changed = true;
    } else if (anchor != null && anchor != _anchor) {
      _anchor = anchor;
      changed = true;
    }
    if (changed) notifyListeners();
  }
}
