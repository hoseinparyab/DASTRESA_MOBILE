import 'dart:convert';

enum AppLanguage { fa, en }

extension AppLanguageX on AppLanguage {
  String get code => this == AppLanguage.fa ? 'fa' : 'en';
  String get label => this == AppLanguage.fa ? 'فارسی' : 'English';
}

enum ReaderThemeId {
  light,
  paper,
  sepia,
  cool,
  warmGray,
  dark,
  amberDark,
  pureHigh,
  highContrast,
}

extension ReaderThemeX on ReaderThemeId {
  String get id => name;
}

class QuickContact {
  const QuickContact({
    required this.id,
    required this.name,
    required this.phone,
    this.photoPath,
  });

  final String id;
  final String name;
  final String phone;
  final String? photoPath;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'phone': phone,
    if (photoPath != null) 'photoPath': photoPath,
  };

  factory QuickContact.fromJson(Map<String, dynamic> json) => QuickContact(
    id: json['id'] as String? ?? '',
    name: json['name'] as String? ?? '',
    phone: json['phone'] as String? ?? '',
    photoPath: json['photoPath'] as String?,
  );
}

class RecentDocument {
  const RecentDocument({
    required this.path,
    required this.title,
    required this.lastPage,
    required this.lastOpenedAt,
  });

  final String path;
  final String title;

  /// 1-based page number.
  final int lastPage;
  final DateTime lastOpenedAt;

  RecentDocument copyWith({
    int? lastPage,
    String? title,
    DateTime? lastOpenedAt,
  }) {
    return RecentDocument(
      path: path,
      title: title ?? this.title,
      lastPage: lastPage ?? this.lastPage,
      lastOpenedAt: lastOpenedAt ?? this.lastOpenedAt,
    );
  }

  Map<String, dynamic> toJson() => {
    'path': path,
    'title': title,
    'lastPage': lastPage,
    'lastOpenedAt': lastOpenedAt.toIso8601String(),
  };

  factory RecentDocument.fromJson(Map<String, dynamic> json) => RecentDocument(
    path: json['path'] as String? ?? '',
    title: json['title'] as String? ?? '',
    lastPage: (json['lastPage'] as num?)?.toInt() ?? 1,
    lastOpenedAt:
        DateTime.tryParse(json['lastOpenedAt'] as String? ?? '') ??
        DateTime.fromMillisecondsSinceEpoch(0),
  );
}

class AppSettings {
  /// Bundled Persian reading font, and the platform default fallback.
  static const String readerFontVazirmatn = 'Vazirmatn';
  static const String readerFontSystem = 'System';
  static const List<String> readerFontFamilies = [
    readerFontVazirmatn,
    readerFontSystem,
  ];

  const AppSettings({
    this.onboardingComplete = false,
    this.language = AppLanguage.fa,
    this.profileId = 'focus',
    this.combinedProfileIds = const [],
    this.themeId = ReaderThemeId.dark,
    this.fontScale = 1.35,
    this.lineHeight = 1.9,
    this.paragraphSpacing = 18,
    this.readerMargin = 20,
    this.readerWidthFactor = 1.0,
    this.readerFontFamily = readerFontVazirmatn,
    this.invertPdf = false,
    this.highContrastPdf = false,
    this.preserveOriginalImagesInPdf = false,
    this.pdfBrightness = 0.0,
    this.pdfContrast = 1.0,
    this.speechRate = 1.0,
    this.showReadingRuler = false,
    this.rulerLines = 3,
    this.rulerDimAmount = 0.25,
    this.rulerHeightFraction = 0.12,
    this.minTargetDp = 48.0,
    this.paperMode = false,
    this.focusMode = false,
    this.simplifiedUi = false,
    this.reduceMotion = false,
    this.suppressNonessentialInterruptions = false,
    this.colorDistinctionMode = false,
    this.oneHandedControls = false,
    this.studyBreakMinutes = 0,
    this.autoAdvancePages = true,
    this.ttsPreload = true,
    this.acknowledgedDictionaryNotice = false,
    this.devicePdfPromptDismissed = false,
    this.appTourCompleted = false,
    this.betaWelcomeDismissed = false,
    this.librarySortMode = 'recent',
    this.libraryGroupMode = 'none',
    this.contacts = const [],
    this.recentDocuments = const [],
  });

  final bool onboardingComplete;
  final AppLanguage language;
  final String profileId;
  final List<String> combinedProfileIds;
  final ReaderThemeId themeId;
  final double fontScale;
  final double lineHeight;
  final double paragraphSpacing;
  final double readerMargin;

  /// Normalized max reading column width fraction (`0.55..1.0`).
  final double readerWidthFactor;

