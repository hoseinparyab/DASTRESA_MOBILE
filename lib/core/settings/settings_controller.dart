import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/accessibility_profile.dart';
import '../models/app_settings.dart';
import 'settings_repository.dart';

class SettingsController extends StateNotifier<AppSettings> {
  SettingsController(this._repository) : super(_repository.load());

  final SettingsRepository _repository;

  Future<void> update(AppSettings next) async {
    state = next;
    await _repository.save(next);
  }

  Future<void> patch(AppSettings Function(AppSettings current) transform) =>
      update(transform(state));

  Future<void> applyProfile(String profileId) =>
      update(AccessibilityProfile.byId(profileId).applyTo(state));

  Future<void> setLanguage(AppLanguage language) =>
      patch((s) => s.copyWith(language: language));

  /// Applies [theme] to the reading experience and keeps the fixed-layout PDF
  /// appearance flags in sync: dark renders PDF pages inverted, high contrast
  /// applies the contrast filter, and light/sepia show the original page.
  Future<void> setTheme(ReaderThemeId theme) => patch(
        (s) => s.copyWith(
          themeId: theme,
          profileId: 'custom',
          invertPdf: theme == ReaderThemeId.dark,
          highContrastPdf: theme == ReaderThemeId.highContrast,
        ),
      );

  Future<void> setReaderTypography({
    double? fontScale,
    double? lineHeight,
    double? paragraphSpacing,
    double? readerMargin,
    String? fontFamily,
  }) =>
      patch(
        (s) => s.copyWith(
          profileId: 'custom',
          fontScale: fontScale,
          lineHeight: lineHeight,
          paragraphSpacing: paragraphSpacing,
          readerMargin: readerMargin,
          readerFontFamily: fontFamily,
        ),
      );

  Future<void> toggleRuler() =>
      patch((s) => s.copyWith(showReadingRuler: !s.showReadingRuler));

  Future<void> toggleInvertPdf() =>
      patch((s) => s.copyWith(invertPdf: !s.invertPdf, profileId: 'custom'));

  Future<void> toggleHighContrastPdf() => patch(
        (s) => s.copyWith(
          highContrastPdf: !s.highContrastPdf,
          profileId: 'custom',
        ),
      );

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
                  s.themeId == ReaderThemeId.highContrast
              ? ReaderThemeId.dark
              : s.themeId,
          fontScale: 1.35,
          readerMargin: 20,
          invertPdf: false,
          highContrastPdf: false,
          pdfBrightness: 0.0,
          pdfContrast: 1.0,
          showReadingRuler: false,
          rulerHeightFraction: 0.12,
        ),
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
