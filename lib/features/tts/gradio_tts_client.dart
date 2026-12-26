import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../core/config/app_config.dart';
import '../../core/models/tts_params.dart';
import '../../core/network/network_factory.dart';
import '../../core/settings/secure_config_store.dart';
import 'gradio_sse.dart';
import 'tts_cache.dart';

/// Client for the private Gradio Persian Neural TTS service.
///
/// Implements the documented two-step protocol:
/// login → `POST /gradio_api/call/synthesize` → SSE completion → download.
class GradioTtsClient {
  GradioTtsClient({
    required SecureConfigStore secrets,
    required TtsCache cache,
  })  : _secrets = secrets,
        _cache = cache;

  final SecureConfigStore _secrets;
  final TtsCache _cache;

  Dio? _dio;
  String? _baseUrl;
  String? _username;
  String? _password;
  DateTime? _loginAt;
  Future<void>? _loginInFlight;

  void clearSession() {
    _dio = null;
    _baseUrl = null;
    _username = null;
    _password = null;
    _loginAt = null;
    _loginInFlight = null;
  }

  Future<bool> isConfigured() async {
    final credentials = await _secrets.loadTtsCredentials();
    return credentials.isConfigured;
  }

  Future<TtsCredentialsSnapshot> _configure() async {
    final credentials = await _secrets.loadTtsCredentials();
    if (!credentials.isConfigured) {
      clearSession();
      throw const TtsException(
        TtsExceptionKind.notConfigured,
        'TTS server details are missing',
      );
    }

    final baseUrl = credentials.baseUrl.replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.tryParse(baseUrl);
    if (uri == null ||
        uri.scheme.toLowerCase() != 'https' ||
        uri.host.isEmpty) {
      throw const TtsException(
        TtsExceptionKind.notConfigured,
        'TTS server URL must use HTTPS',
      );
    }

    if (_dio == null ||
        _baseUrl != baseUrl ||
        _username != credentials.username ||
        _password != credentials.password) {
      _dio = await NetworkFactory.ttsDio(baseUrl);
      _baseUrl = baseUrl;
      _username = credentials.username;
      _password = credentials.password;
      _loginAt = null;
    }

    return TtsCredentialsSnapshot(
      baseUrl: baseUrl,
      username: credentials.username,
      password: credentials.password,
    );
  }

  Future<void> _ensureSession({bool force = false}) async {
    await _configure();
    if (!force &&
        _loginAt != null &&
        DateTime.now().difference(_loginAt!) < AppConfig.ttsSessionTtl) {
      return;
    }

    final inFlight = _loginInFlight;
    if (inFlight != null) {
      await inFlight;
      return;
    }

    final future = _login();
    _loginInFlight = future;
    try {
      await future;
    } finally {
      _loginInFlight = null;
    }
  }

  Future<void> _login() async {
    final dio = _dio!;
    final snapshot = TtsCredentialsSnapshot(
      baseUrl: _baseUrl!,
      username: _username!,
      password: _password!,
    );

    try {
      final response = await dio.post<dynamic>(
        '/login',
        data: {
          'username': snapshot.username,
          'password': snapshot.password,
        },
        options: Options(
          contentType: Headers.formUrlEncodedContentType,
          validateStatus: (status) => status != null && status < 500,
          followRedirects: false,
        ),
      );

      final status = response.statusCode ?? 0;
      if (status == 401 || status == 403) {
        throw const TtsException(
          TtsExceptionKind.auth,
          'TTS login was rejected',
        );
      }
      if (status >= 400) {
        throw TtsException(
          TtsExceptionKind.server,
          'TTS login failed with HTTP $status',
        );
      }

      _loginAt = DateTime.now();
    } on TtsException {
      rethrow;
    } on DioException catch (error) {
      final status = error.response?.statusCode;
      throw TtsException(
        status != null && status >= 500
            ? TtsExceptionKind.server
            : TtsExceptionKind.network,
        'Login request failed (${error.type.name})',
      );
    }
  }

