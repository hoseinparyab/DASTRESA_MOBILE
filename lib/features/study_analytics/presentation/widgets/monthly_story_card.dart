import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../../core/utils/persian_text.dart';
import '../../../../core/widgets/dastresa_logo.dart';
import '../../domain/entities/study_models.dart';

/// Fixed 9:16 (1080×1920) shareable visual recap rendered identically for
/// in-app preview (`FittedBox`) and PNG export (`pixelRatio: 1.0`).
class MonthlyStoryCard extends StatelessWidget {
  const MonthlyStoryCard({
    super.key,
    required this.summary,
    required this.fa,
    this.isDark = true,
    this.showCompletedCount = false,
    this.showGoal = false,
    this.dailyGoalMinutes,
    this.nickname = '',
  });

  static const double cardWidth = 1080;
  static const double cardHeight = 1920;

  final MonthStudySummary summary;
  final bool fa;
  final bool isDark;
  final bool showCompletedCount;
  final bool showGoal;
  final int? dailyGoalMinutes;
  final String nickname;

  @override
  Widget build(BuildContext context) {
    final bg = isDark ? const Color(0xFF0A111A) : const Color(0xFFF6F4EE);
    final surface = isDark ? const Color(0xFF121E2C) : const Color(0xFFFFFFFF);
    final text = isDark ? const Color(0xFFF4F7FA) : const Color(0xFF14202C);
    final muted = isDark ? const Color(0xFF9FB1C3) : const Color(0xFF4B5D6E);
    final accent = isDark ? const Color(0xFF38BDF8) : const Color(0xFF0369A1);
    final accentSoft = isDark
        ? const Color(0xFF1B3A4D)
        : const Color(0xFFDCEEF8);
    final border = isDark ? const Color(0xFF26384B) : const Color(0xFFCBD5E1);

    final heroDuration = formatStudyDuration(summary.totalMs, fa: fa);
    final focusDuration = formatStudyDuration(summary.focusMs, fa: fa);
    final activeDaysText = fa
        ? toPersianDigits('${summary.activeDays}')
        : '${summary.activeDays}';
    final completedText = fa
        ? toPersianDigits('${summary.completedDocsCount}')
        : '${summary.completedDocsCount}';
    final cleanNickname = nickname.trim();

    final maxDayMs = summary.dailyBars.fold<int>(
      1,
      (prev, bar) => math.max(prev, bar.totalMs),
    );

    return Directionality(
      textDirection: fa ? TextDirection.rtl : TextDirection.ltr,
      child: Container(
        width: cardWidth,
        height: cardHeight,
        color: bg,
        padding: const EdgeInsets.fromLTRB(120, 240, 120, 240),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header
            Column(
              children: [
                const DastresaLogo(size: 112),
                const SizedBox(height: 28),
                Text(
                  fa ? 'ماهِ مطالعه من' : 'My Reading Month',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'Vazirmatn',
                    fontSize: 52,
                    fontWeight: FontWeight.w800,
                    color: text,
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  summary.dateRangeLabel,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'Vazirmatn',
                    fontSize: 34,
                    fontWeight: FontWeight.w500,
                    color: muted,
                  ),
                ),
                if (cleanNickname.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text(
                    cleanNickname,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Vazirmatn',
                      fontSize: 30,
                      fontWeight: FontWeight.w600,
                      color: accent,
                    ),
                  ),
                ],
              ],
            ),

            // Hero duration
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 44, vertical: 54),
              decoration: BoxDecoration(
                color: surface,
                borderRadius: BorderRadius.circular(42),
                border: Border.all(color: border, width: 2.5),
              ),
              child: Column(
                children: [
                  Text(
                    heroDuration,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: 'Vazirmatn',
                      fontSize: summary.totalMs >= 10 * 3600000 ? 74 : 84,
                      fontWeight: FontWeight.w800,
                      color: accent,
                      height: 1.25,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    fa ? 'زمان مطالعه فعال' : 'Active reading time',
                    style: TextStyle(
                      fontFamily: 'Vazirmatn',
                      fontSize: 32,
                      fontWeight: FontWeight.w500,
                      color: muted,
                    ),
                  ),
                ],
              ),
            ),

            // Sub-metrics
            Row(
              children: [
                Expanded(
                  child: _StoryStatBox(
                    value: activeDaysText,
                    label: fa ? 'روز فعال' : 'Active days',
                    surface: surface,
                    border: border,
                    text: text,
                    muted: muted,
                  ),
                ),
                const SizedBox(width: 28),
                Expanded(
                  child: _StoryStatBox(
                    value: focusDuration,
                    label: fa ? 'زمان تمرکز' : 'Focus time',
                    surface: surface,
                    border: border,
                    text: text,
                    muted: muted,
                  ),
                ),
              ],
            ),

            if (showCompletedCount || (showGoal && (dailyGoalMinutes ?? 0) > 0))
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 24,
                runSpacing: 16,
                children: [
                  if (showCompletedCount)
                    _StoryPill(
                      text: fa
                          ? '$completedText سند تکمیل‌شده'
                          : '$completedText completed',
                      bg: accentSoft,
                      fg: text,
                    ),
                  if (showGoal && (dailyGoalMinutes ?? 0) > 0)
                    _StoryPill(
                      text: fa
                          ? 'هدف روزانه: ${toPersianDigits('$dailyGoalMinutes')} دقیقه'
                          : 'Daily goal: $dailyGoalMinutes min',
                      bg: accentSoft,
                      fg: text,
                    ),
                ],
              ),

            // Daily bars (always chronological LTR left→right)
            Container(
              padding: const EdgeInsets.fromLTRB(34, 34, 34, 28),
              decoration: BoxDecoration(
                color: surface,
                borderRadius: BorderRadius.circular(36),
                border: Border.all(color: border, width: 2),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: SizedBox(
                      height: 220,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          for (final bar in summary.dailyBars)
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 2.5,
                                ),
                                child: Container(
                                  height: bar.totalMs <= 0
                                      ? 10
                                      : math.max(
                                          18.0,
                                          210.0 * (bar.totalMs / maxDayMs),
                                        ),
                                  decoration: BoxDecoration(
                                    color: bar.totalMs <= 0
                                        ? accentSoft
                                        : accent,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          fa
                              ? 'نمودار روزهای ${summary.monthLabel}'
                              : 'Daily chart · ${summary.monthLabel}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'Vazirmatn',
                            fontSize: 24,
                            color: muted,
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Text(
                        fa
                            ? 'روز ۱ ← ${toPersianDigits('${summary.daysInMonth}')}'
                            : 'Day 1 → ${summary.daysInMonth}',
                        maxLines: 1,
                        style: TextStyle(
                          fontFamily: 'Vazirmatn',
                          fontSize: 22,
                          color: muted,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // Footer
            Column(
              children: [
                Text(
                  'DASTRESA',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'Vazirmatn',
                    fontSize: 30,
                    letterSpacing: 6,
                    fontWeight: FontWeight.w700,
                    color: muted,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  fa ? 'dastresa.ir' : 'dastresa.ir',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'Vazirmatn',
                    fontSize: 24,
                    color: muted,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _StoryStatBox extends StatelessWidget {
  const _StoryStatBox({
    required this.value,
    required this.label,
    required this.surface,
    required this.border,
    required this.text,
    required this.muted,
  });

  final String value;
  final String label;
  final Color surface;
  final Color border;
  final Color text;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 34),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(32),
        border: Border.all(color: border, width: 2),
      ),
      child: Column(
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              maxLines: 1,
              style: TextStyle(
                fontFamily: 'Vazirmatn',
                fontSize: 44,
                fontWeight: FontWeight.w800,
                color: text,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'Vazirmatn',
              fontSize: 28,
              color: muted,
            ),
          ),
        ],
      ),
    );
  }
}

class _StoryPill extends StatelessWidget {
  const _StoryPill({required this.text, required this.bg, required this.fg});

  final String text;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 16),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontFamily: 'Vazirmatn',
          fontSize: 28,
          fontWeight: FontWeight.w600,
          color: fg,
        ),
      ),
    );
  }
}
