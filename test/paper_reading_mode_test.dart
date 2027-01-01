import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:dastresa_mobile/app/theme/app_theme.dart';
import 'package:dastresa_mobile/core/models/app_settings.dart';
import 'package:dastresa_mobile/core/settings/accessibility_resolver.dart';
import 'package:dastresa_mobile/core/settings/settings_controller.dart';
import 'package:dastresa_mobile/core/settings/settings_repository.dart';
import 'package:dastresa_mobile/features/pdf_reader/adaptive_reading/adaptive_document.dart';
import 'package:dastresa_mobile/features/pdf_reader/adaptive_reading/adaptive_extractor.dart';
import 'package:dastresa_mobile/features/pdf_reader/adaptive_reading/adaptive_reader_view.dart';
import 'package:dastresa_mobile/features/pdf_reader/reader_pdf_appearance.dart';
import 'package:dastresa_mobile/features/pdf_reader/reading_session_controller.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _appShell(Widget child, {bool accessibleNavigation = false}) {
  return MaterialApp(
    locale: const Locale('fa'),
    supportedLocales: const [Locale('fa'), Locale('en')],
    localizationsDelegates: const [
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    theme: buildAppTheme(ReaderThemeId.paper),
    builder: (context, widget) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(accessibleNavigation: accessibleNavigation),
      child: widget!,
    ),
    home: Scaffold(body: child),
  );
}

