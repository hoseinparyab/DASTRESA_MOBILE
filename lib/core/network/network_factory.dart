import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';
import 'package:flutter/foundation.dart';

/// Dio configured with a cookie jar for the cookie-based Gradio session.
class NetworkFactory {
  NetworkFactory._();

  static Future<Dio> ttsDio(String baseUrl) async {
    final dio = Dio(
      BaseOptions(
        baseUrl: baseUrl,
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 25),
        sendTimeout: const Duration(seconds: 25),
        followRedirects: false,
        maxRedirects: 0,
        headers: const {'Accept': 'application/json'},
      ),
    );

    if (!kIsWeb) {
      // Keep session cookies in memory only so credentials/tokens are never
      // written to plaintext files on disk.
      dio.interceptors.add(CookieManager(CookieJar()));
    }
    return dio;
  }

  static Dio plainDio(String baseUrl, {Duration? timeout}) {
    return Dio(
      BaseOptions(
        baseUrl: baseUrl,
        connectTimeout: const Duration(seconds: 12),
        receiveTimeout: timeout ?? const Duration(seconds: 45),
        headers: const {'Accept': 'application/json'},
      ),
    );
  }
}
