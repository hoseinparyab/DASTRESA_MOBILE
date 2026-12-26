import 'package:flutter_test/flutter_test.dart';
import 'package:dastresa_mobile/features/tts/gradio_sse.dart';

void main() {
  group('parseGradioSse', () {
    test('extracts the audio URL from the complete event', () {
      const raw = 'event: generating\r\n'
          'data: null\r\n'
          '\r\n'
          'event: complete\r\n'
          'data: [{"url": "https://example.test/audio.wav"}, "meta"]\r\n'
          '\r\n';
      final payload = parseGradioSse(raw);
      expect(payload.first, isA<Map>());
      expect((payload.first as Map)['url'],
          'https://example.test/audio.wav');
    });

    test('throws on an error event', () {
      const raw = 'event: error\ndata: {"error": "boom"}\n\n';
      expect(() => parseGradioSse(raw), throwsFormatException);
    });

    test('throws when no complete event exists', () {
      const raw = 'event: heartbeat\ndata: null\n\n';
      expect(() => parseGradioSse(raw), throwsFormatException);
    });

    test('rejects oversized SSE payloads', () {
      final raw = 'event: complete\ndata: [${'"a"' * 700000}]\n\n';
      expect(() => parseGradioSse(raw), throwsFormatException);
    });
  });
}
