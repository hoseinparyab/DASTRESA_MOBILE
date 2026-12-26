import 'package:dio/dio.dart';

import '../../core/config/app_config.dart';
import '../../core/contracts/summary_provider.dart';
import '../../core/network/network_factory.dart';
import '../../core/settings/secure_config_store.dart';

/// Opt-in client for `dastresa-summary-api`.
///
/// No text is sent until the user explicitly requests a summary.
class DastresaSummaryClient implements SummaryProvider {
  DastresaSummaryClient(this._secrets);

  final SecureConfigStore _secrets;

  @override
  Future<String> summarize({
    required String title,
    required String text,
    required String locale,
  }) async {
    if (text.trim().isEmpty) {
      throw const SummaryException('text_too_short');
    }

    final secrets = await _secrets.load();
    final baseUrl = secrets.summaryBaseUrl.trim().isEmpty
        ? AppConfig.summaryBaseUrl
        : secrets.summaryBaseUrl.trim();
    final baseUri = Uri.tryParse(baseUrl);
    if (baseUri == null ||
        baseUri.scheme.toLowerCase() != 'https' ||
        baseUri.host.isEmpty) {
      throw const SummaryException('summary_failed', 'Summary URL must use HTTPS');
    }

    final apiKey = secrets.summaryApiKey.trim();
    if (RegExp(r'[\x00-\x1F\x7F]').hasMatch(apiKey)) {
      throw const SummaryException('summary_failed', 'Invalid API key format');
    }

    final dio = NetworkFactory.plainDio(baseUrl);
    try {
      final response = await dio.post<dynamic>(
        '/api/summarize',
        data: {
          'title': title,
          'text': text,
          'locale': locale == 'en' ? 'en' : 'fa',
        },
        options: Options(
          contentType: Headers.jsonContentType,
          followRedirects: false,
          validateStatus: (status) => status != null && status < 500,
          headers: apiKey.isEmpty ? null : {'X-Api-Key': apiKey},
        ),
      );

      final data = response.data;
      if (data is Map) {
        final ok = data['ok'] == true;
        final summary = data['summary']?.toString();
        if (ok && summary != null && summary.trim().isNotEmpty) {
          return summary.trim();
        }
        final code = data['error']?.toString() ??
            data['code']?.toString() ??
            'summary_failed';
        throw SummaryException(_normalizeCode(code));
      }

      final status = response.statusCode ?? 0;
      if (status == 429) {
        throw const SummaryException('rate_limited');
      }
      if (status >= 400) {
        throw SummaryException(_normalizeCode('summary_failed'));
      }
      throw const SummaryException('summary_failed');
    } on SummaryException {
      rethrow;
    } on DioException catch (error) {
      final status = error.response?.statusCode;
      if (status == 429) {
        throw const SummaryException('rate_limited');
      }
      final data = error.response?.data;
      if (data is Map) {
        final code = data['error']?.toString() ?? data['code']?.toString();
        if (code != null) throw SummaryException(_normalizeCode(code));
      }
      throw SummaryException(
        'network',
        error.message ?? error.type.name,
      );
    }
  }

  String _normalizeCode(String code) {
    switch (code) {
      case 'invalid_json':
      case 'text_too_short':
      case 'rate_limited':
      case 'server_misconfigured':
      case 'summary_failed':
        return code;
      default:
        return 'summary_failed';
    }
  }
}