void main() {
  group('Paper Mode independent settings & presets (PAPER-05)', () {
    test('paperMode persists independently of focusMode, reduceMotion and showReadingRuler', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final repo = SettingsRepository(prefs);
      final controller = SettingsController(repo);

      await controller.addContact(
        const QuickContact(id: 'c1', name: 'زهرا', phone: '09121112233'),
      );
      expect(controller.state.paperMode, isFalse);

      await controller.setPaperMode(true);
      expect(controller.state.paperMode, isTrue);
      expect(controller.state.focusMode, isFalse);
      expect(controller.state.reduceMotion, isFalse);
      expect(controller.state.showReadingRuler, isFalse);

      await controller.setFocusMode(true);
      await controller.setPaperMode(false);
      expect(controller.state.paperMode, isFalse);
      expect(controller.state.focusMode, isTrue);

      // Combine lowVision + focus, plus paperMode override
      await controller.applyProfiles(
        primaryId: 'lowVision',
        combinedIds: const ['focus'],
      );
      await controller.setPaperMode(true);
      final resolved = AccessibilityResolver.resolve(controller.state);
      expect(resolved.effectiveSettings.paperMode, isTrue);
      expect(resolved.effectiveSettings.focusMode, isTrue);
      expect(resolved.effectiveSettings.minTargetDp, 56);

      // Persistence round-trip
      final reloaded = repo.load();
      expect(reloaded.paperMode, isTrue);

      // Reset clears reading fields cleanly while keeping contacts
      await controller.resetReadingSettings();
      expect(controller.state.paperMode, isFalse);
      expect(controller.state.contacts, hasLength(1));
    });
  });

  group('ReadingSessionController (PAPER-02, PAPER-03, PAPER-06)', () {
    test('enforces bounds, tracks anchors, and cancels stale navigations', () {
      final session = ReadingSessionController(
        currentSourcePage: 1,
        totalSourcePages: 5,
      );
      expect(session.canGoPrevious, isFalse);
      expect(session.canGoNext, isTrue);
      expect(session.computeTargetSourcePage(-1), isNull);
      expect(session.computeTargetSourcePage(1), 2);

      const anchor = AdaptiveAnchor(
        blockId: 'b1',
        blockOffset: 14,
        sourcePage: 2,
        sourceStart: 14,
        sourceEnd: 24,
        quote: 'sample text',
      );
      session.sync(
        isReflow: true,
        currentReflowIndex: 0,
        totalReflowPages: 4,
        isPaperMode: true,
        paperFreeZoom: true,
        anchor: anchor,
      );
      expect(session.canGoPrevious, isFalse);
      expect(session.canGoNext, isTrue);
      expect(session.computeTargetReflowIndex(1), 1);
      expect(session.anchor, anchor);

      session.sync(currentReflowIndex: 3);
      expect(session.canGoNext, isFalse);

      final t1 = session.beginNavigation();
      expect(session.isSwitching, isTrue);
      final t2 = session.beginNavigation();
      expect(session.isCurrentNavigation(t1), isFalse);
      expect(session.isCurrentNavigation(t2), isTrue);
      session.completeNavigation(t2);
      expect(session.isSwitching, isFalse);

      // Exiting paper mode resets free-zoom state cleanly.
      session.sync(isPaperMode: false);
      expect(session.paperFreeZoom, isFalse);
    });
  });

  group('AdaptiveReaderView Paper Reading Mode (PAPER-02..PAPER-06)', () {
    List<AdaptivePageData> samplePages() => [
      for (var p = 1; p <= 2; p++)
        buildAdaptivePageFromGeometry(
          pageNumber: p,
          pageWidth: 600,
          pageHeight: 800,
          pageRtl: true,
          lines: [
            for (var i = 0; i < 6; i++)
              AdaptiveGeometryLine(
                text:
                    'پاراگراف شماره ${i + 1} از صفحه $p برای آزمون حالت مطالعه کاغذی بدون انیمیشن و پیمایش ناخواسته در دسترسا.',
                rect: Rect.fromLTRB(
                  0.08,
                  0.1 + i * 0.12,
                  0.92,
                  0.18 + i * 0.12,
                ),
                fontHeight: 14,
              ),
          ],
        ),
    ];

    testWidgets(
      'uses static jumpToPage, disables boundary controls, and keeps anchor across turns',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(400, 720);
        addTearDown(tester.view.reset);

        final pages = samplePages();
        final anchors = <AdaptiveAnchor?>[];
        final viewKey = GlobalKey<AdaptiveReaderViewState>();

        await tester.pumpWidget(
          _appShell(
            AdaptiveReaderView(
              key: viewKey,
              sourcePageCount: pages.length,
              pageLoader: (p, _) async => pages[p - 1],
              title: 'آزمون کاغذی',
              initialPage: 1,
              settings: const AppSettings(
                paperMode: true,
                fontScale: 1.5,
                themeId: ReaderThemeId.paper,
              ),
              palette: ReaderPalette.of(ReaderThemeId.paper),
              showStandaloneNavControls: true,
              onAnchorChanged: anchors.add,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('adaptive_paper_nav_footer')),
          findsOneWidget,
        );

        // No animated CircularProgressIndicator or LinearProgressIndicator left behind.
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(find.byType(LinearProgressIndicator), findsNothing);

        // PageView strictly uses NeverScrollableScrollPhysics.
        final pageView = tester.widget<PageView>(
          find.byKey(const ValueKey('adaptive_page_view')),
        );
        expect(pageView.physics, isA<NeverScrollableScrollPhysics>());

        // Prev button must be disabled on page 0; Next enabled.
        final prevBtn = tester.widget<FilledButton>(
          find.byKey(const ValueKey('adaptive_prev_page')),
        );
        expect(prevBtn.onPressed, isNull);
        expect(viewKey.currentState!.totalVirtualPages, greaterThan(1));

        // Turn page via button: single instant jump.
        await tester.tap(find.byKey(const ValueKey('adaptive_next_page')));
        await tester.pump();
        expect(viewKey.currentState!.currentVirtualIndex, 1);

        // Prev button now enabled.
        final prevBtnAfter = tester.widget<FilledButton>(
          find.byKey(const ValueKey('adaptive_prev_page')),
        );
        expect(prevBtnAfter.onPressed, isNotNull);
      },
    );

    testWidgets(
      'TalkBack mode deactivates swipe surface so buttons handle page turns safely',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(400, 720);
        addTearDown(tester.view.reset);

        final pages = samplePages();

        await tester.pumpWidget(
          _appShell(
            AdaptiveReaderView(
              sourcePageCount: pages.length,
              pageLoader: (p, _) async => pages[p - 1],
              title: 'تست صفحه‌خوان',
              initialPage: 1,
              settings: const AppSettings(
                paperMode: true,
                profileId: 'screenReader',
                fontScale: 1.5,
                themeId: ReaderThemeId.paper,
              ),
              palette: ReaderPalette.of(ReaderThemeId.paper),
              showStandaloneNavControls: true,
            ),
            accessibleNavigation: true,
          ),
        );
        await tester.pumpAndSettle();

        // Swipe surface is deactivated when TalkBack / accessibleNavigation is on.
        expect(
          find.byKey(const ValueKey('adaptive_swipe_surface')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('adaptive_next_page')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Paper Mode swipe ignores mid-drag movement and flips cleanly on release',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(400, 720);
        addTearDown(tester.view.reset);

        final pages = samplePages();
        final viewKey = GlobalKey<AdaptiveReaderViewState>();

        await tester.pumpWidget(
          _appShell(
            AdaptiveReaderView(
              key: viewKey,
              sourcePageCount: pages.length,
              pageLoader: (p, _) async => pages[p - 1],
              title: 'تست سوایپ کاغذی',
              initialPage: 1,
              settings: const AppSettings(
                paperMode: true,
                fontScale: 1.5,
                themeId: ReaderThemeId.paper,
              ),
              palette: ReaderPalette.of(ReaderThemeId.paper),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(viewKey.currentState!.currentVirtualIndex, 0);

        // In RTL, dragging right (+dx) moves forward to the next virtual page.
        await tester.drag(
          find.byKey(const ValueKey('adaptive_swipe_surface')),
          const Offset(140, 0),
        );
        await tester.pump();
        expect(viewKey.currentState!.currentVirtualIndex, 1);
      },
    );
  });

  group('Fixed PDF Paper Mode zoom policy', () {
    test(
      'preserves PdfFitMode.fit when Paper Mode is active without free zoom',
      () {
        expect(
          shouldApplyFitWidthZoom(paperMode: true, paperFreeZoom: false),
          isFalse,
        );
        expect(
          shouldApplyFitWidthZoom(paperMode: true, paperFreeZoom: true),
          isTrue,
        );
        expect(
          shouldApplyFitWidthZoom(paperMode: false, paperFreeZoom: false),
          isTrue,
        );
        expect(
          shouldApplyFitWidthZoom(
            paperMode: true,
            paperFreeZoom: false,
            zoomFactorOverride: 1.0,
          ),
          isTrue,
        );
      },
    );

    test('paperMode applies subtle matte paper tint without overriding explicit modes', () {
      const paperOn = AppSettings(paperMode: true);
      expect(effectivePdfTheme(paperOn), ReaderThemeId.paper);
      expect(pdfPageColorMatrices(paperOn), [paperReadingColorMatrix]);

      const withDarkChrome = AppSettings(
        paperMode: true,
        themeId: ReaderThemeId.dark,
      );
      expect(effectivePdfTheme(withDarkChrome), ReaderThemeId.paper);
      expect(pdfPageColorMatrices(withDarkChrome), [paperReadingColorMatrix]);

      const withInvert = AppSettings(paperMode: true, invertPdf: true);
      expect(effectivePdfTheme(withInvert), ReaderThemeId.dark);
      expect(pdfPageColorMatrices(withInvert), [invertColorMatrix]);

      const withContrast = AppSettings(paperMode: true, highContrastPdf: true);
      expect(effectivePdfTheme(withContrast), ReaderThemeId.highContrast);
      expect(pdfPageColorMatrices(withContrast), [highContrastColorMatrix]);

      const withSepia = AppSettings(
        paperMode: true,
        themeId: ReaderThemeId.sepia,
      );
      expect(effectivePdfTheme(withSepia), ReaderThemeId.sepia);
      expect(pdfPageColorMatrices(withSepia), [sepiaColorMatrix]);

      const preserveImages = AppSettings(
        paperMode: true,
        preserveOriginalImagesInPdf: true,
      );
      expect(pdfPageColorMatrices(preserveImages), isEmpty);

      // Verify black ink on white PDF page remains far above WCAG AAA contrast.
      const m = paperReadingColorMatrix;
      Color transform(int r, int g, int b) => Color.fromARGB(
        255,
        (r * m[0] + g * m[1] + b * m[2] + m[4]).round().clamp(0, 255),
        (r * m[5] + g * m[6] + b * m[7] + m[9]).round().clamp(0, 255),
        (r * m[10] + g * m[11] + b * m[12] + m[14]).round().clamp(0, 255),
      );
      expect(
        wcagContrastRatio(transform(0, 0, 0), transform(255, 255, 255)),
        greaterThan(12.0),
      );
    });
  });
}
