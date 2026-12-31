import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shamsi_date/shamsi_date.dart';

import '../../app/localization/app_strings.dart';
import '../../app/providers.dart';
import '../../core/models/app_settings.dart';
import '../../core/utils/hash_utils.dart';
import '../../core/utils/persian_text.dart';
import '../pdf_reader/pdf_document_launcher.dart';
import '../reading_progress/domain/entities/reading_progress.dart';
import '../search/presentation/pages/global_search_sheet.dart';
import '../study_analytics/domain/entities/study_models.dart';
import '../study_analytics/presentation/pages/monthly_story_sheet.dart';
import '../study_analytics/presentation/pages/study_history_screen.dart';
import '../study_analytics/presentation/widgets/study_dashboard_section.dart';
import 'highlights_tab.dart';

class LibraryTab extends ConsumerStatefulWidget {
  const LibraryTab({super.key, this.onOpenMenu});

  final VoidCallback? onOpenMenu;

  @override
  ConsumerState<LibraryTab> createState() => _LibraryTabState();
}

class _LibraryTabState extends ConsumerState<LibraryTab> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  bool _picking = false;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _openPdf() async {
    if (_picking) return;
    setState(() => _picking = true);
    try {
      await PdfDocumentLauncher.pickAndOpenPdf(context);
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _openDocument(String path, {int initialPage = 1}) =>
      PdfDocumentLauncher.openDocument(
        context,
        path: path,
        initialPage: initialPage,
      );

  Future<void> _removeRecentWithPolicy(
    RecentDocument doc,
    ReadingProgress? progress,
    bool fa,
  ) async {
    final choice = await showDialog<({bool remove, bool deleteHistory})>(
      context: context,
      builder: (dialogContext) {
        var deleteHistory = false;
        return StatefulBuilder(
          builder: (context, setModalState) => AlertDialog(
            title: Text(fa ? 'حذف از فهرست' : 'Remove document'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(doc.title),
                const SizedBox(height: 12),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: deleteHistory,
                  onChanged: (v) =>
                      setModalState(() => deleteHistory = v == true),
                  title: Text(
                    fa
                        ? 'حذف تاریخچه و زمان مطالعه این سند'
                        : 'Also delete study history for this document',
                  ),
                  subtitle: Text(
                    fa
                        ? 'در صورت برداشتن تیک، جمع کلی مطالعه به‌صورت ناشناس حفظ می‌شود.'
                        : 'If unchecked, aggregate study totals stay anonymized.',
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
                onPressed: () => Navigator.pop(dialogContext, (
                  remove: true,
                  deleteHistory: deleteHistory,
                )),
                style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(dialogContext).colorScheme.error,
                  foregroundColor: Theme.of(dialogContext).colorScheme.onError,
                ),
                child: Text(fa ? 'حذف' : 'Remove'),
              ),
            ],
          ),
        );
      },
    );
    if (choice == null || !choice.remove || !mounted) return;
    await ref.read(settingsControllerProvider.notifier).removeRecent(doc.path);
    final docId = progress?.documentId ?? sha256Hex(doc.path);
    if (choice.deleteHistory) {
      await ref
          .read(readingProgressRepositoryProvider)
          .deleteForDocument(docId, path: doc.path);
    }
    await ref
        .read(studyAnalyticsRepositoryProvider)
        .handleDocumentDeleted(docId, deleteHistory: choice.deleteHistory);
  }