  final String readerFontFamily;
  final bool invertPdf;
  final bool highContrastPdf;

  /// Keeps fixed PDF figures and charts in original natural colors even in
  /// paper/contrast themes unless explicitly inverted.
  final bool preserveOriginalImagesInPdf;

  /// Normalized brightness offset for fixed-layout PDF pages (-0.35..0.35).
  final double pdfBrightness;

  /// Contrast multiplier for fixed-layout PDF pages (0.75..1.85).
  final double pdfContrast;

  /// Voice reading speed multiplier (0.75..1.50).
  final double speechRate;

  final bool showReadingRuler;

  /// Focus ruler band thickness preset: `1` or `3` lines.
  final int rulerLines;

  /// Surrounding opacity outside the reading ruler (`0.15..0.65`).
  final double rulerDimAmount;

  final double rulerHeightFraction;

  /// Minimum interactive control hit-target size in logical dp (`48`, `56`, `60`).
  final double minTargetDp;

  /// Calm E-ink-inspired single-page static Paper Reading Mode (independent of
  /// focus mode, reduce motion, and reading ruler).
  final bool paperMode;

  final bool focusMode;
  final bool simplifiedUi;
  final bool reduceMotion;
  final bool suppressNonessentialInterruptions;
  final bool colorDistinctionMode;
  final bool oneHandedControls;

  /// Optional opt-in study reminder interval in minutes (`0` = off, `15`, `25`).
  final int studyBreakMinutes;

  final bool autoAdvancePages;
  final bool ttsPreload;
  final bool acknowledgedDictionaryNotice;
  final bool devicePdfPromptDismissed;
  final bool appTourCompleted;
  final bool betaWelcomeDismissed;
  final String librarySortMode;
  final String libraryGroupMode;
  final List<QuickContact> contacts;
  final List<RecentDocument> recentDocuments;

  bool get isRtl => language == AppLanguage.fa;
  String get localeCode => language.code;

  AppSettings copyWith({
    bool? onboardingComplete,
    AppLanguage? language,
    String? profileId,
    List<String>? combinedProfileIds,
    ReaderThemeId? themeId,
    double? fontScale,
    double? lineHeight,
    double? paragraphSpacing,
    double? readerMargin,
    double? readerWidthFactor,
    String? readerFontFamily,
    bool? invertPdf,
    bool? highContrastPdf,
    bool? preserveOriginalImagesInPdf,
    double? pdfBrightness,
    double? pdfContrast,
    double? speechRate,
    bool? showReadingRuler,
    int? rulerLines,
    double? rulerDimAmount,
    double? rulerHeightFraction,
    double? minTargetDp,
    bool? paperMode,
    bool? focusMode,
    bool? simplifiedUi,
    bool? reduceMotion,
    bool? suppressNonessentialInterruptions,
    bool? colorDistinctionMode,
    bool? oneHandedControls,
    int? studyBreakMinutes,
    bool? autoAdvancePages,
    bool? ttsPreload,
    bool? acknowledgedDictionaryNotice,
    bool? devicePdfPromptDismissed,
    bool? appTourCompleted,
    bool? betaWelcomeDismissed,
    String? librarySortMode,
    String? libraryGroupMode,
    List<QuickContact>? contacts,
    List<RecentDocument>? recentDocuments,
  }) {
    return AppSettings(
      onboardingComplete: onboardingComplete ?? this.onboardingComplete,
      language: language ?? this.language,
      profileId: profileId ?? this.profileId,
      combinedProfileIds: combinedProfileIds ?? this.combinedProfileIds,
      themeId: themeId ?? this.themeId,
      fontScale: fontScale ?? this.fontScale,
      lineHeight: lineHeight ?? this.lineHeight,
      paragraphSpacing: paragraphSpacing ?? this.paragraphSpacing,
      readerMargin: readerMargin ?? this.readerMargin,
      readerWidthFactor: (readerWidthFactor ?? this.readerWidthFactor)
          .clamp(0.55, 1.0)
          .toDouble(),
      readerFontFamily: readerFontFamily ?? this.readerFontFamily,
      invertPdf: invertPdf ?? this.invertPdf,
      highContrastPdf: highContrastPdf ?? this.highContrastPdf,
      preserveOriginalImagesInPdf:
          preserveOriginalImagesInPdf ?? this.preserveOriginalImagesInPdf,
      pdfBrightness: (pdfBrightness ?? this.pdfBrightness)
          .clamp(-0.35, 0.35)
          .toDouble(),
      pdfContrast: (pdfContrast ?? this.pdfContrast)
          .clamp(0.75, 1.85)
          .toDouble(),
      speechRate: (speechRate ?? this.speechRate).clamp(0.75, 1.50).toDouble(),
      showReadingRuler: showReadingRuler ?? this.showReadingRuler,
      rulerLines: (rulerLines ?? this.rulerLines) == 1 ? 1 : 3,
      rulerDimAmount: (rulerDimAmount ?? this.rulerDimAmount)
          .clamp(0.15, 0.65)
          .toDouble(),
      rulerHeightFraction: rulerHeightFraction ?? this.rulerHeightFraction,
      minTargetDp: (minTargetDp ?? this.minTargetDp)
          .clamp(48.0, 64.0)
          .toDouble(),
      paperMode: paperMode ?? this.paperMode,
      focusMode: focusMode ?? this.focusMode,
      simplifiedUi: simplifiedUi ?? this.simplifiedUi,
      reduceMotion: reduceMotion ?? this.reduceMotion,
      suppressNonessentialInterruptions:
          suppressNonessentialInterruptions ??
          this.suppressNonessentialInterruptions,
      colorDistinctionMode: colorDistinctionMode ?? this.colorDistinctionMode,
      oneHandedControls: oneHandedControls ?? this.oneHandedControls,
      studyBreakMinutes: (studyBreakMinutes ?? this.studyBreakMinutes).clamp(
        0,
        60,
      ),
      autoAdvancePages: autoAdvancePages ?? this.autoAdvancePages,
      ttsPreload: ttsPreload ?? this.ttsPreload,
      acknowledgedDictionaryNotice:
          acknowledgedDictionaryNotice ?? this.acknowledgedDictionaryNotice,
      devicePdfPromptDismissed:
          devicePdfPromptDismissed ?? this.devicePdfPromptDismissed,
      appTourCompleted: appTourCompleted ?? this.appTourCompleted,
      betaWelcomeDismissed: betaWelcomeDismissed ?? this.betaWelcomeDismissed,
      librarySortMode: librarySortMode ?? this.librarySortMode,
      libraryGroupMode: libraryGroupMode ?? this.libraryGroupMode,
      contacts: contacts ?? this.contacts,
      recentDocuments: recentDocuments ?? this.recentDocuments,
    );
  }

