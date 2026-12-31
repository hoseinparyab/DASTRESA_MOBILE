import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'device_pdf_service.dart';

class DeviceLibraryState {
  const DeviceLibraryState({
    this.supported = false,
    this.checked = false,
    this.hasPermission = false,
    this.scanning = false,
    this.files = const [],
    this.error,
  });

  final bool supported;
  final bool checked;
  final bool hasPermission;
  final bool scanning;
  final List<DevicePdfEntry> files;
  final String? error;

  DeviceLibraryState copyWith({
    bool? supported,
    bool? checked,
    bool? hasPermission,
    bool? scanning,
    List<DevicePdfEntry>? files,
    Object? error = _unset,
  }) {
    return DeviceLibraryState(
      supported: supported ?? this.supported,
      checked: checked ?? this.checked,
      hasPermission: hasPermission ?? this.hasPermission,
      scanning: scanning ?? this.scanning,
      files: files ?? this.files,
      error: identical(error, _unset) ? this.error : error as String?,
    );
  }
}

const Object _unset = Object();

class DeviceLibraryController extends StateNotifier<DeviceLibraryState> {
  DeviceLibraryController(this._service)
    : super(DeviceLibraryState(supported: _service.isSupportedPlatform));

  final DevicePdfService _service;
  bool _inFlight = false;

  Future<void> refreshStatusAndScan({bool forceScan = false}) async {
    if (!_service.isSupportedPlatform) {
      if (!state.checked || state.supported) {
        state = const DeviceLibraryState(supported: false, checked: true);
      }
      return;
    }
    if (_inFlight) return;
    _inFlight = true;
    try {
      final granted = await _service.hasStoragePermission();
      if (!mounted) return;
      if (!granted) {
        state = state.copyWith(
          supported: true,
          checked: true,
          hasPermission: false,
          scanning: false,
          files: const [],
          error: null,
        );
        return;
      }
      final shouldScan =
          forceScan || !state.hasPermission || state.files.isEmpty;
      state = state.copyWith(
        supported: true,
        checked: true,
        hasPermission: true,
        scanning: shouldScan,
        error: null,
      );
      if (!shouldScan) return;
      final scanned = await _service.scanDevicePdfs();
      if (!mounted) return;
      state = state.copyWith(
        checked: true,
        hasPermission: true,
        scanning: false,
        files: scanned,
        error: null,
      );
    } catch (_) {
      if (!mounted) return;
      state = state.copyWith(
        checked: true,
        scanning: false,
        error: 'scan_failed',
      );
    } finally {
      _inFlight = false;
    }
  }

  Future<bool> requestPermissionAndScan() async {
    if (!_service.isSupportedPlatform) return false;
    final granted = await _service.requestStoragePermission();
    if (!mounted) return granted;
    if (granted) {
      await refreshStatusAndScan(forceScan: true);
    } else {
      state = state.copyWith(
        supported: true,
        checked: true,
        hasPermission: false,
      );
    }
    return granted;
  }
}
