import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:dastresa_mobile/app/theme/app_theme.dart';
import 'package:dastresa_mobile/core/models/app_settings.dart';
import 'package:dastresa_mobile/core/utils/persian_text.dart';
import 'package:dastresa_mobile/features/highlight/highlight_card_sheet.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

({String text, List<GlyphBox> boxes}) _loadPage2Fixture() {
  final lines = File('test/fixtures/page2_chars.tsv')
      .readAsLinesSync()
      .where((line) => line.isNotEmpty && !line.startsWith('#'))
      .toList();
  final codes = <int>[];
  final boxes = <GlyphBox>[];
  for (final line in lines) {
    final parts = line.split('\t');
    codes.add(int.parse(parts[0]));
    boxes.add((
      left: double.parse(parts[1]),
      bottom: double.parse(parts[2]),
      right: double.parse(parts[3]),
      top: double.parse(parts[4]),
    ));
  }
  return (text: String.fromCharCodes(codes), boxes: boxes);
}

Widget _localizedApp(Widget home) {
  return MaterialApp(
    locale: const Locale('fa'),
    supportedLocales: const [Locale('fa'), Locale('en')],
    localizationsDelegates: const [
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    theme: buildAppTheme(ReaderThemeId.light),
    home: home,
  );
}

void main() {
  group('normalizeExtractedPdfText (real page 2 glyph geometry)', () {
    late List<String> lines;

    setUpAll(() {
      final fixture = _loadPage2Fixture();
      lines = normalizeExtractedPdfText(
        fixture.text,
        fixture.boxes,
      ).split('\n');
    });

    test('keeps guillemets and Latin parentheticals like the PDF', () {
      expect(
        lines[1],
        'نام عملیات نظامی آمریکا علیه ایران، «خشم حماسی» (Operation Epic Fury)، به سبب',
      );
      expect(
        lines[4],
        'جنگ و زور (Force) را می کاود. پرسش محوری او این است که جنگ، پس از آغاز، چه چیزی',
      );
    });

    test('places superscript footnote marker and date parentheses', () {
      expect(lines[2], contains('است.۱ سیمون وی، در'));
      expect(
        lines[13],
        'بامداد ۲۸ فوریه ۲۰۲۶ (۹ اسفند ۱۴۰۴) حملات مشترک آمریکا و اسرائیل به',
      );
    });

    test('leaves no reversed brackets or malformed phrases', () {
      final result = lines.join('\n');
      expect(result, isNot(contains(')Operation')));
      expect(result, isNot(contains(') Fury')));
      expect(result, isNot(contains(') Force')));
      expect(result, isNot(contains('Operation Epic Fury)(')));
      expect(result, isNot(contains('»خشم')));
      expect(result, isNot(contains('»ایلیاد')));
      expect(result, contains('«ابزار قدرت»'));
      expect(result, contains('«قید قدرت»'));
    });
  });

  test('restores a missing space between Persian words from glyph gap', () {
    const raw = 'بهتدریج';
    final boxes = <GlyphBox>[
      (left: 83.27, bottom: 428.42, right: 85.36, top: 433.76),
      (left: 79.30, bottom: 430.66, right: 83.52, top: 435.32),
      (left: 75.71, bottom: 430.66, right: 78.38, top: 436.08),
      (left: 71.12, bottom: 430.64, right: 76.06, top: 435.34),
      (left: 66.80, bottom: 427.71, right: 70.18, top: 432.56),
      (left: 63.59, bottom: 428.44, right: 66.37, top: 433.76),
      (left: 57.91, bottom: 427.34, right: 63.89, top: 434.00),
    ];

    expect(normalizeExtractedPdfText(raw, boxes), 'به تدریج');
  });

  group('normalizeExtractedPdfRange (selected formatted pdfrx range)', () {
    late String rawText;
    late List<GlyphBox> rawBoxes;
    late String formattedText;
    late int selectionStart;
    late int selectionEnd;

    setUpAll(() {
      final fixture = _loadPage2Fixture();
      rawText = fixture.text;
      rawBoxes = fixture.boxes;
      // pdfrx formatted page text equals raw PDFium text minus carriage
      // returns, and rewrites glyph geometry for spaces/segments.
      formattedText = rawText.replaceAll('\r', '');
      selectionStart = formattedText.indexOf(
        'نام عملیات نظامی آمریکا علیه ایران',
      );
      selectionEnd =
          formattedText.indexOf('را می کاود.', selectionStart) +
          'را می کاود.'.length;
      expect(selectionStart, greaterThanOrEqualTo(0));
      expect(selectionEnd, greaterThan(selectionStart));
    });

    test('recovers raw glyph order for selected mixed Persian/Latin text', () {
      final selected = normalizeExtractedPdfRange(
        rawText: rawText,
        rawBoxes: rawBoxes,
        formattedText: formattedText,
        start: selectionStart,
        end: selectionEnd,
      );

      expect(selected, contains('«خشم حماسی» (Operation Epic Fury)، به سبب'));
      expect(selected, contains('(Force) را می کاود.'));
      expect(selected, contains('مقالاتی چون «ایلیاد یا شعر زور»'));
      expect(selected, isNot(contains('OperationEpic')));
      expect(selected, isNot(contains('Fu ry')));
      expect(selected, isNot(contains('Forc e')));
      expect(selected, isNot(contains(')Operation')));
      expect(selected, isNot(contains(') Force')));
      expect(selected, isNot(contains('»خشم')));
      expect(selected.split('\n'), hasLength(4));
    });

    test('keeps non-RTL selections unchanged', () {
      final selected = normalizeExtractedPdfRange(
        rawText: 'Levinas 1961.\r\n',
        rawBoxes: const [],
        formattedText: 'Levinas 1961.\n',
        start: 0,
        end: 'Levinas 1961.'.length,
      );
      expect(selected, 'Levinas 1961.');
    });
  });

  group('repairExtractedPersianText fallback', () {
    test('repairs reversed Latin and flipped Persian parentheses', () {
      const raw =
          'نام عملیات نظامی آمریکا علیه ایران، «خشم حماسی» ) Fury Epic Operation)، به سبب '
          'اشارات صریح‌اش یادآور ایلیاد هومر است.1\r\n'
          'سیمون وی، در مقالاتی چون «ایلیاد یا شعر زور» نسبت جنگ و زور )Force) را می‌کاود؛ '
          'بامداد ۲۸ فوریه ۲۰۲۶ )۹ اسفند 1۴۰۴( حملات آغاز شد.';
      final repaired = repairExtractedPersianText(raw);
      expect(repaired, contains('«خشم حماسی» (Operation Epic Fury)،'));
      expect(repaired, contains('«ایلیاد یا شعر زور»'));
      expect(repaired, contains('(Force)'));
      expect(repaired, contains('(۹ اسفند ۱۴۰۴)'));
      expect(repaired, contains('است.۱'));
      expect(repaired, isNot(contains(') Fury')));
      expect(repaired, isNot(contains(')Force')));
      expect(repaired, isNot(contains(')۹ اسفند')));
    });

    test('does not corrupt already-normalized multi-quote and paren text', () {
      const normalized =
          'مقالاتی چون «ایلیاد یا شعر زور»، «تأملاتی درباره‌ی جنگ» و '
          '«تأملاتی درباره‌ی بربریت» (Epic) و (Fury) را می‌سنجد.\n'
          'دست داده است» و تنها عاطفه‌ای که او را زنده نگه می‌دارد '
          '«عشق به اربابش» است.';
      final repaired = repairExtractedPersianText(normalized);
      expect(
        repaired,
        'مقالاتی چون «ایلیاد یا شعر زور»، «تأملاتی درباره‌ی جنگ» و '
        '«تأملاتی درباره‌ی بربریت» (Epic) و (Fury) را می‌سنجد.\n'
        'دست داده است» و تنها عاطفه‌ای که او را زنده نگه می‌دارد '
        '«عشق به اربابش» است.',
      );
    });

    test('does not convert digits in non-RTL text', () {
      const input =
          'Levinas, Emmanuel. Totalité et infini. Essai sur l’extériorité. 1961.';
      final repaired = repairExtractedPersianText(input);
      expect(repaired, contains('1961'));
      expect(repaired, isNot(contains('۱۹۶۱')));
    });
  });

  group('HighlightCardSheet', () {
    testWidgets('shows corrected parentheses in the quote card', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(430, 932);
      addTearDown(tester.view.reset);

      // Logical text produced by normalizeExtractedPdfText from the real page
      // geometry; physical line breaks must collapse inside the card.
      const normalizedQuote =
          'نام عملیات نظامی آمریکا علیه ایران، «خشم حماسی» (Operation Epic Fury)، به سبب\n'
          'اشارات صریح اش یادآور داستان ایلیاد هومر و تفسیر سیمون وی از آن است.۱ سیمون وی، در\n'
          'مقالاتی چون «ایلیاد یا شعر زور»، «تأملاتی درباره ی جنگ» و «تأملاتی درباره ی بربریت»، نسبت\n'
          'جنگ و زور (Force) را می کاود.';

      await tester.pumpWidget(
        _localizedApp(
          const Scaffold(
            body: HighlightCardSheet(
              initialText: normalizedQuote,
              documentTitle: 'خشم حماسی و زور',
              pageNumber: 2,
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.textContaining('(Operation Epic Fury)'), findsOneWidget);
      expect(find.textContaining('(Force)'), findsOneWidget);
      expect(find.textContaining('«خشم حماسی»'), findsOneWidget);
      expect(find.textContaining(')Operation'), findsNothing);
      expect(find.textContaining(') Fury'), findsNothing);
      expect(find.textContaining(') Force'), findsNothing);
      // Line wraps were collapsed to spaces.
      expect(find.textContaining('به سبب اشارات'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
