# Dastresa Mobile Architecture Blueprint

Dastresa Mobile is an offline-first, accessibility-focused Persian/English PDF reader, Neural TTS narrator, OCR quote extractor, and low-vision reading aid built with Flutter and Riverpod.

## 1. Bounded Contexts

| Context | Core Responsibility | Primary Modules |
|---|---|---|
| **Document Reading & Navigation** | Opening PDFs, page navigation, Reflow view, Reading Ruler, TOC | `features/pdf_reader/reader_screen.dart`, `pdf_document_launcher.dart`, `reflow_view.dart`, `reading_ruler.dart` |
| **Annotations & Study Quotes** | Creating, persisting, merging, and sharing PDF highlights and OCR quotes | `core/contracts/highlight_repository.dart`, `features/highlight/`, `features/pdf_reader/pdf_highlights.dart` |
| **Spoken Accessibility & Profiles** | Accessibility presets, neural TTS (Gradio SSE) with circuit-breaking fallback to device TTS, audio caching, lock-screen media controls | `core/contracts/speech_engine.dart`, `core/models/accessibility_profile.dart`, `features/tts/` |
| **OCR & Visual Aid** | Text/image page classification, region/page Tesseract OCR, camera magnifier | `features/pdf_reader/page_text_detection.dart`, `region_ocr.dart`, `pdf_highlight_ocr.dart`, `features/magnifier/` |
| **Security, Settings & App Shell** | Adaptive shell, onboarding, PIN-protected preferences, FLAG_SECURE, launcher mode | `features/home/app_shell.dart`, `core/settings/`, `core/platform/`, `features/settings/` |

## 2. C4 System & Container View

```mermaid
flowchart TD
    User["Reader (Low Vision / Elderly / Focus Mode)"] --> Shell["AppShell and Feature UI (Flutter Presentation)"]

    subgraph DastresaApp["Dastresa Mobile (Modular Monolith)"]
        Shell --> UseCases["Application Controllers and Launchers (SettingsController, SavedQuotesController, PdfDocumentLauncher)"]
        UseCases --> Ports["Domain Contracts (SpeechEngine, SummaryProvider, HighlightRepository)"]
        UseCases --> PureDomain["Core Models and Pure Text/Date Utilities (AppSettings, persian_text, solar_date)"]
        Ports --> Adapters["Infrastructure and Anti-Corruption Adapters"]
        Adapters --> Prefs["Local Storage (SharedPreferences, FlutterSecureStorage, TtsCache)"]
        Adapters --> Platform["Native Bridges (AudioService, Tesseract OCR, CameraX, Platform Channels)"]
        Adapters --> Net["Hardened HTTPS Network (Dio, GradioTtsClient, DastresaSummaryClient)"]
    end

    Platform --> AndroidOS["Android OS Services (MediaSession, FLAG_SECURE, Keystore)"]
    Net --> TtsApi["Gradio Neural TTS Backend"]
    Net --> SummaryApi["Dastresa Summary Endpoint"]
```

## 3. Dependency Direction & Boundary Rules

1. **Inward dependencies only**: `core/contracts` and pure utilities (`core/utils/persian_text.dart`, `core/utils/text_chunker.dart`, `core/utils/solar_date.dart`) must not import UI widgets or persistence/network drivers.
2. **Ports at unstable boundaries**: External I/O (TTS servers, Summarizer, Encrypted/Shared storage) sits behind explicit interfaces (`SpeechEngine`, `SummaryProvider`, `HighlightRepository`, `SettingsRepository`).
3. **Anti-Corruption Layers (ACL)**:
   - `persian_text.dart`: Repairs reversed RTL glyph sequences and flipped brackets emitted by `pdfrx` text extraction before presentation or quote-card rendering.
   - `gradio_tts_client.dart` + `gradio_sse.dart`: Parses Gradio SSE streams with size bounds, HTTPS/same-origin checks, and audio magic-byte validation; automatically degrades to on-device `flutter_tts` when unavailable.
   - `network_factory.dart`: Enforces TLS/HTTPS, bounded timeouts, and non-persistent in-memory cookies.

## 4. Quality Attribute Trade-Offs

- **Reliability over strict remote consistency**: When Neural TTS fails or is unconfigured, `NeuralSpeechEngine` falls back transparently to offline device TTS rather than blocking reading.
- **Startup & frame responsiveness over eager preprocessing**: Storage and audio cache initialize in parallel without blocking first frame (`AudioService.init` runs post-frame); PDF file SHA-256 hashing runs on a worker isolate (`compute`), and full-page OCR runs on demand rather than eagerly per page turn.
- **Security & privacy by default**: Sensitive settings use `FlutterSecureStorage` with per-install salted PBKDF2-like iterated PIN digests and persistent lockout (`SecureConfigStore`), and sensitive screens activate `FLAG_SECURE`.
- **Reversibility**: Every repository/service adapter is wired through Riverpod providers (`lib/app/providers.dart`) so persistence backends (e.g., migrating highlights from `SharedPreferences` JSON to SQLite/`sqflite`) can be swapped at the provider boundary without editing UI widgets.

## 5. Architecture Decision Records

- [ADR-001: Pragmatic Modular Monolith & Ports](./ADR-001-modular-monolith-and-ports.md)
- [ADR-002: Unified HighlightRepository & SavedQuotes Read Model](./ADR-002-highlight-repository-and-saved-quotes.md)
- [ADR-003: Shared PdfDocumentLauncher & Responsive AppShell Contract](./ADR-003-shared-pdf-launcher-and-responsive-shell.md)
- [ADR-004: Feature-First Vertical Slice Migration & Annotations Port](./ADR-004-feature-first-vertical-slices-and-annotations-port.md)

## 6. Incremental Feature-First Migration Status

| Slice | Status | Notes |
|---|---|---|
| Annotations (bookmarks, notes, reading position) | In progress (Slice 1) | Pure domain entities/ports + `TogglePageBookmark` + `SharedPrefsAnnotationRepository` under `lib/features/annotations/`, wired into `reader_screen.dart` via Riverpod while keeping legacy `SharedPreferences` keys intact |
| Highlights & OCR quotes | Planned (Slice 2) | `PdfHighlightStore` & `RegionQuoteStore` still called directly from `reader_screen.dart` |
| AdaptiveReaderView persistence injection | Planned (Slice 3) | Currently uses static `AdaptiveAnnotationStore` / `AdaptivePositionStore` |
| Reader decomposition | Planned (Slice 4) | Split UI/controllers out of `reader_screen.dart` (4,588 lines) |
| Extraction & Search contracts | Planned (Slice 5) | Decouple `reader` from OCR plugin types; add anchor-based offline search |
| Settings & Library relocation | Planned (Slice 6) | Move once cross-feature references use public ports |
