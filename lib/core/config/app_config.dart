/// Build-time configuration.
///
/// Credentials must never live in source control. Pass them at build time:
///
/// ```sh
/// flutter run \
///   --dart-define=TTS_BASE_URL=https://tts.example.com \
///   --dart-define=TTS_USERNAME=reader \
///   --dart-define=TTS_PASSWORD=secret
/// ```
///
/// Values entered in Settings (stored in `flutter_secure_storage`) take
/// precedence over these defaults.
class AppConfig {
  AppConfig._();

  static const String appVersion = '0.1.0-beta.1';

  /// Marks this build as a public Beta release with tester welcome notice and
  /// explicit, privacy-safe feedback actions.
  static const bool isBeta = true;
  static const String feedbackFormUrl =
      'https://docs.google.com/forms/d/e/1FAIpQLSelrTkuuh22WG5jeoj_HKeTw0jzas1qvhu7xMiiG5Q-kVohtw/viewform';

  /// Disables TTS playback and setup in beta while keeping code ready for the
  /// official release.
  static const bool ttsEnabledInBeta = false;
  static const String privacyPolicyUrl = 'https://dastresa.ir/privacy';
  static const String websiteUrl = 'https://dastresa.ir/';

  /// Private Gradio Persian Neural TTS endpoint. Empty by default.
  static const String ttsBaseUrl = String.fromEnvironment(
    'TTS_BASE_URL',
    defaultValue: '',
  );
  static const String ttsUsername = String.fromEnvironment(
    'TTS_USERNAME',
    defaultValue: '',
  );
  static const String ttsPassword = String.fromEnvironment(
    'TTS_PASSWORD',
    defaultValue: '',
  );

  /// Free-tier summarization backend.
  static const String summaryBaseUrl = String.fromEnvironment(
    'SUMMARY_BASE_URL',
    defaultValue: 'https://api.dastresa.najino.com',
  );

  /// Official Google Gemini REST API origin for optional in-reader word lookup.
  static const String geminiBaseUrl =
      'https://generativelanguage.googleapis.com';
  static const String geminiModel = 'gemini-3.5-flash-lite';
  static const String geminiApiKey = String.fromEnvironment(
    'GEMINI_API_KEY',
    defaultValue: '',
  );

  /// Default synthesis parameters from the API contract.
  static const double ttsTemperature = 0.3;
  static const double ttsEosThreshold = -2.0;
  static const int ttsMaxTokens = 18;
  static const double ttsVoiceSeconds = 5.0;
  static const double ttsJoinSeconds = 0.08;
  static const double ttsPauseSeconds = 0.12;

  /// Session lifetime before a proactive re-login.
  static const Duration ttsSessionTtl = Duration(minutes: 25);
  static const Duration ttsRequestTimeout = Duration(seconds: 25);

  /// Maximum characters sent to the neural voice in one request. Long pages
  /// are chunked at sentence boundaries and prefetched while audio plays.
  static const int ttsChunkCharacters = 180;
}
