import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shamsi_date/shamsi_date.dart';

import '../../../../app/providers.dart';
import '../../../../core/models/app_settings.dart';
import '../../../../core/utils/persian_text.dart';
import '../../../reading_progress/domain/entities/reading_progress.dart';
import '../../domain/entities/study_models.dart';
import 'monthly_story_sheet.dart';

/// Full offline study analytics screen: Today, Week (7 days), Month (with
/// previous/next navigation), daily goal editor, privacy/tracking controls,
/// history reset, and Monthly Story preview launch.
class StudyHistoryScreen extends ConsumerStatefulWidget {
  const StudyHistoryScreen({super.key});

  @override
  ConsumerState<StudyHistoryScreen> createState() => _StudyHistoryScreenState();
}

class _StudyHistoryScreenState extends ConsumerState<StudyHistoryScreen> {
  late int _selectedYear;
  late int _selectedMonth;
  late bool _isSolar;
  bool _initialized = false;

  void _ensureMonthInitialized(bool fa) {
    if (_initialized && _isSolar == fa) return;
    _isSolar = fa;
    final now = DateTime.now();
    if (fa) {
      final j = Jalali.fromDateTime(now);
      _selectedYear = j.year;
      _selectedMonth = j.month;
    } else {
      _selectedYear = now.year;
      _selectedMonth = now.month;
    }
    _initialized = true;
  }

  void _stepMonth(int delta) {
    setState(() {
      var m = _selectedMonth + delta;
      var y = _selectedYear;
      while (m > 12) {
        m -= 12;
        y++;
      }
      while (m < 1) {
        m += 12;
        y--;
      }
      _selectedYear = y;
      _selectedMonth = m;
    });
  }

  Future<void> _editGoal(StudySettings current, bool fa) async {
    final controller = TextEditingController(
      text: '${current.goal.dailyTargetMinutes}',
    );
    var enabled = current.goal.enabled;
    final updated = await showDialog<StudyGoal>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setModalState) => AlertDialog(
          title: Text(fa ? 'هدف مطالعه روزانه' : 'Daily reading goal'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(fa ? 'فعال‌سازی هدف' : 'Enable goal'),
                value: enabled,
                onChanged: (v) => setModalState(() => enabled = v),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: controller,
                enabled: enabled,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: fa ? 'دقیقه در روز' : 'Minutes per day',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(fa ? 'انصراف' : 'Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final normalized = controller.text
                    .trim()
                    .replaceAllMapped(
                      RegExp(r'[\u06F0-\u06F9]'),
                      (m) => '${m.group(0)!.codeUnitAt(0) - 0x06F0}',
                    )
                    .replaceAllMapped(
                      RegExp(r'[\u0660-\u0669]'),
                      (m) => '${m.group(0)!.codeUnitAt(0) - 0x0660}',
                    );
                final parsed = int.tryParse(normalized) ?? 30;
                Navigator.pop(
                  dialogContext,
                  StudyGoal(
                    dailyTargetMinutes: parsed.clamp(0, 720),
                    enabled: enabled,
                    updatedAtUtc: DateTime.now().toUtc(),
                  ),
                );
              },
              child: Text(fa ? 'ذخیره' : 'Save'),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    if (updated == null) return;
    await ref
        .read(studyAnalyticsRepositoryProvider)
        .saveSettings(current.copyWith(goal: updated));
  }

  Future<void> _confirmClearHistory(bool fa) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(fa ? 'پاکسازی تاریخچه مطالعه' : 'Clear study history'),
        content: Text(
          fa
              ? 'فقط زمان‌ها و جلسه‌های مطالعه پاک می‌شوند؛ فایل‌های PDF، هایلایت‌ها و یادداشت‌ها دست‌نخورده باقی می‌مانند.'
              : 'Only study times and sessions will be cleared. PDFs, highlights, and notes stay intact.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(fa ? 'انصراف' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            child: Text(fa ? 'پاکسازی' : 'Clear'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await ref.read(studyAnalyticsRepositoryProvider).clearAllHistory();
    }
  }

