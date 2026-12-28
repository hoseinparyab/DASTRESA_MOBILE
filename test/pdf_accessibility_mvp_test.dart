import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:dastresa_mobile/app/localization/app_strings.dart';
import 'package:dastresa_mobile/app/theme/app_theme.dart';
import 'package:dastresa_mobile/core/models/app_settings.dart';
import 'package:dastresa_mobile/core/settings/settings_controller.dart';
import 'package:dastresa_mobile/core/settings/settings_repository.dart';
import 'package:dastresa_mobile/core/utils/persian_text.dart';
import 'package:dastresa_mobile/core/utils/text_chunker.dart';
import 'package:dastresa_mobile/features/pdf_reader/adaptive_reading/adaptive_document.dart';
import 'package:dastresa_mobile/features/pdf_reader/pdf_focus_card.dart';
import 'package:dastresa_mobile/features/pdf_reader/pdf_highlights.dart';
import 'package:dastresa_mobile/features/pdf_reader/pdf_speech_sync.dart';
import 'package:dastresa_mobile/features/pdf_reader/reader_pdf_appearance.dart';
import 'package:dastresa_mobile/features/pdf_reader/reading_settings_sheet.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _testApp(Widget child) => MaterialApp(
  locale: const Locale('fa'),
  supportedLocales: const [Locale('fa'), Locale('en')],
  localizationsDelegates: const [
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ],
  theme: buildAppTheme(ReaderThemeId.dark),
  home: Scaffold(body: child),
);