  Map<String, dynamic> toJson() => {
    'onboardingComplete': onboardingComplete,
    'language': language.code,
    'profileId': profileId,
    'combinedProfileIds': combinedProfileIds,
    'themeId': themeId.name,
    'fontScale': fontScale,
    'lineHeight': lineHeight,
    'paragraphSpacing': paragraphSpacing,
    'readerMargin': readerMargin,
    'readerWidthFactor': readerWidthFactor,
    'readerFontFamily': readerFontFamily,
    'invertPdf': invertPdf,
    'highContrastPdf': highContrastPdf,
    'preserveOriginalImagesInPdf': preserveOriginalImagesInPdf,
    'pdfBrightness': pdfBrightness,
    'pdfContrast': pdfContrast,
    'speechRate': speechRate,
    'showReadingRuler': showReadingRuler,
    'rulerLines': rulerLines,
    'rulerDimAmount': rulerDimAmount,
    'rulerHeightFraction': rulerHeightFraction,
    'minTargetDp': minTargetDp,
    'paperMode': paperMode,
    'focusMode': focusMode,
    'simplifiedUi': simplifiedUi,
    'reduceMotion': reduceMotion,
    'suppressNonessentialInterruptions': suppressNonessentialInterruptions,
    'colorDistinctionMode': colorDistinctionMode,
    'oneHandedControls': oneHandedControls,
    'studyBreakMinutes': studyBreakMinutes,
    'autoAdvancePages': autoAdvancePages,
    'ttsPreload': ttsPreload,
    'acknowledgedDictionaryNotice': acknowledgedDictionaryNotice,
    'devicePdfPromptDismissed': devicePdfPromptDismissed,
    'appTourCompleted': appTourCompleted,
    'betaWelcomeDismissed': betaWelcomeDismissed,
    'librarySortMode': librarySortMode,
    'libraryGroupMode': libraryGroupMode,
    'contacts': contacts.map((c) => c.toJson()).toList(),
    'recentDocuments': recentDocuments.map((d) => d.toJson()).toList(),
  };