  Future<T> _withSession<T>(Future<T> Function(Dio dio) action) async {
    try {
      await _ensureSession();
      return await action(_dio!);
    } on DioException catch (error) {
      final status = error.response?.statusCode;
      if (status == 401 || status == 403) {
        await _ensureSession(force: true);
        try {
          return await action(_dio!);
        } on DioException catch (retryError) {
          throw _mapDioError(retryError);
        }
      }
      throw _mapDioError(error);
    }
  }

  TtsException _mapDioError(DioException error) {
    final status = error.response?.statusCode;
    if (status == 401 || status == 403) {
      return const TtsException(
        TtsExceptionKind.auth,
        'Session is not authorized',
      );
    }
    if (error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.receiveTimeout ||
        error.type == DioExceptionType.sendTimeout ||
        error.type == DioExceptionType.connectionError) {
      return TtsException(
        TtsExceptionKind.network,
        'Network error (${error.type.name})',
      );
    }
    if (status != null && status >= 500) {
      return TtsException(
        TtsExceptionKind.server,
        'Server error HTTP $status',
      );
    }
    return TtsException(
      TtsExceptionKind.network,
      'Request failed (${error.type.name})',
    );
  }

  /// Returns a cached file when available, otherwise performs the two-step
  /// synthesis and stores the WAV bytes keyed by text + parameters.
  Future<File> synthesizeToFile(
    String text, {
    TtsParams params = const TtsParams(),
    bool forceRefresh = false,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      throw const TtsException(
        TtsExceptionKind.contract,
        'Cannot synthesize empty text',
      );
    }

    final cached = _cache.fileFor(trimmed, params);
    if (!forceRefresh && cached.existsSync() && cached.lengthSync() > 512) {
      return cached;
    }

    await _ensureSession();
    final eventId = await _startSynthesis(trimmed, params);
    final audioUrl = await _pollResult(eventId);
    final bytes = await _downloadAudio(audioUrl);

    await cached.parent.create(recursive: true);
    final temporary = File('${cached.path}.part');
    await temporary.writeAsBytes(bytes, flush: true);
    if (cached.existsSync()) {
      await cached.delete();
    }
    return temporary.rename(cached.path);
  }

  Future<String> _startSynthesis(String text, TtsParams params) async {
    final response = await _withSession(
      (dio) => dio.post<dynamic>(
        '/gradio_api/call/synthesize',
        data: {'data': params.toApiData(text)},
        options: Options(
          contentType: Headers.jsonContentType,
        ),
      ),
    );

    final status = response.statusCode ?? 0;
    if (status >= 400) {
      throw TtsException(
        TtsExceptionKind.server,
        'Synthesis request failed with HTTP $status',
      );
    }

    dynamic payload = response.data;
    if (payload is String) {
      try {
        payload = jsonDecode(payload);
      } catch (_) {
        throw const TtsException(
          TtsExceptionKind.contract,
          'Synthesis response is not JSON',
        );
      }
    }
    if (payload is Map && payload['event_id'] is String) {
      return payload['event_id'] as String;
    }
    throw const TtsException(
      TtsExceptionKind.contract,
      'Missing event_id in synthesis response',
    );
  }