void main() {
  const strings = AppStrings(AppLanguage.fa);

  group('PDF brightness, contrast, speed & reset persistence', () {
    test('default AppSettings emits no extra color matrices', () {
      const settings = AppSettings();
      expect(settings.pdfBrightness, 0.0);
      expect(settings.pdfContrast, 1.0);
      expect(settings.speechRate, 1.0);
      expect(pdfPageColorMatrices(settings), isEmpty);
    });

    test('brightness and contrast append normalized color matrix', () {
      const adjusted = AppSettings(pdfBrightness: 0.2, pdfContrast: 1.4);
      final matrices = pdfPageColorMatrices(adjusted);
      expect(matrices, hasLength(1));
      expect(matrices.first, hasLength(20));
      expect(matrices.first[0], closeTo(1.4, 1e-6));
    });

    test('SettingsController persists speechRate, visuals and resets cleanly', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final repo = SettingsRepository(prefs);
      final controller = SettingsController(repo);

      await controller.setPdfVisuals(
        brightness: 0.15,
        contrast: 1.3,
        rulerHeightFraction: 0.20,
      );
      await controller.setSpeechRate(1.25);

      var loaded = repo.load();
      expect(loaded.pdfBrightness, closeTo(0.15, 1e-6));
      expect(loaded.pdfContrast, closeTo(1.3, 1e-6));
      expect(loaded.rulerHeightFraction, closeTo(0.20, 1e-6));
      expect(loaded.speechRate, closeTo(1.25, 1e-6));

      await controller.resetPdfAppearance();
      expect(controller.state.pdfBrightness, 0.0);
      expect(controller.state.pdfContrast, 1.0);
      expect(controller.state.invertPdf, isFalse);
      expect(controller.state.highContrastPdf, isFalse);
      expect(controller.state.showReadingRuler, isFalse);

      await controller.resetReadingSettings();
      loaded = repo.load();
      expect(loaded.speechRate, 1.0);
      expect(loaded.pdfBrightness, 0.0);
      expect(loaded.pdfContrast, 1.0);
    });
  });

  group('PdfSpokenPageMap coordinate sync', () {
    test('adaptive text lines map chunks cleanly to normalized rects without drift', () {
      const line1 = AdaptiveSourceLine(
        text: 'جمله اول برای آزمایش است.',
        start: 0,
        end: 25,
        rect: Rect.fromLTRB(0.1, 0.1, 0.9, 0.16),
      );
      const line2 = AdaptiveSourceLine(
        text: 'جمله دوم از پی\u200cدی\u200cاف متنی و mixed RTL/LTR است.',
        start: 26,
        end: 74,
        rect: Rect.fromLTRB(0.1, 0.2, 0.9, 0.26),
      );
      final page = AdaptivePageData(
        pageNumber: 3,
        width: 600,
        height: 800,
        source: AdaptivePageSource.text,
        sourceText: '',
        rtl: true,
        blocks: [
          AdaptiveBlock(
            id: 'p3-b1',
            pageNumber: 3,
            type: AdaptiveBlockType.paragraph,
            text: '${line1.text} ${line2.text}',
            charStart: 0,
            charEnd: 74,
            rtl: true,
            pageSource: AdaptivePageSource.text,
            lines: const [line1, line2],
            rect: const Rect.fromLTRB(0.1, 0.1, 0.9, 0.26),
          ),
        ],
      );

      final map = buildSpokenPageFromAdaptive(page);
      expect(normalizeForSpeech(map.text), map.text);
      final chunks = chunkText(map.text, maxCharacters: 30);
      expect(chunks.length, greaterThanOrEqualTo(2));
      expect(map.rectsForChunk(chunks.first), contains(line1.rect));
      expect(map.rectsForChunk(chunks.last), contains(line2.rect));
    });

    test('OCR page lines and words preserve reading order and exact word boxes', () {
      const w0 = OcrWord(
        index: 0,
        lineIndex: 0,
        text: 'کتاب',
        bounds: Rect.fromLTRB(0.7, 0.1, 0.85, 0.15),
      );
      const w1 = OcrWord(
        index: 1,
        lineIndex: 0,
        text: 'دسترسا',
        bounds: Rect.fromLTRB(0.5, 0.1, 0.68, 0.15),
      );
      const parsed = ParsedOcr(
        [OcrLine(bounds: Rect.fromLTRB(0.5, 0.1, 0.85, 0.15), words: [w0, w1])],
        [w0, w1],
      );

      final map = buildSpokenPageFromOcr(2, parsed);
      expect(map.text, 'کتاب دسترسا');
      expect(map.wordSpans, hasLength(2));
      expect(map.rectsForWordRange(0, 4), [w0.bounds]);
      expect(map.rectsForWordRange(5, 11), [w1.bounds]);
    });
  });

  group('PdfFocusCard & enhanced ReadingSettingsSheet', () {
    testWidgets('PdfFocusCard resizes font and toggles contrast without leaving view', (tester) async {
      var readTapped = false;
      await tester.pumpWidget(
        _testApp(
          Stack(
            children: [
              PdfFocusCard(
                text: 'این یک متن نمونه برای بزرگ‌نمای موضعی است.',
                pageNumber: 4,
                palette: ReaderPalette.of(ReaderThemeId.dark),
                strings: strings,
                fa: true,
                fontFamily: 'Vazirmatn',
                initialFontSize: 24,
                normalizedSelectionY: 0.7,
                onReadAloud: () => readTapped = true,
                onClose: () {},
              ),
            ],
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const ValueKey('pdf_focus_card')), findsOneWidget);
      expect(find.text('۲۴'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('pdf_focus_font_increase')));
      await tester.pump();
      expect(find.text('۲۶'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('pdf_focus_font_decrease')));
      await tester.pump();
      expect(find.text('۲۴'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('pdf_focus_contrast_toggle')));
      await tester.pump();

      await tester.tap(find.text(strings['pdf_focus_read']));
      await tester.pump();
      expect(readTapped, isTrue);
    });

    testWidgets('ReadingSettingsSheet exposes live brightness, contrast, speed and reset when wired', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(440, 1000);
      addTearDown(tester.view.reset);

      double? brightness;
      double? contrast;
      double? rate;
      var resetViewCalled = false;

      await tester.pumpWidget(
        _testApp(
          Align(
            alignment: Alignment.bottomCenter,
            child: ReadingSettingsSheet(
              fixedLayout: true,
              settings: const AppSettings(),
              strings: strings,
              fa: true,
              onFontScale: (_) {},
              onMargin: (_) {},
              onTheme: (_) {},
              onBrightness: (v) => brightness = v,
              onContrast: (v) => contrast = v,
              onSpeechRate: (v) => rate = v,
              onResetPdfView: () => resetViewCalled = true,
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const ValueKey('pdf-brightness-slider')), findsOneWidget);
      expect(find.byKey(const ValueKey('pdf-contrast-slider')), findsOneWidget);
      expect(find.byKey(const ValueKey('pdf-speech-rate-1.25')), findsOneWidget);
      expect(find.byKey(const ValueKey('pdf-reset-view-button')), findsOneWidget);

      await tester.ensureVisible(find.byKey(const ValueKey('pdf-brightness-slider')));
      await tester.drag(find.byKey(const ValueKey('pdf-brightness-slider')), const Offset(-60, 0));
      await tester.pump();
      expect(brightness, isNotNull);

      await tester.ensureVisible(find.byKey(const ValueKey('pdf-contrast-slider')));
      await tester.drag(find.byKey(const ValueKey('pdf-contrast-slider')), const Offset(-60, 0));
      await tester.pump();
      expect(contrast, isNotNull);

      await tester.ensureVisible(find.byKey(const ValueKey('pdf-speech-rate-1.25')));
      await tester.tap(find.byKey(const ValueKey('pdf-speech-rate-1.25')));
      await tester.pump();
      expect(rate, 1.25);

      await tester.ensureVisible(find.byKey(const ValueKey('pdf-reset-view-button')));
      await tester.tap(find.byKey(const ValueKey('pdf-reset-view-button')));
      await tester.pump();
      expect(resetViewCalled, isTrue);
    });
  });
}
