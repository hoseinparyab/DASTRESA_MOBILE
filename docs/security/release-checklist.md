# Dastresa Mobile Security Release Checklist

Use before publishing any release APK/AAB to stores or external testers. Do **not** mark an item passed without fresh evidence from the exact release artifact.

## 1. Automated Repository Gates
- [ ] `git status` clean of secrets (`dart_defines.json`, `android/key.properties`, `*.jks`, `*.keystore`, `.env`).
- [ ] `powershell -ExecutionPolicy Bypass -File tool/security_check.ps1` reports `0 failures`.
- [ ] `flutter analyze --no-pub` reports `No issues found!`.
- [ ] `flutter test --no-pub` passes 100% including `test/security_controls_test.dart` and `test/core/security/ocr_bounds_test.dart`.
- [ ] Review `flutter pub deps` / `flutter pub outdated` and upstream advisories for `pdfrx`, `tesseract_ocr`, `flutter_secure_storage`, `dio`, `camera`, and `superwallkit_flutter`.

## 2. Build, Signing & Obfuscation
- [ ] Build using `tool/build_release.ps1` (enforces dedicated keystore, R8 `isMinifyEnabled = true`, `isShrinkResources = true`, `--obfuscate --split-debug-info`).
- [ ] Verify APK signature: `apksigner verify --print-certs build/app/outputs/flutter-apk/app-release.apk`.
- [ ] Confirm `android:debuggable="false"` and expected `applicationId` (`ir.dastresa.dastresa_mobile`) in the release artifact.
- [ ] Archive R8 `mapping.txt` and Dart `--split-debug-info` symbols privately (never commit to Git).
- [ ] Inspect release APK strings to confirm no `AIza...`, `AQ....`, or TTS passwords were embedded accidentally.

## 3. Merged Release Manifest & Permissions
- [ ] Inspect `build/app/intermediates/merged_manifests/release/processReleaseManifest/AndroidManifest.xml`:
  - [ ] `android:allowBackup="false"`, `android:fullBackupContent="false"`, `android:dataExtractionRules="@xml/data_extraction_rules"`.
  - [ ] `android:usesCleartextTraffic="false"`, `android:networkSecurityConfig="@xml/network_security_config"`.
  - [ ] `RECORD_AUDIO` is **absent**.
  - [ ] `READ_EXTERNAL_STORAGE` has `android:maxSdkVersion="32"` and `WRITE_EXTERNAL_STORAGE` has `android:maxSdkVersion="28"`.
  - [ ] Only expected components are `android:exported="true"` (`MainActivity`, `LauncherAlias` disabled by default, `AudioService`, `MediaButtonReceiver`, `ProfileInstallReceiver` with `DUMP`).

## 4. Runtime, Network & Accessibility Smoke Tests (Physical Device)
- [ ] Test completely offline (airplane mode): open digital PDF, scanned PDF with OCR, add highlight/note/bookmark, relaunch, confirm persistence.
- [ ] Test invalid/synthetic PDFs: truncated file, `.pdf`-renamed non-PDF text file, huge aspect-ratio page, password-protected PDF — confirm graceful failure and no orphaned temp dirs.
- [ ] Test external intents (`adb shell am start` / share sheet) with harmless invalid URI and valid PDF.
- [ ] Test invalid/self-signed TLS certificate on staging endpoint — confirm rejection.
- [ ] Confirm no PDF text, OCR output, API keys, or PINs appear in `adb logcat`.
- [ ] Verify TalkBack navigation, RTL layout, font scaling (up to 200%), Paper Reading Mode, magnifier camera (`enableAudio: false`), and `FLAG_SECURE` on Settings/PIN screens.

## 5. Pending Owner Decisions
- **SEC-08 (At-rest AEAD encryption for annotations/recents):** Decide whether rooted-device physical threat justifies migrating `SharedPreferences` annotations/recents into an encrypted database (SQLCipher/Keystore-backed AEAD) with documented recovery strategy for lockscreen reset/reinstall.
- **SEC-09 (Build-time `GEMINI_API_KEY`):** Confirm whether release builds ship with an empty `GEMINI_API_KEY` (personal key only, recommended for privacy/quota isolation) or a backend proxy instead of a shared client key.
- **Superwall SDK (`superwallkit_flutter`):** Confirm whether `superwallkit_flutter` should remain as an optional build-flag integration or be removed if unused in offline builds.