  @override
  Widget build(BuildContext context) {
    final fa = ref.watch(settingsControllerProvider).language == AppLanguage.fa;
    _ensureMonthInitialized(fa);
    final repo = ref.watch(studyAnalyticsRepositoryProvider);
    final progressRepo = ref.watch(readingProgressRepositoryProvider);
    ref.watch(studyAnalyticsRevisionProvider);
    ref.watch(readingProgressRevisionProvider);

    final settings = repo.loadSettingsSync();
    final sessions = repo.loadSessionsSync();
    final segments = repo.loadSegmentsSync();
    final completedDates = progressRepo
        .loadAllSync()
        .values
        .where(
          (p) =>
              p.status == ReadingStatus.completed && p.completedAtUtc != null,
        )
        .map((p) => p.completedAtUtc!)
        .toList(growable: false);

    final nowLocal = DateTime.now();
    final today = aggregateDay(
      localDay: nowLocal,
      segments: segments,
      sessions: sessions,
      fa: fa,
    );
    final week = aggregateWeek(
      todayLocal: nowLocal,
      segments: segments,
      sessions: sessions,
      fa: fa,
    );
    final weekTotalMs = week.fold<int>(0, (sum, d) => sum + d.totalMs);
    final weekFocusMs = week.fold<int>(0, (sum, d) => sum + d.focusMs);
    final weekActiveDays = week.where((d) => d.totalMs > 0).length;
    final month = aggregateMonth(
      year: _selectedYear,
      month: _selectedMonth,
      isSolar: _isSolar,
      todayLocal: nowLocal,
      segments: segments,
      completedDatesUtc: completedDates,
    );
    final goalPct = computeGoalPercent(today.totalMs, settings.goal);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(fa ? 'آمار و تاریخچه مطالعه' : 'Study Analytics'),
        actions: [
          IconButton(
            tooltip: fa ? 'ساخت استوری ماهانه' : 'Monthly story',
            onPressed: () => showMonthlyStorySheet(
              context: context,
              summary: month,
              fa: fa,
              dailyGoalMinutes: settings.goal.enabled
                  ? settings.goal.dailyTargetMinutes
                  : null,
            ),
            icon: const Icon(Icons.auto_awesome_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 32),
          children: [
            // Today
            _SectionCard(
              title: fa ? 'مطالعه امروز' : 'Today',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    today.totalMs > 0
                        ? formatStudyDuration(today.totalMs, fa: fa)
                        : (fa
                              ? 'هنوز زمان مطالعه‌ای ثبت نشده'
                              : 'No reading time recorded yet'),
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    fa
                        ? 'تمرکز: ${formatStudyDuration(today.focusMs, fa: true)} · جلسه‌ها: ${toPersianDigits('${today.sessionCount}')}'
                        : 'Focus: ${formatStudyDuration(today.focusMs, fa: false)} · Sessions: ${today.sessionCount}',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (goalPct != null) ...[
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          fa
                              ? 'هدف روزانه: ${toPersianDigits('${settings.goal.dailyTargetMinutes}')} دقیقه'
                              : 'Daily goal: ${settings.goal.dailyTargetMinutes} min',
                        ),
                        Text(
                          fa ? '${toPersianDigits('$goalPct')}٪' : '$goalPct%',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        minHeight: 10,
                        value: (goalPct / 100.0).clamp(0.0, 1.0),
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      onPressed: () => _editGoal(settings, fa),
                      icon: const Icon(Icons.flag_outlined, size: 18),
                      label: Text(fa ? 'تنظیم هدف روزانه' : 'Set daily goal'),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Week
            _SectionCard(
              title: fa ? 'هفت روز گذشته' : 'Last 7 days',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    fa
                        ? 'مجموع: ${formatStudyDuration(weekTotalMs, fa: true)} · تمرکز: ${formatStudyDuration(weekFocusMs, fa: true)} · ${toPersianDigits('$weekActiveDays')} روز فعال'
                        : 'Total: ${formatStudyDuration(weekTotalMs, fa: false)} · Focus: ${formatStudyDuration(weekFocusMs, fa: false)} · $weekActiveDays active days',
                    style: theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 14),
                  _BarChartRow(bars: week, fa: fa),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Month
            _SectionCard(
              title: fa ? 'گزارش ماهانه' : 'Monthly summary',
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: fa ? 'ماه قبل' : 'Previous month',
                    onPressed: () => _stepMonth(-1),
                    icon: const Icon(Icons.chevron_left_rounded),
                  ),
                  IconButton(
                    tooltip: fa ? 'ماه بعد' : 'Next month',
                    onPressed: () => _stepMonth(1),
                    icon: const Icon(Icons.chevron_right_rounded),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    month.dateRangeLabel,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    month.isEmpty
                        ? (fa
                              ? 'داده‌ای برای این ماه ثبت نشده'
                              : 'No data recorded for this month')
                        : formatStudyDuration(month.totalMs, fa: fa),
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 14,
                    runSpacing: 6,
                    children: [
                      Text(
                        fa
                            ? 'تمرکز: ${formatStudyDuration(month.focusMs, fa: true)}'
                            : 'Focus: ${formatStudyDuration(month.focusMs, fa: false)}',
                      ),
                      Text(
                        fa
                            ? 'روزهای فعال: ${toPersianDigits('${month.activeDays}')}'
                            : 'Active days: ${month.activeDays}',
                      ),
                      Text(
                        fa
                            ? 'میانگین در بازه نمایش‌داده‌شده: ${formatStudyDuration(month.averagePerDayMs, fa: true)}'
                            : 'Avg/day in range: ${formatStudyDuration(month.averagePerDayMs, fa: false)}',
                      ),
                      Text(
                        fa
                            ? 'اسناد تکمیل‌شده: ${toPersianDigits('${month.completedDocsCount}')}'
                            : 'Completed: ${month.completedDocsCount}',
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  _BarChartRow(bars: month.dailyBars, fa: fa, compact: true),
                  const SizedBox(height: 12),
                  FilledButton.tonalIcon(
                    onPressed: () => showMonthlyStorySheet(
                      context: context,
                      summary: month,
                      fa: fa,
                      dailyGoalMinutes: settings.goal.enabled
                          ? settings.goal.dailyTargetMinutes
                          : null,
                    ),
                    icon: const Icon(Icons.auto_awesome_rounded),
                    label: Text(
                      fa ? 'ساخت استوری این ماه' : 'Create monthly story',
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Disclaimer + Privacy controls
            _SectionCard(
              title: fa ? 'تنظیمات ثبت و حریم خصوصی' : 'Tracking & privacy',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    fa
                        ? 'زمان مطالعه صرفاً برآوردی از مدت باز بودن خواننده در پیش‌زمینه است و نشانه دقت یا درک مطلب نیست. همه داده‌ها فقط روی دستگاه شما نگهداری می‌شوند.'
                        : 'Study time is an estimate of eligible foreground reading time, not a measure of attention or comprehension. All data stays locally on your device.',
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(fa ? 'ثبت زمان مطالعه' : 'Track reading time'),
                    value: settings.trackingEnabled,
                    onChanged: (enabled) async {
                      await repo.saveSettings(
                        settings.copyWith(trackingEnabled: enabled),
                      );
                      await ref
                          .read(studyTrackerProvider)
                          .onTrackingEnabledChanged(enabled);
                    },
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      fa
                          ? 'یادآوری ملایم پس از عدم تعامل'
                          : 'Gentle inactivity check',
                    ),
                    subtitle: Text(
                      fa
                          ? 'هر ${toPersianDigits('${settings.inactivityMinutes}')} دقیقه بدون لمس، با دکمه ادامه/توقف'
                          : 'Every ${settings.inactivityMinutes} min without interaction',
                    ),
                    value: settings.inactivityCheckEnabled,
                    onChanged: (enabled) => repo.saveSettings(
                      settings.copyWith(inactivityCheckEnabled: enabled),
                    ),
                  ),
                  if (settings.inactivityCheckEnabled)
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final mins in const [5, 10])
                          ChoiceChip(
                            label: Text(
                              fa
                                  ? '${toPersianDigits('$mins')} دقیقه'
                                  : '$mins min',
                            ),
                            selected: settings.inactivityMinutes == mins,
                            onSelected: (_) => repo.saveSettings(
                              settings.copyWith(inactivityMinutes: mins),
                            ),
                          ),
                      ],
                    ),
                  const SizedBox(height: 10),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: OutlinedButton.icon(
                      onPressed: () => _confirmClearHistory(fa),
                      icon: const Icon(Icons.delete_outline_rounded),
                      label: Text(
                        fa ? 'پاکسازی تاریخچه مطالعه' : 'Clear study history',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.title, required this.child, this.trailing});

  final String title;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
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
              Expanded(
                child: Text(
                  title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }
}

class _BarChartRow extends StatelessWidget {
  const _BarChartRow({
    required this.bars,
    required this.fa,
    this.compact = false,
  });

  final List<DailyStudySummary> bars;
  final bool fa;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final maxMs = bars.fold<int>(1, (m, b) => math.max(m, b.totalMs));
    final height = compact ? 84.0 : 108.0;

    return Directionality(
      textDirection: TextDirection.ltr,
      child: SizedBox(
        height: height + (compact ? 6 : 24),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (final bar in bars)
              Expanded(
                child: Semantics(
                  label: fa
                      ? '${bar.localDate}: ${formatStudyDuration(bar.totalMs, fa: true)}'
                      : '${bar.localDate}: ${formatStudyDuration(bar.totalMs, fa: false)}',
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: compact ? 1.0 : 3.0,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Container(
                          height: bar.totalMs <= 0
                              ? (bar.hasRecordedData ? 6.0 : 3.0)
                              : math.max(
                                  10.0,
                                  (height - 8) * (bar.totalMs / maxMs),
                                ),
                          decoration: BoxDecoration(
                            color: bar.totalMs <= 0
                                ? theme.dividerColor.withValues(alpha: 0.45)
                                : theme.colorScheme.primary,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                        if (!compact) ...[
                          const SizedBox(height: 4),
                          Text(bar.label, style: theme.textTheme.labelSmall),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
