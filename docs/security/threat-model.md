# Dastresa Mobile Threat Model (OWASP MASVS v2 / STRIDE)

- **Last Audited:** 2026-12-31
- **Baseline:** `flutter >=3.50.0`, `sdk ^3.14.0`, `pdfrx ^3.9.1`, `tesseract_ocr ^0.6.0`, `flutter_secure_storage ^11.2.0`, `dio ^5.11.1`, `camera ^0.12.2`, `superwallkit_flutter 2.10.0`.
- **Legacy Reference:** Complements [THREAT_MODEL.md](./THREAT_MODEL.md) with merged release manifest, network/SDK inventory, and API 31+ backup/TLS hardening findings.

## 1. Data Classification & Private Storage Locations

| Asset | Sensitivity | Location | Backup / Transfer |
|---|---|---|---|
| TTS server URL, username, password | Restricted | `FlutterSecureStorage` (Android Keystore) | Excluded (`dataExtractionRules` + `allowBackup="false"`) |
| Summary API key & personal Gemini API key | Restricted | `FlutterSecureStorage` | Excluded |
| Caregiver 4-digit PIN salt + 5000× SHA-256 digest + lockout state | Restricted | `FlutterSecureStorage` | Excluded |
| Opened PDF paths/titles, recent docs, preferences | Confidential | `SharedPreferences` (`dastresa.settings.v1`) | Excluded |
| Highlights, OCR quotes, bookmarks, notes, reading position | Confidential | `SharedPreferences` (keyed by PDF SHA-256) | Excluded |
| Cached TTS audio (`.wav`) | Internal / Confidential | App support `tts_cache/` (bounded to 250 MB via `prune()`) | Excluded |
| OCR raster temp PNGs | Confidential (transient) | App temp `dastresa_ocr_*` / `dastresa_highlight_ocr_*` | Deleted in `finally` + startup cleanup >15 min |
| Share-card PNGs | User-initiated export | App temp `dastresa-quote-*.png` via `ShareFileProvider` | Cleaned after 10 min |
| Original PDF documents | User-owned | External/SAF or picker copy | Never modified; never claimed encrypted at rest |

## 2. External Network Endpoints & SDK Inventory

| Endpoint / SDK | Purpose | Trigger / Consent | Leaves Device |
|---|---|---|---|
| Core PDF reading, Reflow, local OCR (`pdfrx`, `tesseract_ocr`) | Offline reading & Persian OCR | Local only | Nothing leaves device |
| `https://generativelanguage.googleapis.com` (`GeminiWordMeaningClient`) | Optional contextual word lookup | Explicit user selection + first-use notice dialog; personal or build-time key | Selected word + ≤280-char context sentence |
| `https://api.dastresa.najino.com` (default `SUMMARY_BASE_URL`, overridable) | Optional page/doc summarization | Explicit user Summarize action | Title + capped text (≤50,000 chars) |
| User-configured `TTS_BASE_URL` (`GradioTtsClient`) | Optional Persian Neural TTS | Explicit user play action + credentials | Chunked text (≤180 chars) |
| `superwallkit_flutter 2.10.0` | Optional onboarding milestone | Active only if `SUPERWALL_ANDROID_API_KEY` (`pk_...`) is passed at build time | Onboarding placement event (no PDF text) |
| `https://dastresa.ir/` & `/privacy` | Website / privacy policy links | Explicit tap in About / Settings | Opens external system browser |

## 3. Android App Surface (from Merged Release Manifest)

- **Exported components:**
  - `MainActivity` (`MAIN/LAUNCHER`, `VIEW`/`SEND` for `application/pdf`, `content`/`file` schemes) — validated by `PdfFileGuard.validateLocalFile` in both launcher and `ReaderScreen`.
  - `LauncherAlias` (`HOME`, disabled by default `android:enabled="false"`).
  - `AudioService` (`MediaBrowserService`, `foregroundServiceType="mediaPlayback"`).
  - `MediaButtonReceiver` (`MEDIA_BUTTON`).
  - `ProfileInstallReceiver` (protected by `android.permission.DUMP`).
- **Non-exported components:** `ShareFileProvider` (`exported="false"`, scoped `grantUriPermissions="true"`), `SharePlusPendingIntent`, `WebViewActivity` (unused by app UI), `MetadataHolderService`, `InitializationProvider`.
- **Permissions posture after hardening:**
  - Kept: `INTERNET`, `CAMERA` (`enableAudio: false`), `WAKE_LOCK`, `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_MEDIA_PLAYBACK`, `WRITE_EXTERNAL_STORAGE` (`maxSdkVersion="28"`), `READ_EXTERNAL_STORAGE` (`maxSdkVersion="32"`), `ACCESS_NETWORK_STATE`, `DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION`.
  - Removed: `RECORD_AUDIO` (injected by `camera` plugin, removed via `tools:node="remove"`).
- **Rooted device boundary:** A compromised/rooted OS with debugger or kernel access is outside Dastresa's client-side trust boundary. No absolute guarantees are made against local root compromise.
