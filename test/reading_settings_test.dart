import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:dastresa_mobile/app/localization/app_strings.dart';
import 'package:dastresa_mobile/app/theme/app_theme.dart';
import 'package:dastresa_mobile/core/models/app_settings.dart';
import 'package:dastresa_mobile/core/settings/settings_controller.dart';
import 'package:dastresa_mobile/core/settings/settings_repository.dart';
import 'package:dastresa_mobile/features/pdf_reader/reader_pdf_appearance.dart';
import 'package:dastresa_mobile/features/pdf_reader/reading_settings_sheet.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _sheetApp(Widget sheet) => MaterialApp(
  locale: const Locale('fa'),
  supportedLocales: const [Locale('fa'), Locale('en')],
  localizationsDelegates: const [
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ],
  theme: buildAppTheme(ReaderThemeId.light),
  home: Scaffold(
    body: Align(alignment: Alignment.bottomCenter, child: sheet),
  ),
);

void _tallPhoneSurface(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(420, 1100);
  addTearDown(tester.view.reset);
}

void main() {
  const strings = AppStrings(AppLanguage.fa);

  group('reader PDF appearance', () {
    test('default dark chrome keeps the original PDF untinted', () {
      const settings = AppSettings();
      expect(effectivePdfTheme(settings), ReaderThemeId.light);
      expect(pdfPageColorMatrices(settings), isEmpty);
      expect(
        pdfZoomFactorForFontScale(settings.fontScale),
        closeTo(1.0125, 1e-9),
      );
    });

    test('dark theme with invert flag inverts the PDF page', () {
      const settings = AppSettings(
        themeId: ReaderThemeId.dark,
        invertPdf: true,
      );
      expect(effectivePdfTheme(settings), ReaderThemeId.dark);
      expect(pdfPageColorMatrices(settings), [invertColorMatrix]);
    });

    test('high contrast flag applies the contrast matrix', () {
      const settings = AppSettings(
        themeId: ReaderThemeId.highContrast,
        highContrastPdf: true,
      );
      expect(effectivePdfTheme(settings), ReaderThemeId.highContrast);
      expect(pdfPageColorMatrices(settings), [highContrastColorMatrix]);

      // Verify Rec. 709 centered contrast darkens faint gray ink instead of
      // blowing it out to white while snapping dirty scanned paper to white.
      Color applyMatrix(List<double> m, int r, int g, int b) => Color.fromARGB(
        255,
        (r * m[0] + g * m[1] + b * m[2] + m[4]).round().clamp(0, 255),
        (r * m[5] + g * m[6] + b * m[7] + m[9]).round().clamp(0, 255),
        (r * m[10] + g * m[11] + b * m[12] + m[14]).round().clamp(0, 255),
      );
      final darkGray = applyMatrix(highContrastColorMatrix, 80, 80, 80);
      final lightBg = applyMatrix(highContrastColorMatrix, 210, 210, 210);
      final black = applyMatrix(highContrastColorMatrix, 0, 0, 0);
      final white = applyMatrix(highContrastColorMatrix, 255, 255, 255);
      expect(darkGray.r * 255, lessThan(40));
      expect(lightBg.r * 255, closeTo(255, 1));
      expect(wcagContrastRatio(black, white), closeTo(21.0, 0.1));
    });

    test('legacy invert and contrast stay chained', () {
      const settings = AppSettings(invertPdf: true, highContrastPdf: true);
      expect(effectivePdfTheme(settings), ReaderThemeId.highContrast);
      expect(pdfPageColorMatrices(settings), [
        highContrastColorMatrix,
        invertColorMatrix,
      ]);
    });

    test('sepia tints only pages without a legacy override', () {
      const sepia = AppSettings(themeId: ReaderThemeId.sepia);
      expect(effectivePdfTheme(sepia), ReaderThemeId.sepia);
      expect(pdfPageColorMatrices(sepia), [sepiaColorMatrix]);

      const overridden = AppSettings(
        themeId: ReaderThemeId.sepia,
        invertPdf: true,
      );
      expect(effectivePdfTheme(overridden), ReaderThemeId.dark);
      expect(pdfPageColorMatrices(overridden), [invertColorMatrix]);
    });

    test('font sizes map to fit-width zoom multipliers', () {
      double factorFor(int chipSize) =>
          pdfZoomFactorForFontScale(chipSize / 18);
      expect(factorFor(18), closeTo(0.75, 1e-9));
      expect(factorFor(24), closeTo(1.0, 1e-9));
      expect(factorFor(32), closeTo(4 / 3, 1e-9));
      expect(factorFor(48), closeTo(2.0, 1e-9));
      expect(pdfZoomFactorForFontScale(0.1), 0.6);
      expect(pdfZoomFactorForFontScale(10), 3.0);
    });
  });

  group('SettingsController theme sync', () {
    test(
      'setTheme keeps fixed-layout PDF flags in sync and persists',
      () async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final repository = SettingsRepository(prefs);
        final controller = SettingsController(repository);
        expect(controller.state.themeId, ReaderThemeId.dark);
        expect(controller.state.invertPdf, isFalse);

        await controller.setTheme(ReaderThemeId.dark);
        expect(controller.state.themeId, ReaderThemeId.dark);
        expect(controller.state.invertPdf, isTrue);
        expect(controller.state.highContrastPdf, isFalse);
        expect(effectivePdfTheme(controller.state), ReaderThemeId.dark);

        await controller.setTheme(ReaderThemeId.highContrast);
        expect(controller.state.invertPdf, isFalse);
        expect(controller.state.highContrastPdf, isTrue);
        expect(effectivePdfTheme(controller.state), ReaderThemeId.highContrast);

        await controller.setTheme(ReaderThemeId.sepia);
        expect(controller.state.invertPdf, isFalse);
        expect(controller.state.highContrastPdf, isFalse);
        expect(effectivePdfTheme(controller.state), ReaderThemeId.sepia);

        await controller.setTheme(ReaderThemeId.light);
        expect(controller.state.invertPdf, isFalse);
        expect(controller.state.highContrastPdf, isFalse);
        expect(effectivePdfTheme(controller.state), ReaderThemeId.light);

        final reloaded = repository.load();
        expect(reloaded.themeId, ReaderThemeId.light);
        expect(reloaded.invertPdf, isFalse);
        expect(reloaded.highContrastPdf, isFalse);
      },
    );
  });

  group('ReadingSettingsSheet', () {
    testWidgets(
      'fixed layout disables reflow-only controls and forwards PDF controls',
      (tester) async {
        _tallPhoneSurface(tester);
        final fontSizes = <double>[];
        final margins = <double>[];
        final themes = <ReaderThemeId>[];
        const settings = AppSettings(
          fontScale: 1.35,
          lineHeight: 1.9,
          readerMargin: 20,
          themeId: ReaderThemeId.dark,
        );

        await tester.pumpWidget(
          _sheetApp(
            ReadingSettingsSheet(
              fixedLayout: true,
              settings: settings,
              strings: strings,
              fa: true,
              effectiveTheme: effectivePdfTheme(settings),
              onFontScale: fontSizes.add,
              onMargin: margins.add,
              onTheme: themes.add,
            ),
          ),
        );
        await tester.pump();

        expect(find.text('PDF اصلی • چیدمان ثابت'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('pdf-settings-fixed-note')),
          findsOneWidget,
        );
        expect(find.textContaining('بزرگ‌نمایی صفحه'), findsOneWidget);

        final lineHeight = tester.widget<Slider>(
          find.byKey(const ValueKey('adaptive-line-height-slider')),
        );
        expect(lineHeight.onChanged, isNull);
        expect(lineHeight.onChangeEnd, isNull);

        final marginSlider = tester.widget<Slider>(
          find.byKey(const ValueKey('adaptive-margin-slider')),
        );
        expect(marginSlider.onChanged, isNotNull);
        expect(marginSlider.onChangeEnd, isNotNull);

        for (final family in AppSettings.readerFontFamilies) {
          final chip = tester.widget<ChoiceChip>(
            find.byKey(ValueKey('adaptive-font-family-$family')),
          );
          expect(chip.onSelected, isNull);
        }

        // Default 1.35 * 18 = 24.3 selects the 24 chip.
        expect(
          tester
              .widget<ChoiceChip>(
                find.byKey(const ValueKey('adaptive-font-size-24')),
              )
              .selected,
          isTrue,
        );
        await tester.ensureVisible(
          find.byKey(const ValueKey('adaptive-font-size-32')),
        );
        await tester.tap(find.byKey(const ValueKey('adaptive-font-size-32')));
        await tester.pump();
        expect(fontSizes, [32 / 18]);
        expect(
          tester
              .widget<ChoiceChip>(
                find.byKey(const ValueKey('adaptive-font-size-32')),
              )
              .selected,
          isTrue,
        );

        // Dragging in the RTL sheet increases the margin and commits on release.
        await tester.drag(
          find.byKey(const ValueKey('adaptive-margin-slider')),
          const Offset(-60, 0),
        );
        await tester.pump();
        expect(margins, isNotEmpty);
        expect(margins.last, greaterThan(20));

        // The light chip is selected for the untouched default PDF appearance.
        expect(
          tester
              .widget<ChoiceChip>(
                find.byKey(const ValueKey('adaptive-theme-light')),
              )
              .selected,
          isTrue,
        );
        await tester.ensureVisible(
          find.byKey(const ValueKey('adaptive-theme-sepia')),
        );
        await tester.tap(find.byKey(const ValueKey('adaptive-theme-sepia')));
        await tester.pump();
        expect(themes, [ReaderThemeId.sepia]);
        expect(
          tester
              .widget<ChoiceChip>(
                find.byKey(const ValueKey('adaptive-theme-light')),
              )
              .selected,
          isFalse,
        );
      },
    );

    testWidgets(
      'adaptive sheet keeps line spacing and font family interactive',
      (tester) async {
        _tallPhoneSurface(tester);
        final lineHeights = <double>[];
        final fontFamilies = <String>[];
        final themes = <ReaderThemeId>[];
        const settings = AppSettings(
          fontScale: 1,
          lineHeight: 1.8,
          readerMargin: 20,
          themeId: ReaderThemeId.light,
        );

        await tester.pumpWidget(
          _sheetApp(
            ReadingSettingsSheet(
              settings: settings,
              strings: strings,
              fa: true,
              onFontScale: (_) {},
              onLineHeight: lineHeights.add,
              onMargin: (_) {},
              onFontFamily: fontFamilies.add,
              onTheme: themes.add,
            ),
          ),
        );
        await tester.pump();

        expect(find.text('PDF اصلی • چیدمان ثابت'), findsNothing);
        expect(
          find.byKey(const ValueKey('pdf-settings-fixed-note')),
          findsNothing,
        );

        final lineHeight = tester.widget<Slider>(
          find.byKey(const ValueKey('adaptive-line-height-slider')),
        );
        expect(lineHeight.onChanged, isNotNull);
        expect(lineHeight.onChangeEnd, isNotNull);

        await tester.tap(
          find.byKey(const ValueKey('adaptive-font-family-System')),
        );
        await tester.pump();
        expect(fontFamilies, ['System']);

        await tester.drag(
          find.byKey(const ValueKey('adaptive-line-height-slider')),
          const Offset(-60, 0),
        );
        await tester.pump();
        expect(lineHeights, isNotEmpty);
        expect(lineHeights.last, greaterThan(1.8));

        await tester.tap(find.byKey(const ValueKey('adaptive-theme-dark')));
        await tester.pump();
        expect(themes, [ReaderThemeId.dark]);
      },
    );

    testWidgets(
      'PDF settings sheet unlocks reflow typography when mode toggle is enabled',
      (tester) async {
        _tallPhoneSurface(tester);
        final modeChanges = <bool>[];
        final lineHeights = <double>[];
        final fontFamilies = <String>[];
        const settings = AppSettings(
          fontScale: 1,
          lineHeight: 1.8,
          readerMargin: 20,
          themeId: ReaderThemeId.light,
        );

        await tester.pumpWidget(
          _sheetApp(
            ReadingSettingsSheet(
              fixedLayout: true,
              reflowOnPdfTypography: true,
              onReflowOnPdfTypographyChanged: modeChanges.add,
              settings: settings,
              strings: strings,
              fa: true,
              onFontScale: (_) {},
              onLineHeight: lineHeights.add,
              onMargin: (_) {},
              onFontFamily: fontFamilies.add,
              onTheme: (_) {},
            ),
          ),
        );
        await tester.pump();

        expect(find.byKey(const ValueKey('pdf-mode-reflow')), findsOneWidget);
        expect(find.byKey(const ValueKey('pdf-mode-zoom')), findsOneWidget);
        expect(
          tester
              .widget<Slider>(
                find.byKey(const ValueKey('adaptive-line-height-slider')),
              )
              .onChanged,
          isNotNull,
        );

        await tester.ensureVisible(
          find.byKey(const ValueKey('adaptive-font-family-System')),
        );
        await tester.tap(
          find.byKey(const ValueKey('adaptive-font-family-System')),
        );
        await tester.pump();
        expect(fontFamilies, ['System']);

        await tester.ensureVisible(find.byKey(const ValueKey('pdf-mode-zoom')));
        await tester.tap(find.byKey(const ValueKey('pdf-mode-zoom')));
        await tester.pump();
        expect(modeChanges, [false]);
        expect(
          tester
              .widget<Slider>(
                find.byKey(const ValueKey('adaptive-line-height-slider')),
              )
              .onChanged,
          isNull,
        );
      },
    );
  });
}
