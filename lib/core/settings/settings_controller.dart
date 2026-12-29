import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/accessibility_profile.dart';
import '../models/app_settings.dart';
import 'settings_repository.dart';

class SettingsController extends StateNotifier<AppSettings> {
  SettingsController(this._repository) : super(_repository.load());

  final SettingsRepository _repository;
  final List<AppSettings> _undoStack = [];
  static const int _maxUndoDepth = 8;

  bool get canUndo => _undoStack.isNotEmpty;

  void _recordUndo(AppSettings snapshot) {
    _undoStack.add(snapshot);
    if (_undoStack.length > _maxUndoDepth) {
      _undoStack.removeAt(0);
    }
  }

  Future<void> update(AppSettings next, {bool recordUndo = false}) async {
    if (recordUndo && state != next) {
      _recordUndo(state);
    }
    state = next;
    await _repository.save(next);
  }

  Future<void> patch(
    AppSettings Function(AppSettings current) transform, {
    bool recordUndo = false,
  }) =>
      update(transform(state), recordUndo: recordUndo);

  Future<bool> undoLastChange() async {
    if (_undoStack.isEmpty) return false;
    final previous = _undoStack.removeLast();
    state = previous;
    await _repository.save(previous);
    return true;
  }

  Future<void> applyProfile(String profileId) => update(
        AccessibilityProfile.byId(profileId).applyTo(state),
        recordUndo: true,
      );

  Future<void> applyProfiles({
    required String primaryId,
    List<String> combinedIds = const [],
  }) =>
      update(
        AccessibilityProfile.applyCombinationTo(
          state,
          primaryId: primaryId,
          combinedIds: combinedIds,
        ),
        recordUndo: true,
      );

  Future<void> toggleCombinedProfile(String profileId) {
    final normalized = AccessibilityProfile.byId(profileId).id;
    if (normalized == 'custom') return Future.value();
    final primary = AccessibilityProfile.byId(state.profileId).id;
    if (primary == 'custom') {
      return applyProfiles(primaryId: normalized);
    }
    if (normalized == primary) return Future.value();
    final currentCombined = List<String>.of(state.combinedProfileIds);
    if (currentCombined.contains(normalized)) {
      currentCombined.remove(normalized);
    } else {
      currentCombined.add(normalized);
    }
    return applyProfiles(primaryId: primary, combinedIds: currentCombined);
  }

  Future<void> setLanguage(AppLanguage language) =>
      patch((s) => s.copyWith(language: language));

  /// Applies [theme] to the reading experience and keeps the fixed-layout PDF
  /// appearance flags in sync: dark renders PDF pages inverted, high contrast
  /// applies the contrast filter, and light/paper/sepia/cool/warmGray keep
  /// gentle paper tones or original pages.
  Future<void> setTheme(ReaderThemeId theme) => patch(
        (s) => s.copyWith(
          themeId: theme,
          profileId: 'custom',
          invertPdf:
              theme == ReaderThemeId.dark || theme == ReaderThemeId.amberDark,
          highContrastPdf: theme == ReaderThemeId.highContrast ||
              theme == ReaderThemeId.pureHigh,
        ),
        recordUndo: true,
      );

  Future<void> setReaderTypography({
    double? fontScale,
    double? lineHeight,
    double? paragraphSpacing,
    double? readerMargin,
    double? readerWidthFactor,
    String? fontFamily,
  }) =>
      patch(
        (s) => s.copyWith(
          profileId: 'custom',
          fontScale: fontScale,
          lineHeight: lineHeight,
          paragraphSpacing: paragraphSpacing,
          readerMargin: readerMargin,
          readerWidthFactor: readerWidthFactor,
          readerFontFamily: fontFamily,
        ),
        recordUndo: true,
      );

  Future<void> toggleRuler() => patch(
        (s) => s.copyWith(showReadingRuler: !s.showReadingRuler),
        recordUndo: true,
      );

  Future<void> setRulerConfig({int? lines, double? dimAmount}) => patch(
        (s) => s.copyWith(
          rulerLines: lines,
          rulerDimAmount: dimAmount,
          rulerHeightFraction: lines == null
              ? s.rulerHeightFraction
              : (lines == 1 ? 0.08 : 0.14),
        ),
      );

  Future<void> toggleInvertPdf() => patch(
        (s) => s.copyWith(invertPdf: !s.invertPdf, profileId: 'custom'),
        recordUndo: true,
      );

  Future<void> toggleHighContrastPdf() => patch(
        (s) => s.copyWith(
          highContrastPdf: !s.highContrastPdf,
          profileId: 'custom',
        ),
        recordUndo: true,
      );

