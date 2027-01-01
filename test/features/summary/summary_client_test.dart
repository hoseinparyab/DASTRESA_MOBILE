import 'dart:convert';
import 'dart:typed_data';

import 'package:dastresa_mobile/core/contracts/summary_provider.dart';
import 'package:dastresa_mobile/core/models/app_secrets.dart';
import 'package:dastresa_mobile/core/settings/secure_config_store.dart';
import 'package:dastresa_mobile/features/summary/summary_client.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeSecretsStore extends SecureConfigStore {
  _FakeSecretsStore({this.summaryBaseUrl = '', this.geminiApiKey = ''});

  final String summaryBaseUrl;
  final String geminiApiKey;

  @override
  Future<AppSecrets> load() async => AppSecrets(
    ttsCredentials: const TtsCredentials(
      baseUrl: '',
      username: '',
      password: '',
    ),
    summaryBaseUrl: summaryBaseUrl,
    geminiApiKey: geminiApiKey,
  );
}

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this._handler);

  final Future<ResponseBody> Function(RequestOptions options) _handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => _handler(options);

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonBody(Map<String, dynamic> body, int status) =>
    ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json; charset=utf-8'],
      },
    );

void main() {
  test('returns backend summary when primary service succeeds', () async {
    var geminiCalled = false;
    final primaryDio = Dio(BaseOptions(baseUrl: 'https://api.example.com'))
      ..httpClientAdapter = _StubAdapter(
        (_) async => _jsonBody({'ok': true, 'summary': 'خلاصه اصلی'}, 200),
      );
    final geminiDio =
        Dio(BaseOptions(baseUrl: 'https://generativelanguage.googleapis.com'))
          ..httpClientAdapter = _StubAdapter((_) async {
            geminiCalled = true;
            return _jsonBody({}, 200);
          });

    final client = DastresaSummaryClient(
      _FakeSecretsStore(geminiApiKey: 'test-key'),
      dio: primaryDio,
      geminiDio: geminiDio,
    );

    final out = await client.summarize(
      title: 'Test',
      text: 'این یک متن طولانی‌تر برای آزمایش سرویس خلاصه‌سازی است.',
      locale: 'fa',
    );
    expect(out, 'خلاصه اصلی');
    expect(geminiCalled, isFalse);
  });

  test(
    'falls back to Gemini when default backend returns Insufficient balance',
    () async {
      String? sentHeaderKey;
      final primaryDio = Dio(BaseOptions(baseUrl: 'https://api.example.com'))
        ..httpClientAdapter = _StubAdapter(
          (_) async =>
              _jsonBody({'ok': false, 'error': 'Insufficient balance'}, 502),
        );
      final geminiDio =
          Dio(BaseOptions(baseUrl: 'https://generativelanguage.googleapis.com'))
            ..httpClientAdapter = _StubAdapter((options) async {
              sentHeaderKey = options.headers['x-goog-api-key']?.toString();
              return _jsonBody({
                'candidates': [
                  {
                    'content': {
                      'parts': [
                        {'text': 'خلاصه از جمینای'},
                      ],
                    },
                  },
                ],
              }, 200);
            });

      final client = DastresaSummaryClient(
        _FakeSecretsStore(geminiApiKey: 'dummy-local-key'),
        dio: primaryDio,
        geminiDio: geminiDio,
      );

      final out = await client.summarize(
        title: 'کتاب',
        text: 'این یک متن نمونه برای آزمایش جایگزین خلاصه‌سازی است.',
        locale: 'fa',
      );
      expect(out, 'خلاصه از جمینای');
      expect(sentHeaderKey, 'dummy-local-key');
    },
  );

  test('surfaces insufficient_balance when no Gemini key or custom backend is configured', () async {
    final primaryDio = Dio(BaseOptions(baseUrl: 'https://api.example.com'))
      ..httpClientAdapter = _StubAdapter(
        (_) async =>
            _jsonBody({'ok': false, 'error': 'Insufficient balance'}, 502),
      );

    final noKeyClient = DastresaSummaryClient(
      _FakeSecretsStore(),
      dio: primaryDio,
    );
    await expectLater(
      noKeyClient.summarize(
        title: 'کتاب',
        text: 'متن نمونه برای بررسی خطا',
        locale: 'fa',
      ),
      throwsA(
        isA<SummaryException>().having(
          (e) => e.code,
          'code',
          'insufficient_balance',
        ),
      ),
    );

    var geminiCalled = false;
    final customBackendClient = DastresaSummaryClient(
      _FakeSecretsStore(
        summaryBaseUrl: 'https://custom.example.com',
        geminiApiKey: 'dummy-local-key',
      ),
      dio: primaryDio,
      geminiDio:
          Dio(BaseOptions(baseUrl: 'https://generativelanguage.googleapis.com'))
            ..httpClientAdapter = _StubAdapter((_) async {
              geminiCalled = true;
              return _jsonBody({}, 200);
            }),
    );
    await expectLater(
      customBackendClient.summarize(
        title: 'کتاب',
        text: 'متن نمونه برای بررسی عدم ارسال به سرویس دیگر',
        locale: 'fa',
      ),
      throwsA(
        isA<SummaryException>().having(
          (e) => e.code,
          'code',
          'insufficient_balance',
        ),
      ),
    );
    expect(geminiCalled, isFalse);
  });
}
