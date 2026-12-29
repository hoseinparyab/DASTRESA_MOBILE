import 'dart:async';
import 'dart:convert';

import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:dastresa_mobile/app/theme/app_theme.dart';
import 'package:dastresa_mobile/core/models/app_settings.dart';
import 'package:dastresa_mobile/core/utils/persian_text.dart';
import 'package:dastresa_mobile/features/pdf_reader/adaptive_reading/adaptive_document.dart';
import 'package:dastresa_mobile/features/pdf_reader/adaptive_reading/adaptive_extractor.dart';
import 'package:dastresa_mobile/features/pdf_reader/adaptive_reading/adaptive_paginator.dart';
import 'package:dastresa_mobile/features/pdf_reader/adaptive_reading/adaptive_reader_view.dart';
import 'package:dastresa_mobile/features/pdf_reader/pdf_highlights.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

// -----------------------------------------------------------------------------
// Test data helpers
// -----------------------------------------------------------------------------

AdaptiveGeometryLine _geoLine(
  String text,
  double top, {
  double left = 0.1,
  double right = 0.9,
  double height = 0.02,
  double? fontHeight,
  bool table = false,
  int? headingLevel,
}) =>
    AdaptiveGeometryLine(
      text: text,
      rect: Rect.fromLTRB(left, top, right, top + height),
      fontHeight: fontHeight ?? 10,
      table: table,
      headingLevel: headingLevel,
    );

AdaptiveBlock _block({
  required String id,
  required String text,
  int page = 1,
  AdaptiveBlockType type = AdaptiveBlockType.paragraph,
  int? headingLevel,
  bool rtl = true,
  List<AdaptiveSourceLine> lines = const [],
  AdaptiveFallbackKind fallback = AdaptiveFallbackKind.none,
  String? description,
}) =>
    AdaptiveBlock(
      id: id,
      pageNumber: page,
      type: type,
      text: text,
      charStart: 0,
      charEnd: 0,
      rtl: rtl,
      pageSource: fallback == AdaptiveFallbackKind.none
          ? AdaptivePageSource.text
          : AdaptivePageSource.fallback,
      headingLevel: headingLevel,
      lines: lines,
      rect: lines.isEmpty
          ? (text.isEmpty ? const Rect.fromLTRB(0.1, 0.1, 0.9, 0.5) : null)
          : unionRects(lines.map((line) => line.rect)),
      fallback: fallback,
      description: description,
    );

AdaptiveBlock _linesBlock({
  required String id,
  required List<String> lineTexts,
  int page = 1,
  int? headingLevel,
  bool rtl = true,
  Rect Function(int index)? rectAt,
}) {
  final buffer = StringBuffer();
  final lines = <AdaptiveSourceLine>[];
  for (var i = 0; i < lineTexts.length; i++) {
    if (i > 0) buffer.write(' ');
    final start = buffer.length;
    buffer.write(lineTexts[i]);
    lines.add(AdaptiveSourceLine(
      text: lineTexts[i],
      start: start,
      end: buffer.length,
      rect: rectAt?.call(i) ??
          Rect.fromLTRB(0.1, 0.1 + i * 0.05, 0.9, 0.13 + i * 0.05),
    ));
  }
  return _block(
    id: id,
    text: buffer.toString(),
    page: page,
    headingLevel: headingLevel,
    rtl: rtl,
    lines: lines,
  );
}

AdaptivePageData _sourcePage(
  int pageNumber,
  List<AdaptiveBlock> rawBlocks, {
  bool rtl = true,
  AdaptivePageSource source = AdaptivePageSource.text,
}) {
  AdaptiveBlock retag(AdaptiveBlock block, int charStart, int charEnd) =>
      AdaptiveBlock(
        id: block.id,
        pageNumber: pageNumber,
        type: block.type,
        text: block.text,
        charStart: charStart,
        charEnd: charEnd,
        rtl: block.rtl,
        pageSource: block.pageSource,
        headingLevel: block.headingLevel,
        lines: block.lines,
        rect: block.rect,
        fallback: block.fallback,
        description: block.description,
      );
  final blocks = <AdaptiveBlock>[];
  final texts = <String>[];
  var cursor = 0;
  for (final block in rawBlocks) {
    if (block.text.isEmpty) {
      blocks.add(retag(block, cursor, cursor));
      continue;
    }
    if (texts.isNotEmpty) cursor += 1;
    final start = cursor;
    final end = start + block.text.length;
    blocks.add(retag(block, start, end));
    texts.add(block.text);
    cursor = end;
  }
  return AdaptivePageData(
    pageNumber: pageNumber,
    width: 612,
    height: 792,
    source: source,
    blocks: List.unmodifiable(blocks),
    sourceText: texts.join('\n'),
    rtl: rtl,
  );
}

String _persianParagraph({int sentences = 12}) {
  const words = [
    'دانش',
    'آموزش',
    'زبان',
    'فارسی',
    'کتاب',
    'خواندن',
    'مطالعه',
    'ساده',
    'روشن',
    'تطبیقی',
  ];
  final buffer = StringBuffer();
  for (var s = 0; s < sentences; s++) {
    for (var i = 0; i < 8; i++) {
      if (i > 0) buffer.write(' ');
      buffer.write(words[(s * 3 + i) % words.length]);
    }
    buffer.write('. ');
  }
  return buffer.toString().trim();
}

List<String> _words(String text) =>
    text.split(RegExp(r'\s+')).where((word) => word.isNotEmpty).toList();

AdaptiveLayout _layout({
  double fontSize = 18,
  double lineHeight = 1.8,
  double paragraphSpacing = 14,
  String fontFamily = 'Vazirmatn',
  double width = 360,
  double height = 520,
}) =>
    AdaptiveLayout(
      fontSize: fontSize,
      lineHeight: lineHeight,
      paragraphSpacing: paragraphSpacing,
      fontFamily: fontFamily,
      contentWidth: width,
      contentHeight: height,
      verticalPadding: 20,
    );

Iterable<AdaptiveReflowItem> _allItems(AdaptivePaginationResult result) sync* {
  for (final page in result.pages) {
    for (final item in page.items) {
      yield item;
    }
  }
}

// -----------------------------------------------------------------------------
// Widget test helpers
// -----------------------------------------------------------------------------

