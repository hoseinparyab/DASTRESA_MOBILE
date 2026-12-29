import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:dastresa_mobile/app/localization/app_strings.dart';
import 'package:dastresa_mobile/app/theme/app_theme.dart';
import 'package:dastresa_mobile/core/models/accessibility_profile.dart';
import 'package:dastresa_mobile/core/models/app_settings.dart';
import 'package:dastresa_mobile/core/settings/accessibility_resolver.dart';
import 'package:dastresa_mobile/core/settings/settings_controller.dart';
import 'package:dastresa_mobile/core/settings/settings_repository.dart';
import 'package:dastresa_mobile/features/accessibility/preset_selector_sheet.dart';
import 'package:dastresa_mobile/features/pdf_reader/pdf_highlight_sheet.dart';
import 'package:dastresa_mobile/features/pdf_reader/pdf_highlights.dart';
import 'package:dastresa_mobile/features/pdf_reader/reader_pdf_appearance.dart';
import 'package:dastresa_mobile/features/pdf_reader/reading_ruler.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _wrappedApp(
  Widget child, {
  Locale locale = const Locale('fa'),
  ReaderThemeId themeId = ReaderThemeId.paper,
  double textScale = 1.0,
}) {
  return MaterialApp(
    locale: locale,
    supportedLocales: const [Locale('fa'), Locale('en')],
    localizationsDelegates: const [
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    theme: buildAppTheme(themeId, minTargetDp: 48),
    builder: (context, widget) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: TextScaler.linear(textScale),
      ),
      child: widget!,
    ),
    home: Scaffold(body: child),
  );
}

