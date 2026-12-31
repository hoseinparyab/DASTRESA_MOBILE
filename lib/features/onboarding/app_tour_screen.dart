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
    required this.titleFa,
    required this.titleEn,
    required this.bodyFa,
    required this.bodyEn,
    required this.tipsFa,
    required this.tipsEn,
    this.showLogo = false,
  });

  final IconData icon;
  final String titleFa;
  final String titleEn;
  final String bodyFa;
  final String bodyEn;
  final List<({IconData icon, String label})> tipsFa;
  final List<({IconData icon, String label})> tipsEn;
  final bool showLogo;
}

const List<_TourSlide> _kTourSlides = [
  _TourSlide(
    icon: Icons.auto_stories_rounded,
    showLogo: true,
    titleFa: 'خوش آمدید به دسترسا',
    titleEn: 'Welcome to Dastresa',
    bodyFa: 'یک کتابخوان آرام، سریع و امن برای مطالعهٔ PDF؛ بدون تبلیغ، بدون ردیابی و طراحی‌شده برای خواندن راحت در گوشی و تبلت.',
    bodyEn: 'A calm, fast, and private PDF reader built for comfortable reading on phones and tablets — no ads, no tracking.',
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
    titleFa: 'خانه؛ تمرکز روی کتاب فعلی',
    titleEn: 'Home: Focus on your current book',
    bodyFa: 'در صفحهٔ خانه فقط کتاب در حال مطالعه، پیشرفت واقعی و گزیده‌های همان کتاب نمایش داده می‌شود. پس از رسیدن به ۱۰۰٪ یا ثبت خوانده‌شده، کتاب بعدی پیشنهاد می‌شود.',
    bodyEn: 'Home keeps only your active book, real progress, and that book’s highlights. When you finish or mark it completed, your next book is suggested.',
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
    titleFa: 'کتابخانه و دسته‌بندی هوشمند',
    titleEn: 'Library & Smart Categories',
    bodyFa: 'با اجازهٔ دسترسی فایل، همهٔ PDFهای دستگاه به‌صورت خودکار و آفلاین بارگذاری می‌شوند. اگر دسترسی ندهید هم با «باز کردن PDF» می‌توانید فایل‌ها را یکی‌یکی انتخاب کنید.',
    bodyEn: 'Grant optional file access to load all PDFs on your device offline, or keep opening individual files anytime with "Open a PDF".',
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
    titleFa: 'خلاصهٔ کتاب پیش از مطالعه',
    titleEn: 'Book Overview Before Reading',
    bodyFa: 'پیش از باز شدن هر کتاب، صفحهٔ خلاصه نشان می‌دهد روی چه صفحه‌ای بوده‌اید، چقدر مطالعه کرده‌اید و چه هایلایت‌ها و یادداشت‌هایی ثبت کرده‌اید.',
    bodyEn: 'Before opening a PDF, see your cover, exact page position, total study time, and saved highlights so you never lose context.',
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
    icon: Icons.record_voice_over_rounded,
    titleFa: 'ابزارهای مطالعه داخل PDF',
    titleEn: 'Reading & Accessibility Tools',
    bodyFa: 'اندازهٔ واقعی متن را در حالت تطبیقی تغییر دهید، با نمای کاغذی و خط‌کش مطالعه تمرکز کنید، متن را صوتی بشنوید، کلمات را معنی کنید و کارت نقل‌قول بسازید.',
    bodyEn: 'Use Adaptive Reading reflow, Paper Mode, focus ruler, Persian voice reading, word meanings, and shareable quote cards directly inside the reader.',
    tipsFa: [
      (icon: Icons.text_fields_rounded, label: 'متن تطبیقی بدون برش'),
      (icon: Icons.headphones_rounded, label: 'خواندن صوتی و هایلایت'),
      (icon: Icons.share_outlined, label: 'کارت نقل‌قول برای اشتراک'),
    ],
    tipsEn: [
      (icon: Icons.text_fields_rounded, label: 'True text reflow'),
      (icon: Icons.headphones_rounded, label: 'Audio & highlighting'),
      (icon: Icons.share_outlined, label: 'Shareable quote cards'),
    ],
  ),
  _TourSlide(
    icon: Icons.verified_user_outlined,
    titleFa: 'حریم خصوصی و شروع آرام',
    titleEn: 'Privacy & Ready to Read',
    bodyFa: 'تمام کتاب‌ها، یادداشت‌ها، هایلایت‌ها و زمان مطالعه فقط روی دستگاه شما می‌مانند. هر زمان خواستید می‌توانید این تور را دوباره از منوی برنامه یا «درباره ما» ببینید.',
    bodyEn: 'All books, notes, highlights, and reading analytics stay on your device. Replay this tour anytime from the menu or About screen.',
    tipsFa: [
      (icon: Icons.lock_outline_rounded, label: 'داده‌ها فقط روی دستگاه شما'),
      (icon: Icons.replay_rounded, label: 'دسترسی همیشگی از منو'),
    ],
    tipsEn: [
      (icon: Icons.lock_outline_rounded, label: 'Local-only data'),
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
                              const SizedBox(height: 22),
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
                              const SizedBox(height: 20),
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
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (var i = 0; i < _kTourSlides.length; i++)
                          AnimatedContainer(
                            duration: reduce
                                ? Duration.zero
                                : const Duration(milliseconds: 180),
                            margin: const EdgeInsets.symmetric(horizontal: 4),
                            width: i == _index ? 22 : 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: i == _index
                                  ? colors.primary
                                  : colors.outlineVariant,
                              borderRadius: BorderRadius.circular(999),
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
