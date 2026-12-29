import 'dart:convert';
import 'dart:io';

import 'package:dastresa_mobile/core/utils/hash_utils.dart';
import 'package:dastresa_mobile/features/pdf_reader/pdf_highlights.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _hocr = '''
<html><body><div class='ocr_page' title='bbox 0 0 1000 1400'>
<span class='ocr_line' title='bbox 100 200 900 260'>
<span class='ocrx_word' title='bbox 750 200 900 260'>سلام</span>
<span class='ocrx_word' title='bbox 600 205 740 255'>دنیا</span>
</span>
<span class='ocr_line' title='bbox 100 400 800 450'>
<span class='ocrx_word' title='bbox 100 400 250 450'>Hello</span>
<span class='ocrx_word' title='bbox 300 400 500 450'>world &amp; more</span>
</span>
</div></body></html>
''';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('normalized geometry', () {
    test('merges fragments of one visual line and keeps other lines', () {
      final merged = mergeNormalizedLineRects([
        const Rect.fromLTRB(0.10, 0.10, 0.30, 0.14),
        const Rect.fromLTRB(0.32, 0.10, 0.50, 0.14),
        const Rect.fromLTRB(0.10, 0.20, 0.40, 0.24),
      ]);
      expect(merged, hasLength(2));
      expect(merged[0].left, closeTo(0.10, 1e-9));
      expect(merged[0].right, closeTo(0.50, 1e-9));
      expect(merged[1].top, closeTo(0.20, 1e-9));
    });

    test('does not merge far-apart fragments on the same baseline', () {
      final merged = mergeNormalizedLineRects([
        const Rect.fromLTRB(0.05, 0.10, 0.20, 0.14),
        const Rect.fromLTRB(0.70, 0.10, 0.90, 0.14),
      ]);
      expect(merged, hasLength(2));
    });

    test('finds the most recent highlight at a normalized point', () {
      const first = PdfHighlight(
        id: 'h1',
        documentId: 'doc',
        pageNumber: 1,
        rects: [Rect.fromLTRB(0.1, 0.1, 0.5, 0.15)],
        text: 'first',
        color: 0xFFFFD54F,
      );
      const second = PdfHighlight(
        id: 'h2',
        documentId: 'doc',
        pageNumber: 1,
        rects: [Rect.fromLTRB(0.2, 0.1, 0.6, 0.15)],
        text: 'second',
        color: 0xFF81C784,
      );
      expect(
        findPdfHighlightAt([first, second], 1, const Offset(0.3, 0.12))?.id,
        'h2',
      );
      expect(
        findPdfHighlightAt([first, second], 1, const Offset(0.55, 0.12))?.id,
        'h2',
      );
      expect(
        findPdfHighlightAt([first, second], 1, const Offset(0.9, 0.9)),
        isNull,
      );
      expect(
        findPdfHighlightAt([first, second], 2, const Offset(0.3, 0.12)),
        isNull,
      );
    });
  });

  group('hOCR parsing and selection', () {
    test('orders RTL lines right-to-left and Latin lines left-to-right', () {
      final parsed = parseHocr(_hocr, 1000, 1400);
      expect(parsed.lines, hasLength(2));
      expect(parsed.words, hasLength(4));
      expect(parsed.lines[0].text, 'سلام دنیا');
      expect(parsed.lines[1].text, 'Hello world & more');

      final first = parsed.words[0].bounds;
      expect(first.left, closeTo(0.75, 1e-9));
      expect(first.top, closeTo(200 / 1400, 1e-9));
      expect(first.right, closeTo(0.90, 1e-9));
      expect(first.bottom, closeTo(260 / 1400, 1e-9));
      expect(parsed.words[1].bounds.left, closeTo(0.60, 1e-9));

      final latin = parsed.words[2].bounds;
      expect(latin.left, closeTo(0.10, 1e-9));
      expect(parsed.words[3].bounds.left, closeTo(0.30, 1e-9));
      expect(parsed.words[3].lineIndex, 1);
    });

    test('empty or malformed output is handled without throwing', () {
      expect(parseHocr('', 1000, 1400).words, isEmpty);
      expect(parseHocr('<html><body>', 1000, 1400).words, isEmpty);
      expect(parseHocr(_hocr, 0, 1400).words, isEmpty);
    });

    test('keeps Tesseract word confidence from x_wconf', () {
      const xml = '''
