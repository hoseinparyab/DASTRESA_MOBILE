import 'dart:io';

import 'package:dastresa_mobile/core/security/ocr_bounds.dart';
import 'package:dastresa_mobile/features/tts/tts_cache.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('computeSafeOcrRenderSize', () {
    test('scales normal A4 page proportionally to target width', () {
      final size = computeSafeOcrRenderSize(pageWidth: 595, pageHeight: 842);
      expect(size, isNotNull);
      expect(size!.width, lessThanOrEqualTo(3200));
      expect(size.height, lessThanOrEqualTo(3200));
      expect(size.width * size.height, lessThanOrEqualTo(8000000));
      expect(size.height, greaterThan(size.width));
    });

    test('caps extreme tall and wide PDF pages to prevent bitmap OOM', () {
      final tall = computeSafeOcrRenderSize(pageWidth: 100, pageHeight: 10000);
      expect(tall, isNotNull);
      expect(tall!.height, lessThanOrEqualTo(3200));
      expect(tall.width * tall.height, lessThanOrEqualTo(8000000));

      final wide = computeSafeOcrRenderSize(pageWidth: 10000, pageHeight: 100);
      expect(wide, isNotNull);
      expect(wide!.width, lessThanOrEqualTo(3200));
      expect(wide.width * wide.height, lessThanOrEqualTo(8000000));
    });

    test('rejects zero, negative, NaN, and infinite dimensions', () {
      expect(computeSafeOcrRenderSize(pageWidth: 0, pageHeight: 800), isNull);
      expect(computeSafeOcrRenderSize(pageWidth: 600, pageHeight: -10), isNull);
      expect(
        computeSafeOcrRenderSize(pageWidth: double.nan, pageHeight: 800),
        isNull,
      );
      expect(
        computeSafeOcrRenderSize(pageWidth: double.infinity, pageHeight: 800),
        isNull,
      );
    });
  });

  group('cleanupStaleOcrTempDirs', () {
    test(
      'removes only stale OCR temp dirs and preserves fresh/unrelated data',
      () async {
        final root = await Directory.systemTemp.createTemp(
          'dastresa_sec_test_',
        );
        addTearDown(() async {
          if (root.existsSync()) await root.delete(recursive: true);
        });

        final staleDir = await Directory('${root.path}/dastresa_ocr_old')
            .create();
        final unrelatedDir = await Directory('${root.path}/user_folder')
            .create();

        // Advance synthetic clock past maxAge so staleDir is deleted while
        // unrelatedDir is never touched.
        final futureNow = (await staleDir.stat()).modified.add(
          const Duration(minutes: 30),
        );
        final removedOld = await cleanupStaleOcrTempDirs(
          root,
          maxAge: const Duration(minutes: 15),
          now: futureNow,
        );
        expect(removedOld, 1);
        expect(staleDir.existsSync(), isFalse);
        expect(unrelatedDir.existsSync(), isTrue);

        // Using the real clock, a newly created OCR directory must survive.
        final freshDir = await Directory(
          '${root.path}/dastresa_highlight_ocr_new',
        ).create();
        expect(
          await cleanupStaleOcrTempDirs(
            root,
            maxAge: const Duration(minutes: 15),
          ),
          0,
        );
        expect(freshDir.existsSync(), isTrue);
      },
    );
  });

  group('TtsCache.prune', () {
    test('evicts oldest audio files until total bytes fit maxBytes', () async {
      final root = await Directory.systemTemp.createTemp('dastresa_tts_prune_');
      addTearDown(() async {
        if (root.existsSync()) await root.delete(recursive: true);
      });

      final cache = TtsCache.at(root);
      final oldest = File('${root.path}/a_oldest.wav')
        ..writeAsBytesSync(List.filled(600, 1));
      await oldest.setLastModified(DateTime.utc(2026, 1, 1));

      final middle = File('${root.path}/b_middle.wav')
        ..writeAsBytesSync(List.filled(600, 2));
      await middle.setLastModified(DateTime.utc(2026, 6, 1));

      final newest = File('${root.path}/c_newest.wav')
        ..writeAsBytesSync(List.filled(600, 3));
      await newest.setLastModified(DateTime.utc(2026, 12, 1));

      final removed = await cache.prune(maxBytes: 1200);
      expect(removed, 1);
      expect(oldest.existsSync(), isFalse);
      expect(middle.existsSync(), isTrue);
      expect(newest.existsSync(), isTrue);
      expect(await cache.totalBytes(), lessThanOrEqualTo(1200));
    });
  });
}
