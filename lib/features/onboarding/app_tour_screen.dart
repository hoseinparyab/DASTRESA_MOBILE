import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../core/models/app_settings.dart';
import '../../core/utils/persian_text.dart';
import '../../core/widgets/adaptive_content.dart';
import '../../core/widgets/dastresa_logo.dart';

class _TourSlide {
  const _TourSlide({
    required this.icon,
    required this.sectionFa,
    required this.sectionEn,
    required this.titleFa,
    required this.titleEn,
    required this.bodyFa,
    required this.bodyEn,
    required this.whereFa,
    required this.whereEn,
    required this.tipsFa,
    required this.tipsEn,
    this.showLogo = false,
  });

  final IconData icon;
  final String sectionFa;
  final String sectionEn;
  final String titleFa;
  final String titleEn;
  final String bodyFa;
  final String bodyEn;
  final String whereFa;
  final String whereEn;
  final List<({IconData icon, String label})> tipsFa;
  final List<({IconData icon, String label})> tipsEn;
  final bool showLogo;
}

const List<_TourSlide> _kTourSlides = [
  _TourSlide(
    icon: Icons.auto_stories_rounded,
    showLogo: true,
    sectionFa: 'شروع',
    sectionEn: 'Start',
    titleFa: 'خوش آمدید به دسترسا',
    titleEn: 'Welcome to Dastresa',
    bodyFa: 'یک کتابخوان آرام، سریع و امن برای مطالعهٔ PDF؛ بدون تبلیغ، بدون ردیابی و طراحی‌شده برای خواندن راحت در گوشی و تبلت.',
    bodyEn: 'A calm, fast, and private PDF reader built for comfortable reading on phones and tablets — no ads, no tracking.',
    whereFa: 'ساخت ناجینو · dastresa.ir',
    whereEn: 'Built by Najino · dastresa.ir',
    tipsFa: [
      (icon: Icons.wifi_off_rounded, label: 'کاملاً آفلاین و خصوصی'),
      (icon: Icons.accessibility_new_rounded, label: 'دسترس‌پذیر و خوانا'),
    ],
    tipsEn: [
      (icon: Icons.wifi_off_rounded, label: 'Offline & private'),
      (icon: Icons.accessibility_new_rounded, label: 'Accessible design'),
    ],
  ),
  _TourSlide(
    icon: Icons.home_rounded,
    sectionFa: 'خانه',
    sectionEn: 'Home',
    titleFa: 'خانه؛ تمرکز روی کتاب فعلی',
    titleEn: 'Home: Focus on your current book',
    bodyFa: 'در صفحهٔ خانه فقط کتاب در حال مطالعه، پیشرفت واقعی و گزیده‌های همان کتاب نمایش داده می‌شود. وقتی کتاب به ۱۰۰٪ برسد یا تیک خوانده‌شده بخورد، کتاب بعدی پیشنهاد می‌شود.',
    bodyEn: 'Home keeps only your active book, real progress, and that book’s highlights. When it reaches 100% or is marked completed, your next book is suggested.',
    whereFa: 'مسیر: تب خانه',
    whereEn: 'Location: Home tab',
    tipsFa: [
      (
        icon: Icons.track_changes_rounded,
        label: 'پیشرفت واقعی و صفحات باقی‌مانده',
      ),
      (icon: Icons.format_quote_rounded, label: 'گزیده‌های دقیق همان کتاب'),
    ],
    tipsEn: [
      (icon: Icons.track_changes_rounded, label: 'Real page progress'),
      (icon: Icons.format_quote_rounded, label: 'Exact highlight location'),
    ],
  ),
  _TourSlide(
    icon: Icons.auto_awesome_rounded,
    sectionFa: 'کتابخانه',
    sectionEn: 'Library',
    titleFa: 'کتابخانه و دسته‌بندی هوشمند',
    titleEn: 'Library & Smart Categories',
    bodyFa: 'با اجازهٔ دسترسی فایل، همهٔ PDFهای دستگاه به‌صورت خودکار و آفلاین بارگذاری می‌شوند. بدون دسترسی هم می‌توانید با «باز کردن PDF» فایل‌ها را یکی‌یکی انتخاب کنید.',
    bodyEn: 'Grant optional file access to load all PDFs on your device offline, or keep opening individual files anytime with "Open a PDF".',
    whereFa: 'مسیر: تب کتابخانه',
    whereEn: 'Location: Library tab',
    tipsFa: [
      (icon: Icons.sort_rounded, label: 'مرتب‌سازی سریع و آیکونیک'),
      (icon: Icons.category_outlined, label: 'دسته‌بندی موضوعی هوشمند'),
      (
        icon: Icons.playlist_add_rounded,
        label: 'صف خواندن، برگزیده و خوانده‌شده',
      ),
    ],
    tipsEn: [
      (icon: Icons.sort_rounded, label: 'Minimal icon sorting'),
      (icon: Icons.category_outlined, label: 'Smart topic categories'),
      (icon: Icons.playlist_add_rounded, label: 'Queue, favorites & completed'),
    ],
  ),
  _TourSlide(
    icon: Icons.menu_book_rounded,
    sectionFa: 'معرفی کتاب',
    sectionEn: 'Overview',
    titleFa: 'خلاصهٔ کتاب پیش از مطالعه',
    titleEn: 'Book Overview Before Reading',
    bodyFa: 'پیش از بازشدن هر کتاب، تصویر جلد بزرگ، شماره صفحهٔ فعلی، مدت زمان واقعی مطالعه و هایلایت‌ها و یادداشت‌های ذخیره‌شده نمایش داده می‌شوند تا هیچ‌وقت ریسمان مطالعه گم نشود.',
    bodyEn: 'Before opening a PDF, see its large cover, exact page position, total study time, and saved highlights so you never lose context.',
    whereFa: 'مسیر: لمس هر کتاب در خانه یا کتابخانه',
    whereEn: 'Location: Tap any book card',
    tipsFa: [
      (icon: Icons.schedule_rounded, label: 'ثبت زمان مطالعهٔ واقعی'),
      (icon: Icons.open_in_new_rounded, label: 'پرش مستقیم به هر هایلایت'),
    ],
    tipsEn: [
      (icon: Icons.schedule_rounded, label: 'Real study duration'),
      (icon: Icons.open_in_new_rounded, label: 'Jump straight to highlights'),
    ],
  ),
  _TourSlide(
    icon: Icons.chrome_reader_mode_rounded,
    sectionFa: 'نمایش PDF',
    sectionEn: 'Reader Views',
    titleFa: 'نمای اصلی، متن تطبیقی و مطالعه کاغذی',
    titleEn: 'Original PDF, Reflow & Paper Mode',
    bodyFa: 'در PDF ثابت بخوانید یا برای تغییر واقعی اندازهٔ فونت و بازچینی صفحات به «متن تطبیقی» بروید. «مطالعه کاغذی» نمایش تک‌صفحهٔ ثابت و ملایم دارد و «خط‌کش تمرکز»، «کنتراست بالا» و تمام‌صفحه همیشه در دسترس‌اند.',
    bodyEn: 'Read the original layout or switch to Adaptive Reflow for true text resizing. Paper Mode gives calm static pages alongside Focus Ruler, High Contrast, and Fullscreen.',
    whereFa: 'مسیر: نوار پایین و منوی سه‌نقطه در خواننده',
    whereEn: 'Location: Reader bottom bar & overflow menu',
    tipsFa: [
      (icon: Icons.text_fields_rounded, label: 'متن تطبیقی بدون برش'),
      (icon: Icons.article_outlined, label: 'مطالعه کاغذی ثابت و ملایم'),
      (icon: Icons.contrast_rounded, label: 'کنتراست بالا و خط‌کش تمرکز'),
    ],
    tipsEn: [
      (icon: Icons.text_fields_rounded, label: 'True text reflow'),
      (icon: Icons.article_outlined, label: 'Static matte Paper Mode'),
      (icon: Icons.contrast_rounded, label: 'High contrast & focus ruler'),
    ],
  ),
  _TourSlide(
    icon: Icons.bookmarks_rounded,
    sectionFa: 'گزیده‌ها و یادداشت',
    sectionEn: 'Highlights & Notes',
    titleFa: 'هایلایت، یادداشت، نشانک و OCR',
    titleEn: 'Highlights, Notes, Bookmarks & OCR',
    bodyFa: 'متن را با رنگ دلخواه هایلایت کنید، نشانک و یادداشت بگذارید، برای صفحات اسکن‌شده با OCR متن استخراج کنید و از نقل‌قول‌ها کارت تصویری برای اشتراک بسازید.',
    bodyEn: 'Highlight with multiple colors, add bookmarks and notes, run OCR on scanned pages, and turn quotes into shareable cards.',
    whereFa: 'مسیر: انتخاب متن، تب گزیده‌ها و منوی خواننده',
    whereEn: 'Location: Select text, Highlights tab & reader menu',
    tipsFa: [
      (icon: Icons.border_color_rounded, label: 'هایلایت و پرش دقیق به خط'),
      (
        icon: Icons.document_scanner_outlined,
        label: 'استخراج متن برای اسکن‌ها',
      ),
      (icon: Icons.share_outlined, label: 'کارت نقل‌قول برای اشتراک'),
    ],
    tipsEn: [
      (icon: Icons.border_color_rounded, label: 'Direct jump to exact line'),
      (icon: Icons.document_scanner_outlined, label: 'OCR for scanned pages'),
      (icon: Icons.share_outlined, label: 'Shareable quote cards'),
    ],
  ),
  _TourSlide(
    icon: Icons.search_rounded,
    sectionFa: 'جست‌وجو',
    sectionEn: 'Search',
    titleFa: 'جست‌وجوی سراسری آفلاین',
    titleEn: 'Global Offline Search',
    bodyFa: 'نام کتاب‌ها (از جمله فایل‌های روی دستگاه)، متن صفحات استخراج‌شده و تمام یادداشت‌ها و هایلایت‌ها را به‌صورت یکجا و کاملاً آفلاین جست‌وجو کنید و مستقیم به همان صفحه بپرید.',
    bodyEn: 'Search book titles (including device PDFs), extracted/OCR passages, and all notes & highlights offline, then jump straight to the matching page.',
    whereFa: 'مسیر: آیکون جست‌وجو در کتابخانه یا گزیده‌ها',
    whereEn: 'Location: Search icon in Library or Highlights',
    tipsFa: [
      (icon: Icons.menu_book_outlined, label: 'جست‌وجو در عنوان کتاب‌ها'),
      (icon: Icons.article_outlined, label: 'یافتن متن و یادداشت‌ها'),
    ],
    tipsEn: [
      (icon: Icons.menu_book_outlined, label: 'Find books & device PDFs'),
      (icon: Icons.article_outlined, label: 'Search passages & notes'),
    ],
  ),
  _TourSlide(
    icon: Icons.auto_fix_high_rounded,
    sectionFa: 'ابزارهای هوشمند',
    sectionEn: 'Smart Tools',
    titleFa: 'معنی کلمه، خلاصه و پروفایل اختصاصی کتاب',
    titleEn: 'Word Lookup, Summary & Book Profile',
    bodyFa: 'با انتخاب هر کلمه معنای آن را با Gemini ببینید، صفحه را خلاصه کنید و در «تنظیمات این کتاب» تم، اندازه متن، کنتراست، خط‌کش و زوم را فقط برای همان کتاب جدا کنید.',
    bodyEn: 'Look up word meanings with Gemini, summarize pages, and use Book Reading Profile to isolate theme, size, contrast, ruler, and zoom for a single book.',
    whereFa: 'مسیر: انتخاب کلمه و منوی سه‌نقطه در خواننده',
    whereEn: 'Location: Text selection & reader overflow menu',
    tipsFa: [
      (icon: Icons.translate_rounded, label: 'معنی درجا با کلید شخصی'),
      (icon: Icons.summarize_outlined, label: 'خلاصهٔ صفحه و ادامهٔ کتاب'),
      (icon: Icons.tune_rounded, label: 'تنظیمات جدا برای هر کتاب'),
    ],
    tipsEn: [
      (icon: Icons.translate_rounded, label: 'Inline lookup (BYO key)'),
      (icon: Icons.summarize_outlined, label: 'Page & section summary'),
      (icon: Icons.tune_rounded, label: 'Per-book isolated settings'),
    ],
  ),
  _TourSlide(
    icon: Icons.bar_chart_rounded,
    sectionFa: 'آمار و ذلّه‌بین',
    sectionEn: 'Stats & Magnifier',
    titleFa: 'آمار مطالعه، جلسه تمرکز و ذلّه‌بین',
    titleEn: 'Study Analytics, Focus & Magnifier',
    bodyFa: 'زمان مطالعه روزانه، هفتگی و ماهانه را با هدف شخصی و استوری ماهانه ببینید، جلسه تمرکز ۲۵ دقیقه‌ای اجرا کنید و از ذلّه‌بین دوربین برای خواندن متون کاغذی استفاده کنید.',
    bodyEn: 'Track daily, weekly, and monthly reading time with goals and Monthly Story cards, run 25-minute Focus Sessions, and use the camera Magnifier for printed text.',
    whereFa: 'مسیر: کارت آمار، منوی خواننده و سایدبار',
    whereEn: 'Location: Stats card, reader menu & sidebar',
    tipsFa: [
      (icon: Icons.timer_outlined, label: 'جلسه تمرکز و هدف روزانه'),
      (icon: Icons.zoom_in_rounded, label: 'ذلّه‌بین دوربین با کنتراست بالا'),
      (icon: Icons.info_outline_rounded, label: 'خواندن صوتی: در نسخه رسمی'),
    ],
    tipsEn: [
      (icon: Icons.timer_outlined, label: 'Focus timer & daily goal'),
      (icon: Icons.zoom_in_rounded, label: 'High-contrast camera magnifier'),
      (
        icon: Icons.info_outline_rounded,
        label: 'TTS: coming in official release',
      ),
    ],
  ),
  _TourSlide(
    icon: Icons.verified_user_outlined,
    sectionFa: 'تنظیمات و حریم خصوصی',
    sectionEn: 'Settings & Privacy',
    titleFa: 'پروفایل‌های دسترس‌پذیری و شروع آرام',
    titleEn: 'Accessibility Presets & Privacy',
    bodyFa: 'پروفایل‌های آمادهٔ دسترس‌پذیری را در تنظیمات انتخاب کنید، کلید API شخصی جمینای را امن روی دستگاه نگه دارید و هر زمان خواستید این تور را دوباره از منو یا «درباره ما» ببینید.',
    bodyEn: 'Pick ready accessibility presets in Settings, store personal API keys encrypted on-device, and replay this tour anytime from the menu or About screen.',
    whereFa: 'مسیر: تب تنظیمات، سایدبار و درباره ما',
    whereEn: 'Location: Settings tab, sidebar & About',
    tipsFa: [
      (icon: Icons.lock_outline_rounded, label: 'داده‌ها فقط روی دستگاه شما'),
      (icon: Icons.replay_rounded, label: 'پخش دوبارهٔ تور در هر زمان'),
    ],
    tipsEn: [
      (icon: Icons.lock_outline_rounded, label: 'Local-only encrypted data'),
      (icon: Icons.replay_rounded, label: 'Replay anytime from menu'),
    ],
  ),
];