  static AppSettings fromJson(Map<String, dynamic> json) {
    final themeName = json['themeId'] as String? ?? ReaderThemeId.sepia.name;
    final languageCode = json['language'] as String? ?? 'fa';
    return AppSettings(
      onboardingComplete: json['onboardingComplete'] as bool? ?? false,
      language: languageCode == 'en' ? AppLanguage.en : AppLanguage.fa,
      profileId: json['profileId'] as String? ?? 'focus',
      combinedProfileIds: ((json['combinedProfileIds'] as List?) ?? const [])
          .whereType<String>()
          .toList(growable: false),
      themeId: ReaderThemeId.values.firstWhere(
        (t) => t.name == themeName,
        orElse: () => ReaderThemeId.sepia,
      ),
      fontScale: (json['fontScale'] as num?)?.toDouble() ?? 1.35,
      lineHeight: (json['lineHeight'] as num?)?.toDouble() ?? 1.9,
      paragraphSpacing: (json['paragraphSpacing'] as num?)?.toDouble() ?? 18,
      readerMargin: (json['readerMargin'] as num?)?.toDouble() ?? 20,
      readerWidthFactor:
          ((json['readerWidthFactor'] as num?)?.toDouble() ?? 1.0)
              .clamp(0.55, 1.0)
              .toDouble(),
      readerFontFamily: readerFontFamilies.contains(json['readerFontFamily'])
          ? json['readerFontFamily'] as String
          : readerFontVazirmatn,
      invertPdf: json['invertPdf'] as bool? ?? false,
      highContrastPdf: json['highContrastPdf'] as bool? ?? false,
      preserveOriginalImagesInPdf:
          json['preserveOriginalImagesInPdf'] as bool? ?? false,
      pdfBrightness: ((json['pdfBrightness'] as num?)?.toDouble() ?? 0.0)
          .clamp(-0.35, 0.35)
          .toDouble(),
      pdfContrast: ((json['pdfContrast'] as num?)?.toDouble() ?? 1.0)
          .clamp(0.75, 1.85)
          .toDouble(),
      speechRate: ((json['speechRate'] as num?)?.toDouble() ?? 1.0)
          .clamp(0.75, 1.50)
          .toDouble(),
      showReadingRuler: json['showReadingRuler'] as bool? ?? false,
      rulerLines: (json['rulerLines'] as num?)?.toInt() == 1 ? 1 : 3,
      rulerDimAmount: ((json['rulerDimAmount'] as num?)?.toDouble() ?? 0.25)
          .clamp(0.15, 0.65)
          .toDouble(),
      rulerHeightFraction:
          (json['rulerHeightFraction'] as num?)?.toDouble() ?? 0.12,
      minTargetDp: ((json['minTargetDp'] as num?)?.toDouble() ?? 48.0)
          .clamp(48.0, 64.0)
          .toDouble(),
      paperMode: json['paperMode'] as bool? ?? false,
      focusMode: json['focusMode'] as bool? ?? false,
      simplifiedUi: json['simplifiedUi'] as bool? ?? false,
      reduceMotion: json['reduceMotion'] as bool? ?? false,
      suppressNonessentialInterruptions:
          json['suppressNonessentialInterruptions'] as bool? ?? false,
      colorDistinctionMode: json['colorDistinctionMode'] as bool? ?? false,
      oneHandedControls: json['oneHandedControls'] as bool? ?? false,
      studyBreakMinutes: ((json['studyBreakMinutes'] as num?)?.toInt() ?? 0)
          .clamp(0, 60),
      autoAdvancePages: json['autoAdvancePages'] as bool? ?? true,
      ttsPreload: json['ttsPreload'] as bool? ?? true,
      acknowledgedDictionaryNotice:
          json['acknowledgedDictionaryNotice'] as bool? ?? false,
      devicePdfPromptDismissed:
          json['devicePdfPromptDismissed'] as bool? ?? false,
      appTourCompleted: json['appTourCompleted'] as bool? ?? false,
      betaWelcomeDismissed: json['betaWelcomeDismissed'] as bool? ?? false,
      librarySortMode: json['librarySortMode'] as String? ?? 'recent',
      libraryGroupMode: json['libraryGroupMode'] as String? ?? 'none',
      contacts: ((json['contacts'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => QuickContact.fromJson(e.cast<String, dynamic>()))
          .toList(growable: false),
      recentDocuments: ((json['recentDocuments'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => RecentDocument.fromJson(e.cast<String, dynamic>()))
          .toList(growable: false),
    );
  }

  String encode() => jsonEncode(toJson());

  static AppSettings decode(String source) {
    try {
      final decoded = jsonDecode(source);
      if (decoded is Map<String, dynamic>) return AppSettings.fromJson(decoded);
      if (decoded is Map) {
        return AppSettings.fromJson(decoded.cast<String, dynamic>());
      }
    } catch (_) {
      // Corrupt settings fall back to safe defaults rather than crashing.
    }
    return const AppSettings();
  }
}
