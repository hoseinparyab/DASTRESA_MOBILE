import 'package:material_ui/material_ui.dart';

import '../../../../core/utils/persian_text.dart';
import '../../domain/entities/study_models.dart';

/// Compact «آمار مطالعه» overview card embedded inside Library / Home.
class StudyDashboardSection extends StatelessWidget {
  const StudyDashboardSection({
    super.key,
    required this.today,
    required this.month,
    required this.settings,
    required this.fa,
    required this.onOpenHistory,
    required this.onOpenStory,
    this.onStartReading,
  });

  final DailyStudySummary today;
  final MonthStudySummary month;
  final StudySettings settings;
  final bool fa;
  final VoidCallback onOpenHistory;
  final VoidCallback onOpenStory;
  final VoidCallback? onStartReading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final goalPct = computeGoalPercent(today.totalMs, settings.goal);
    final hasAnyData = today.totalMs > 0 || !month.isEmpty;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: theme.dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.bar_chart_rounded,
                color: theme.colorScheme.primary,
                size: 22,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  fa ? 'آمار مطالعه' : 'Study stats',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              TextButton(
                onPressed: onOpenHistory,
                child: Text(fa ? 'گزارش کامل' : 'Full history'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (!hasAnyData) ...[
            Text(
              fa
                  ? 'هنوز زمان مطالعه‌ای ثبت نشده.'
                  : 'No reading time recorded yet.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (onStartReading != null)
                  FilledButton.tonalIcon(
                    onPressed: onStartReading,
                    icon: const Icon(Icons.menu_book_rounded, size: 18),
                    label: Text(fa ? 'شروع مطالعه' : 'Start reading'),
                  ),
                if (!settings.trackingEnabled)
                  Chip(
                    avatar: const Icon(Icons.pause_circle_outline, size: 16),
                    label: Text(
                      fa ? 'ثبت زمان غیرفعال است' : 'Tracking paused',
                    ),
                  ),
              ],
            ),
          ] else ...[
            Wrap(
              spacing: 14,
              runSpacing: 6,
              children: [
                Text(
                  fa
                      ? 'امروز: ${formatStudyDuration(today.totalMs, fa: true)}'
                      : 'Today: ${formatStudyDuration(today.totalMs, fa: false)}',
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  fa
                      ? 'تمرکز: ${formatStudyDuration(today.focusMs, fa: true)}'
                      : 'Focus: ${formatStudyDuration(today.focusMs, fa: false)}',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            if (goalPct != null) ...[
              const SizedBox(height: 8),
              Semantics(
                label: fa
                    ? 'پیشرفت هدف روزانه: ${toPersianDigits('$goalPct')} درصد'
                    : 'Daily goal progress: $goalPct percent',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          fa
                              ? 'هدف امروز: ${toPersianDigits('${settings.goal.dailyTargetMinutes}')} دقیقه'
                              : 'Goal: ${settings.goal.dailyTargetMinutes} min',
                          style: theme.textTheme.bodySmall,
                        ),
                        Text(
                          fa ? '${toPersianDigits('$goalPct')}٪' : '$goalPct%',
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        minHeight: 8,
                        value: (goalPct / 100.0).clamp(0.0, 1.0),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Text(
                    fa
                        ? '${month.monthLabel}: ${formatStudyDuration(month.totalMs, fa: true)} · ${toPersianDigits('${month.activeDays}')} روز فعال'
                        : '${month.monthLabel}: ${formatStudyDuration(month.totalMs, fa: false)} · ${month.activeDays} active days',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall,
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: onOpenStory,
                  icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                  label: Text(fa ? 'استوری ماه' : 'Story'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