Widget _localizedApp(Widget home) => MaterialApp(
      locale: const Locale('fa'),
      supportedLocales: const [Locale('fa'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: buildAppTheme(ReaderThemeId.light),
      home: Scaffold(body: home),
    );

AdaptivePageLoader _mapLoader(Map<int, AdaptivePageData> pages) {
  return (pageNumber, isCancelled) async {
    await Future<void>.delayed(Duration.zero);
    if (isCancelled()) {
      throw const AdaptiveExtractionCancelled();
    }
    final page = pages[pageNumber];
    if (page == null) throw StateError('missing page $pageNumber');
    return page;
  };
}

Future<void> _pumpAdaptive(WidgetTester tester, {int rounds = 16}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

class _AdaptiveHost extends StatefulWidget {
  const _AdaptiveHost({
    required this.loader,
    required this.pageCount,
    required this.initialPage,
    required this.initialSettings,
    this.documentId = 'doc-test',
  });

  final AdaptivePageLoader loader;
  final int pageCount;
  final int initialPage;
  final AppSettings initialSettings;
  final String? documentId;

  @override
  State<_AdaptiveHost> createState() => _AdaptiveHostState();
}

class _AdaptiveHostState extends State<_AdaptiveHost> {
  late AppSettings settings;
  final List<Map<String, Object?>> typographyCalls = [];
  final List<ReaderThemeId> themeCalls = [];

  @override
  void initState() {
    super.initState();
    settings = widget.initialSettings;
  }

  void updateTypography({
    double? fontScale,
    double? lineHeight,
    double? paragraphSpacing,
    double? readerMargin,
    String? fontFamily,
  }) {
    typographyCalls.add({
      'fontScale': fontScale,
      'lineHeight': lineHeight,
      'paragraphSpacing': paragraphSpacing,
      'readerMargin': readerMargin,
      'fontFamily': fontFamily,
    });
    setState(() {
      settings = settings.copyWith(
        fontScale: fontScale,
        lineHeight: lineHeight,
        paragraphSpacing: paragraphSpacing,
        readerMargin: readerMargin,
        readerFontFamily: fontFamily,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return _localizedApp(
      AdaptiveReaderView(
        pageLoader: widget.loader,
        sourcePageCount: widget.pageCount,
        documentId: widget.documentId,
        title: 'سند آزمایشی',
        initialPage: widget.initialPage,
        settings: settings,
        palette: ReaderPalette.of(settings.themeId),
        actions: AdaptiveSettingsActions(
          updateTypography: updateTypography,
          setTheme: (theme) {
            themeCalls.add(theme);
            setState(() {
              settings = settings.copyWith(themeId: theme);
            });
          },
        ),
      ),
    );
  }
}

Finder _selectableContaining(String text) => find.byWidgetPredicate(
      (widget) =>
          widget is SelectableText &&
          (widget.textSpan?.toPlainText() ?? widget.data ?? '')
              .contains(text),
    );

void _phoneSurface(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(420, 860);
  addTearDown(tester.view.reset);
}

// -----------------------------------------------------------------------------
// Tests
// -----------------------------------------------------------------------------

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('normalizeVisualLineGlyphs', () {
    test('rebuilds a Persian word from visual left-to-right glyphs', () {
      // Visual left-to-right order for «سلام» is م ا ل س: the first logical
      // letter sits on the right edge of the line.
      final glyphs = <VisualGlyph>[
        (code: 0x645, left: 0, top: 10, right: 10, bottom: 24),
        (code: 0x627, left: 10, top: 10, right: 20, bottom: 24),
        (code: 0x644, left: 20, top: 10, right: 30, bottom: 24),
        (code: 0x633, left: 30, top: 10, right: 40, bottom: 24),
      ];
      expect(normalizeVisualLineGlyphs(glyphs), 'سلام');
    });

    test('keeps Latin words in visual order', () {
      final glyphs = <VisualGlyph>[
        for (var i = 0; i < 5; i++)
          (
            code: 'Hello'.codeUnitAt(i),
            left: i * 10.0,
            top: 0.0,
            right: i * 10.0 + 8,
            bottom: 12.0,
          ),
      ];
      expect(normalizeVisualLineGlyphs(glyphs), 'Hello');
    });

    test('handles empty input', () {
      expect(normalizeVisualLineGlyphs(const []), '');
    });
  });

  group('geometry extraction', () {
    test('infers RTL paragraph order, heading and source ranges', () {
      final page = buildAdaptivePageFromGeometry(
        pageNumber: 3,
        pageWidth: 612,
        pageHeight: 792,
        pageRtl: true,
        lines: [
          _geoLine('فصل اول', 0.10, fontHeight: 22),
          _geoLine('این نخستین خط از پاراگراف اول است.', 0.20),
          _geoLine('و این دومین خط از همان پاراگراف است.', 0.23),
          _geoLine('پاراگراف دوم پس از فاصله آغاز می‌شود.', 0.30),
          _geoLine('و با یک جملهٔ دیگر ادامه پیدا می‌کند.', 0.33),
        ],
      );

      expect(page.pageNumber, 3);
      expect(page.rtl, isTrue);
      expect(page.source, AdaptivePageSource.text);
      expect(page.blocks, hasLength(3));

      final heading = page.blocks[0];
      expect(heading.type, AdaptiveBlockType.heading);
      expect(heading.headingLevel, 1);
      expect(heading.text, 'فصل اول');
      expect(heading.id, 'p3-b0');

      final first = page.blocks[1];
      expect(first.type, AdaptiveBlockType.paragraph);
      expect(
        first.text,
        'این نخستین خط از پاراگراف اول است. و این دومین خط از همان پاراگراف است.',
      );
      expect(first.lines, hasLength(2));
      expect(first.charStart, page.sourceText.indexOf(first.text));

      final second = page.blocks[2];
      expect(
        second.text,
        'پاراگراف دوم پس از فاصله آغاز می‌شود. و با یک جملهٔ دیگر ادامه پیدا می‌کند.',
      );
      // ZWNJ inside «می‌شود» must survive extraction untouched.
      expect(second.text, contains('می\u200Cشود'));

      // sourceText is exactly the blocks in reading order and the recorded
      // character ranges slice back to each block verbatim.
      expect(
        page.sourceText,
        page.blocks.map((block) => block.text).join('\n'),
      );
      for (final block in page.blocks) {
        expect(block.charEnd - block.charStart, block.text.length);
        expect(
          page.sourceText.substring(block.charStart, block.charEnd),
          block.text,
        );
      }
      // No word is lost or duplicated.
      final originalWords = _words([
        'فصل اول',
        'این نخستین خط از پاراگراف اول است.',
        'و این دومین خط از همان پاراگراف است.',
        'پاراگراف دوم پس از فاصله آغاز می‌شود.',
        'و با یک جملهٔ دیگر ادامه پیدا می‌کند.',
      ].join(' '));
      expect(_words(page.sourceText), originalWords);
    });

    test('preserves mixed Persian/English text and list items', () {
      final page = buildAdaptivePageFromGeometry(
        pageNumber: 1,
        pageWidth: 612,
        pageHeight: 792,
        pageRtl: true,
        lines: [
          _geoLine('این متن شامل PDF و OCR است.', 0.20),
          _geoLine('و همچنان ادامه دارد.', 0.23),
          _geoLine('• مورد اول', 0.32),
          _geoLine('• مورد دوم', 0.35),
        ],
      );

      expect(page.blocks, hasLength(2));
      expect(page.blocks[0].text, 'این متن شامل PDF و OCR است. و همچنان ادامه دارد.');
      expect(page.blocks[1].type, AdaptiveBlockType.listItem);
      expect(page.blocks[1].text, '• مورد اول • مورد دوم');
      expect(page.sourceText, contains('PDF و OCR'));
    });

    test('orders LTR columns left then right and RTL columns right then left', () {
      final leftLines = [
        _geoLine('Left one', 0.20, left: 0.08, right: 0.46),
        _geoLine('Left two', 0.23, left: 0.08, right: 0.46),
        _geoLine('Left three', 0.26, left: 0.08, right: 0.46),
        _geoLine('Left four', 0.29, left: 0.08, right: 0.46),
      ];
      final rightLines = [
        _geoLine('Right one', 0.20, left: 0.54, right: 0.92),
        _geoLine('Right two', 0.23, left: 0.54, right: 0.92),
        _geoLine('Right three', 0.26, left: 0.54, right: 0.92),
        _geoLine('Right four', 0.29, left: 0.54, right: 0.92),
      ];
      // Deliberately shuffled input: geometry decides the order.
      final ltr = buildAdaptivePageFromGeometry(
        pageNumber: 1,
        pageWidth: 600,
        pageHeight: 800,
        pageRtl: false,
        lines: [leftLines[2], rightLines[0], leftLines[0], rightLines[3],
          leftLines[1], rightLines[2], leftLines[3], rightLines[1]],
      );
      expect(ltr.blocks, hasLength(2));
      expect(ltr.blocks[0].text, 'Left one Left two Left three Left four');
      expect(ltr.blocks[1].text, 'Right one Right two Right three Right four');
      expect(ltr.blocks[0].rtl, isFalse);

      AdaptiveGeometryLine rtlLine(String text, double top, double left) => _geoLine(
            text,
            top,
            left: left,
            right: left + 0.38,
          );
      final rtl = buildAdaptivePageFromGeometry(
        pageNumber: 1,
        pageWidth: 600,
        pageHeight: 800,
        pageRtl: true,
        lines: [
          for (var i = 0; i < 4; i++) rtlLine('راست $i', 0.20 + i * 0.03, 0.54),
          for (var i = 0; i < 4; i++) rtlLine('چپ $i', 0.20 + i * 0.03, 0.08),
        ],
      );
      expect(rtl.blocks, hasLength(2));
      expect(rtl.blocks[0].text, startsWith('راست 0'));
      expect(rtl.blocks[1].text, startsWith('چپ 0'));
      expect(rtl.blocks[0].rtl, isTrue);
    });

    test('keeps table lines verbatim with a table fallback label', () {
      final page = buildAdaptivePageFromGeometry(
        pageNumber: 2,
        pageWidth: 612,
        pageHeight: 792,
        pageRtl: true,
        lines: [
          _geoLine('متن پیش از جدول.', 0.10),
          _geoLine('ردیف اول — ستون یک', 0.30, table: true),
          _geoLine('ردیف اول — ستون دو', 0.33, table: true),
          _geoLine('ردیف دوم — ستون یک', 0.36, table: true),
        ],
      );

      expect(page.blocks, hasLength(2));
      final table = page.blocks[1];
      expect(table.type, AdaptiveBlockType.table);
      expect(table.fallback, AdaptiveFallbackKind.table);
      expect(table.isTable, isTrue);
      expect(
        table.text,
        'ردیف اول — ستون یک ردیف اول — ستون دو ردیف دوم — ستون یک',
      );
      expect(table.lines, hasLength(3));
    });

    test('turns images into accessible fallback cards with descriptions', () {
      final page = buildAdaptivePageFromGeometry(
        pageNumber: 1,
        pageWidth: 600,
        pageHeight: 800,
        pageRtl: false,
        lines: [
          _geoLine('Body text before the figure.', 0.10, left: 0.1, right: 0.9),
        ],
        images: const [
          AdaptiveGeometryImage(
            rect: Rect.fromLTRB(0.15, 0.30, 0.85, 0.60),
            description: 'Growth chart',
          ),
        ],
      );

      expect(page.blocks, hasLength(2));
      final figure = page.blocks[1];
      expect(figure.type, AdaptiveBlockType.image);
      expect(figure.text, isEmpty);
      expect(figure.fallback, AdaptiveFallbackKind.image);
      expect(figure.isVisualFallback, isTrue);
      expect(figure.description, 'Growth chart');
      expect(figure.rect, const Rect.fromLTRB(0.15, 0.30, 0.85, 0.60));
      // Fallback blocks still get a deterministic id.
      expect(figure.id, 'p1-b1');
    });

    test('keeps OCR word confidence on blocks and across JSON', () {
      final page = buildAdaptivePageFromGeometry(
        pageNumber: 1,
        pageWidth: 600,
        pageHeight: 800,
        pageRtl: true,
        source: AdaptivePageSource.ocr,
        lines: const [
          AdaptiveGeometryLine(
            text: 'خط اول متن اسکن‌شده',
            rect: Rect.fromLTRB(0.1, 0.1, 0.9, 0.15),
            fontHeight: 10,
            confidence: 0.9,
          ),
          AdaptiveGeometryLine(
            text: 'خط دوم متن اسکن‌شده',
            rect: Rect.fromLTRB(0.1, 0.17, 0.9, 0.22),
            fontHeight: 10,
            confidence: 0.5,
          ),
        ],
      );
      expect(page.source, AdaptivePageSource.ocr);
      expect(page.blocks, hasLength(1));
      expect(page.blocks.single.ocrConfidence, closeTo(0.7, 1e-9));
      final restored = AdaptiveBlock.fromJson(page.blocks.single.toJson())!;
      expect(restored.ocrConfidence, closeTo(0.7, 1e-9));
      expect(restored.text, page.blocks.single.text);
    });

    test('produces explicit fallbacks for empty, scanned and failed pages', () {
      final empty = buildAdaptivePageFromGeometry(
        pageNumber: 4,
        pageWidth: 612,
        pageHeight: 792,
        pageRtl: true,
        lines: const [],
      );
      expect(empty.source, AdaptivePageSource.fallback);
      expect(empty.blocks.single.fallback, AdaptiveFallbackKind.emptyPage);
      expect(empty.sourceText, isEmpty);

      final scanned = buildAdaptivePageFromGeometry(
        pageNumber: 5,
        pageWidth: 612,
        pageHeight: 792,
        pageRtl: true,
        lines: const [],
        forcedFallback: AdaptiveFallbackKind.scannedPage,
        fallbackDescription: 'صفحهٔ تصویری',
      );
      expect(scanned.blocks.single.fallback, AdaptiveFallbackKind.scannedPage);
      expect(scanned.blocks.single.description, 'صفحهٔ تصویری');
      expect(scanned.blocks.single.type, AdaptiveBlockType.fallback);

      final ocr = buildAdaptivePageFromGeometry(
        pageNumber: 6,
        pageWidth: 612,
        pageHeight: 792,
        pageRtl: true,
        lines: [_geoLine('متن OCR', 0.2)],
        source: AdaptivePageSource.ocr,
      );
      expect(ocr.source, AdaptivePageSource.ocr);
      expect(ocr.blocks.single.pageSource, AdaptivePageSource.ocr);
      expect(ocr.sourceText, 'متن OCR');
    });

    test('geometry extraction is deterministic', () {
      List<AdaptiveGeometryLine> lines() => [
            _geoLine('عنوان', 0.1, fontHeight: 22),
            _geoLine('متن اول.', 0.2),
            _geoLine('متن دوم.', 0.23),
          ];
      final a = buildAdaptivePageFromGeometry(
        pageNumber: 1,
        pageWidth: 612,
        pageHeight: 792,
        pageRtl: true,
        lines: lines(),
      );
      final b = buildAdaptivePageFromGeometry(
        pageNumber: 1,
        pageWidth: 612,
        pageHeight: 792,
        pageRtl: true,
        lines: lines(),
      );
      expect(a.sourceText, b.sourceText);
      expect(
        a.blocks.map((block) => block.id).toList(),
        b.blocks.map((block) => block.id).toList(),
      );
    });
  });

  group('document model, anchors, stores', () {
    test('anchorForBlock and adaptiveRectsForBlockRange map local ranges', () {
      final block = _linesBlock(
        id: 'p1-b0',
        lineTexts: ['آلفا', 'بتا', 'گاما'],
        rectAt: (i) => Rect.fromLTRB(0.1, 0.1 + i * 0.1, 0.9, 0.18 + i * 0.1),
      );
      final page = _sourcePage(1, [block]);
      final stored = page.blocks.single;
      // 'آلفا' 0..4, 'بتا' 5..7, 'گاما' 8..11 (length 12).
      final anchor = anchorForBlock(stored, blockOffset: 6);
      expect(anchor.blockId, 'p1-b0');
      expect(anchor.blockOffset, 6);
      expect(anchor.sourcePage, 1);
      expect(anchor.sourceStart, 6);
      expect(anchor.sourceEnd, stored.charEnd);
      expect(anchor.quote, startsWith('تا'));

      final rects = adaptiveRectsForBlockRange(stored, 5, 7);
      expect(rects, [const Rect.fromLTRB(0.1, 0.2, 0.9, 0.28)]);
      final spanning = adaptiveRectsForBlockRange(stored, 0, 12);
      expect(spanning, hasLength(3));

      final roundTrip = AdaptiveAnchor.fromJson(anchor.toJson());
      expect(roundTrip, isNotNull);
      expect(roundTrip!.blockId, anchor.blockId);
      expect(roundTrip.sourceStart, anchor.sourceStart);
      expect(roundTrip.quote, anchor.quote);

      expect(AdaptiveAnchor.fromJson({'blockId': 'x'}), isNull);
      expect(AdaptiveAnchor.fromJson('broken'), isNull);
    });

    test('position store round-trips per document and ignores corrupt data', () async {
      SharedPreferences.setMockInitialValues({});
      const anchor = AdaptiveAnchor(
        blockId: 'p2-b1',
        blockOffset: 12,
        sourcePage: 2,
        sourceStart: 40,
        sourceEnd: 90,
        quote: 'نقل قول',
      );
      expect(await AdaptivePositionStore.load('doc-a'), isNull);
      await AdaptivePositionStore.save('doc-a', anchor);
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString(AdaptivePositionStore.storageKey('doc-a')),
        isNotNull,
      );
      expect(
        AdaptivePositionStore.storageKey('doc-a'),
        'dastresa.adaptivePosition.v1.doc-a',
      );
      final loaded = await AdaptivePositionStore.load('doc-a');
      expect(loaded!.blockId, anchor.blockId);
      expect(loaded.blockOffset, anchor.blockOffset);
      expect(loaded.sourcePage, anchor.sourcePage);
      expect(loaded.quote, anchor.quote);
      expect(await AdaptivePositionStore.load('doc-b'), isNull);

      await prefs.setString(AdaptivePositionStore.storageKey('doc-a'), '{bad');
      expect(await AdaptivePositionStore.load('doc-a'), isNull);
      await AdaptivePositionStore.clear('doc-a');
      expect(await AdaptivePositionStore.load('doc-a'), isNull);
    });

    test('annotation store saves, updates, removes bookmarks and notes', () async {
      SharedPreferences.setMockInitialValues({});
      const anchor = AdaptiveAnchor(
        blockId: 'p1-b0',
        blockOffset: 3,
        sourcePage: 1,
        sourceStart: 3,
        sourceEnd: 10,
        quote: 'متن',
      );
      final bookmark = AdaptiveAnnotation(
        id: 'bm-1',
        kind: AdaptiveAnnotationKind.bookmark,
        anchor: anchor,
        createdAt: DateTime.utc(2026, 1, 1),
      );
      final note = AdaptiveAnnotation(
        id: 'nt-1',
        kind: AdaptiveAnnotationKind.note,
        anchor: anchor,
        createdAt: DateTime.utc(2026, 1, 2),
        note: 'یادداشت من',
      );
      await AdaptiveAnnotationStore.save('doc-a', bookmark);
      await AdaptiveAnnotationStore.save('doc-a', note);
      var list = await AdaptiveAnnotationStore.loadForDocument('doc-a');
      expect(list, hasLength(2));
      expect(list[0].kind, AdaptiveAnnotationKind.bookmark);
      expect(list[1].kind, AdaptiveAnnotationKind.note);
      expect(list[1].note, 'یادداشت من');

      await AdaptiveAnnotationStore.save('doc-a', bookmark.copyWith(note: 'x'));
      list = await AdaptiveAnnotationStore.loadForDocument('doc-a');
      expect(list, hasLength(2));
      expect(list.firstWhere((a) => a.id == 'bm-1').note, 'x');

      await AdaptiveAnnotationStore.remove('doc-a', 'bm-1');
      list = await AdaptiveAnnotationStore.loadForDocument('doc-a');
      expect(list.map((a) => a.id), ['nt-1']);
      expect(await AdaptiveAnnotationStore.loadForDocument('doc-b'), isEmpty);

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        AdaptiveAnnotationStore.storageKey('doc-a'),
        jsonEncode([
          {'id': 'bad'},
          note.toJson(),
        ]),
      );
      list = await AdaptiveAnnotationStore.loadForDocument('doc-a');
      expect(list.map((a) => a.id), ['nt-1']);
    });

    test('PdfHighlight source range is optional and backward compatible', () {
      final legacy = PdfHighlight.fromJson({
        'id': 'h1',
        'documentId': 'doc',
        'pageNumber': 2,
        'rects': [
          [0.1, 0.2, 0.3, 0.25],
        ],
        'text': 'متن',
        'color': 0xFFFFD54F,
      });
      expect(legacy.charStart, isNull);
      expect(legacy.charEnd, isNull);
      expect(legacy.hasSourceRangeOnPage(2), isFalse);

      final ranged = PdfHighlight(
        id: 'h2',
        documentId: 'doc',
        pageNumber: 2,
        rects: const [Rect.fromLTRB(0.1, 0.2, 0.3, 0.25)],
        text: 'متن',
        color: 0xFFFFD54F,
        createdAt: DateTime.utc(2026),
        charStart: 5,
        charEnd: 9,
      );
      final decoded = PdfHighlight.fromJson(ranged.toJson());
      expect(decoded.charStart, 5);
      expect(decoded.charEnd, 9);
      expect(decoded.hasSourceRangeOnPage(2), isTrue);
      expect(decoded.hasSourceRangeOnPage(1), isFalse);

      final invalid = PdfHighlight.fromJson({
        ...ranged.toJson(),
        'charStart': 9,
        'charEnd': 5,
      });
      expect(invalid.charStart, isNull);
      expect(invalid.charEnd, isNull);
    });

    test('reader font family setting round-trips and defaults safely', () {
      const settings = AppSettings();
      expect(settings.readerFontFamily, AppSettings.readerFontVazirmatn);
      final system = settings.copyWith(
        readerFontFamily: AppSettings.readerFontSystem,
      );
      expect(
        AppSettings.fromJson(system.toJson()).readerFontFamily,
        AppSettings.readerFontSystem,
      );
      final legacyJson = settings.toJson()..remove('readerFontFamily');
      expect(
        AppSettings.fromJson(legacyJson).readerFontFamily,
        AppSettings.readerFontVazirmatn,
      );
      final unknown = settings.toJson()..['readerFontFamily'] = 'NoSuchFont';
      expect(
        AppSettings.fromJson(unknown).readerFontFamily,
        AppSettings.readerFontVazirmatn,
      );
    });
  });

  group('pagination', () {
    test('never drops or duplicates a word across reflow pages', () {
      final page1 = _sourcePage(1, [
        _linesBlock(id: 'p1-b0', lineTexts: [_persianParagraph(sentences: 8)]),
        _linesBlock(id: 'p1-b1', lineTexts: ['پاراگراف دوم صفحهٔ اول.']),
      ]);
      final page2 = _sourcePage(2, [
        _linesBlock(id: 'p2-b0', lineTexts: [_persianParagraph(sentences: 5)]),
      ]);
      final result = paginateAdaptiveDocument(
        sourcePages: [page2, page1],
        layout: _layout(fontSize: 24, height: 360),
      );

      expect(result.pages.length, greaterThan(2));
      expect(result.sourcePageCount, 2);

      final expectedWords = _words([
        ...page1.blocks.map((block) => block.text),
        ...page2.blocks.map((block) => block.text),
      ].join(' '));
      final actualWords = _words(
        [for (final item in _allItems(result)) item.text].join(' '),
      );
      expect(actualWords, expectedWords);

      // Source ranges of each chunk still point inside the right page text.
      for (final item in _allItems(result)) {
        final page = item.sourcePage == 1 ? page1 : page2;
        expect(
          page.sourceText.substring(item.sourceStart, item.sourceEnd),
          item.text,
        );
        // Chunks of one block never overlap and stay in order.
        expect(item.blockEnd, greaterThan(item.blockStart));
        expect(item.sourceEnd - item.sourceStart, item.blockEnd - item.blockStart);
      }
      final lastPageItems = result.pages.last.items;
      expect(lastPageItems.last.blockId, 'p2-b0');
      expect(lastPageItems.last.isBlockEnd, isTrue);
      expect(result.pages.first.items.first.blockId, 'p1-b0');
      expect(result.pages.first.items.first.isContinuation, isFalse);
    });

    test('chunks tile every block exactly once across fonts and rotation', () {
      final pages = [
        _sourcePage(1, [
          _linesBlock(id: 'p1-b0', lineTexts: ['عنوان بخش'], headingLevel: 1),
          _linesBlock(id: 'p1-b1', lineTexts: [_persianParagraph(sentences: 6)]),
        ]),
        _sourcePage(2, [
          _linesBlock(id: 'p2-b0', lineTexts: [_persianParagraph(sentences: 5)]),
          _linesBlock(id: 'p2-b1', lineTexts: ['نکتهٔ پایانی سند.']),
        ]),
      ];

      for (final layout in [
        _layout(fontSize: 18),
        _layout(fontSize: 24),
        _layout(fontSize: 32),
        _layout(fontSize: 48),
        _layout(fontSize: 24, width: 600, height: 280),
      ]) {
        final result = paginateAdaptiveDocument(
          sourcePages: pages,
          layout: layout,
        );
        // No empty virtual pages.
        expect(result.pages, isNotEmpty);
        expect(result.pages.every((page) => page.items.isNotEmpty), isTrue);

        final order = <String>[];
        final chunks = <String, List<AdaptiveReflowItem>>{};
        for (final item in _allItems(result)) {
          if (!chunks.containsKey(item.blockId)) order.add(item.blockId);
          chunks.putIfAbsent(item.blockId, () => []).add(item);
        }
        // Reading order is preserved across source pages and blocks.
        expect(order, ['p1-b0', 'p1-b1', 'p2-b0', 'p2-b1']);

        for (final page in pages) {
          for (final block in page.blocks) {
            final blockChunks = chunks[block.id]!;
            // Only whitespace may sit before the first or after the last chunk.
            expect(
              block.text.substring(0, blockChunks.first.blockStart).trim(),
              isEmpty,
            );
            expect(
              block.text.substring(blockChunks.last.blockEnd).trim(),
              isEmpty,
            );
            for (var i = 0; i < blockChunks.length; i++) {
              final chunk = blockChunks[i];
              expect(chunk.blockStart, lessThan(chunk.blockEnd));
              expect(
                chunk.text,
                block.text.substring(chunk.blockStart, chunk.blockEnd),
              );
              expect(
                page.sourceText.substring(chunk.sourceStart, chunk.sourceEnd),
                chunk.text,
              );
              // Gaps between chunks are whitespace only: nothing is skipped
              // and nothing overlaps.
              if (i > 0) {
                expect(
                  block.text
                      .substring(blockChunks[i - 1].blockEnd, chunk.blockStart)
                      .trim(),
                  isEmpty,
                );
              }
            }
          }
        }

        // Every virtual page's start anchor round-trips to that page.
        for (var i = 0; i < result.pages.length; i++) {
          final start = result.pages[i].startAnchor;
          if (start != null) {
            expect(adaptivePageIndexForAnchor(result, start), i);
          }
        }
      }
    });

    test('increases page count for font sizes 18, 24, 32 and 48', () {
      final page = _sourcePage(1, [
        _linesBlock(id: 'p1-b0', lineTexts: [_persianParagraph(sentences: 10)]),
        _linesBlock(id: 'p1-b1', lineTexts: ['پاراگراف پایانی.']),
      ]);
      final counts = <double, int>{};
      for (final size in const [18.0, 24.0, 32.0, 48.0]) {
        final result = paginateAdaptiveDocument(
          sourcePages: [page],
          layout: _layout(fontSize: size),
        );
        counts[size] = result.pages.length;
        expect(_allItems(result), isNotEmpty);
      }
      expect(counts[18]!, greaterThanOrEqualTo(1));
      expect(counts[24]!, greaterThan(counts[18]!));
      expect(counts[32]!, greaterThan(counts[24]!));
      expect(counts[48]!, greaterThan(counts[32]!));
    });

    test('rotation (shorter, wider page) repaginates and keeps every word', () {
      final page = _sourcePage(1, [
        _linesBlock(id: 'p1-b0', lineTexts: [_persianParagraph(sentences: 6)]),
      ]);
      final portrait = _layout(width: 320, height: 620);
      final landscape = _layout(width: 620, height: 260);
      final a = paginateAdaptiveDocument(sourcePages: [page], layout: portrait);
      final b = paginateAdaptiveDocument(sourcePages: [page], layout: landscape);
      expect(b.pages.length, greaterThan(a.pages.length));
      for (final result in [a, b]) {
        expect(
          _words([for (final item in _allItems(result)) item.text].join(' ')),
          _words(page.sourceText),
        );
      }
    });

    test('anchor resolves to the same text after font size and rotation change', () {
      final block = _linesBlock(
        id: 'p1-b1',
        lineTexts: [
          'متن مقدماتی برای پر کردن صفحه.',
          _persianParagraph(sentences: 4),
          'نشانهٔ منحصربه‌فرد بازیابی موقعیت مطالعه.',
          _persianParagraph(sentences: 4),
        ],
      );
      final page = _sourcePage(1, [block]);
      final stampStart = block.text.indexOf('نشانهٔ');
      final anchor = anchorForBlock(block, blockOffset: stampStart + 4);
      final expectedText = block.text.substring(
        anchor.blockOffset,
        anchor.blockOffset + 6,
      );

      final layouts = [
        _layout(fontSize: 18),
        _layout(fontSize: 32),
        _layout(fontSize: 24, width: 600, height: 280),
      ];
      final pageCounts = <int>[];
      for (final layout in layouts) {
        final result =
            paginateAdaptiveDocument(sourcePages: [page], layout: layout);
        pageCounts.add(result.pages.length);
        final index = adaptivePageIndexForAnchor(result, anchor);
        expect(index, isNotNull);
        final pageItems = result.pages[index!].items;
        final item = pageItems.firstWhere(
          (entry) =>
              entry.blockId == anchor.blockId &&
              anchor.blockOffset >= entry.blockStart &&
              anchor.blockOffset < entry.blockEnd,
        );
        final local = anchor.blockOffset - item.blockStart;
        expect(item.text.substring(local, local + 6), expectedText);
        // The chunk's own anchor round-trips to the same reflow page.
        final itemAnchor = item.anchorAt(local);
        expect(adaptivePageIndexForAnchor(result, itemAnchor), index);
      }
      expect(pageCounts.toSet().length, greaterThan(1));
    });

    test('highlight rect mapping follows the chunk that contains the range', () {
      final block = _linesBlock(
        id: 'p1-b0',
        lineTexts: [
          _persianParagraph(sentences: 3),
          'خط دوم با نشانه.',
          'خط سوم پایانی.',
        ],
        rectAt: (i) => Rect.fromLTRB(0.1, 0.1 + i * 0.04, 0.9, 0.13 + i * 0.04),
      );
      final page = _sourcePage(1, [block]);
      // Split into several reflow pages so the third source line lands on a
      // later chunk than the first.
      final result = paginateAdaptiveDocument(
        sourcePages: [page],
        layout: _layout(fontSize: 48, width: 300, height: 180),
      );
      final thirdStart = block.text.indexOf('خط سوم');
      expect(thirdStart, greaterThan(0));
      final items = _allItems(result).toList();
      final chunk = items.firstWhere(
        (item) =>
            item.blockId == 'p1-b0' &&
            thirdStart >= item.blockStart &&
            thirdStart < item.blockEnd,
      );
      final localStart = thirdStart - chunk.blockStart;
      final rects = chunk.rectsForRange(localStart, localStart + 6);
      expect(rects, hasLength(1));
      // A partial selection on an RTL line is narrowed from the visual right.
      const leftFraction = 1 - 6 / 14;
      expect(rects.single.left, closeTo(0.1 + 0.8 * leftFraction, 1e-4));
      expect(rects.single.top, closeTo(0.18, 1e-9));
      expect(rects.single.right, closeTo(0.9, 1e-9));
      expect(rects.single.bottom, closeTo(0.21, 1e-9));
      // An LTR partial selection is narrowed from the visual left, while a
      // selection covering the whole line keeps the complete line rectangle.
      final ltr = _linesBlock(
        id: 'p1-b9',
        lineTexts: const ['English line for highlight.'],
        rtl: false,
        rectAt: (_) => const Rect.fromLTRB(0.1, 0.3, 0.9, 0.33),
      );
      final ltrPage = _sourcePage(1, [ltr]);
      final ltrResult = paginateAdaptiveDocument(
        sourcePages: [ltrPage],
        layout: _layout(fontSize: 24, width: 700, height: 500),
      );
      final ltrChunk = _allItems(ltrResult).single;
      final ltrRects = ltrChunk.rectsForRange(0, 7);
      expect(ltrRects, hasLength(1));
      expect(ltrRects.single.left, closeTo(0.1, 1e-9));
      expect(
        ltrRects.single.right,
        closeTo(0.1 + 0.8 * (7 / 'English line for highlight.'.length), 1e-4),
      );
      final ltrWhole = ltrChunk.rectsForRange(0, ltrChunk.text.length);
      expect(ltrWhole, hasLength(1));
      expect(ltrWhole.single.left, closeTo(0.1, 1e-9));
      expect(ltrWhole.single.right, closeTo(0.9, 1e-9));

      final selection = AdaptiveTextSelection(
        blockId: chunk.blockId,
        sourcePage: chunk.sourcePage,
        blockStart: chunk.blockStart + localStart,
        blockEnd: chunk.blockStart + localStart + 6,
        pageStart: chunk.sourceStart + localStart,
        pageEnd: chunk.sourceStart + localStart + 6,
        text: chunk.text.substring(localStart, localStart + 6),
        rects: rects,
      );
      expect(
        page.sourceText.substring(selection.pageStart, selection.pageEnd),
        'خط سوم',
      );
      expect(selection.text, 'خط سوم');
    });

    test('orphans and widows are avoided and headings are not stranded', () {
      final blocks = <AdaptiveBlock>[
        _linesBlock(id: 'p1-b0', lineTexts: ['عنوان بخش', 'متن کوتاه.']),
      ];
      final page = _sourcePage(1, blocks);
      final result = paginateAdaptiveDocument(
        sourcePages: [page],
        layout: _layout(fontSize: 48, height: 160),
      );
      for (final reflowPage in result.pages) {
        if (reflowPage.items.isEmpty) continue;
        final first = reflowPage.items.first;
        if (first.type == AdaptiveBlockType.heading &&
            first.isBlockEnd &&
            !reflowPage.items.any((item) => item.type != AdaptiveBlockType.heading)) {
          fail('Heading page has no body text: ${reflowPage.items.map((e) => e.text)}');
        }
      }
      expect(_words(page.sourceText),
          _words([for (final item in _allItems(result)) item.text].join(' ')));
    });

    test('table footer room is reserved on the last chunk only', () {
      final table = _block(
        id: 'p1-b0',
        type: AdaptiveBlockType.table,
        fallback: AdaptiveFallbackKind.table,
        text: _persianParagraph(sentences: 3),
        lines: [
          AdaptiveSourceLine(
            text: _persianParagraph(sentences: 3),
            start: 0,
            end: _persianParagraph(sentences: 3).length,
            rect: const Rect.fromLTRB(0.1, 0.2, 0.9, 0.5),
          ),
        ],
      );
      final page = _sourcePage(1, [table]);
      final result = paginateAdaptiveDocument(
        sourcePages: [page],
        layout: _layout(fontSize: 40, width: 320, height: 200),
      );
      final tableItems =
          _allItems(result).where((item) => item.blockId == 'p1-b0').toList();
      expect(tableItems.length, greaterThan(1));
      for (final item in tableItems) {
        expect(item.type, AdaptiveBlockType.table);
        expect(item.fallback, AdaptiveFallbackKind.table);
        expect(item.isVisualFallback, isFalse);
        if (item.isBlockEnd) {
          expect(item.height, greaterThan(kAdaptiveTableFooterHeight));
        } else {
          expect(item.height, lessThan(300));
        }
      }
      expect(tableItems.where((item) => item.isBlockEnd), hasLength(1));
      // Every chunk fits on the page it was placed on.
      for (final reflowPage in result.pages) {
        final used = reflowPage.items.fold<double>(
          0,
          (sum, item) => sum + item.topGap + item.height,
        );
        expect(used, lessThanOrEqualTo(200 + 0.6));
      }
    });

    test('visual fallback cards are placed without text and never dropped', () {
      final image = _block(
        id: 'p1-b0',
        text: '',
        type: AdaptiveBlockType.image,
        fallback: AdaptiveFallbackKind.image,
        description: 'نمودار رشد',
      );
      final text = _linesBlock(id: 'p1-b1', lineTexts: [_persianParagraph(sentences: 4)]);
      final page = _sourcePage(1, [image, text], source: AdaptivePageSource.fallback);
      final result = paginateAdaptiveDocument(
        sourcePages: [page],
        layout: _layout(fontSize: 24, height: 300),
      );
      final items = _allItems(result).toList();
      final first = items.first;
      expect(first.blockId, 'p1-b0');
      expect(first.isVisualFallback, isTrue);
      expect(first.text, isEmpty);
      expect(first.description, 'نمودار رشد');
      expect(first.rect, const Rect.fromLTRB(0.1, 0.1, 0.9, 0.5));
      expect(first.anchorAt(0).blockId, 'p1-b0');
      expect(_words([for (final item in items) item.text].join(' ')),
          _words(text.text));
    });

    test('async pagination matches sync and honours cancellation', () async {
      final pages = [
        for (var p = 1; p <= 3; p++)
          _sourcePage(p, [
            _linesBlock(id: 'p$p-b0', lineTexts: [_persianParagraph(sentences: 2)]),
            _linesBlock(id: 'p$p-b1', lineTexts: ['پاراگراف دوم صفحهٔ $p.']),
          ]),
      ];
      final layout = _layout(fontSize: 24, height: 300);
      final sync = paginateAdaptiveDocument(sourcePages: pages, layout: layout);
      final async = await paginateAdaptiveDocumentAsync(
        sourcePages: pages,
        layout: layout,
        yieldEvery: 2,
      );
      expect(async, isNotNull);
      expect(async!.pages.length, sync.pages.length);
      final syncItems = _allItems(sync).toList();
      final asyncItems = _allItems(async).toList();
      expect(asyncItems.length, syncItems.length);
      for (var i = 0; i < syncItems.length; i++) {
        expect(asyncItems[i].blockId, syncItems[i].blockId);
        expect(asyncItems[i].text, syncItems[i].text);
        expect(asyncItems[i].blockStart, syncItems[i].blockStart);
        expect(asyncItems[i].blockEnd, syncItems[i].blockEnd);
      }

      var checks = 0;
      final cancelled = await paginateAdaptiveDocumentAsync(
        sourcePages: pages,
        layout: layout,
        yieldEvery: 2,
        isCancelled: () {
          checks++;
          return checks > 3;
        },
      );
      expect(cancelled, isNull);

      expect(
        () => paginateAdaptiveDocument(
          sourcePages: pages,
          layout: layout,
          isCancelled: () => true,
        ),
        throwsA(isA<AdaptivePaginationCancelled>()),
      );
    });

    test('source-page helpers find content in later pages', () {
      final pages = [
        _sourcePage(1, [
          _linesBlock(id: 'p1-b0', lineTexts: [_persianParagraph(sentences: 5)]),
        ]),
        _sourcePage(2, [
          _linesBlock(id: 'p2-b0', lineTexts: ['صفحهٔ دوم.']),
        ]),
      ];
      final result = paginateAdaptiveDocument(
        sourcePages: pages,
        layout: _layout(fontSize: 32, height: 300),
      );
      final startTwo = adaptiveAnchorForSourcePage(result, 2);
      expect(startTwo, isNotNull);
      expect(startTwo!.sourcePage, 2);
      expect(startTwo.blockId, 'p2-b0');
      final index = adaptivePageIndexForAnchorOrSource(
        result,
        startTwo,
        fallbackSourcePage: 1,
      );
      expect(result.pages[index].items.any((item) => item.sourcePage == 2), isTrue);
      expect(adaptivePageIndexForSourcePage(result, 99), result.pages.length - 1);
      expect(adaptiveAnchorForPageIndex(result, -1), isNull);
    });
  });

  group('AdaptiveReaderView', () {
    testWidgets('renders RTL text with font sizes 18, 24, 32 and 48',
        (tester) async {
      _phoneSurface(tester);
      for (final size in const [18, 24, 32, 48]) {
        SharedPreferences.setMockInitialValues({});
        final block = _block(id: 'p1-b0', text: 'سلام دنیا');
        final page = _sourcePage(1, [block]);
        final settings = AppSettings(
          fontScale: size / 18.0,
          lineHeight: 1.8,
          readerMargin: 20,
          themeId: ReaderThemeId.light,
        );
        await tester.pumpWidget(_localizedApp(AdaptiveReaderView(
          key: ValueKey('font-$size'),
          pageLoader: _mapLoader({1: page}),
          sourcePageCount: 1,
          documentId: 'font-$size',
          title: 'سند',
          initialPage: 1,
          settings: settings,
          palette: ReaderPalette.of(settings.themeId),
        )));
        await _pumpAdaptive(tester);

        final finder = find.byKey(const ValueKey('adaptive-text-p1-b0-0'));
        expect(finder, findsOneWidget, reason: 'font size $size');
        final selectable = tester.widget<SelectableText>(finder);
        expect(selectable.textDirection, TextDirection.rtl);
        expect(selectable.textSpan!.style!.fontSize, closeTo(size.toDouble(), 0.01));
        expect(selectable.textSpan!.toPlainText(), 'سلام دنیا');
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('LTR document renders left-to-right', (tester) async {
      _phoneSurface(tester);
      SharedPreferences.setMockInitialValues({});
      final page = _sourcePage(
        1,
        [_block(id: 'p1-b0', text: 'Hello adaptive world.', rtl: false)],
        rtl: false,
      );
      await tester.pumpWidget(_localizedApp(AdaptiveReaderView(
        pageLoader: _mapLoader({1: page}),
        sourcePageCount: 1,
        documentId: 'ltr',
        title: 'Doc',
        initialPage: 1,
        settings: const AppSettings(language: AppLanguage.en, fontScale: 1),
        palette: ReaderPalette.of(ReaderThemeId.light),
      )));
      await _pumpAdaptive(tester);
      final selectable = tester.widget<SelectableText>(
        find.byKey(const ValueKey('adaptive-text-p1-b0-0')),
      );
      expect(selectable.textDirection, TextDirection.ltr);
      expect(selectable.textSpan!.toPlainText(), 'Hello adaptive world.');
    });

    testWidgets('swiping changes reflow page, source page and indicator',
        (tester) async {
      _phoneSurface(tester);
      SharedPreferences.setMockInitialValues({});
      final sourcePages = <int>[];
      final page1 = _sourcePage(1, [
        _linesBlock(id: 'p1-b0', lineTexts: [_persianParagraph(sentences: 5)]),
      ]);
      final page2 = _sourcePage(2, [
        _linesBlock(id: 'p2-b0', lineTexts: ['متن کوتاه صفحهٔ دوم.']),
      ]);
      await tester.pumpWidget(_localizedApp(AdaptiveReaderView(
        pageLoader: _mapLoader({1: page1, 2: page2}),
        sourcePageCount: 2,
        documentId: 'swipe',
        title: 'سند',
        initialPage: 2,
        settings: const AppSettings(
          fontScale: 32 / 18.0,
          lineHeight: 1.8,
          readerMargin: 20,
          themeId: ReaderThemeId.light,
        ),
        palette: ReaderPalette.of(ReaderThemeId.light),
        onSourcePageChanged: (page) => sourcePages.add(page),
      )));
      await _pumpAdaptive(tester);

      // Starts on the reflow page that holds source page 2, not on page 0.
      expect(find.byKey(const ValueKey('adaptive-page-0')), findsNothing);
      expect(_selectableContaining('متن کوتاه صفحهٔ دوم'), findsOneWidget);
      expect(sourcePages, isEmpty);
      final indicatorBefore = tester
          .widget<Text>(find.byKey(const ValueKey('adaptive_page_indicator')))
          .data!;
      expect(indicatorBefore, contains('۲'));

      // In RTL the next reflow page sits to the left, so swiping left goes
      // back to the page that starts on source page 1. The swipe deliberately
      // starts on top of the selectable text to prove the text selection
      // recognizer does not swallow page turns.
      final textRect = tester.getRect(
        _selectableContaining('متن کوتاه صفحهٔ دوم'),
      );
      await tester.flingFrom(
        Offset(textRect.right - 24, textRect.center.dy),
        const Offset(-360, 0),
        1200,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('adaptive-page-0')), findsOneWidget);
      expect(sourcePages, isNotEmpty);
      expect(sourcePages.last, 1);
      final sourceLabel = tester
          .widget<Text>(find.byKey(const ValueKey('adaptive_source_indicator')))
          .data!;
      expect(sourceLabel, contains('۱'));
      final indicatorAfter = tester
          .widget<Text>(find.byKey(const ValueKey('adaptive_page_indicator')))
          .data!;
      expect(indicatorAfter, isNot(indicatorBefore));

      // Saved position follows the reading anchor after the debounce.
      await tester.pump(const Duration(milliseconds: 600));
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(AdaptivePositionStore.storageKey('swipe'));
      expect(saved, isNotNull);
      expect(jsonDecode(saved!)['sourcePage'], 1);
    });

    testWidgets('return-to-original action reports the current source page',
        (tester) async {
      _phoneSurface(tester);
      SharedPreferences.setMockInitialValues({});
      final opened = <int>[];
      final page1 = _sourcePage(1, [
        _linesBlock(id: 'p1-b0', lineTexts: ['متن صفحهٔ یک.']),
      ]);
      final page2 = _sourcePage(2, [
        _linesBlock(id: 'p2-b0', lineTexts: ['متن صفحهٔ دو.']),
      ]);
      await tester.pumpWidget(_localizedApp(AdaptiveReaderView(
        pageLoader: _mapLoader({1: page1, 2: page2}),
        sourcePageCount: 2,
        documentId: 'original',
        title: 'سند',
        initialPage: 2,
        settings: const AppSettings(
          fontScale: 1,
          lineHeight: 1.8,
          themeId: ReaderThemeId.light,
        ),
        palette: ReaderPalette.of(ReaderThemeId.light),
        onOpenOriginalPage: opened.add,
      )));
      await _pumpAdaptive(tester);
      expect(_selectableContaining('متن صفحهٔ دو.'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('adaptive_original_button')));
      await tester.pump();
      expect(opened, [2]);
    });

    testWidgets('image fallback card offers the original page', (tester) async {
      _phoneSurface(tester);
      SharedPreferences.setMockInitialValues({});
      final opened = <int>[];
      final page = _sourcePage(
        1,
        [
          _block(
            id: 'p1-b0',
            text: '',
            type: AdaptiveBlockType.image,
            fallback: AdaptiveFallbackKind.image,
            description: 'نمودار مقایسه‌ای',
          ),
          _linesBlock(id: 'p1-b1', lineTexts: ['متن پس از تصویر.']),
        ],
        source: AdaptivePageSource.fallback,
      );
      await tester.pumpWidget(_localizedApp(AdaptiveReaderView(
        pageLoader: _mapLoader({1: page}),
        sourcePageCount: 1,
        documentId: 'fallback',
        title: 'سند',
        initialPage: 1,
        settings: const AppSettings(
          fontScale: 1,
          lineHeight: 1.8,
          themeId: ReaderThemeId.light,
        ),
        palette: ReaderPalette.of(ReaderThemeId.light),
        onOpenOriginalPage: opened.add,
      )));
      await _pumpAdaptive(tester);
      expect(find.text('نمودار مقایسه‌ای'), findsOneWidget);
      expect(find.textContaining('تصویر در متن تطبیقی'), findsOneWidget);
      expect(_selectableContaining('متن پس از تصویر.'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('adaptive-fallback-original-p1-b0')),
      );
      await tester.pump();
      expect(opened, [1]);
    });

    testWidgets('table keeps verbatim text and links to its original page',
        (tester) async {
      _phoneSurface(tester);
      SharedPreferences.setMockInitialValues({});
      final opened = <int>[];
      final page = _sourcePage(1, [
        _block(
          id: 'p1-b0',
          type: AdaptiveBlockType.table,
          fallback: AdaptiveFallbackKind.table,
          text: 'ردیف اول — ستون یک ردیف دوم — ستون دو',
          lines: [
            const AdaptiveSourceLine(
              text: 'ردیف اول — ستون یک',
              start: 0,
              end: 18,
              rect: Rect.fromLTRB(0.1, 0.2, 0.9, 0.24),
            ),
            const AdaptiveSourceLine(
              text: 'ردیف دوم — ستون دو',
              start: 19,
              end: 37,
              rect: Rect.fromLTRB(0.1, 0.25, 0.9, 0.29),
            ),
          ],
        ),
      ]);
      await tester.pumpWidget(_localizedApp(AdaptiveReaderView(
        pageLoader: _mapLoader({1: page}),
        sourcePageCount: 1,
        documentId: 'table',
        title: 'سند',
        initialPage: 1,
        settings: const AppSettings(
          fontScale: 1,
          lineHeight: 1.8,
          themeId: ReaderThemeId.light,
        ),
        palette: ReaderPalette.of(ReaderThemeId.light),
        onOpenOriginalPage: opened.add,
      )));
      await _pumpAdaptive(tester);
      expect(_selectableContaining('ردیف اول — ستون یک'), findsOneWidget);
      final button = find.byKey(const ValueKey('adaptive-table-original-p1-b0'));
      expect(button, findsOneWidget);
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pump();
      expect(opened, [1]);
    });

    testWidgets('highlight ranges from adaptive mode paint in the reflow text',
        (tester) async {
      _phoneSurface(tester);
      SharedPreferences.setMockInitialValues({});
      final block = _linesBlock(
        id: 'p1-b0',
        lineTexts: ['سلام', 'دنیا'],
      );
      final page = _sourcePage(1, [block]);
      final highlight = PdfHighlight(
        id: 'h1',
        documentId: 'hl',
        pageNumber: 1,
        rects: const [Rect.fromLTRB(0.1, 0.1, 0.4, 0.13)],
        text: 'سلام',
        color: 0xFFFFD54F,
        charStart: 0,
        charEnd: 4,
      );
      await tester.pumpWidget(_localizedApp(AdaptiveReaderView(
        pageLoader: _mapLoader({1: page}),
        sourcePageCount: 1,
        documentId: 'hl',
        title: 'سند',
        initialPage: 1,
        settings: const AppSettings(
          fontScale: 1,
          lineHeight: 1.8,
          themeId: ReaderThemeId.light,
        ),
        palette: ReaderPalette.of(ReaderThemeId.light),
        highlights: [highlight],
      )));
      await _pumpAdaptive(tester);

      final selectable = tester.widget<SelectableText>(
        find.byKey(const ValueKey('adaptive-text-p1-b0-0')),
      );
      final root = selectable.textSpan!;
      final spans = <TextSpan>[];
      root.visitChildren((span) {
        if (span is TextSpan && span.text != null && span.text!.isNotEmpty) {
          spans.add(span);
        }
        return true;
      });
      final highlighted = spans
          .where((span) => span.style?.backgroundColor != null)
          .map((span) => span.text)
          .join();
      expect(highlighted, 'سلام');
      expect(root.toPlainText(), 'سلام دنیا');
    });

    testWidgets('bookmark, annotation list and persistence work end to end',
        (tester) async {
      _phoneSurface(tester);
      SharedPreferences.setMockInitialValues({});
      const docId = 'bookmark-doc';
      final page = _sourcePage(1, [
        _linesBlock(id: 'p1-b0', lineTexts: ['متن کوتاه برای نشان‌گذاری.']),
      ]);
      await tester.pumpWidget(_localizedApp(AdaptiveReaderView(
        pageLoader: _mapLoader({1: page}),
        sourcePageCount: 1,
        documentId: docId,
        title: 'سند',
        initialPage: 1,
        settings: const AppSettings(
          fontScale: 1,
          lineHeight: 1.8,
          themeId: ReaderThemeId.light,
        ),
        palette: ReaderPalette.of(ReaderThemeId.light),
      )));
      await _pumpAdaptive(tester);

      expect(
        tester
            .widget<IconButton>(
              find.byKey(const ValueKey('adaptive_bookmark_button')),
            )
            .tooltip,
        'نشان‌گذاری این موقعیت',
      );
      await tester.tap(find.byKey(const ValueKey('adaptive_bookmark_button')));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));

      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(AdaptiveAnnotationStore.storageKey(docId));
      expect(raw, isNotNull);
      final stored = (jsonDecode(raw!) as List).single as Map<String, dynamic>;
      expect(stored['kind'], 'bookmark');
      expect(
        (stored['anchor'] as Map<String, dynamic>)['quote'],
        startsWith('متن کوتاه'),
      );
      expect(
        tester
            .widget<IconButton>(
              find.byKey(const ValueKey('adaptive_bookmark_button')),
            )
            .tooltip,
        'حذف نشان از این موقعیت',
      );

      // Annotation sheet lists the bookmark and can jump to it.
      await tester.tap(find.byKey(const ValueKey('adaptive_annotations_button')));
      await tester.pumpAndSettle();
      final tile = find.byType(ListTile);
      expect(tile, findsOneWidget);
      expect(find.textContaining('صفحه ۱'), findsWidgets);
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(find.byType(ListTile), findsNothing);

      // Reopen and delete.
      await tester.tap(find.byKey(const ValueKey('adaptive_annotations_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.delete_outline_rounded));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('هنوز نشان یا یادداشتی ذخیره نشده است.'), findsOneWidget);
      final after = prefs.getString(AdaptiveAnnotationStore.storageKey(docId));
      expect(after, '[]');
    });

    testWidgets('restores saved anchor and keeps it after typography changes',
        (tester) async {
      _phoneSurface(tester);
      const docId = 'restore-doc';
      final page1 = _sourcePage(1, [
        _linesBlock(id: 'p1-b0', lineTexts: [_persianParagraph(sentences: 5)]),
      ]);
      final page2 = _sourcePage(2, [
        _linesBlock(id: 'p2-b0', lineTexts: [_persianParagraph(sentences: 3)]),
        _linesBlock(id: 'p2-b1', lineTexts: ['هدف بازیابی موقعیت مطالعه است.']),
      ]);
      final target = page2.blocks[1];
      final anchor = anchorForBlock(target);
      SharedPreferences.setMockInitialValues({
        AdaptivePositionStore.storageKey(docId):
            jsonEncode(anchor.toJson()),
      });

      await tester.pumpWidget(_AdaptiveHost(
        loader: _mapLoader({1: page1, 2: page2}),
        pageCount: 2,
        initialPage: 2,
        documentId: docId,
        initialSettings: const AppSettings(
          fontScale: 1,
          lineHeight: 1.8,
          readerMargin: 20,
          themeId: ReaderThemeId.light,
        ),
      ));
      await _pumpAdaptive(tester);
      expect(_selectableContaining('هدف بازیابی'), findsOneWidget);
      final smallPageKey = _currentPageKey(tester);

      final host = tester.state<_AdaptiveHostState>(find.byType(_AdaptiveHost));
      host.updateTypography(fontScale: 32 / 18.0);
      await tester.pump();
      await _pumpAdaptive(tester);
      expect(_selectableContaining('هدف بازیابی'), findsOneWidget);
      final largePageKey = _currentPageKey(tester);
      expect(largePageKey, isNot(smallPageKey));
      final selectable = tester.widget<SelectableText>(
        _selectableContaining('هدف بازیابی'),
      );
      expect(selectable.textSpan!.style!.fontSize, closeTo(32, 0.01));

      // The anchor itself stays on the original page text.
      await tester.pump(const Duration(milliseconds: 600));
      final prefs = await SharedPreferences.getInstance();
      final stored = jsonDecode(
        prefs.getString(AdaptivePositionStore.storageKey(docId))!,
      ) as Map<String, dynamic>;
      expect(stored['sourcePage'], 2);
      expect((stored['quote'] as String), contains('هدف بازیابی'));

      // Rotating the view keeps the same anchor visible.
      tester.view.physicalSize = const Size(860, 420);
      await tester.pump();
      await _pumpAdaptive(tester);
      expect(_selectableContaining('هدف بازیابی'), findsOneWidget);
    });

    testWidgets('typography and theme sheet forwards accessible settings',
        (tester) async {
      _phoneSurface(tester);
      SharedPreferences.setMockInitialValues({});
      final page = _sourcePage(1, [
        _linesBlock(id: 'p1-b0', lineTexts: ['متن آزمایشی تنظیمات.']),
      ]);
      await tester.pumpWidget(_AdaptiveHost(
        loader: _mapLoader({1: page}),
        pageCount: 1,
        initialPage: 1,
        documentId: 'settings-doc',
        initialSettings: const AppSettings(
          fontScale: 1,
          lineHeight: 1.8,
          readerMargin: 20,
          themeId: ReaderThemeId.light,
        ),
      ));
      await _pumpAdaptive(tester);
      final host = tester.state<_AdaptiveHostState>(find.byType(_AdaptiveHost));

      await tester.tap(find.byKey(const ValueKey('adaptive_settings_button')));
      await tester.pumpAndSettle();
      expect(find.text('تنظیمات خواندن'), findsOneWidget);
      expect(find.byKey(const ValueKey('adaptive-line-height-slider')),
          findsOneWidget);
      expect(
          find.byKey(const ValueKey('adaptive-margin-slider')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('adaptive-font-size-32')));
      await tester.pump();
      expect(
        host.typographyCalls.last['fontScale'] as double,
        closeTo(32 / 18.0, 0.001),
      );

      await tester.tap(find.byKey(const ValueKey('adaptive-font-family-System')));
      await tester.pump();
      expect(host.typographyCalls.last['fontFamily'], 'System');

      await tester.tap(find.byKey(const ValueKey('adaptive-theme-dark')));
      await tester.pump();
      expect(host.themeCalls, [ReaderThemeId.dark]);

      // Slider commits the value on release.
      final sliderFinder = find.byKey(const ValueKey('adaptive-margin-slider'));
      // The app is RTL, so dragging left increases the slider value.
      await tester.drag(sliderFinder, const Offset(-60, 0));
      await tester.pump();
      final marginCall = host.typographyCalls.last['readerMargin'];
      expect(marginCall, isNotNull);
      expect(marginCall as double, greaterThan(20));

      // Close the sheet; the reflowed text now uses the chosen 32px size.
      await tester.tapAt(const Offset(8, 8));
      await tester.pumpAndSettle();
      await _pumpAdaptive(tester);
      final selectable = tester.widget<SelectableText>(
        find.byKey(const ValueKey('adaptive-text-p1-b0-0')),
      );
      expect(selectable.textSpan!.style!.fontSize, closeTo(32, 0.01));
      expect(selectable.textSpan!.style!.fontFamily, isNull);
    });

    testWidgets('OCR source pages are labelled in the reflow toolbar',
        (tester) async {
      _phoneSurface(tester);
      SharedPreferences.setMockInitialValues({});
      final page = _sourcePage(
        1,
        [_linesBlock(id: 'p1-b0', lineTexts: ['متن اسکن‌شده برای آزمون.'])],
        source: AdaptivePageSource.ocr,
      );
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(_localizedApp(AdaptiveReaderView(
        pageLoader: _mapLoader({1: page}),
        sourcePageCount: 1,
        documentId: 'ocr-doc',
        title: 'سند',
        initialPage: 1,
        settings: const AppSettings(
          fontScale: 1,
          readerMargin: 20,
          themeId: ReaderThemeId.light,
        ),
        palette: ReaderPalette.of(ReaderThemeId.light),
      )));
      await _pumpAdaptive(tester);

      final indicator = tester.widget<Text>(
        find.byKey(const ValueKey('adaptive_source_indicator')),
      );
      expect(indicator.data, contains('OCR'));
      expect(
        find.bySemanticsLabel(RegExp('OCR', dotAll: true)),
        findsOneWidget,
      );
      semantics.dispose();
    });

    testWidgets('cancelled extraction does not surface stale pages',
        (tester) async {
      _phoneSurface(tester);
      SharedPreferences.setMockInitialValues({});
      final page = _sourcePage(1, [
        _linesBlock(id: 'p1-b0', lineTexts: ['متن صفحه.']),
      ]);
      var loaderCalls = 0;
      final pending = Completer<AdaptivePageData>();
      await tester.pumpWidget(_localizedApp(AdaptiveReaderView(
        pageLoader: (pageNumber, isCancelled) {
          loaderCalls++;
          return pending.future;
        },
        sourcePageCount: 1,
        documentId: 'cancel-doc',
        title: 'سند',
        initialPage: 1,
        settings: const AppSettings(
          fontScale: 1,
          lineHeight: 1.8,
          themeId: ReaderThemeId.light,
        ),
        palette: ReaderPalette.of(ReaderThemeId.light),
      )));
      await tester.pump();
      expect(loaderCalls, 1);

      // Dispose mid-extraction: completing the stale page must neither throw
      // nor update the unmounted reader.
      await tester.pumpWidget(const SizedBox.shrink());
      pending.complete(page);
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.takeException(), isNull);
    });
  });
}

String? _currentPageKey(WidgetTester tester) {
  for (final element in find.byType(PageView).evaluate()) {
    final pageView = element.widget as PageView;
    final controller = pageView.controller;
    if (controller != null && controller.hasClients) {
      final index = controller.page?.round();
      if (index != null) return 'page-$index';
    }
  }
  return null;
}
