import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart' show rootBundle;

import 'app_settings.dart';

enum AccessibilityPresetTier { core, advanced, custom }

/// Immutable functional accessibility preset loaded from the local JSON
/// catalog (`assets/presets/accessibility_presets.json`) or fallback constants.
///
/// Presets describe functional preferences and reading ergonomics — never
/// clinical diagnoses or therapeutic claims.
class AccessibilityProfile {
  const AccessibilityProfile({
    required this.id,
    required this.tier,
    required this.labelFa,
    required this.labelEn,
    required this.descriptionFa,
    required this.descriptionEn,
    required this.whyChangedFa,
    required this.whyChangedEn,
    required this.functionalNeed,
    required this.evidence,
    required this.themeId,
    required this.readerFontSize,
    required this.lineHeight,
    required this.paragraphGapEm,
    required this.minTargetDp,
    required this.focusMode,
    required this.simplifiedUi,
    required this.reduceMotion,
    required this.rulerEnabled,
    required this.rulerLines,
    required this.rulerDimAmount,
    required this.suppressInAppNonessentialInterruptions,
    required this.useReflowOnFontChange,
    required this.readerWidthFactor,
    required this.preserveOriginalImagesInPdf,
    required this.colorDistinctionMode,
    required this.oneHandedControls,
  });

  final String id;
  final AccessibilityPresetTier tier;
  final String labelFa;
  final String labelEn;
  final String descriptionFa;
  final String descriptionEn;
  final String whyChangedFa;
  final String whyChangedEn;
  final List<String> functionalNeed;
  final List<String> evidence;

  /// Nullable for presets like `screenReader` that defer theme to the system
  /// or user's existing choice.
  final ReaderThemeId? themeId;

  /// Nullable logical font size (`18`..`24`+) when the preset respects system size.
  final double? readerFontSize;
  final double lineHeight;
  final double paragraphGapEm;
  final double minTargetDp;
  final bool focusMode;
  final bool simplifiedUi;
  final bool reduceMotion;
  final bool rulerEnabled;
  final int rulerLines;
  final double rulerDimAmount;
  final bool suppressInAppNonessentialInterruptions;
  final bool useReflowOnFontChange;
  final double readerWidthFactor;
  final bool preserveOriginalImagesInPdf;
  final bool colorDistinctionMode;
  final bool oneHandedControls;

  bool get isCustom => id == 'custom';

  double get fontScale => readerFontSize == null
      ? 1.35
      : (readerFontSize! / 18.0).clamp(1.0, 2.6).toDouble();

  double get paragraphSpacing =>
      ((readerFontSize ?? 18.0) * paragraphGapEm).clamp(10.0, 44.0).toDouble();

  bool get invertPdf =>
      !preserveOriginalImagesInPdf &&
      (themeId == ReaderThemeId.dark || themeId == ReaderThemeId.amberDark);

  bool get highContrastPdf =>
      !preserveOriginalImagesInPdf &&
      (themeId == ReaderThemeId.highContrast ||
          themeId == ReaderThemeId.pureHigh);

  bool get showReadingRuler => rulerEnabled;

  String label(bool fa) => fa ? labelFa : labelEn;
  String description(bool fa) => fa ? descriptionFa : descriptionEn;
  String whyChanged(bool fa) => fa ? whyChangedFa : whyChangedEn;