void main() {
  group('Accessibility preset catalog & schema', () {
    test('local JSON catalog matches 8 core + 2 advanced presets and Section 5 defaults', () async {
      final raw = await File('assets/presets/accessibility_presets.json')
          .readAsString();
      final decoded = AccessibilityProfile.decodeCatalogJson(raw);

      expect(AccessibilityProfile.coreProfiles, hasLength(8));
      expect(AccessibilityProfile.advancedProfiles, hasLength(2));

      const expectedIds = [
        'focus',
        'lowVision',
        'screenReader',
        'older',
        'readingEase',
        'lightMotion',
        'calmCognitive',
        'motor',
        'colorDistinction',
        'fieldOfView',
      ];
      for (final id in expectedIds) {
        final fromJson = decoded.firstWhere((p) => p.id == id);
        final builtin = AccessibilityProfile.byId(id);
        expect(fromJson.id, builtin.id);
        expect(fromJson.minTargetDp, builtin.minTargetDp);
        expect(fromJson.lineHeight, builtin.lineHeight);
        expect(fromJson.readerFontSize, builtin.readerFontSize);
        expect(fromJson.themeId, builtin.themeId);
      }

      // Legacy migration alias
      expect(AccessibilityProfile.byId('elderly').id, 'older');
      expect(AccessibilityProfile.byId('motor').minTargetDp, 60);
      expect(AccessibilityProfile.byId('lowVision').minTargetDp, 56);
      expect(AccessibilityProfile.byId('lowVision').readerFontSize, 24);
      expect(AccessibilityProfile.byId('screenReader').readerFontSize, isNull);
    });
  });

  group('WCAG 2.2 palette contrast (BASE-01)', () {
    test('all reading themes meet AA 4.5:1+ contrast for body, muted, primary and error pairs', () {
      for (final themeId in ReaderThemeId.values) {
        final palette = ReaderPalette.of(themeId);
        final theme = buildAppTheme(themeId);
        final scheme = theme.colorScheme;

        expect(
          wcagContrastRatio(palette.text, palette.background),
          greaterThanOrEqualTo(7.0),
          reason: '${themeId.name} body/bg must reach AAA (>=7:1)',
        );
        expect(
          wcagContrastRatio(palette.mutedText, palette.surface),
          greaterThanOrEqualTo(4.5),
          reason: '${themeId.name} muted/surface must reach AA (>=4.5:1)',
        );
        expect(
          wcagContrastRatio(scheme.onPrimary, scheme.primary),
          greaterThanOrEqualTo(4.5),
          reason: '${themeId.name} onPrimary/primary must reach AA (>=4.5:1)',
        );
        expect(
          wcagContrastRatio(scheme.onError, scheme.error),
          greaterThanOrEqualTo(4.5),
          reason: '${themeId.name} onError/error must reach AA (>=4.5:1)',
        );
      }
    });
  });

  group('AccessibilityResolver & preset combinations', () {
    test('4-layer precedence enforces BASE floors, system features and pairwise combinations', () {
      // Pairwise: lowVision + motor
      final lowVisionMotor = AccessibilityProfile.applyCombinationTo(
        const AppSettings(),
        primaryId: 'lowVision',
        combinedIds: const ['motor'],
      );
      expect(lowVisionMotor.profileId, 'lowVision');
      expect(lowVisionMotor.combinedProfileIds, ['motor']);
      expect(lowVisionMotor.minTargetDp, 60);
      expect((lowVisionMotor.fontScale * 18).round(), 24);
      expect(lowVisionMotor.themeId, ReaderThemeId.pureHigh);
      expect(lowVisionMotor.oneHandedControls, isTrue);
      expect(lowVisionMotor.reduceMotion, isTrue);

      // Pairwise: focus + screenReader
      final focusSr = AccessibilityProfile.applyCombinationTo(
        const AppSettings(),
        primaryId: 'focus',
        combinedIds: const ['screenReader'],
      );
      expect(focusSr.focusMode, isTrue);
      expect(focusSr.suppressNonessentialInterruptions, isTrue);
      expect(focusSr.preserveOriginalImagesInPdf, isTrue);
      expect(pdfPageColorMatrices(focusSr), isEmpty);

      // Pairwise: calmCognitive + colorDistinction + fieldOfView
      final multi = AccessibilityProfile.applyCombinationTo(
        const AppSettings(),
        primaryId: 'calmCognitive',
        combinedIds: const ['colorDistinction', 'fieldOfView'],
      );
      expect(multi.simplifiedUi, isTrue);
      expect(multi.colorDistinctionMode, isTrue);
      expect(multi.readerWidthFactor, closeTo(0.72, 1e-6));
      expect(multi.minTargetDp, 56);

      // System overrides & safety floor
      final resolved = AccessibilityResolver.resolve(
        const AppSettings(minTargetDp: 48, reduceMotion: false),
        system: const SystemAccessibilitySnapshot(
          disableAnimations: true,
          highContrast: true,
          accessibleNavigation: true,
        ),
      );
      expect(resolved.ttsAutoPlay, isFalse);
      expect(resolved.persianLetterSpacing, 0.0);
      expect(resolved.zeroIntentionalFlash, isTrue);
      expect(resolved.reduceMotion, isTrue);
      expect(resolved.minTargetDp, greaterThanOrEqualTo(52));
      expect(resolved.screenReaderActive, isTrue);
      expect(
        resolved.effectiveSettings.themeId,
        anyOf(ReaderThemeId.pureHigh, ReaderThemeId.highContrast),
      );
    });

    test('SettingsController supports combining presets, undo, and safe reset', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final controller = SettingsController(SettingsRepository(prefs));

      await controller.addContact(
        const QuickContact(id: 'c1', name: 'علی', phone: '09120000000'),
      );
      await controller.applyProfile('lowVision');
      expect(controller.state.minTargetDp, 56);
      expect(controller.canUndo, isTrue);

      await controller.toggleCombinedProfile('motor');
      expect(controller.state.combinedProfileIds, ['motor']);
      expect(controller.state.minTargetDp, 60);

      final undone = await controller.undoLastChange();
      expect(undone, isTrue);
      expect(controller.state.combinedProfileIds, isEmpty);
      expect(controller.state.minTargetDp, 56);

      await controller.resetReadingSettings();
      expect(controller.state.contacts, hasLength(1));
      expect(controller.state.profileId, 'focus');
    });
  });

  group('Accessibility widget guidelines & semantics', () {
    testWidgets('PresetSelectorSheet works at 200% text scale and passes Flutter a11y guidelines', (tester) async {
      final handle = tester.ensureSemantics();
      try {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 820);
        addTearDown(tester.view.reset);

        String? appliedPrimary;
        List<String>? appliedCombined;

        await tester.pumpWidget(
          _wrappedApp(
            PresetSelectorSheet(
              initialSettings: const AppSettings(themeId: ReaderThemeId.paper),
              strings: const AppStrings(AppLanguage.fa),
              canUndo: true,
              onUndo: () async => true,
              onReset: () async {},
              onApply: (primary, combined, _) async {
                appliedPrimary = primary;
                appliedCombined = combined;
              },
            ),
            textScale: 2.0,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('preset_live_preview')), findsOneWidget);
        await tester.ensureVisible(
          find.byKey(const ValueKey('preset_card_lowVision')),
        );
        await tester.tap(find.byKey(const ValueKey('preset_card_lowVision')));
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.byKey(const ValueKey('preset_combine_motor')),
        );
        await tester.tap(find.byKey(const ValueKey('preset_combine_motor')));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('preset_apply_button')));
        await tester.pumpAndSettle();

        expect(appliedPrimary, 'lowVision');
        expect(appliedCombined, ['motor']);

        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      } finally {
        handle.dispose();
      }
    });

    testWidgets('HighlightColorChips provides text role labels and 48dp touch targets', (tester) async {
      final handle = tester.ensureSemantics();
      try {
        Color selected = pdfHighlightDefaultColor;
        await tester.pumpWidget(
          _wrappedApp(
            Padding(
              padding: const EdgeInsets.all(16),
              child: HighlightColorChips(
                strings: const AppStrings(AppLanguage.fa),
                selected: selected,
                onSelected: (c) => selected = c,
                onCustom: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('مهم'), findsOneWidget);
        expect(find.text('نکته کلیدی'), findsOneWidget);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      } finally {
        handle.dispose();
      }
    });

    testWidgets('ReadingRulerOverlay offers non-drag button controls when step controls are enabled', (tester) async {
      double fraction = 0.5;
      await tester.pumpWidget(
        _wrappedApp(
          StatefulBuilder(
            builder: (context, setState) => SizedBox(
              width: 360,
              height: 600,
              child: ReadingRulerOverlay(
                fraction: fraction,
                dimAmount: 0.2,
                showStepControls: true,
                onChanged: (next) => setState(() => fraction = next),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('حرکت خط‌کش به بالا'));
      await tester.pump();
      expect(fraction, closeTo(0.42, 1e-6));

      await tester.tap(find.byTooltip('حرکت خط‌کش به پایین'));
      await tester.pump();
      expect(fraction, closeTo(0.50, 1e-6));
    });
  });
}
