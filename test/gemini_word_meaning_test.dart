import 'dart:convert';
import 'dart:typed_data';

import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:dastresa_mobile/app/theme/app_theme.dart';
import 'package:dastresa_mobile/core/contracts/word_meaning_provider.dart';
import 'package:dastresa_mobile/core/models/app_settings.dart';
import 'package:dastresa_mobile/core/settings/secure_config_store.dart';
import 'package:dastresa_mobile/features/dictionary/gemini_word_meaning_client.dart';
import 'package:dastresa_mobile/features/dictionary/word_meaning_overlay.dart';
import 'package:dio/dio.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _RecordingGeminiAdapter implements HttpClientAdapter {
  _RecordingGeminiAdapter({
    required this.statusCode,
    required this.responseJson,
  });

  int statusCode;
  Map<String, dynamic> responseJson;
  int callCount = 0;
  RequestOptions? lastRequest;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    callCount++;
    lastRequest = options;
    return ResponseBody.fromString(
      jsonEncode(responseJson),
      statusCode,
      headers: {
        Headers.contentTypeHeader: ['application/json; charset=utf-8'],
      },
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('GeminiWordMeaningClient', () {
    test('throws not_configured when no API key is present', () async {
      FlutterSecureStorage.setMockInitialValues({});
      final store = SecureConfigStore();
      final client = GeminiWordMeaningClient(store);

      expect(await client.isConfigured(), isFalse);
      await expectLater(
        () => client.lookup(const WordMeaningRequest(word: 'حماسی')),
        throwsA(
          isA<WordMeaningException>().having((e) => e.code, 'code', 'not_configured'),
        ),
      );
    });

    test('sends key via x-goog-api-key header, caches lookups, and resets on key change',
        () async {
      final backing = <String, String>{};
      FlutterSecureStorage.setMockInitialValues(backing);
      final store = SecureConfigStore();
      await store.saveGeminiApiKey('AIzaSyTestUserKey1234');

      final adapter = _RecordingGeminiAdapter(
        statusCode: 200,
        responseJson: {
          'candidates': [
            {
              'content': {
                'parts': [
                  {'text': 'حماسی: مربوط به حماسه، شجاعت و دلاوری.'},
                ],
              },
            },
          ],
        },
      );
      final dio = Dio(BaseOptions(baseUrl: 'https://generativelanguage.googleapis.com'))
        ..httpClientAdapter = adapter;
      final client = GeminiWordMeaningClient(store, dio: dio);

      expect(await client.isConfigured(), isTrue);

      final first = await client.lookup(
        const WordMeaningRequest(
          word: 'حماسی',
          contextSentence: 'این داستان لحن حماسی دارد.',
          targetLanguage: 'fa',
        ),
      );
      expect(first.meaning, 'حماسی: مربوط به حماسه، شجاعت و دلاوری.');
      expect(adapter.callCount, 1);
      expect(adapter.lastRequest?.headers['x-goog-api-key'], 'AIzaSyTestUserKey1234');
      expect(adapter.lastRequest?.queryParameters, isEmpty);
      expect(
        adapter.lastRequest?.path,
        '/v1beta/models/gemini-3.5-flash-lite:generateContent',
      );

      // Second lookup of same word+context hits in-memory cache cleanly.
      final cached = await client.lookup(
        const WordMeaningRequest(
          word: 'حماسی',
          contextSentence: 'این داستان لحن حماسی دارد.',
          targetLanguage: 'fa',
        ),
      );
      expect(cached.meaning, first.meaning);
      expect(adapter.callCount, 1);

      // Rotating user key invalidates the session cache.
      await store.saveGeminiApiKey('AIzaSyAnotherUserKey5678');
      await client.lookup(
        const WordMeaningRequest(
          word: 'حماسی',
          contextSentence: 'این داستان لحن حماسی دارد.',
          targetLanguage: 'fa',
        ),
      );
      expect(adapter.callCount, 2);
      expect(
        adapter.lastRequest?.headers['x-goog-api-key'],
        'AIzaSyAnotherUserKey5678',
      );
    });

    test('maps invalid key, rate limits, and overly long selections', () async {
      FlutterSecureStorage.setMockInitialValues({
        'dictionary.geminiApiKey': 'AIzaSyBadKey',
      });
      final store = SecureConfigStore();

      final adapter = _RecordingGeminiAdapter(
        statusCode: 403,
        responseJson: {
          'error': {'message': 'API key not valid'},
        },
      );
      final dio = Dio(BaseOptions(baseUrl: 'https://generativelanguage.googleapis.com'))
        ..httpClientAdapter = adapter;
      final client = GeminiWordMeaningClient(store, dio: dio);

      await expectLater(
        () => client.lookup(const WordMeaningRequest(word: 'واژه')),
        throwsA(
          isA<WordMeaningException>().having((e) => e.code, 'code', 'invalid_key'),
        ),
      );

      adapter.statusCode = 429;
      await expectLater(
        () => client.lookup(const WordMeaningRequest(word: 'واژه')),
        throwsA(
          isA<WordMeaningException>().having((e) => e.code, 'code', 'rate_limited'),
        ),
      );

      adapter.statusCode = 404;
      await expectLater(
        () => client.lookup(const WordMeaningRequest(word: 'واژه')),
        throwsA(
          isA<WordMeaningException>().having((e) => e.code, 'code', 'failed'),
        ),
      );

      await expectLater(
        () => client.lookup(WordMeaningRequest(word: 'کلمه ' * 30)),
        throwsA(
          isA<WordMeaningException>().having((e) => e.code, 'code', 'too_long'),
        ),
      );
    });
  });

  group('WordMeaningOverlay & context extraction', () {
    test('extractContextSnippet captures surrounding text window cleanly', () {
      const page = 'اول متن اینجا است. سیمون وی درباره معنای واژه آزادی در فلسفه می‌نویسد. پایان جمله.';
      final snippet = extractContextSnippet(page, 'آزادی');
      expect(snippet, contains('آزادی'));
      expect(snippet, contains('فلسفه'));
    });

    testWidgets('WordMeaningOverlay displays meaning and missing-key setup CTA',
        (tester) async {
      var configureTapped = false;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('fa'),
          supportedLocales: const [Locale('fa'), Locale('en')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: SizedBox(
              width: 400,
              height: 700,
              child: WordMeaningOverlay(
                word: 'حماسه',
                anchor: const Offset(200, 350),
                palette: ReaderPalette.of(ReaderThemeId.dark),
                loading: false,
                errorCode: 'not_configured',
                onClose: () {},
                onRetry: () {},
                onConfigureKey: () => configureTapped = true,
              ),
            ),
          ),
        ),
      );

      expect(find.text('حماسه'), findsOneWidget);
      expect(find.text('تنظیم کلید API'), findsOneWidget);
      await tester.tap(find.text('تنظیم کلید API'));
      expect(configureTapped, isTrue);

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('fa'),
          supportedLocales: const [Locale('fa'), Locale('en')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: SizedBox(
              width: 400,
              height: 700,
              child: WordMeaningOverlay(
                word: 'حماسه',
                anchor: const Offset(200, 350),
                palette: ReaderPalette.of(ReaderThemeId.dark),
                loading: false,
                meaning: 'داستان قهرمانی و پهلوانی',
                onClose: () {},
                onRetry: () {},
              ),
            ),
          ),
        ),
      );
      expect(find.text('داستان قهرمانی و پهلوانی'), findsOneWidget);
    });
  });
}