  Future<void> setPreserveOriginalImagesInPdf(bool value) => patch(
        (s) => s.copyWith(preserveOriginalImagesInPdf: value),
        recordUndo: true,
      );

  Future<void> setColorDistinctionMode(bool value) => patch(
        (s) => s.copyWith(colorDistinctionMode: value),
        recordUndo: true,
      );

  Future<void> setFocusMode(bool value) => patch(
        (s) => s.copyWith(focusMode: value),
        recordUndo: true,
      );

  Future<void> setPaperMode(bool value) => patch(
        (s) => s.copyWith(paperMode: value),
        recordUndo: true,
      );

  Future<void> togglePaperMode() => patch(
        (s) => s.copyWith(paperMode: !s.paperMode),
        recordUndo: true,
      );

  Future<void> setReduceMotion(bool value) => patch(
        (s) => s.copyWith(reduceMotion: value),
        recordUndo: true,
      );

  Future<void> setOneHandedControls(bool value) => patch(
        (s) => s.copyWith(oneHandedControls: value),
        recordUndo: true,
      );

  Future<void> setStudyBreakMinutes(int minutes) =>
      patch((s) => s.copyWith(studyBreakMinutes: minutes));

  Future<void> setPdfVisuals({
    double? brightness,
    double? contrast,
    double? rulerHeightFraction,
  }) =>
      patch(
        (s) => s.copyWith(
          profileId: 'custom',
          pdfBrightness: brightness,
          pdfContrast: contrast,
          rulerHeightFraction: rulerHeightFraction?.clamp(0.06, 0.32).toDouble(),
        ),
      );

  Future<void> setSpeechRate(double rate) =>
      patch((s) => s.copyWith(speechRate: rate.clamp(0.75, 1.50).toDouble()));

  /// Restores the fixed-layout PDF viewer to normal visual appearance (no
  /// filters, default brightness/contrast, ruler off, fit-width scale).
  Future<void> resetPdfAppearance() => patch(
        (s) => s.copyWith(
          profileId: 'custom',
          themeId: s.themeId == ReaderThemeId.sepia ||
                  s.themeId == ReaderThemeId.highContrast ||
                  s.themeId == ReaderThemeId.pureHigh ||
                  s.themeId == ReaderThemeId.amberDark
              ? ReaderThemeId.dark
              : s.themeId,
          fontScale: 1.35,
          readerMargin: 20,
          readerWidthFactor: 1.0,
          invertPdf: false,
          highContrastPdf: false,
          pdfBrightness: 0.0,
          pdfContrast: 1.0,
          showReadingRuler: false,
          rulerHeightFraction: 0.12,
        ),
        recordUndo: true,
      );

  /// Resets reading preferences while keeping user contacts, history, and
  /// language intact.
  Future<void> resetReadingSettings() => patch(
        (s) => const AppSettings().copyWith(
          onboardingComplete: s.onboardingComplete,
          language: s.language,
          acknowledgedDictionaryNotice: s.acknowledgedDictionaryNotice,
          contacts: s.contacts,
          recentDocuments: s.recentDocuments,
        ),
        recordUndo: true,
      );

  Future<void> completeOnboarding(AppSettings settings) =>
      update(settings.copyWith(onboardingComplete: true));

  Future<void> addContact(QuickContact contact) => patch(
        (s) => s.copyWith(contacts: [...s.contacts, contact]),
      );

  Future<void> removeContact(String id) => patch(
        (s) => s.copyWith(
          contacts: s.contacts.where((c) => c.id != id).toList(),
        ),
      );

  Future<void> rememberDocument({
    required String path,
    required String title,
    required int page,
  }) {
    final now = DateTime.now();
    final existing = state.recentDocuments.where((d) => d.path == path);
    final others = state.recentDocuments.where((d) => d.path != path);
    final updated = [
      if (existing.isNotEmpty)
        existing.first.copyWith(lastPage: page, lastOpenedAt: now)
      else
        RecentDocument(
          path: path,
          title: title,
          lastPage: page,
          lastOpenedAt: now,
        ),
      ...others,
    ].take(8).toList();
    return patch((s) => s.copyWith(recentDocuments: updated));
  }

  Future<void> removeRecent(String path) => patch(
        (s) => s.copyWith(
          recentDocuments:
              s.recentDocuments.where((d) => d.path != path).toList(),
        ),
      );

  Future<void> resetToDefaults({required bool keepLanguage}) => update(
        AppSettings(
          onboardingComplete: state.onboardingComplete,
          language: keepLanguage ? state.language : AppLanguage.fa,
        ),
      );
}