<div class='ocr_page' title='bbox 0 0 1000 1400'>
<span class='ocr_line' title='bbox 100 200 900 260'>
<span class='ocrx_word' title='bbox 750 200 900 260; x_wconf 92'>سلام</span>
<span class='ocrx_word' title='bbox 600 205 740 255; x_wconf 41'>دنیا</span>
<span class='ocrx_word' title='bbox 100 400 250 450'>بدون</span>
</span>
</div>
''';
      final parsed = parseHocr(xml, 1000, 1400);
      expect(parsed.words, hasLength(3));
      final byText = {
        for (final word in parsed.words) word.text: word.confidence,
      };
      expect(byText['سلام'], closeTo(0.92, 1e-9));
      expect(byText['دنیا'], closeTo(0.41, 1e-9));
      expect(byText['بدون'], isNull);
      // Confidence travels with the reading-order word objects.
      expect(parsed.words.first.text, 'سلام');
      expect(parsed.words.first.confidence, closeTo(0.92, 1e-9));
    });

    test('selects a word, then extends across lines with one rect per line', () {
      final parsed = parseHocr(_hocr, 1000, 1400);

      final single = buildOcrSelection(parsed, const OcrSelection(0, 0));
      expect(single.lineCount, 1);
      expect(single.text, 'سلام');
      expect(single.rects.single.left, closeTo(0.75 - 0.004, 1e-9));
      expect(single.rects.single.right, closeTo(0.90 + 0.004, 1e-9));

      final multi = buildOcrSelection(parsed, const OcrSelection(0, 2));
      expect(multi.lineCount, 2);
      expect(multi.text, 'سلام دنیا\nHello');
      expect(multi.rects[0].left, closeTo(0.60 - 0.004, 1e-9));
      expect(multi.rects[0].right, closeTo(0.90 + 0.004, 1e-9));
      expect(multi.rects[1].left, closeTo(0.10 - 0.004, 1e-9));
      expect(multi.rects[1].right, closeTo(0.25 + 0.004, 1e-9));

      final reversed = buildOcrSelection(parsed, const OcrSelection(2, 0));
      expect(reversed.text, multi.text);
    });

    test('expands a single glyph to the surrounding word for RTL and Latin', () {
      const heading = 'راهنمای هایلایت متن در دسترسا';
      final wordStart = heading.indexOf('هایلایت');
      final expanded = expandPdfTextWord(
        heading,
        wordStart + 3,
        wordStart + 4,
      );
      expect(heading.substring(expanded.start, expanded.end), 'هایلایت');

      const mix = 'Flutter 3.50 works with pdfrx 3.7.0 and ZWNJ: نقل‌قول';
      final latin = mix.indexOf('pdfrx');
      final latinWord = expandPdfTextWord(mix, latin + 1, latin + 2);
      expect(mix.substring(latinWord.start, latinWord.end), 'pdfrx');

      final zwnj = mix.indexOf('نقل‌قول');
      final zwnjWord = expandPdfTextWord(mix, zwnj + 4, zwnj + 5);
      expect(mix.substring(zwnjWord.start, zwnjWord.end), 'نقل‌قول');

      const sentence = 'سلام دنیا.';
      final period = sentence.indexOf('.');
      final punctuation = expandPdfTextWord(sentence, period, period + 1);
      expect(sentence.substring(punctuation.start, punctuation.end), '.');
      final lastLetter = expandPdfTextWord(sentence, period - 1, period);
      expect(sentence.substring(lastLetter.start, lastLetter.end), 'دنیا');
      expect(expandPdfTextWord('', 0, 0), (start: 0, end: 0));
    });

    test('snaps a whitespace fragment to the nearest word before expanding', () {
      const line = 'This sample document';
      final firstSpace = line.indexOf(' ');
      final left = nearestWordTextRange(line, firstSpace, firstSpace + 1);
      expect(line.substring(left.start, left.end), 'This');

      final secondSpace = line.indexOf(' ', firstSpace + 1);
      final stillLeft = nearestWordTextRange(
        line,
        secondSpace,
        secondSpace + 1,
      );
      expect(line.substring(stillLeft.start, stillLeft.end), 'sample');

      final leading = nearestWordTextRange('  word  ', 0, 1);
      expect('  word  '.substring(leading.start, leading.end), 'word');

      final onLetter = nearestWordTextRange(line, secondSpace + 2, secondSpace + 3);
      expect(line.substring(onLetter.start, onLetter.end), 'document');
      expect(nearestWordTextRange('   ', 0, 1), (start: 0, end: 3));
      expect(nearestWordTextRange('', 0, 0), (start: 0, end: 0));
    });

    test('nearest word hit-testing respects bounds and distance limit', () {
      final parsed = parseHocr(_hocr, 1000, 1400);
      expect(
        nearestOcrWord(parsed, const Offset(0.80, 0.16))?.text,
        'سلام',
      );
      expect(
        nearestOcrWord(parsed, const Offset(0.65, 0.16))?.text,
        'دنیا',
      );
      expect(
        nearestOcrWord(parsed, const Offset(0.20, 0.30))?.text,
        'Hello',
      );
      expect(nearestOcrWord(parsed, const Offset(0.95, 0.9)), isNull);
    });
  });

  group('highlight model and persistence', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('round-trips JSON and clamps out-of-range coordinates', () {
      final highlight = PdfHighlight.fromJson({
        'id': 'hl-1',
        'documentId': 'doc-a',
        'pageNumber': 3,
        'rects': [
          [-0.1, 0.2, 1.4, 0.3],
          [0.4, 0.5, 0.4, 0.6],
          [0.2, 0.6, 0.7, 0.8],
        ],
        'text': 'متن نمونه',
        'color': 0xFF64B5F6,
        'createdAt': '2026-12-24T10:00:00.000Z',
      });
      expect(highlight.rects, hasLength(2));
      expect(highlight.rects.first, const Rect.fromLTRB(0, 0.2, 1, 0.3));
      expect(highlight.createdAt, isNotNull);

      final again = PdfHighlight.fromJson(highlight.toJson());
      expect(again.id, highlight.id);
      expect(again.documentId, highlight.documentId);
      expect(again.pageNumber, highlight.pageNumber);
      expect(again.rects, highlight.rects);
      expect(again.text, highlight.text);
      expect(again.color, highlight.color);

      expect(
        () => PdfHighlight.fromJson({
          'id': 'hl-1',
          'documentId': 'doc-a',
          'pageNumber': 1,
          'rects': [
            [0.2, 0.2, 0.2, 0.3],
          ],
          'text': 'x',
          'color': 1,
        }),
        throwsFormatException,
      );
    });

    test('persists, recolors and deletes per document under dastresa.*', () async {
      const colorA = 0xFFFFD54F;
      const colorB = 0xFF81C784;
      final first = PdfHighlight(
        id: 'hl-a1',
        documentId: 'doc-a',
        pageNumber: 1,
        rects: const [Rect.fromLTRB(0.1, 0.2, 0.5, 0.25)],
        text: 'اول',
        color: colorA,
        createdAt: DateTime.utc(2026, 12, 24),
      );
      final otherDoc = PdfHighlight(
        id: 'hl-b1',
        documentId: 'doc-b',
        pageNumber: 2,
        rects: const [Rect.fromLTRB(0.2, 0.3, 0.6, 0.35)],
        text: 'other',
        color: colorA,
      );

      await PdfHighlightStore.save(first);
      await PdfHighlightStore.save(otherDoc);

      expect(
        SharedPreferences.getInstance().then(
          (prefs) => prefs.getString(
            PdfHighlightStore.storageKey('doc-a'),
          ),
        ),
        completion(contains('hl-a1')),
      );
      final loadedA = await PdfHighlightStore.loadForDocument('doc-a');
      final loadedB = await PdfHighlightStore.loadForDocument('doc-b');
      expect(loadedA.map((item) => item.id), ['hl-a1']);
      expect(loadedB.map((item) => item.id), ['hl-b1']);
      expect(await PdfHighlightStore.loadForDocument('missing'), isEmpty);

      await PdfHighlightStore.save(first.copyWith(color: colorB));
      final recolored = await PdfHighlightStore.loadForDocument('doc-a');
      expect(recolored, hasLength(1));
      expect(recolored.single.color, colorB);

      // A corrupted entry must not discard valid highlights.
      final prefs = await SharedPreferences.getInstance();
      final raw = jsonDecode(
        prefs.getString(PdfHighlightStore.storageKey('doc-a'))!,
      ) as List;
      raw.add({'id': 'broken'});
      await prefs.setString(
        PdfHighlightStore.storageKey('doc-a'),
        jsonEncode(raw),
      );
      final tolerant = await PdfHighlightStore.loadForDocument('doc-a');
      expect(tolerant.map((item) => item.id), ['hl-a1']);

      await PdfHighlightStore.delete('doc-a', 'hl-a1');
      expect(await PdfHighlightStore.loadForDocument('doc-a'), isEmpty);
      expect(
        (await PdfHighlightStore.loadForDocument('doc-b')).single.id,
        'hl-b1',
      );
    });

    test('document id follows PDF bytes instead of the picker cache path', () async {
      final dir = await Directory.systemTemp.createTemp('dastresa_hl_');
      addTearDown(() => dir.delete(recursive: true));
      final first = File('${dir.path}/first.pdf')..writeAsBytesSync([1, 2, 3, 4]);
      final copy = File('${dir.path}/second.pdf')..writeAsBytesSync([1, 2, 3, 4]);
      final other = File('${dir.path}/other.pdf')..writeAsBytesSync([9, 9]);

      final firstId = await sha256FileHex(first.path);
      final copyId = await sha256FileHex(copy.path);
      final otherId = await sha256FileHex(other.path);

      expect(firstId, copyId);
      expect(firstId, isNot(otherId));
      expect(firstId, matches(RegExp(r'^[0-9a-f]{64}$')));
    });

    test('invalid manager payload is ignored', () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(PdfHighlightStore.storageKey('doc-c'), '{bad');
      expect(await PdfHighlightStore.loadForDocument('doc-c'), isEmpty);
    });
  });
}
