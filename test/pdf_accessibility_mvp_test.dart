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
import 'package:dastresa_mobile/features/pdf_reader/adaptive_reading/adaptive_extractor.dart';
import 'package:dastresa_mobile/features/pdf_reader/adaptive_reading/adaptive_paginator.dart';
import 'package:dastresa_mobile/features/pdf_reader/adaptive_reading/adaptive_reader_view.dart';
import 'package:dastresa_mobile/core/contracts/speech_engine.dart';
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

  group('Strict Dynamic Reflow & Extraction Guarantees (P0-02..P1-07)', () {
    test('verifyReflowCoverage preserves 100% Persian/BiDi/ZWNJ content across font sizes 12..48', () {
      const lines = [
        AdaptiveGeometryLine(
          text: 'فصل اول: کتاب\u200cخوان دسترسا و بازچینی پویا',
          rect: Rect.fromLTRB(0.1, 0.08, 0.9, 0.14),
          fontHeight: 18,
        ),
        AdaptiveGeometryLine(
          text: 'در این آزمایش عبارت انگلیسی (Dynamic Reflow 2026) به همراه اعداد ۱۲۳ و نیم\u200cفاصله حفظ می\u200cشود.',
          rect: Rect.fromLTRB(0.1, 0.18, 0.9, 0.24),
          fontHeight: 12,
        ),
        AdaptiveGeometryLine(
          text: 'افزایش اندازه فونت باید بدون حذف یا تکرار هیچ کلمه\u200cای تعداد صفحات مجازی را بیشتر کند و متن را دوباره بشکند.',
          rect: Rect.fromLTRB(0.1, 0.26, 0.9, 0.32),
          fontHeight: 12,
        ),
        AdaptiveGeometryLine(
          text: 'هر خط و هر پاراگراف در صفحه منبع نگاشت دقیق و جای مطالعه پایدار دارد.',
          rect: Rect.fromLTRB(0.1, 0.34, 0.9, 0.40),
          fontHeight: 12,
        ),
      ];
      final sourcePage = buildAdaptivePageFromGeometry(
        pageNumber: 1,
        pageWidth: 600,
        pageHeight: 800,
        pageRtl: true,
        lines: lines,
      );

      final counts = <int, int>{};
      for (final fontSize in const [12.0, 16.0, 18.0, 24.0, 32.0, 48.0]) {
        final layout = AdaptiveLayout(
          fontSize: fontSize,
          lineHeight: 1.8,
          paragraphSpacing: 16,
          fontFamily: 'Vazirmatn',
          contentWidth: 320,
          contentHeight: 280,
          verticalPadding: 14,
        );
        final result = paginateAdaptiveDocument(
          sourcePages: [sourcePage],
          layout: layout,
        );
        expect(
          verifyReflowCoverage([sourcePage], result),
          isTrue,
          reason: 'Coverage invariant failed at fontSize=$fontSize',
        );
        counts[fontSize.round()] = result.reflowPageCount;
      }

      expect(counts[12]!, lessThanOrEqualTo(counts[18]!));
      expect(counts[18]!, lessThanOrEqualTo(counts[24]!));
      expect(counts[24]!, lessThan(counts[48]!));
    });

    test('corrupt text layer is rejected cleanly for OCR fallback', () {
      expect(isCorruptPdfTextLayer('سلام دنیا Hello 123'), isFalse);
      expect(
        isCorruptPdfTextLayer('\uFFFD\uFFFD\uFFFD\uE001\uE002\uE003\uFFFD\uE004\uFFFD'),
        isTrue,
      );
    });

    test('running headers/footers detected conservatively only on >=3 repeating pages', () {
      List<AdaptivePageData> buildDoc(int count) => [
            for (var p = 1; p <= count; p++)
              buildAdaptivePageFromGeometry(
                pageNumber: p,
                pageWidth: 600,
                pageHeight: 800,
                pageRtl: true,
                lines: [
                  const AdaptiveGeometryLine(
                    text: 'فصل دوم — معماری سیستم',
                    rect: Rect.fromLTRB(0.15, 0.03, 0.85, 0.06),
                    fontHeight: 10,
                  ),
                  AdaptiveGeometryLine(
                    text: 'متن اصلی صفحه $p که نباید هرگز پنهان شود.',
                    rect: const Rect.fromLTRB(0.1, 0.25, 0.9, 0.35),
                    fontHeight: 12,
                  ),
                  AdaptiveGeometryLine(
                    text: 'صفحه $p',
                    rect: const Rect.fromLTRB(0.45, 0.93, 0.55, 0.96),
                    fontHeight: 10,
                  ),
                ],
              ),
          ];

      expect(detectRunningHeaderFooterBlockIds(buildDoc(2)), isEmpty);
      final hidden = detectRunningHeaderFooterBlockIds(buildDoc(4));
      expect(hidden, isNotEmpty);
      // Body paragraph blocks must never appear in hidden header/footer IDs.
      for (final page in buildDoc(4)) {
        final body = page.blocks.firstWhere((b) => b.text.contains('متن اصلی'));
        expect(hidden.contains(body.id), isFalse);
      }
    });

    test('resolveAdaptiveRangeForHighlight connects Fixed PDF highlights into Reflow source offsets', () {
      final page = buildAdaptivePageFromGeometry(
        pageNumber: 2,
        pageWidth: 600,
        pageHeight: 800,
        pageRtl: true,
        lines: const [
          AdaptiveGeometryLine(
            text: 'درود بر دنیای خواندن دسترس‌پذیر برای همگان.',
            rect: Rect.fromLTRB(0.1, 0.2, 0.9, 0.26),
            fontHeight: 12,
          ),
        ],
      );
      final range = resolveAdaptiveRangeForHighlight(
        page,
        'خواندن دسترس‌پذیر',
        const [Rect.fromLTRB(0.3, 0.2, 0.6, 0.26)],
      );
      expect(range, isNotNull);
      expect(
        page.sourceText.substring(range!.start, range.end),
        'خواندن دسترس‌پذیر',
      );
    });

    testWidgets('AdaptiveReaderView renders OCR low-confidence badge and reversible header notice + active TTS', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(420, 860);
      addTearDown(tester.view.reset);

      final pages = [
        for (var p = 1; p <= 3; p++)
          buildAdaptivePageFromGeometry(
            pageNumber: p,
            pageWidth: 600,
            pageHeight: 800,
            pageRtl: true,
            source: AdaptivePageSource.ocr,
            lines: [
              const AdaptiveGeometryLine(
                text: 'عنوان کتاب تکراری',
                rect: Rect.fromLTRB(0.2, 0.03, 0.8, 0.06),
                fontHeight: 10,
                confidence: 0.9,
              ),
              AdaptiveGeometryLine(
                text: 'پاراگراف نخست در صفحه $p با دقت پایین برای آزمایش.',
                rect: const Rect.fromLTRB(0.1, 0.2, 0.9, 0.28),
                fontHeight: 12,
                confidence: 0.45,
              ),
            ],
          ),
      ];

      await tester.pumpWidget(
        _testApp(
          AdaptiveReaderView(
            sourcePageCount: 3,
            pageLoader: (page, _) async => pages[page - 1],
            title: 'تست OCR',
            initialPage: 1,
            settings: const AppSettings(fontScale: 1.0),
            palette: ReaderPalette.of(ReaderThemeId.dark),
            speechState: const SpeechState(
              isPlaying: true,
              activeChunk: TtsChunk(text: 'پاراگراف نخست', start: 0, end: 13),
            ),
            speechSourcePage: 1,
            speechBaseOffset: 18,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('adaptive_headers_toggle')), findsOneWidget);
      expect(find.textContaining('OCR • دقت پایین'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('adaptive_headers_toggle')));
      await tester.pumpAndSettle();
      expect(find.textContaining('عنوان کتاب تکراری'), findsWidgets);
    });

    test('buildAdaptivePageFromGeometry keeps mixed RTL/LTR blocks and list items separate', () {
      final page = buildAdaptivePageFromGeometry(
        pageNumber: 1,
        pageWidth: 600,
        pageHeight: 800,
        pageRtl: true,
        lines: const [
          AdaptiveGeometryLine(
            text: 'دسترسا یک برنامهٔ ساده برای خواندن فایل‌های PDF است. با قابلیت هایلایت، می‌توانید بخش‌های مهم متن را رنگی کنید و بعداً سریع‌تر پیدا کنید.',
            rect: Rect.fromLTRB(0.10, 0.14, 0.90, 0.165),
            fontHeight: 12,
          ),
          AdaptiveGeometryLine(
            text: 'دسته‌های انتخاب را بکشید تا جمله یا چند خط انتخاب شود. رنگ دلخواه را از نوار پایین انتخاب کنید.',
            rect: Rect.fromLTRB(0.22, 0.17, 0.90, 0.195),
            fontHeight: 12,
          ),
          AdaptiveGeometryLine(
            text: 'متن انگلیسی و اعداد',
            rect: Rect.fromLTRB(0.66, 0.23, 0.90, 0.255),
            fontHeight: 13.5,
          ),
          AdaptiveGeometryLine(
            text: 'This sample document mixes Persian and English. Flutter 3.50 works with pdfrx 3.7.0',
            rect: Rect.fromLTRB(0.10, 0.265, 0.90, 0.29),
            fontHeight: 12,
          ),
          AdaptiveGeometryLine(
            text: 'and supports text selection across multiple lines.',
            rect: Rect.fromLTRB(0.10, 0.295, 0.55, 0.32),
            fontHeight: 12,
          ),
          AdaptiveGeometryLine(
            text: 'نکته: کتابخانهٔ pdfrx مختصات هر کلمه را برمی‌گرداند و هایلایت روی همان مختصات صفحه رسم',
            rect: Rect.fromLTRB(0.10, 0.33, 0.90, 0.355),
            fontHeight: 12,
          ),
          AdaptiveGeometryLine(
            text: 'می‌شود.',
            rect: Rect.fromLTRB(0.82, 0.36, 0.90, 0.385),
            fontHeight: 12,
          ),
          AdaptiveGeometryLine(
            text: 'فهرست کارها',
            rect: Rect.fromLTRB(0.75, 0.42, 0.90, 0.445),
            fontHeight: 13.5,
          ),
          AdaptiveGeometryLine(
            text: '• باز کردن فایل PDF و رفتن به صفحهٔ مورد نظر',
            rect: Rect.fromLTRB(0.45, 0.455, 0.87, 0.48),
            fontHeight: 12,
          ),
          AdaptiveGeometryLine(
            text: '• لمس طولانی روی کلمه برای شروع انتخاب',
            rect: Rect.fromLTRB(0.48, 0.485, 0.87, 0.51),
            fontHeight: 12,
          ),
          AdaptiveGeometryLine(
            text: '• کشیدن دسته‌ها برای انتخاب جمله یا چند خط',
            rect: Rect.fromLTRB(0.46, 0.515, 0.87, 0.54),
            fontHeight: 12,
          ),
          AdaptiveGeometryLine(
            text: '• انتخاب رنگ و ذخیرهٔ هایلایت روی همان صفحه',
            rect: Rect.fromLTRB(0.44, 0.545, 0.87, 0.57),
            fontHeight: 12,
          ),
          AdaptiveGeometryLine(
            text: 'پس از بستن و باز کردن دوبارهٔ فایل، همهٔ هایلایت‌ها سر جای خود باقی می‌مانند. فایل اصلی PDF هرگز تغییر',
            rect: Rect.fromLTRB(0.10, 0.585, 0.90, 0.61),
            fontHeight: 12,
          ),
          AdaptiveGeometryLine(
            text: 'نمی‌کند.',
            rect: Rect.fromLTRB(0.81, 0.615, 0.90, 0.64),
            fontHeight: 12,
          ),
        ],
      );

      final englishBlock = page.blocks.firstWhere(
        (b) => b.text.contains('This sample document'),
      );
      expect(englishBlock.rtl, isFalse);
      expect(englishBlock.text, contains('pdfrx 3.7.0'));
      expect(englishBlock.text, contains('and supports text selection'));
      expect(englishBlock.text, isNot(contains('متن انگلیسی و اعداد')));
      expect(englishBlock.text, isNot(contains('نکته:')));

      final noteBlock = page.blocks.firstWhere(
        (b) => b.text.contains('نکته:'),
      );
      expect(noteBlock.rtl, isTrue);
      expect(noteBlock.text, contains('pdfrx'));
      expect(noteBlock.text, contains('می‌شود.'));

      final listBlocks = page.blocks
          .where((b) => b.type == AdaptiveBlockType.listItem)
          .toList();
      expect(listBlocks, hasLength(4));
      for (final item in listBlocks) {
        expect(item.text, startsWith('•'));
      }

      final layout = paginateAdaptiveDocument(
        sourcePages: [page],
        layout: const AdaptiveLayout(
          fontSize: 18,
          lineHeight: 1.5,
          paragraphSpacing: 12,
          fontFamily: 'Vazirmatn',
          contentWidth: 380,
          contentHeight: 640,
          verticalPadding: 16,
        ),
      );
      expect(verifyReflowCoverage([page], layout), isTrue);

      // Even if a PDF draws vector bullets (no bullet glyph in text layer),
      // short list lines must still split instead of becoming one paragraph.
      final vectorBulletPage = buildAdaptivePageFromGeometry(
        pageNumber: 1,
        pageWidth: 600,
        pageHeight: 800,
        pageRtl: true,
        lines: const [
          AdaptiveGeometryLine(
            text: 'فهرست کارها',
            rect: Rect.fromLTRB(0.75, 0.42, 0.90, 0.445),
            fontHeight: 13.5,
          ),
          AdaptiveGeometryLine(
            text: 'باز کردن فایل PDF و رفتن به صفحهٔ مورد نظر',
            rect: Rect.fromLTRB(0.45, 0.455, 0.87, 0.48),
            fontHeight: 12,
          ),
          AdaptiveGeometryLine(
            text: 'لمس طولانی روی کلمه برای شروع انتخاب',
            rect: Rect.fromLTRB(0.48, 0.485, 0.87, 0.51),
            fontHeight: 12,
          ),
          AdaptiveGeometryLine(
            text: 'کشیدن دسته‌ها برای انتخاب جمله یا چند خط',
            rect: Rect.fromLTRB(0.46, 0.515, 0.87, 0.54),
            fontHeight: 12,
          ),
          AdaptiveGeometryLine(
            text: 'پس از بستن و باز کردن دوبارهٔ فایل، همهٔ هایلایت‌ها سر جای خود باقی می‌مانند. فایل اصلی PDF هرگز تغییر',
            rect: Rect.fromLTRB(0.10, 0.56, 0.90, 0.585),
            fontHeight: 12,
          ),
          AdaptiveGeometryLine(
            text: 'نمی‌کند.',
            rect: Rect.fromLTRB(0.81, 0.59, 0.90, 0.615),
            fontHeight: 12,
          ),
        ],
      );
      expect(vectorBulletPage.blocks.length, greaterThanOrEqualTo(5));
      expect(
        vectorBulletPage.blocks.last.text,
        allOf(
          contains('پس از بستن و باز کردن دوبارهٔ فایل'),
          contains('نمی‌کند.'),
        ),
      );
    });

    test('normalizeVisualLineGlyphs preserves LTR tokens, version numbers and PUA bullets inside RTL lines', () {
      const visualOrder = 'راک pdfrx 3.7.0 اب \uF0B7';
      final glyphs = <({int code, double left, double top, double right, double bottom})>[
        for (var i = 0; i < visualOrder.length; i++)
          (
            code: visualOrder.codeUnitAt(i),
            left: 20.0 + i * 8.0,
            top: 100.0,
            right: 20.0 + (i + 1) * 8.0,
            bottom: 112.0,
          ),
      ];
      final normalized = normalizeVisualLineGlyphs(glyphs);
      expect(normalized, startsWith('•'));
      expect(normalized, contains('با'));
      expect(normalized, contains('pdfrx'));
      expect(normalized, anyOf(contains('3.7.0'), contains('۳.۷.۰')));
      expect(normalized, isNot(anyOf(contains('0.7.3'), contains('۰.۷.۳'))));
      expect(normalized, contains('کار'));
    });
  });
}