  factory AccessibilityProfile.fromJson(Map<String, dynamic> json) {
    final defaults = (json['defaults'] as Map?)?.cast<String, dynamic>() ??
        const <String, dynamic>{};
    final ruler = (defaults['readerRuler'] as Map?)?.cast<String, dynamic>() ??
        const <String, dynamic>{};
    final themeName = defaults['readerThemeId'] as String?;
    final ReaderThemeId? parsedTheme = themeName == null
        ? null
        : ReaderThemeId.values.firstWhere(
            (t) => t.name == themeName,
            orElse: () => ReaderThemeId.paper,
          );
    final rawTier = json['tier'] as String? ?? 'core';
    final tier = rawTier == 'advanced'
        ? AccessibilityPresetTier.advanced
        : (rawTier == 'custom'
            ? AccessibilityPresetTier.custom
            : AccessibilityPresetTier.core);

    return AccessibilityProfile(
      id: json['id'] as String? ?? 'custom',
      tier: tier,
      labelFa: json['labelFa'] as String? ?? '',
      labelEn: json['labelEn'] as String? ?? '',
      descriptionFa: json['descriptionFa'] as String? ?? '',
      descriptionEn: json['descriptionEn'] as String? ?? '',
      whyChangedFa: json['whyChangedFa'] as String? ?? '',
      whyChangedEn: json['whyChangedEn'] as String? ?? '',
      functionalNeed: ((json['functionalNeed'] as List?) ?? const [])
          .whereType<String>()
          .toList(growable: false),
      evidence: ((json['evidence'] as List?) ?? const [])
          .whereType<String>()
          .toList(growable: false),
      themeId: parsedTheme,
      readerFontSize: (defaults['readerFontSize'] as num?)?.toDouble(),
      lineHeight: (defaults['lineHeight'] as num?)?.toDouble() ?? 1.7,
      paragraphGapEm: (defaults['paragraphGapEm'] as num?)?.toDouble() ?? 1.0,
      minTargetDp:
          ((defaults['minTargetDp'] as num?)?.toDouble() ?? 48.0).clamp(48.0, 64.0),
      focusMode: defaults['focusMode'] as bool? ?? false,
      simplifiedUi: defaults['simplifiedUi'] as bool? ?? false,
      reduceMotion: defaults['reduceMotion'] as bool? ?? false,
      rulerEnabled: ruler['enabled'] as bool? ?? false,
      rulerLines: (ruler['lines'] as num?)?.toInt() == 1 ? 1 : 3,
      rulerDimAmount:
          ((ruler['dimAmount'] as num?)?.toDouble() ?? 0.25).clamp(0.15, 0.65),
      suppressInAppNonessentialInterruptions:
          defaults['suppressInAppNonessentialInterruptions'] as bool? ?? false,
      useReflowOnFontChange: defaults['useReflowOnFontChange'] as bool? ?? true,
      readerWidthFactor:
          ((defaults['readerWidthFactor'] as num?)?.toDouble() ?? 1.0)
              .clamp(0.55, 1.0),
      preserveOriginalImagesInPdf:
          defaults['preserveOriginalImagesInPdf'] as bool? ?? false,
      colorDistinctionMode: defaults['colorDistinctionMode'] as bool? ?? false,
      oneHandedControls: defaults['oneHandedControls'] as bool? ?? false,
    );
  }

