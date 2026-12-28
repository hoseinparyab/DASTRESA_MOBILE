import '../models/app_settings.dart';

class AccessibilityProfile {
  const AccessibilityProfile({
    required this.id,
    required this.labelFa,
    required this.labelEn,
    required this.descriptionFa,
    required this.descriptionEn,
    required this.themeId,
    required this.fontScale,
    required this.lineHeight,
    required this.paragraphSpacing,
    required this.invertPdf,
    required this.highContrastPdf,
    required this.showReadingRuler,
  });

  final String id;
  final String labelFa;
  final String labelEn;
  final String descriptionFa;
  final String descriptionEn;
  final ReaderThemeId themeId;
  final double fontScale;
  final double lineHeight;
  final double paragraphSpacing;
  final bool invertPdf;
  final bool highContrastPdf;
  final bool showReadingRuler;

  String label(bool fa) => fa ? labelFa : labelEn;
  String description(bool fa) => fa ? descriptionFa : descriptionEn;

  static const List<AccessibilityProfile> all = [
    AccessibilityProfile(
      id: 'elderly',
      labelFa: 'سالمند',
      labelEn: 'Elderly',
      descriptionFa: 'متن بزرگ، دکمه‌های بزرگ و تم گرم و آرام',
      descriptionEn: 'Larger text, large controls, warm calm theme',
      themeId: ReaderThemeId.sepia,
      fontScale: 1.75,
      lineHeight: 2.1,
      paragraphSpacing: 24,
      invertPdf: false,
      highContrastPdf: false,
      showReadingRuler: false,
    ),
    AccessibilityProfile(
      id: 'lowVision',
      labelFa: 'کم‌بینا',
      labelEn: 'Low Vision',
      descriptionFa: 'کنتراست بالا، متن خیلی بزرگ و خط‌کش مطالعه',
      descriptionEn: 'High contrast, very large text, reading ruler',
      themeId: ReaderThemeId.highContrast,
      fontScale: 2.2,
      lineHeight: 2.2,
      paragraphSpacing: 28,
      invertPdf: false,
      highContrastPdf: true,
      showReadingRuler: true,
    ),
    AccessibilityProfile(
      id: 'focus',
      labelFa: 'مطالعه متمرکز',
      labelEn: 'Focus Reader',
      descriptionFa: 'متن روان و متعادل برای مطالعه طولانی',
      descriptionEn: 'Balanced reflow typography for long sessions',
      themeId: ReaderThemeId.dark,
      fontScale: 1.35,
      lineHeight: 1.9,
      paragraphSpacing: 18,
      invertPdf: false,
      highContrastPdf: false,
      showReadingRuler: false,
    ),
    AccessibilityProfile(
      id: 'custom',
      labelFa: 'سفارشی',
      labelEn: 'Custom',
      descriptionFa: 'تنظیمات دلخواه خودتان را نگه می‌دارد',
      descriptionEn: 'Keeps your own tuned settings',
      themeId: ReaderThemeId.sepia,
      fontScale: 1.35,
      lineHeight: 1.9,
      paragraphSpacing: 18,
      invertPdf: false,
      highContrastPdf: false,
      showReadingRuler: false,
    ),
  ];

  static AccessibilityProfile byId(String id) =>
      all.firstWhere((p) => p.id == id, orElse: () => all.last);

  AppSettings applyTo(AppSettings settings) {
    if (id == 'custom') return settings.copyWith(profileId: id);
    return settings.copyWith(
      profileId: id,
      themeId: themeId,
      fontScale: fontScale,
      lineHeight: lineHeight,
      paragraphSpacing: paragraphSpacing,
      invertPdf: invertPdf,
      highContrastPdf: highContrastPdf,
      pdfBrightness: 0.0,
      pdfContrast: 1.0,
      showReadingRuler: showReadingRuler,
    );
  }
}