  Future<void> _toggleCompleted(
    RecentDocument doc,
    ReadingProgress? existing,
    bool fa,
  ) async {
    final repo = ref.read(readingProgressRepositoryProvider);
    final nowUtc = DateTime.now().toUtc();
    final base =
        existing ??
        ReadingProgress(
          documentId: sha256Hex(doc.path),
          lastPath: doc.path,
          lastSourcePage: doc.lastPage > 0 ? doc.lastPage : null,
          status: ReadingStatus.inProgress,
          updatedAtUtc: nowUtc,
        );
    final wasCompleted = base.status == ReadingStatus.completed;
    final next = wasCompleted
        ? base.reopen(nowUtc)
        : base.markCompleted(nowUtc);
    await repo.save(next);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            wasCompleted
                ? (fa
                      ? 'سند دوباره به حالت در حال مطالعه برگشت.'
                      : 'Document reopened.')
                : (fa
                      ? 'سند به‌عنوان خوانده‌شده علامت‌گذاری شد.'
                      : 'Marked as completed.'),
          ),
          action: SnackBarAction(
            label: fa ? 'واگرد' : 'Undo',
            onPressed: () {
              repo.save(base);
            },
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final settings = ref.watch(settingsControllerProvider);
    final fa = settings.language == AppLanguage.fa;
    final theme = Theme.of(context);
    final progressRepo = ref.watch(readingProgressRepositoryProvider);
    final studyRepo = ref.watch(studyAnalyticsRepositoryProvider);
    ref.watch(readingProgressRevisionProvider);
    ref.watch(studyAnalyticsRevisionProvider);

    final allDocs = settings.recentDocuments;
    final q = _query.trim().toLowerCase();
    final docs = q.isEmpty
        ? allDocs
        : allDocs.where((d) => d.title.toLowerCase().contains(q)).toList();

    final nowLocal = DateTime.now();
    final studySettings = studyRepo.loadSettingsSync();
    final sessions = studyRepo.loadSessionsSync();
    final segments = studyRepo.loadSegmentsSync();
    final today = aggregateDay(
      localDay: nowLocal,
      segments: segments,
      sessions: sessions,
      fa: fa,
    );
    final jalaliNow = Jalali.fromDateTime(nowLocal);
    final completedDates = progressRepo
        .loadAllSync()
        .values
        .where(
          (p) =>
              p.status == ReadingStatus.completed && p.completedAtUtc != null,
        )
        .map((p) => p.completedAtUtc!)
        .toList(growable: false);
    final month = aggregateMonth(
      year: fa ? jalaliNow.year : nowLocal.year,
      month: fa ? jalaliNow.month : nowLocal.month,
      isSolar: fa,
      todayLocal: nowLocal,
      segments: segments,
      completedDatesUtc: completedDates,
    );

    return Scaffold(
      body: SafeArea(
        child: ListView.builder(
          padding: const EdgeInsets.fromLTRB(24, 18, 24, 32),
          itemCount: (allDocs.isEmpty || docs.isEmpty) ? 2 : docs.length + 1,
          itemBuilder: (context, index) {
            if (index == 0) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final textScale = MediaQuery.textScalerOf(context)
                          .scale(1);
                      final stackActions =
                          constraints.maxWidth < 430 || textScale > 1.25;

                      final headerRow = Row(
                        children: [
                          if (widget.onOpenMenu != null) ...[
                            IconButton.filledTonal(
                              tooltip: strings['reader_menu'],
                              onPressed: widget.onOpenMenu,
                              icon: const Icon(Icons.menu_rounded),
                            ),
                            const SizedBox(width: 10),
                          ],
                          Expanded(
                            child: Text(
                              strings['library_tab'],
                              style: theme.textTheme.headlineMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      );

                      final openButton = OutlinedButton.icon(
                        onPressed: _picking ? null : _openPdf,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: theme.colorScheme.onSurface,
                          side: BorderSide(
                            color: theme.colorScheme.primary,
                            width: 1.8,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        icon: Icon(
                          Icons.note_add_outlined,
                          color: theme.colorScheme.primary,
                        ),
                        label: Text(strings['home_open_pdf']),
                      );

                      if (stackActions) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            headerRow,
                            const SizedBox(height: 12),
                            openButton,
                          ],
                        );
                      }

                      return Row(
                        children: [
                          Expanded(child: headerRow),
                          const SizedBox(width: 12),
                          openButton,
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 16),
                  StudyDashboardSection(
                    today: today,
                    month: month,
                    settings: studySettings,
                    fa: fa,
                    onOpenHistory: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const StudyHistoryScreen(),
                      ),
                    ),
                    onOpenStory: () => showMonthlyStorySheet(
                      context: context,
                      summary: month,
                      fa: fa,
                      dailyGoalMinutes: studySettings.goal.enabled
                          ? studySettings.goal.dailyTargetMinutes
                          : null,
                    ),
                    onStartReading: allDocs.isEmpty
                        ? _openPdf
                        : () => _openDocument(
                            allDocs.first.path,
                            initialPage: allDocs.first.lastPage,
                          ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _searchController,
                    onChanged: (v) => setState(() => _query = v),
                    decoration: InputDecoration(
                      hintText: strings['home_search_hint'],
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_query.isNotEmpty)
                            IconButton(
                              tooltip: strings['home_search_clear'],
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _query = '');
                              },
                              icon: const Icon(Icons.close_rounded),
                            ),
                          IconButton(
                            tooltip: fa
                                ? 'جست‌وجو در متن و یادداشت‌ها'
                                : 'Global search',
                            onPressed: () => showGlobalSearchSheet(
                              context,
                              initialQuery: _query,
                            ),
                            icon: const Icon(Icons.manage_search_rounded),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                ],
              );
            }

            if (allDocs.isEmpty) {
              return Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: theme.dividerColor),
                ),
                child: Column(
                  children: [
                    Icon(
                      Icons.menu_book_outlined,
                      size: 44,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      strings['home_no_recent'],
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyLarge,
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: _openPdf,
                      icon: const Icon(Icons.folder_open_rounded),
                      label: Text(strings['home_open_first_pdf']),
                    ),
                  ],
                ),
              );
            }