  /// Parses the full local preset JSON string and appends the built-in `custom`
  /// fallback entry.
  static List<AccessibilityProfile> decodeCatalogJson(String source) {
    final decoded = jsonDecode(source);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Invalid preset catalog format');
    }
    final rawPresets = decoded['presets'];
    if (rawPresets is! List) {
      throw const FormatException('Missing presets array');
    }
    final parsed = rawPresets
        .whereType<Map>()
        .map((e) => AccessibilityProfile.fromJson(e.cast<String, dynamic>()))
        .toList();
    if (!parsed.any((p) => p.id == custom.id)) {
      parsed.add(custom);
    }
    return List.unmodifiable(parsed);
  }

  static Future<List<AccessibilityProfile>> loadCatalogFromAsset() async {
    try {
      final raw = await rootBundle.loadString(
        'assets/presets/accessibility_presets.json',
      );
      final parsed = decodeCatalogJson(raw);
      if (parsed.length >= 10) {
        _runtimeCatalog = parsed;
      }
      return parsed;
    } catch (_) {
      return all;
    }
  }

  static const AccessibilityProfile custom = AccessibilityProfile(
    id: 'custom',
    tier: AccessibilityPresetTier.custom,
    labelFa: 'سفارشی / تنظیم دستی',
    labelEn: 'Custom / Manual',
    descriptionFa: 'تنظیمات دلخواه خودتان را بدون پیش‌فرض اجباری نگه می‌دارد.',
    descriptionEn: 'Keeps your own tuned settings without preset overrides.',
    whyChangedFa: 'همه کنترل‌ها مطابق انتخاب شخصی شما باقی می‌مانند.',
    whyChangedEn: 'All controls remain exactly as tuned by you.',
    functionalNeed: ['custom'],
    evidence: ['WCAG_2_2'],
    themeId: ReaderThemeId.paper,
    readerFontSize: 18,
    lineHeight: 1.7,
    paragraphGapEm: 1.0,
    minTargetDp: 48,
    focusMode: false,
    simplifiedUi: false,
    reduceMotion: false,
    rulerEnabled: false,
    rulerLines: 3,
    rulerDimAmount: 0.25,
    suppressInAppNonessentialInterruptions: false,
    useReflowOnFontChange: true,
    readerWidthFactor: 1.0,
    preserveOriginalImagesInPdf: false,
    colorDistinctionMode: false,
    oneHandedControls: false,
  );

  static const List<AccessibilityProfile> _builtinPresets = [
    AccessibilityProfile(
      id: 'focus',
      tier: AccessibilityPresetTier.core,
      labelFa: 'تمرکز بیشتر (ADHD و دشواری توجه)',
      labelEn: 'Better Focus (Attention Support)',
      descriptionFa:
          'کاهش شلوغی صفحه و محرک‌های بصری برای حفظ تمرکز و بازگشت آسان به خط مطالعه.',
      descriptionEn:
          'Minimizes distractions and visual clutter to help maintain reading focus.',
      whyChangedFa:
          'حالت تمرکز، تم کم‌تحریک، خط‌کش اختیاری ۳ خطی و توقف حرکت‌های اضافی فعال می‌شوند.',
      whyChangedEn:
          'Enables calm focus mode, low-stimulation palette, optional 3-line ruler, and reduced motion.',
      functionalNeed: ['attention', 'cognitiveLoad'],
      evidence: ['W3C_COGA'],
      themeId: ReaderThemeId.warmGray,
      readerFontSize: 18,
      lineHeight: 1.65,
      paragraphGapEm: 0.9,
      minTargetDp: 48,
      focusMode: true,
      simplifiedUi: false,
      reduceMotion: true,
      rulerEnabled: false,
      rulerLines: 3,
      rulerDimAmount: 0.2,
      suppressInAppNonessentialInterruptions: true,
      useReflowOnFontChange: true,
      readerWidthFactor: 0.92,
      preserveOriginalImagesInPdf: false,
      colorDistinctionMode: false,
      oneHandedControls: false,
    ),
    AccessibilityProfile(
      id: 'lowVision',
      tier: AccessibilityPresetTier.core,
      labelFa: 'متن و دید بهتر (کم‌بینایی)',
      labelEn: 'Larger Text & Contrast (Low Vision)',
      descriptionFa:
          'متن درشت با بازچینی واقعی، کنتراست بسیار بالا (هدف ۷:۱) و دکمه‌های بزرگ ۵۶dp.',
      descriptionEn:
          'Large reflowable text, high-contrast surfaces (7:1+ target), and 56dp controls.',
      whyChangedFa:
          'اندازه قلم ۲۴، کنتراست حداکثری، دکمه‌های بزرگ‌تر و بازچینی خودکار فعال می‌شوند.',
      whyChangedEn:
          'Sets 24px base text, maximum contrast, 56dp targets, and automatic reflow.',
      functionalNeed: ['lowVision', 'contrast'],
      evidence: ['NEI_LOW_VISION', 'WCAG_AAA'],
      themeId: ReaderThemeId.pureHigh,
      readerFontSize: 24,
      lineHeight: 1.7,
      paragraphGapEm: 1.0,
      minTargetDp: 56,
      focusMode: false,
      simplifiedUi: false,
      reduceMotion: true,
      rulerEnabled: false,
      rulerLines: 3,
      rulerDimAmount: 0.35,
      suppressInAppNonessentialInterruptions: false,
      useReflowOnFontChange: true,
      readerWidthFactor: 1.0,
      preserveOriginalImagesInPdf: false,
      colorDistinctionMode: false,
      oneHandedControls: false,
    ),
    AccessibilityProfile(
      id: 'screenReader',
      tier: AccessibilityPresetTier.core,
      labelFa: 'مطالعه صوتی و صفحه‌خوان (نابینایی و دید بسیار محدود)',
      labelEn: 'Screen Reader & Audio (Blindness)',
      descriptionFa:
          'هماهنگ با TalkBack و VoiceOver، برچسب‌های کامل و کنترل دستی خوانش صوتی فارسی.',
      descriptionEn:
          'Optimized for TalkBack/VoiceOver semantics and manual Persian TTS controls.',
      whyChangedFa:
          'پخش خودکار خاموش می‌ماند، حرکت‌های اضافه حذف می‌شوند و تمرکز روی ترتیب منطقی و کنترل صوتی است.',
      whyChangedEn:
          'Keeps manual-only audio, disables motion, and prioritizes semantic navigation.',
      functionalNeed: ['screenReader', 'audio'],
      evidence: ['WCAG2ICT', 'ANDROID_A11Y', 'APPLE_HIG'],
      themeId: null,
      readerFontSize: null,
      lineHeight: 1.6,
      paragraphGapEm: 1.0,
      minTargetDp: 48,
      focusMode: false,
      simplifiedUi: false,
      reduceMotion: true,
      rulerEnabled: false,
      rulerLines: 3,
      rulerDimAmount: 0.2,
      suppressInAppNonessentialInterruptions: true,
      useReflowOnFontChange: true,
      readerWidthFactor: 1.0,
      preserveOriginalImagesInPdf: true,
      colorDistinctionMode: false,
      oneHandedControls: false,
    ),
    AccessibilityProfile(
      id: 'older',
      tier: AccessibilityPresetTier.core,
      labelFa: 'خواندن ساده (سالمندان)',
      labelEn: 'Simplified Reading (Older Adults)',
      descriptionFa:
          'چیدمان ساده و خوانا، فونت درشت ۲۲، تم کاغذی گرم و اهداف لمسی بزرگ ۵۶dp.',
      descriptionEn:
          'Simplified interface, 22px warm reading layout, and large 56dp buttons.',
      whyChangedFa:
          'رابط ساده‌تر، متن درشت، فاصله خط راحت، تم کاغذی و دکمه‌های ۵۶dp تنظیم می‌شوند.',
      whyChangedEn:
          'Enables simplified UI, warm paper palette, 22px text, and 56dp touch targets.',
      functionalNeed: ['olderUsers', 'simplifiedUi', 'touchPrecision'],
      evidence: ['W3C_OLDER_USERS', 'W3C_COGA'],
      themeId: ReaderThemeId.sepia,
      readerFontSize: 22,
      lineHeight: 1.7,
      paragraphGapEm: 1.0,
      minTargetDp: 56,
      focusMode: false,
      simplifiedUi: true,
      reduceMotion: true,
      rulerEnabled: false,
      rulerLines: 3,
      rulerDimAmount: 0.25,
      suppressInAppNonessentialInterruptions: false,
      useReflowOnFontChange: true,
      readerWidthFactor: 1.0,
      preserveOriginalImagesInPdf: false,
      colorDistinctionMode: false,
      oneHandedControls: false,
    ),
    AccessibilityProfile(
      id: 'readingEase',
      tier: AccessibilityPresetTier.core,
      labelFa: 'خواندن روان (نارساخوانی و دشواری خواندن)',
      labelEn: 'Fluent Reading (Reading Difficulty)',
      descriptionFa:
          'فاصله خط بیشتر (۱.۸)، تراز استاندارد راست‌به‌چپ بدون کشیدگی و حفظ پیوستگی حروف فارسی.',
      descriptionEn:
          'Generous 1.8 line height, start-aligned text, and intact Persian letter joining.',
      whyChangedFa:
          'فاصله خطوط ۱.۸، قلم وزیرمتن بدون فاصله‌اندازی مخرب بین حروف و تم کاغذی گرم اعمال می‌شود.',
      whyChangedEn:
          'Applies 1.8 line height, clean Vazirmatn script rendering, and sepia/warm comfort.',
      functionalNeed: ['readingEase', 'typography'],
      evidence: ['BDA_STYLE', 'W3C_COGNITIVE'],
      themeId: ReaderThemeId.sepia,
      readerFontSize: 20,
      lineHeight: 1.8,
      paragraphGapEm: 1.0,
      minTargetDp: 48,
      focusMode: false,
      simplifiedUi: false,
      reduceMotion: true,
      rulerEnabled: false,
      rulerLines: 1,
      rulerDimAmount: 0.25,
      suppressInAppNonessentialInterruptions: false,
      useReflowOnFontChange: true,
      readerWidthFactor: 0.94,
      preserveOriginalImagesInPdf: false,
      colorDistinctionMode: false,
      oneHandedControls: false,
    ),
    AccessibilityProfile(
      id: 'lightMotion',
      tier: AccessibilityPresetTier.core,
      labelFa: 'نور ملایم (حساسیت نوری، میگرن و حرکت)',
      labelEn: 'Gentle Light & Low Motion (Light & Motion Sensitivity)',
      descriptionFa:
          'پس‌زمینه کم‌نور و ملایم، توقف کامل انیمیشن‌های جابه‌جایی و حذف تغییر ناگهانی نور.',
      descriptionEn:
          'Soft low-glare background, reduced animations, and zero abrupt transitions.',
      whyChangedFa:
          'تم خاکستری گرم، حذف انیمیشن‌ها و انقباض نوارهای اضافه فعال می‌شود.',
      whyChangedEn:
          'Enables warm-gray low-glare theme, focus mode, and zero-motion transitions.',
      functionalNeed: ['photophobia', 'reduceMotion'],
      evidence: ['AMF_PHOTOPHOBIA', 'EPILEPSY_FOUNDATION', 'WCAG_2_3_3'],
      themeId: ReaderThemeId.warmGray,
      readerFontSize: 20,
      lineHeight: 1.7,
      paragraphGapEm: 1.0,
      minTargetDp: 48,
      focusMode: true,
      simplifiedUi: false,
      reduceMotion: true,
      rulerEnabled: false,
      rulerLines: 3,
      rulerDimAmount: 0.2,
      suppressInAppNonessentialInterruptions: true,
      useReflowOnFontChange: true,
      readerWidthFactor: 1.0,
      preserveOriginalImagesInPdf: false,
      colorDistinctionMode: false,
      oneHandedControls: false,
    ),
    AccessibilityProfile(
      id: 'calmCognitive',
      tier: AccessibilityPresetTier.core,
      labelFa: 'محیط آرام و شناختی (اوتیسم، حافظه و پردازش)',
      labelEn: 'Calm Cognitive Space (Sensory & Memory)',
      descriptionFa:
          'ساختار قابل پیش‌بینی، رابط ساده، حذف پیام‌های ناگهانی و دکمه‌های بزرگ ۵۶dp.',
      descriptionEn:
          'Predictable layout, simplified UI, no surprise popups, and 56dp controls.',
      whyChangedFa:
          'رابط ساده، حذف اعلان‌های مزاحم درون‌برنامه‌ای، حرکت خاموش و کنترل‌های ثابت ۵۶dp فعال می‌شوند.',
      whyChangedEn:
          'Activates simplified UI, calmer colors, reduced motion, and interruption suppression.',
      functionalNeed: ['sensoryLoad', 'memory', 'predictability'],
      evidence: ['W3C_COGA'],
      themeId: ReaderThemeId.warmGray,
      readerFontSize: 20,
      lineHeight: 1.7,
      paragraphGapEm: 1.0,
      minTargetDp: 56,
      focusMode: false,
      simplifiedUi: true,
      reduceMotion: true,
      rulerEnabled: false,
      rulerLines: 3,
      rulerDimAmount: 0.2,
      suppressInAppNonessentialInterruptions: true,
      useReflowOnFontChange: true,
      readerWidthFactor: 0.94,
      preserveOriginalImagesInPdf: false,
      colorDistinctionMode: false,
      oneHandedControls: false,
    ),
    AccessibilityProfile(
      id: 'motor',
      tier: AccessibilityPresetTier.core,
      labelFa: 'کنترل راحت (محدودیت حرکتی و لرزش دست)',
      labelEn: 'Easy Control (Motor & Tremor Support)',
      descriptionFa:
          'دکمه‌های بسیار بزرگ ۶۰dp با فاصله مناسب و جایگزین تک‌لمسی برای ژست‌های کشیدنی.',
      descriptionEn:
          'Extra-large 60dp targets with generous spacing and single-tap gesture alternatives.',
      whyChangedFa:
          'اندازه لمس به ۶۰dp افزایش می‌یابد، حرکت‌های اضافه خاموش شده و کنترل تک‌دستی دم‌دست قرار می‌گیرد.',
      whyChangedEn:
          'Sets 60dp touch targets, enables one-handed controls, and reduces motion.',
      functionalNeed: ['motorPrecision', 'switchAccess'],
      evidence: ['WCAG_2_5_8', 'WCAG_2_5_1', 'ANDROID_A11Y'],
      themeId: ReaderThemeId.paper,
      readerFontSize: 18,
      lineHeight: 1.6,
      paragraphGapEm: 0.9,
      minTargetDp: 60,
      focusMode: false,
      simplifiedUi: false,
      reduceMotion: true,
      rulerEnabled: false,
      rulerLines: 3,
      rulerDimAmount: 0.25,
      suppressInAppNonessentialInterruptions: false,
      useReflowOnFontChange: true,
      readerWidthFactor: 1.0,
      preserveOriginalImagesInPdf: false,
      colorDistinctionMode: false,
      oneHandedControls: true,
    ),
    AccessibilityProfile(
      id: 'colorDistinction',
      tier: AccessibilityPresetTier.advanced,
      labelFa: 'تفکیک رنگ (کاهش تشخیص رنگ)',
      labelEn: 'Color Distinction Support',
      descriptionFa:
          'افزودن برچسب متنی و خط‌دور متمایز به هایلایت‌ها و حفظ رنگ اصلی تصاویر و نمودارها.',
      descriptionEn:
          'Adds text labels and shape outlines to highlights while preserving original chart colors.',
      whyChangedFa:
          'برچسب و الگوی متمایز هایلایت فعال شده و رنگ تصاویر و نمودارهای PDF حفظ می‌شود.',
      whyChangedEn:
          'Enables named/outlined highlight cues and preserves PDF chart colors.',
      functionalNeed: ['colorIndependence'],
      evidence: ['WCAG_1_4_1'],
      themeId: ReaderThemeId.paper,
      readerFontSize: 18,
      lineHeight: 1.6,
      paragraphGapEm: 0.9,
      minTargetDp: 48,
      focusMode: false,
      simplifiedUi: false,
      reduceMotion: false,
      rulerEnabled: false,
      rulerLines: 3,
      rulerDimAmount: 0.2,
      suppressInAppNonessentialInterruptions: false,
      useReflowOnFontChange: true,
      readerWidthFactor: 1.0,
      preserveOriginalImagesInPdf: true,
      colorDistinctionMode: true,
      oneHandedControls: false,
    ),
    AccessibilityProfile(
      id: 'fieldOfView',
      tier: AccessibilityPresetTier.advanced,
      labelFa: 'میدان دید محدود (دید مرکزی یا محیطی)',
      labelEn: 'Field of View (Central / Peripheral Support)',
      descriptionFa:
          'متن درشت ۲۴ در ستون تک‌ستونه با عرض قابل تنظیم، دکمه‌های ۵۶dp و کنترل‌های ثابت.',
      descriptionEn:
          'Single-column adjustable reading width with 24px text and 56dp controls.',
      whyChangedFa:
          'عرض ستون خواندن متمرکزتر و دکمه‌های ۵۶dp با کنتراست روشن کاغذی اعمال می‌شود.',
      whyChangedEn:
          'Applies narrower single-column width, 24px text, 56dp targets, and reduced motion.',
      functionalNeed: ['fieldOfView', 'lowVision'],
      evidence: ['NEI_LOW_VISION', 'WCAG_1_4_10'],
      themeId: ReaderThemeId.paper,
      readerFontSize: 24,
      lineHeight: 1.7,
      paragraphGapEm: 1.0,
      minTargetDp: 56,
      focusMode: false,
      simplifiedUi: false,
      reduceMotion: true,
      rulerEnabled: false,
      rulerLines: 3,
      rulerDimAmount: 0.3,
      suppressInAppNonessentialInterruptions: false,
      useReflowOnFontChange: true,
      readerWidthFactor: 0.72,
      preserveOriginalImagesInPdf: false,
      colorDistinctionMode: false,
      oneHandedControls: true,
    ),
    custom,
  ];

  static List<AccessibilityProfile>? _runtimeCatalog;

  static List<AccessibilityProfile> get all =>
      _runtimeCatalog ?? _builtinPresets;

  static List<AccessibilityProfile> get coreProfiles => all
      .where((p) => p.tier == AccessibilityPresetTier.core)
      .toList(growable: false);

  static List<AccessibilityProfile> get advancedProfiles => all
      .where((p) => p.tier == AccessibilityPresetTier.advanced)
      .toList(growable: false);

  /// Resolves [id] safely, migrating legacy `'elderly'` ids to `'older'`.
  static AccessibilityProfile byId(String id) {
    final normalized = id == 'elderly' ? 'older' : id;
    return all.firstWhere((p) => p.id == normalized, orElse: () => custom);
  }

  /// Combines a [primaryId] preset with zero or more [combinedIds] presets at
  /// field level following non-destructive accessibility precedence:
  /// - larger hit target wins
  /// - reduced motion / focus / simplified UI / color independence union cleanly
  /// - larger readable font/spacing and tighter single-column width win
  static AppSettings applyCombinationTo(
    AppSettings settings, {
    required String primaryId,
    List<String> combinedIds = const [],
  }) {
    final primary = byId(primaryId);
    final uniqueCombined = <String>{
      for (final id in combinedIds)
        if (id != primary.id &&
            id != 'custom' &&
            byId(id).id != primary.id &&
            !byId(id).isCustom)
          byId(id).id,
    }.toList(growable: false);

    if (primary.isCustom && uniqueCombined.isEmpty) {
      return settings.copyWith(
        profileId: 'custom',
        combinedProfileIds: const [],
      );
    }

    final activeProfiles = <AccessibilityProfile>[
      if (!primary.isCustom) primary,
      for (final id in uniqueCombined) byId(id),
    ];

    ReaderThemeId resolvedTheme = settings.themeId;
    if (!primary.isCustom && primary.themeId != null) {
      resolvedTheme = primary.themeId!;
    } else {
      for (final p in activeProfiles) {
        if (p.themeId != null) {
          resolvedTheme = p.themeId!;
          break;
        }
      }
    }

    double fontScale = settings.fontScale;
    final fontCandidates = activeProfiles
        .where((p) => p.readerFontSize != null)
        .map((p) => p.fontScale)
        .toList();
    if (fontCandidates.isNotEmpty) {
      fontScale = fontCandidates.reduce(math.max);
    }

    final lineHeight = activeProfiles
        .map((p) => p.lineHeight)
        .reduce(math.max);
    final paragraphSpacing = activeProfiles
        .map((p) => p.paragraphSpacing)
        .reduce(math.max);
    final minTargetDp = activeProfiles
        .map((p) => p.minTargetDp)
        .reduce(math.max);
    final readerWidthFactor = activeProfiles
        .map((p) => p.readerWidthFactor)
        .reduce(math.min);
    final focusMode = activeProfiles.any((p) => p.focusMode);
    final simplifiedUi = activeProfiles.any((p) => p.simplifiedUi);
    final reduceMotion = activeProfiles.any((p) => p.reduceMotion);
    final suppressInterruptions = activeProfiles.any(
      (p) => p.suppressInAppNonessentialInterruptions,
    );
    final preserveImages = activeProfiles.any(
      (p) => p.preserveOriginalImagesInPdf,
    );
    final colorDistinction = activeProfiles.any((p) => p.colorDistinctionMode);
    final oneHanded = activeProfiles.any((p) => p.oneHandedControls);
    final rulerEnabled = activeProfiles.any((p) => p.rulerEnabled);
    final rulerLines = activeProfiles.any((p) => p.rulerLines == 1) ? 1 : 3;
    final rulerDim = activeProfiles
        .map((p) => p.rulerDimAmount)
        .reduce(math.max);
    final rulerFraction = rulerLines == 1 ? 0.08 : 0.14;

    final invertPdf = !preserveImages &&
        (resolvedTheme == ReaderThemeId.dark ||
            resolvedTheme == ReaderThemeId.amberDark);
    final highContrastPdf = !preserveImages &&
        (resolvedTheme == ReaderThemeId.highContrast ||
            resolvedTheme == ReaderThemeId.pureHigh);

    return settings.copyWith(
      profileId: primary.id,
      combinedProfileIds: uniqueCombined,
      themeId: resolvedTheme,
      fontScale: fontScale,
      lineHeight: lineHeight,
      paragraphSpacing: paragraphSpacing,
      readerWidthFactor: readerWidthFactor,
      invertPdf: invertPdf,
      highContrastPdf: highContrastPdf,
      preserveOriginalImagesInPdf: preserveImages,
      pdfBrightness: 0.0,
      pdfContrast: 1.0,
      showReadingRuler: rulerEnabled,
      rulerLines: rulerLines,
      rulerDimAmount: rulerDim,
      rulerHeightFraction: rulerFraction,
      minTargetDp: minTargetDp,
      focusMode: focusMode,
      simplifiedUi: simplifiedUi,
      reduceMotion: reduceMotion,
      suppressNonessentialInterruptions: suppressInterruptions,
      colorDistinctionMode: colorDistinction,
      oneHandedControls: oneHanded,
    );
  }

  AppSettings applyTo(AppSettings settings) =>
      applyCombinationTo(settings, primaryId: id);
}