  Future<String> _pollResult(String eventId) async {
    if (!RegExp(r'^[A-Za-z0-9._-]+$').hasMatch(eventId)) {
      throw const TtsException(
        TtsExceptionKind.contract,
        'Invalid synthesis event_id',
      );
    }
    final response = await _withSession(
      (dio) => dio.get<String>(
        '/gradio_api/call/synthesize/$eventId',
        options: Options(
          responseType: ResponseType.plain,
          headers: const {'Accept': 'text/event-stream'},
          receiveTimeout: AppConfig.ttsRequestTimeout,
        ),
      ),
    );

    final status = response.statusCode ?? 0;
    if (status >= 400) {
      throw TtsException(
        TtsExceptionKind.server,
        'Synthesis stream failed with HTTP $status',
      );
    }

    final raw = response.data ?? '';
    final List<dynamic> payload;
    try {
      payload = parseGradioSse(raw);
    } on FormatException catch (error) {
      throw TtsException(TtsExceptionKind.contract, error.message);
    }

    if (payload.isEmpty) {
      throw const TtsException(
        TtsExceptionKind.contract,
        'Empty synthesis payload',
      );
    }

    final first = payload.first;
    String? audioUrl;
    if (first is Map) {
      audioUrl = (first['url'] ?? first['path'])?.toString();
    } else if (first is String) {
      audioUrl = first;
    }

    if (audioUrl == null || audioUrl.isEmpty) {
      throw const TtsException(
        TtsExceptionKind.contract,
        'No audio URL in synthesis result',
      );
    }

    final baseUri = Uri.parse(_baseUrl!);
    final resolved = baseUri.resolve(audioUrl);
    if (resolved.scheme.toLowerCase() != 'https' ||
        resolved.host.toLowerCase() != baseUri.host.toLowerCase() ||
        resolved.port != baseUri.port) {
      throw const TtsException(
        TtsExceptionKind.contract,
        'Audio URL origin does not match configured TTS server',
      );
    }
    return resolved.toString();
  }

  static const int _maxAudioBytes = 50 * 1024 * 1024;

  Future<Uint8List> _downloadAudio(String url) async {
    final response = await _withSession(
      (dio) => dio.get<List<int>>(
        url,
        options: Options(
          responseType: ResponseType.bytes,
          receiveTimeout: AppConfig.ttsRequestTimeout,
          followRedirects: false,
          headers: const {'Accept': 'audio/wav, audio/*'},
        ),
      ),
    );

    final status = response.statusCode ?? 0;
    final data = response.data;
    if (status >= 400 || data == null) {
      throw TtsException(
        TtsExceptionKind.server,
        'Audio download failed with HTTP $status',
      );
    }

    if (data.length > _maxAudioBytes) {
      throw const TtsException(
        TtsExceptionKind.contract,
        'Downloaded audio exceeds size limit',
      );
    }

    final bytes = Uint8List.fromList(data);
    if (bytes.length <= 512) {
      throw const TtsException(
        TtsExceptionKind.contract,
        'Downloaded audio is empty',
      );
    }
    if (!_isValidAudioBytes(bytes)) {
      throw const TtsException(
        TtsExceptionKind.contract,
        'Downloaded payload is not a supported audio format',
      );
    }
    return bytes;
  }

  static bool _isValidAudioBytes(Uint8List bytes) {
    if (bytes.length < 12) return false;
    // WAV: "RIFF....WAVE"
    if (bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x41 &&
        bytes[10] == 0x56 &&
        bytes[11] == 0x45) {
      return true;
    }
    // OGG: "OggS"
    if (bytes[0] == 0x4F &&
        bytes[1] == 0x67 &&
        bytes[2] == 0x67 &&
        bytes[3] == 0x53) {
      return true;
    }
    // FLAC: "fLaC"
    if (bytes[0] == 0x66 &&
        bytes[1] == 0x4C &&
        bytes[2] == 0x61 &&
        bytes[3] == 0x43) {
      return true;
    }
    // MP3 ID3 tag or frame sync
    if (bytes[0] == 0x49 && bytes[1] == 0x44 && bytes[2] == 0x33) {
      return true;
    }
    if (bytes[0] == 0xFF && (bytes[1] & 0xE0) == 0xE0) {
      return true;
    }
    return false;
  }

  /// Small end-to-end check used by Settings › Test voice.
  Future<File> testSynthesis() => synthesizeToFile(
        'سلام. این یک آزمایش صدا است.',
        forceRefresh: true,
      );
}

class TtsCredentialsSnapshot {
  const TtsCredentialsSnapshot({
    required this.baseUrl,
    required this.username,
    required this.password,
  });

  final String baseUrl;
  final String username;
  final String password;
}