/// Interactive, accessible, RTL-aware guided tour of Dastresa's core flows.
class AppTourScreen extends ConsumerStatefulWidget {
  const AppTourScreen({super.key, this.onFinished});

  final VoidCallback? onFinished;

  @override
  ConsumerState<AppTourScreen> createState() => _AppTourScreenState();
}

class _AppTourScreenState extends ConsumerState<AppTourScreen> {
  final PageController _pageController = PageController();
  int _index = 0;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  bool get _isFirst => _index == 0;
  bool get _isLast => _index == _kTourSlides.length - 1;

  Future<void> _complete() async {
    await ref
        .read(settingsControllerProvider.notifier)
        .patch((s) => s.copyWith(appTourCompleted: true));
    if (!mounted) return;
    if (widget.onFinished != null) {
      widget.onFinished!();
    } else {
      Navigator.of(context).pop();
    }
  }

  Future<void> _goToPage(int next) async {
    if (next < 0 || next >= _kTourSlides.length) return;
    final reduce =
        MediaQuery.disableAnimationsOf(context) ||
        ref.read(settingsControllerProvider).reduceMotion;
    if (reduce) {
      _pageController.jumpToPage(next);
    } else {
      await _pageController.animateToPage(
        next,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final settings = ref.watch(settingsControllerProvider);
    final fa = settings.language == AppLanguage.fa;
    final reduce =
        MediaQuery.disableAnimationsOf(context) || settings.reduceMotion;

    String n(int v) => fa ? toPersianDigits('$v') : '$v';

    return Scaffold(
      body: SafeArea(
        child: AdaptiveContent(
          maxWidth: 720,
          child: Column(
            children: [
              // Top bar: step counter + Skip
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: colors.surfaceContainerHighest.withValues(
                          alpha: 0.65,
                        ),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        fa
                            ? '${n(_index + 1)} از ${n(_kTourSlides.length)}'
                            : '${_index + 1} / ${_kTourSlides.length}',
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const Spacer(),
                    TextButton(
                      key: const ValueKey('app_tour_skip'),
                      onPressed: _complete,
                      child: Text(fa ? 'رد کردن' : 'Skip'),
                    ),
                  ],
                ),
              ),

              // Main interactive slides
              Expanded(
                child: PageView.builder(
                  controller: _pageController,
                  itemCount: _kTourSlides.length,
                  onPageChanged: (next) => setState(() => _index = next),
                  itemBuilder: (context, idx) {
                    final slide = _kTourSlides[idx];
                    final tips = fa ? slide.tipsFa : slide.tipsEn;
                    return Center(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 16,
                        ),
                        child: Container(
                          constraints: const BoxConstraints(maxWidth: 560),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 24,
                            vertical: 28,
                          ),
                          decoration: BoxDecoration(
                            color: colors.surfaceContainerLow,
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(color: theme.dividerColor),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (slide.showLogo)
                                const DastresaLogo(size: 88)
                              else
                                Container(
                                  width: 84,
                                  height: 84,
                                  decoration: BoxDecoration(
                                    color: colors.primaryContainer,
                                    borderRadius: BorderRadius.circular(24),
                                  ),
                                  child: Icon(
                                    slide.icon,
                                    size: 42,
                                    color: colors.primary,
                                  ),
                                ),
                              const SizedBox(height: 16),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: colors.primaryContainer.withValues(
                                    alpha: 0.7,
                                  ),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  fa ? slide.sectionFa : slide.sectionEn,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: colors.onPrimaryContainer,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 10),
                              Text(
                                fa ? slide.titleFa : slide.titleEn,
                                textAlign: TextAlign.center,
                                style: theme.textTheme.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                fa ? slide.bodyFa : slide.bodyEn,
                                textAlign: TextAlign.center,
                                style: theme.textTheme.bodyLarge?.copyWith(
                                  color: colors.onSurfaceVariant,
                                  height: 1.65,
                                ),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                fa ? slide.whereFa : slide.whereEn,
                                textAlign: TextAlign.center,
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: colors.primary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 18),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                alignment: WrapAlignment.center,
                                children: [
                                  for (final tip in tips)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 7,
                                      ),
                                      decoration: BoxDecoration(
                                        color: colors.surface,
                                        borderRadius: BorderRadius.circular(
                                          999,
                                        ),
                                        border: Border.all(
                                          color: theme.dividerColor,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            tip.icon,
                                            size: 16,
                                            color: colors.primary,
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            tip.label,
                                            style: theme.textTheme.labelMedium
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w600,
                                                ),
                                          ),
                                        ],
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),

              // Bottom progress dots + Back / Next buttons
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 4,
                      runSpacing: 4,
                      children: [
                        for (var i = 0; i < _kTourSlides.length; i++)
                          Semantics(
                            button: true,
                            selected: i == _index,
                            label: fa
                                ? 'رفتن به بخش ${n(i + 1)}: ${_kTourSlides[i].sectionFa}'
                                : 'Go to step ${i + 1}: ${_kTourSlides[i].sectionEn}',
                            child: InkWell(
                              borderRadius: BorderRadius.circular(999),
                              onTap: () => _goToPage(i),
                              child: Padding(
                                padding: const EdgeInsets.all(3),
                                child: AnimatedContainer(
                                  duration: reduce
                                      ? Duration.zero
                                      : const Duration(milliseconds: 180),
                                  width: i == _index ? 22 : 8,
                                  height: 8,
                                  decoration: BoxDecoration(
                                    color: i == _index
                                        ? colors.primary
                                        : colors.outlineVariant,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        if (!_isFirst) ...[
                          OutlinedButton.icon(
                            key: const ValueKey('app_tour_back'),
                            onPressed: () => _goToPage(_index - 1),
                            icon: const Icon(Icons.arrow_back_rounded),
                            label: Text(fa ? 'قبلی' : 'Back'),
                          ),
                          const SizedBox(width: 12),
                        ],
                        Expanded(
                          child: FilledButton.icon(
                            key: const ValueKey('app_tour_next'),
                            style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(50),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            onPressed: _isLast
                                ? _complete
                                : () => _goToPage(_index + 1),
                            icon: Icon(
                              _isLast
                                  ? Icons.check_rounded
                                  : Icons.arrow_forward_rounded,
                            ),
                            label: Text(
                              _isLast
                                  ? (fa ? 'شروع استفاده' : 'Get started')
                                  : (fa ? 'بعدی' : 'Next'),
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
