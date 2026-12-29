import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../models/accessibility_profile.dart';
import '../models/app_settings.dart';

/// Platform accessibility flags extracted from [MediaQueryData] or test fixtures.
class SystemAccessibilitySnapshot {
  const SystemAccessibilitySnapshot({
    this.disableAnimations = false,
    this.highContrast = false,
    this.boldText = false,
    this.accessibleNavigation = false,
  });

  final bool disableAnimations;
  final bool highContrast;
  final bool boldText;
  final bool accessibleNavigation;

  static SystemAccessibilitySnapshot maybeOf(BuildContext context) {
    final media = MediaQuery.maybeOf(context);
    if (media == null) return const SystemAccessibilitySnapshot();
    return SystemAccessibilitySnapshot(
      disableAnimations: media.disableAnimations,
      highContrast: media.highContrast,
      boldText: media.boldText,
      accessibleNavigation: media.accessibleNavigation,
    );
  }
}

/// Final resolved accessibility state after enforcing the 4-layer precedence:
/// 1) Non-negotiable baseline safety floor (`BASE-01`..`BASE-12`)
/// 2) Platform system accessibility features
/// 3) Active preset + field-level combined presets
/// 4) Explicit user overrides
class ResolvedAccessibilityState {
  const ResolvedAccessibilityState({
    required this.effectiveSettings,
    required this.minTargetDp,
    required this.reduceMotion,
    required this.ttsAutoPlay,
    required this.persianLetterSpacing,
    required this.screenReaderActive,
    required this.systemHighContrast,
    required this.systemBoldText,
    required this.zeroIntentionalFlash,
  });

  final AppSettings effectiveSettings;
  final double minTargetDp;
  final bool reduceMotion;

  /// Always false unless explicitly initiated by user gesture.
  final bool ttsAutoPlay;

  /// Must stay 0.0 for Arabic/Persian cursive script so ligatures never break.
  final double persianLetterSpacing;

  final bool screenReaderActive;
  final bool systemHighContrast;
  final bool systemBoldText;
  final bool zeroIntentionalFlash;
}

/// Pure resolver computing the safe runtime accessibility configuration.
class AccessibilityResolver {
  const AccessibilityResolver._();

  static const double baseMinTargetDp = 48.0;

  static ResolvedAccessibilityState resolve(
    AppSettings settings, {
    SystemAccessibilitySnapshot system = const SystemAccessibilitySnapshot(),
  }) {
    final reduceMotion = settings.reduceMotion || system.disableAnimations;
    final screenReaderActive = system.accessibleNavigation ||
        settings.profileId == 'screenReader' ||
        settings.combinedProfileIds.contains('screenReader');
    final minTargetDp = math.max(
      baseMinTargetDp,
      math.max(
        settings.minTargetDp,
        system.accessibleNavigation ? 52.0 : baseMinTargetDp,
      ),
    );

    var resolvedTheme = settings.themeId;
    if (system.highContrast &&
        resolvedTheme != ReaderThemeId.pureHigh &&
        resolvedTheme != ReaderThemeId.highContrast) {
      resolvedTheme = ReaderPaletteBrightnessHelper.isDark(resolvedTheme)
          ? ReaderThemeId.pureHigh
          : ReaderThemeId.highContrast;
    }

    final effective = settings.copyWith(
      themeId: resolvedTheme,
      minTargetDp: minTargetDp,
      reduceMotion: reduceMotion,
    );

    return ResolvedAccessibilityState(
      effectiveSettings: effective,
      minTargetDp: minTargetDp,
      reduceMotion: reduceMotion,
      ttsAutoPlay: false,
      persianLetterSpacing: 0.0,
      screenReaderActive: screenReaderActive,
      systemHighContrast: system.highContrast,
      systemBoldText: system.boldText,
      zeroIntentionalFlash: true,
    );
  }

  /// Summarizes all active preset IDs (primary + combined) without duplicates.
  static List<AccessibilityProfile> activeProfilesFor(AppSettings settings) {
    final list = <AccessibilityProfile>[];
    final seen = <String>{};
    final primary = AccessibilityProfile.byId(settings.profileId);
    if (!primary.isCustom && seen.add(primary.id)) {
      list.add(primary);
    }
    for (final id in settings.combinedProfileIds) {
      final p = AccessibilityProfile.byId(id);
      if (!p.isCustom && seen.add(p.id)) {
        list.add(p);
      }
    }
    return list;
  }
}

class ReaderPaletteBrightnessHelper {
  const ReaderPaletteBrightnessHelper._();

  static bool isDark(ReaderThemeId id) =>
      id == ReaderThemeId.dark ||
      id == ReaderThemeId.amberDark ||
      id == ReaderThemeId.pureHigh ||
      id == ReaderThemeId.highContrast;
}
