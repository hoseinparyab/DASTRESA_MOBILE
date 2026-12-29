import 'package:flutter/foundation.dart';
import 'package:superwallkit_flutter/superwallkit_flutter.dart';

/// True when the Superwall SDK finished configuration for this launch.
bool _superwallReady = false;

/// Configures Superwall on mobile builds when a public API key is supplied
/// with `--dart-define` or `--dart-define-from-file=superwall.env`.
void configureSuperwall() {
  _superwallReady = false;
  if (kIsWeb) return;
  if (defaultTargetPlatform != TargetPlatform.iOS &&
      defaultTargetPlatform != TargetPlatform.android) {
    return;
  }
  const iosKey = String.fromEnvironment('SUPERWALL_IOS_API_KEY');
  const androidKey = String.fromEnvironment('SUPERWALL_ANDROID_API_KEY');
  final key = switch (defaultTargetPlatform) {
    TargetPlatform.iOS => iosKey,
    TargetPlatform.android => androidKey,
    _ => '',
  };
  if (key.isEmpty || !key.startsWith('pk_')) return;
  try {
    Superwall.configure(key, completion: () async {
      try {
        _superwallReady =
            await Superwall.shared.getConfigurationStatus() ==
            ConfigurationStatus.configured;
      } catch (_) {}
    });
  } catch (_) {
    _superwallReady = false;
  }
}

/// Records the onboarding-completed milestone once Superwall is ready.
Future<void> recordOnboardingCompleted() async {
  if (!_superwallReady) return;
  try {
    final result = await Superwall.shared
        .getPresentationResult('app_metric_onboarding_completed');
    if (result is PlacementNotFoundPresentationResult) {
      await Superwall.shared
          .registerPlacement('app_metric_onboarding_completed');
    }
  } catch (_) {}
}