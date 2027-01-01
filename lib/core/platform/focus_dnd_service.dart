import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter/services.dart';

/// Optional, opt-in Android Do Not Disturb helper used strictly during active
/// reading Focus sessions. Never reads notification content and always restores
/// the user's previous interruption filter on pause, end, or reader exit.
class FocusDndService {
  FocusDndService({MethodChannel? channel})
    : _channel =
          channel ??
          const MethodChannel('ir.dastresa.dastresa_mobile/focus_dnd');

  final MethodChannel _channel;
  bool _isDndActive = false;

  bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  bool get isDndActive => _isDndActive;

  Future<bool> isAccessGranted() async {
    if (!isSupported) return false;
    try {
      return (await _channel.invokeMethod<bool>('isAccessGranted')) ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> openAccessSettings() async {
    if (!isSupported) return false;
    try {
      return (await _channel.invokeMethod<bool>('openAccessSettings')) ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> setEnabled(bool enabled) async {
    if (!isSupported) {
      if (!enabled) _isDndActive = false;
      return false;
    }
    try {
      final applied =
          (await _channel.invokeMethod<bool>('setFocusDndEnabled', {
            'enabled': enabled,
          })) ??
          false;
      if (enabled) {
        _isDndActive = applied;
      } else if (applied || !_isDndActive) {
        _isDndActive = false;
      }
      return applied;
    } on MissingPluginException {
      if (!enabled) _isDndActive = false;
      return false;
    } on PlatformException {
      if (!enabled) _isDndActive = false;
      return false;
    }
  }

  Future<void> restoreIfActive() async {
    if (!_isDndActive) return;
    await setEnabled(false);
  }
}
