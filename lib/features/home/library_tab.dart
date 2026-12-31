import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shamsi_date/shamsi_date.dart';

import '../../app/localization/app_strings.dart';
import '../../app/providers.dart';
import '../../core/models/app_settings.dart';
import '../../core/utils/hash_utils.dart';
import '../../core/utils/persian_text.dart';
import '../device_library/device_pdf_service.dart';
import '../pdf_reader/pdf_cover_thumbnail.dart';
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

enum _LibraryShelf { all, device, queue, completed, favorites }

class _LibraryTabState extends ConsumerState<LibraryTab> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  _LibraryShelf _shelf = _LibraryShelf.all;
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
    await PdfCoverCache.deleteForPath(doc.path);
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

  Future<void> _toggleFavorite(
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
    final next = base.toggleFavorite(nowUtc);
    await repo.save(next);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            next.isFavorite
                ? (fa ? 'به علاقه‌مندی‌ها اضافه شد.' : 'Added to favorites.')
                : (fa ? 'از علاقه‌مندی‌ها حذف شد.' : 'Removed from favorites.'),
          ),
        ),
      );
  }

  Future<void> _toggleQueue(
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
    final next = base.toggleReadingQueue(nowUtc);
    await repo.save(next);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            next.inReadingQueue
                ? (fa ? 'به صف خواندن اضافه شد.' : 'Added to reading queue.')
                : (fa
                      ? 'از صف خواندن برداشته شد.'
                      : 'Removed from reading queue.'),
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
    final deviceState = ref.watch(deviceLibraryControllerProvider);
    ref.watch(readingProgressRevisionProvider);
    ref.watch(studyAnalyticsRevisionProvider);

    final recentDocs = settings.recentDocuments;
    final recentPaths = <String>{for (final d in recentDocs) d.path};
    final deviceFilesByPath = <String, DevicePdfEntry>{
      for (final f in deviceState.files) f.path: f,
    };
    final deviceAsDocs = <RecentDocument>[
      for (final f in deviceState.files)
        RecentDocument(
          path: f.path,
          title: f.title,
          lastPage: 1,
          lastOpenedAt: DateTime.fromMillisecondsSinceEpoch(f.modifiedMs),
        ),
    ];
    final combinedAllDocs = <RecentDocument>[
      ...recentDocs,
      for (final d in deviceAsDocs)
        if (!recentPaths.contains(d.path)) d,
    ];
    final allDocs = combinedAllDocs;
    final progressByPath = <String, ReadingProgress?>{
      for (final d in allDocs) d.path: progressRepo.findByPathSync(d.path),
    };
    final queueCount = allDocs
        .where((d) => progressByPath[d.path]?.inReadingQueue == true)
        .length;
    final completedCount = allDocs
        .where((d) => progressByPath[d.path]?.status == ReadingStatus.completed)
        .length;
    final favoriteCount = allDocs
        .where((d) => progressByPath[d.path]?.isFavorite == true)
        .length;

    final q = _query.trim().toLowerCase();
    final activeShelf =
        (_shelf == _LibraryShelf.device && !deviceState.hasPermission)
        ? _LibraryShelf.all
        : _shelf;
    final sourceForShelf = activeShelf == _LibraryShelf.device
        ? deviceAsDocs
        : allDocs;
    final docs = sourceForShelf.where((d) {
      final folder = deviceFilesByPath[d.path]?.folder.toLowerCase() ?? '';
      if (q.isNotEmpty &&
          !d.title.toLowerCase().contains(q) &&
          !folder.contains(q)) {
        return false;
      }
      final p = progressByPath[d.path];
      return switch (activeShelf) {
        _LibraryShelf.all => true,
        _LibraryShelf.device => true,
        _LibraryShelf.queue => p?.inReadingQueue == true,
        _LibraryShelf.completed => p?.status == ReadingStatus.completed,
        _LibraryShelf.favorites => p?.isFavorite == true,
      };
    }).toList();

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
                          if (deviceState.hasPermission)
                            IconButton(
                              tooltip: fa
                                  ? 'بازخوانی PDFهای دستگاه'
                                  : 'Rescan device PDFs',
                              onPressed: deviceState.scanning
                                  ? null
                                  : () => ref
                                        .read(
                                          deviceLibraryControllerProvider
                                              .notifier,
                                        )
                                        .refreshStatusAndScan(forceScan: true),
                              icon: deviceState.scanning
                                  ? const SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.refresh_rounded),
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
                  const SizedBox(height: 14),
                  if (deviceState.supported &&
                      deviceState.checked &&
                      !deviceState.hasPermission) ...[
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: theme.colorScheme.primary.withValues(
                            alpha: 0.35,
                          ),
                        ),
                      ),
                      child: Wrap(
                        spacing: 12,
                        runSpacing: 10,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 460),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.folder_copy_outlined,
                                  color: theme.colorScheme.primary,
                                ),
                                const SizedBox(width: 10),
                                Flexible(
                                  child: Text(
                                    fa
                                        ? 'برای نمایش خودکار همهٔ PDFهای دستگاه، دسترسی فایل را فعال کنید؛ یا با «باز کردن PDF» فایل‌ها را یکی‌یکی انتخاب کنید.'
                                        : 'Allow file access to list all device PDFs automatically, or keep opening PDFs one by one.',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      height: 1.5,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          FilledButton.tonalIcon(
                            key: const ValueKey('library_grant_storage_access'),
                            onPressed: () => ref
                                .read(deviceLibraryControllerProvider.notifier)
                                .requestPermissionAndScan(),
                            icon: const Icon(
                              Icons.folder_open_rounded,
                              size: 18,
                            ),
                            label: Text(
                              fa ? 'فعال‌سازی دسترسی' : 'Allow access',
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final entry in [
                          (
                            _LibraryShelf.all,
                            fa
                                ? 'تمام کتاب‌ها (${toPersianDigits('${allDocs.length}')})'
                                : 'All (${allDocs.length})',
                            Icons.library_books_outlined,
                          ),
                          if (deviceState.hasPermission)
                            (
                              _LibraryShelf.device,
                              fa
                                  ? 'روی دستگاه (${toPersianDigits('${deviceState.files.length}')})'
                                  : 'On device (${deviceState.files.length})',
                              Icons.folder_outlined,
                            ),
                          (
                            _LibraryShelf.queue,
                            fa
                                ? 'در صف خواندن (${toPersianDigits('$queueCount')})'
                                : 'Queue ($queueCount)',
                            Icons.playlist_play_rounded,
                          ),
                          (
                            _LibraryShelf.completed,
                            fa
                                ? 'خوانده‌شده (${toPersianDigits('$completedCount')})'
                                : 'Completed ($completedCount)',
                            Icons.task_alt_rounded,
                          ),
                          (
                            _LibraryShelf.favorites,
                            fa
                                ? 'مورد علاقه (${toPersianDigits('$favoriteCount')})'
                                : 'Favorites ($favoriteCount)',
                            Icons.star_outline_rounded,
                          ),
                        ])
                          Padding(
                            padding: const EdgeInsetsDirectional.only(end: 8),
                            child: ChoiceChip(
                              key: ValueKey('library_shelf_${entry.$1.name}'),
                              avatar: Icon(entry.$3, size: 18),
                              label: Text(entry.$2),
                              selected: activeShelf == entry.$1,
                              onSelected: (_) =>
                                  setState(() => _shelf = entry.$1),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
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
              final emptyMessage = q.isNotEmpty
                  ? strings['home_search_empty']
                  : switch (activeShelf) {
                      _LibraryShelf.device =>
                        deviceState.scanning
                            ? (fa
                                  ? 'در حال جست‌وجوی PDFهای دستگاه…'
                                  : 'Scanning device PDFs…')
                            : (fa
                                  ? 'فایل PDF جدیدی روی دستگاه پیدا نشد.'
                                  : 'No PDF files found on device.'),
                      _LibraryShelf.queue =>
                        fa
                            ? 'کتابی در صف خواندن نیست؛ با آیکون صف روی هر کتاب آن را اضافه کنید.'
                            : 'No books in your reading queue yet.',
                      _LibraryShelf.completed =>
                        fa
                            ? 'هنوز کتابی به‌عنوان خوانده‌شده علامت‌گذاری نشده است.'
                            : 'No completed books yet.',
                      _LibraryShelf.favorites =>
                        fa
                            ? 'هنوز کتابی به علاقه‌مندی‌ها اضافه نشده است.'
                            : 'No favorite books yet.',
                      _LibraryShelf.all => strings['home_no_recent'],
                    };
              return Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  emptyMessage,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyLarge?.copyWith(height: 1.6),
                ),
              );
            }

            final doc = docs[index - 1];
            final isRecent = recentPaths.contains(doc.path);
            final deviceMeta = deviceFilesByPath[doc.path];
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
            final isFavorite = progress?.isFavorite == true;
            final inQueue = progress?.inReadingQueue == true;
            final viewed = progress?.viewedPageCount ?? 0;
            final resumePage = currentPage < 1 ? 1 : currentPage;
            final docId = progress?.documentId ?? sha256Hex(doc.path);

            String n(int v) => fa ? toPersianDigits('$v') : '$v';
            String formatBytes(int bytes) {
              if (bytes <= 0) return '';
              final kb = bytes / 1024;
              if (kb < 1024) {
                return fa
                    ? '${toPersianDigits(kb.round().toString())} کیلوبایت'
                    : '${kb.round()} KB';
              }
              final mb = (kb / 1024).toStringAsFixed(1);
              return fa ? '${toPersianDigits(mb)} مگابایت' : '$mb MB';
            }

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
                          PdfCoverThumbnail(
                            path: doc.path,
                            width: 56,
                            height: 76,
                            borderRadius: 10,
                            completed: completed,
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
                                      : (!isRecent && deviceMeta != null)
                                      ? [
                                          if (deviceMeta.folder.isNotEmpty)
                                            deviceMeta.folder,
                                          if (deviceMeta.sizeBytes > 0)
                                            formatBytes(deviceMeta.sizeBytes),
                                          fa ? 'روی دستگاه' : 'On device',
                                        ].join(' • ')
                                      : (fa
                                            ? '${strings['home_last_read']}: ${n(resumePage)}'
                                            : '${strings['home_last_read']}: $resumePage'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          PopupMenuButton<String>(
                            tooltip: strings['reader_menu'],
                            onSelected: (action) {
                              if (action == 'queue') {
                                _toggleQueue(doc, progress, fa);
                              } else if (action == 'completed') {
                                _toggleCompleted(doc, progress, fa);
                              } else if (action == 'delete') {
                                _removeRecentWithPolicy(doc, progress, fa);
                              }
                            },
                            itemBuilder: (_) => [
                              if (!completed)
                                PopupMenuItem(
                                  value: 'queue',
                                  child: ListTile(
                                    leading: Icon(
                                      inQueue
                                          ? Icons.playlist_add_check_rounded
                                          : Icons.playlist_add_rounded,
                                    ),
                                    title: Text(
                                      inQueue
                                          ? (fa
                                                ? 'حذف از صف خواندن'
                                                : 'Remove from queue')
                                          : (fa
                                                ? 'افزودن به صف خواندن'
                                                : 'Add to queue'),
                                    ),
                                  ),
                                ),
                              PopupMenuItem(
                                value: 'completed',
                                child: ListTile(
                                  leading: Icon(
                                    completed
                                        ? Icons.replay_rounded
                                        : Icons.task_alt_rounded,
                                  ),
                                  title: Text(
                                    completed
                                        ? (fa ? 'بازگشایی مطالعه' : 'Reopen')
                                        : (fa
                                              ? 'علامت‌گذاری به‌عنوان خوانده‌شده'
                                              : 'Mark completed'),
                                  ),
                                ),
                              ),
                              if (isRecent)
                                PopupMenuItem(
                                  value: 'delete',
                                  child: ListTile(
                                    leading: const Icon(
                                      Icons.delete_outline_rounded,
                                    ),
                                    title: Text(strings['home_remove']),
                                  ),
                                ),
                            ],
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
                        runSpacing: 8,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (!completed)
                                _ShelfToggleIconButton(
                                  key: ValueKey('library_queue_toggle_$docId'),
                                  selected: inQueue,
                                  tooltip: inQueue
                                      ? (fa
                                            ? 'حذف از صف خواندن'
                                            : 'Remove from reading queue')
                                      : (fa
                                            ? 'افزودن به صف خواندن'
                                            : 'Add to reading queue'),
                                  icon: Icons.playlist_add_rounded,
                                  selectedIcon:
                                      Icons.playlist_add_check_rounded,
                                  onPressed: () =>
                                      _toggleQueue(doc, progress, fa),
                                ),
                              if (!completed) const SizedBox(width: 6),
                              _ShelfToggleIconButton(
                                key: ValueKey(
                                  'library_completed_toggle_$docId',
                                ),
                                selected: completed,
                                tooltip: completed
                                    ? (fa ? 'بازگشایی مطالعه' : 'Reopen')
                                    : (fa
                                          ? 'علامت‌گذاری به‌عنوان خوانده‌شده'
                                          : 'Mark completed'),
                                icon: Icons.task_alt_rounded,
                                selectedIcon: Icons.check_circle_rounded,
                                onPressed: () =>
                                    _toggleCompleted(doc, progress, fa),
                              ),
                              const SizedBox(width: 6),
                              _ShelfToggleIconButton(
                                key: ValueKey('library_favorite_toggle_$docId'),
                                selected: isFavorite,
                                selectedColor: const Color(0xFFF59E0B),
                                tooltip: isFavorite
                                    ? (fa
                                          ? 'حذف از علاقه‌مندی‌ها'
                                          : 'Unfavorite')
                                    : (fa
                                          ? 'افزودن به علاقه‌مندی‌ها'
                                          : 'Favorite'),
                                icon: Icons.star_outline_rounded,
                                selectedIcon: Icons.star_rounded,
                                onPressed: () =>
                                    _toggleFavorite(doc, progress, fa),
                              ),
                            ],
                          ),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              TextButton.icon(
                                onPressed: () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => HighlightsTab(
                                      initialDocumentId: docId,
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
                                      : (fa
                                            ? 'ادامهٔ مطالعه'
                                            : 'Resume reading'),
                                ),
                              ),
                            ],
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

class _ShelfToggleIconButton extends StatelessWidget {
  const _ShelfToggleIconButton({
    super.key,
    required this.selected,
    required this.tooltip,
    required this.icon,
    required this.selectedIcon,
    required this.onPressed,
    this.selectedColor,
  });

  final bool selected;
  final String tooltip;
  final IconData icon;
  final IconData selectedIcon;
  final VoidCallback onPressed;
  final Color? selectedColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final activeFg = selectedColor ?? theme.colorScheme.primary;
    final activeBg = selectedColor != null
        ? selectedColor!.withValues(alpha: 0.16)
        : theme.colorScheme.primaryContainer;

    return Semantics(
      toggled: selected,
      button: true,
      label: tooltip,
      child: IconButton(
        tooltip: tooltip,
        isSelected: selected,
        onPressed: onPressed,
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        style: IconButton.styleFrom(
          backgroundColor: selected
              ? activeBg
              : theme.colorScheme.surfaceContainerHighest.withValues(
                  alpha: 0.45,
                ),
          foregroundColor: selected
              ? activeFg
              : theme.colorScheme.onSurfaceVariant,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(
              color: selected
                  ? activeFg.withValues(alpha: 0.5)
                  : theme.dividerColor,
            ),
          ),
        ),
        icon: Icon(icon, size: 20),
        selectedIcon: Icon(selectedIcon, size: 20),
      ),
    );
  }
}