            if (docs.isEmpty) {
              return Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  strings['home_search_empty'],
                  textAlign: TextAlign.center,
                ),
              );
            }

            final doc = docs[index - 1];
            final progress = progressRepo.findByPathSync(doc.path);
            final displayTitle = doc.title.replaceAll(
              RegExp(r'\.pdf$', caseSensitive: false),
              '',
            );
            final currentPage = progress?.safeCurrentPage ?? doc.lastPage;
            final totalPages = progress?.hasKnownPageCount == true
                ? progress!.sourcePageCount!
                : null;
            final remaining = progress?.remainingAfterCurrent;
            final pct = progress != null && progress.hasKnownPageCount
                ? progress.positionPercent.round()
                : null;
            final completed = progress?.status == ReadingStatus.completed;
            final viewed = progress?.viewedPageCount ?? 0;
            final resumePage = currentPage < 1 ? 1 : currentPage;

            String n(int v) => fa ? toPersianDigits('$v') : '$v';

            return Card(
              margin: const EdgeInsets.only(bottom: 12),
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: theme.dividerColor),
              ),
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () => _openDocument(doc.path, initialPage: resumePage),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 44,
                            height: 50,
                            decoration: BoxDecoration(
                              color: theme.colorScheme.surfaceContainerLow,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: theme.dividerColor),
                            ),
                            child: Icon(
                              completed
                                  ? Icons.check_circle_outline_rounded
                                  : Icons.menu_book_outlined,
                              color: theme.colorScheme.primary,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  displayTitle,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  totalPages != null
                                      ? (fa
                                            ? 'صفحهٔ ${n(resumePage)} از ${n(totalPages)}'
                                            : 'Page $resumePage of $totalPages')
                                      : (fa
                                            ? '${strings['home_last_read']}: ${n(resumePage)}'
                                            : '${strings['home_last_read']}: $resumePage'),
                                  style: theme.textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: completed
                                ? (fa ? 'بازگشایی مطالعه' : 'Reopen')
                                : (fa
                                      ? 'علامت‌گذاری به‌عنوان خوانده‌شده'
                                      : 'Mark completed'),
                            onPressed: () =>
                                _toggleCompleted(doc, progress, fa),
                            icon: Icon(
                              completed
                                  ? Icons.replay_rounded
                                  : Icons.task_alt_rounded,
                            ),
                          ),
                          IconButton(
                            tooltip: strings['home_remove'],
                            onPressed: () =>
                                _removeRecentWithPolicy(doc, progress, fa),
                            icon: const Icon(Icons.delete_outline_rounded),
                          ),
                        ],
                      ),
                      if (totalPages != null &&
                          remaining != null &&
                          pct != null) ...[
                        const SizedBox(height: 10),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: LinearProgressIndicator(
                            minHeight: 7,
                            value: progress!.positionFraction,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 12,
                          runSpacing: 4,
                          children: [
                            Text(
                              fa
                                  ? '${n(remaining)} صفحه باقی‌مانده'
                                  : '$remaining pages remaining',
                              style: theme.textTheme.bodySmall,
                            ),
                            Text(
                              fa
                                  ? '${n(pct)}٪ موقعیت مطالعه'
                                  : '$pct% reading position',
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (viewed > 0)
                              Text(
                                fa
                                    ? '${n(viewed)} صفحه مشاهده‌شده'
                                    : '$viewed viewed pages',
                                style: theme.textTheme.bodySmall,
                              ),
                            if (completed)
                              Text(
                                fa ? 'خوانده‌شده' : 'Completed',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.primary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          TextButton.icon(
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => HighlightsTab(
                                  initialDocumentId:
                                      progress?.documentId ??
                                      sha256Hex(doc.path),
                                  showBackButton: true,
                                ),
                              ),
                            ),
                            icon: const Icon(
                              Icons.sticky_note_2_outlined,
                              size: 18,
                            ),
                            label: Text(
                              fa ? 'یادداشت‌های این کتاب' : 'Book notes',
                            ),
                          ),
                          FilledButton.tonalIcon(
                            onPressed: () => _openDocument(
                              doc.path,
                              initialPage: resumePage,
                            ),
                            icon: const Icon(
                              Icons.play_arrow_rounded,
                              size: 18,
                            ),
                            label: Text(
                              progress == null && resumePage <= 1
                                  ? (fa ? 'شروع مطالعه' : 'Start reading')
                                  : (fa ? 'ادامهٔ مطالعه' : 'Resume reading'),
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
    );
  }
}
