import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shamsi_date/shamsi_date.dart';

import '../../app/providers.dart';
import '../../core/contracts/saved_quote_repository.dart';
import '../../core/models/app_settings.dart';
import '../../core/utils/hash_utils.dart';
import '../../core/utils/persian_text.dart';
import '../device_library/smart_book_classifier.dart';
import '../highlight/highlight_card_sheet.dart';
import '../home/highlights_tab.dart';
import '../reading_progress/domain/entities/reading_progress.dart';
import 'pdf_cover_thumbnail.dart';
import 'reader_screen.dart';

/// Pre-reading overview screen showing a book's real local reading summary
/// (page, progress, study time, highlights, and notes) before opening the PDF.
class BookSummaryScreen extends ConsumerWidget {
  const BookSummaryScreen({
    super.key,
    required this.path,
    required this.title,
    this.initialPage = 1,
  });

  final String path;
  final String title;
  final int initialPage;

  void _openReader(
    BuildContext context, {
    required int page,
    List<Rect>? anchorRects,
    String? anchorText,
  }) {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => ReaderScreen(
          path: path,
          title: title,
          initialPage: page < 1 ? 1 : page,
          initialAnchorRects: anchorRects,
          initialAnchorText: anchorText,
        ),
      ),
    );
  }

  String _formatDuration(int ms, bool fa) {
    if (ms <= 0) return fa ? 'هنوز ثبت نشده' : 'Not recorded';
    final totalMinutes = ms ~/ 60000;
    if (totalMinutes < 1) return fa ? 'کمتر از ۱ دقیقه' : '< 1 min';
    final hours = totalMinutes ~/ 60;
    final mins = totalMinutes % 60;
    if (hours == 0) {
      return fa ? '${toPersianDigits('$mins')} دقیقه' : '$mins min';
    }
    if (mins == 0) {
      return fa ? '${toPersianDigits('$hours')} ساعت' : '$hours h';
    }
    return fa
        ? '${toPersianDigits('$hours')} ساعت و ${toPersianDigits('$mins')} دقیقه'
        : '${hours}h ${mins}m';
  }

  String _formatLastRead(DateTime utc, bool fa) {
    final local = utc.toLocal();
    if (fa) {
      final j = Jalali.fromDateTime(local);
      return '${toPersianDigits('${j.year}')}/${toPersianDigits('${j.month}'.padLeft(2, '0'))}/${toPersianDigits('${j.day}'.padLeft(2, '0'))}';
    }
    return '${local.year}-${local.month.toString().padLeft(2, '0')}-${local.day.toString().padLeft(2, '0')}';
  }

  String _kindLabel(String kind, bool fa) => switch (kind) {
    'ocrQuote' => fa ? 'نقل‌قول تصویر' : 'OCR quote',
    'note' => fa ? 'یادداشت' : 'Note',
    'bookmark' => fa ? 'نشانک' : 'Bookmark',
    _ => fa ? 'هایلایت' : 'Highlight',
  };

  IconData _kindIcon(String kind) => switch (kind) {
    'ocrQuote' => Icons.crop_free_rounded,
    'note' => Icons.sticky_note_2_outlined,
    'bookmark' => Icons.bookmark_rounded,
    _ => Icons.format_quote_rounded,
  };

  String? _regionLabel(String? regionKey, bool fa) => switch (regionKey) {
    'top' => fa ? 'بالای صفحه' : 'Top',
    'middle' => fa ? 'میانهٔ صفحه' : 'Middle',
    'bottom' => fa ? 'پایین صفحه' : 'Bottom',
    _ => null,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final settings = ref.watch(settingsControllerProvider);
    final fa = settings.language == AppLanguage.fa;
    final progressRepo = ref.watch(readingProgressRepositoryProvider);
    final studyRepo = ref.watch(studyAnalyticsRepositoryProvider);
    final deviceState = ref.watch(deviceLibraryControllerProvider);
    final allQuotes =
        ref.watch(savedQuotesProvider).valueOrNull ?? const <SavedQuoteEntry>[];
    ref.watch(readingProgressRevisionProvider);
    ref.watch(studyAnalyticsRevisionProvider);

    final progress = progressRepo.findByPathSync(path);
    final docId = progress?.documentId ?? sha256Hex(path);
    final deviceMeta = deviceState.files
        .where((f) => f.path == path)
        .cast()
        .firstOrNull;
    final displayTitle = title.replaceAll(
      RegExp(r'\.pdf$', caseSensitive: false),
      '',
    );
    final category = classifyBook(
      title: title,
      folder: deviceMeta?.folder ?? '',
    );

    final resumePage =
        (progress?.safeCurrentPage ?? (initialPage > 0 ? initialPage : 1))
            .clamp(1, 1 << 20);
    final totalPages = progress?.hasKnownPageCount == true
        ? progress!.sourcePageCount!
        : null;
    final remaining = progress?.remainingAfterCurrent;
    final pct = progress != null && progress.hasKnownPageCount
        ? progress.positionPercent.round()
        : null;
    final viewedPages = progress?.viewedPageCount ?? 0;
    final completed = progress?.status == ReadingStatus.completed;
    final isFavorite = progress?.isFavorite == true;
    final inQueue = progress?.inReadingQueue == true;

    final pathDocId = sha256Hex(path);
    final totalStudyMs = studyRepo
        .loadSessionsSync()
        .where((s) => s.documentId == docId || s.documentId == pathDocId)
        .fold<int>(0, (sum, s) => sum + s.activeDurationMs);

    final bookQuotes = allQuotes
        .where((q) => q.documentPath == path || q.documentId == docId)
        .toList(growable: false);
    final highlightCount = bookQuotes
        .where((q) => q.kind == 'highlight' || q.kind == 'ocrQuote')
        .length;
    final noteCount = bookQuotes.where((q) => q.kind == 'note').length;
    final bookmarkCount = bookQuotes.where((q) => q.kind == 'bookmark').length;
    final previewQuotes = bookQuotes.length > 5
        ? bookQuotes.sublist(0, 5)
        : bookQuotes;

    String n(int v) => fa ? toPersianDigits('$v') : '$v';

    Future<void> saveFlag(
      ReadingProgress Function(ReadingProgress) transform,
    ) async {
      final nowUtc = DateTime.now().toUtc();
      final base =
          progress ??
          ReadingProgress(
            documentId: docId,
            lastPath: path,
            lastSourcePage: resumePage > 1 ? resumePage : null,
            status: ReadingStatus.inProgress,
            updatedAtUtc: nowUtc,
          );
      await progressRepo.save(transform(base));
    }

    final statusLabel = completed
        ? (fa ? 'خوانده‌شده' : 'Completed')
        : inQueue
        ? (fa ? 'در صف خواندن' : 'In queue')
        : (progress != null && progress.isOpened)
        ? (fa ? 'در حال مطالعه' : 'Reading')
        : (fa ? 'جدید' : 'New');

    return Scaffold(
      appBar: AppBar(title: Text(fa ? 'خلاصه و معرفی کتاب' : 'Book overview')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          children: [
            // Hero cover + title + category + quick shelf toggles
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: theme.dividerColor),
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final isWide = constraints.maxWidth >= 500;
                  final coverWidget = DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.14),
                          blurRadius: 16,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: PdfCoverThumbnail(
                      path: path,
                      width: isWide ? 168 : 180,
                      height: isWide ? 234 : 252,
                      borderRadius: 16,
                      completed: completed,
                    ),
                  );
                  final detailsWidget = Column(
                    crossAxisAlignment: isWide
                        ? CrossAxisAlignment.start
                        : CrossAxisAlignment.center,
                    children: [
                      Text(
                        displayTitle,
                        textAlign: isWide ? TextAlign.start : TextAlign.center,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          height: 1.3,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        alignment: isWide
                            ? WrapAlignment.start
                            : WrapAlignment.center,
                        children: [
                          _InfoPill(
                            label: statusLabel,
                            icon: completed
                                ? Icons.task_alt_rounded
                                : inQueue
                                ? Icons.playlist_play_rounded
                                : Icons.menu_book_outlined,
                            highlighted: completed || inQueue,
                          ),
                          if (category != BookCategory.other)
                            _InfoPill(
                              label: category.shortLabel(fa),
                              icon: Icons.auto_awesome_outlined,
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        alignment: isWide
                            ? WrapAlignment.start
                            : WrapAlignment.center,
                        children: [
                          if (!completed)
                            _QuickActionIcon(
                              key: const ValueKey('summary_queue_toggle'),
                              selected: inQueue,
                              tooltip: inQueue
                                  ? (fa
                                        ? 'حذف از صف خواندن'
                                        : 'Remove from queue')
                                  : (fa
                                        ? 'افزودن به صف خواندن'
                                        : 'Add to queue'),
                              icon: Icons.playlist_add_rounded,
                              selectedIcon: Icons.playlist_add_check_rounded,
                              onPressed: () => saveFlag(
                                (b) => b.toggleReadingQueue(
                                  DateTime.now().toUtc(),
                                ),
                              ),
                            ),
                          _QuickActionIcon(
                            key: const ValueKey('summary_completed_toggle'),
                            selected: completed,
                            tooltip: completed
                                ? (fa ? 'بازگشایی مطالعه' : 'Reopen')
                                : (fa
                                      ? 'ثبت به‌عنوان خوانده‌شده'
                                      : 'Mark completed'),
                            icon: Icons.task_alt_rounded,
                            selectedIcon: Icons.check_circle_rounded,
                            onPressed: () => saveFlag(
                              (b) => completed
                                  ? b.reopen(DateTime.now().toUtc())
                                  : b.markCompleted(DateTime.now().toUtc()),
                            ),
                          ),
                          _QuickActionIcon(
                            key: const ValueKey('summary_favorite_toggle'),
                            selected: isFavorite,
                            selectedColor: const Color(0xFFF59E0B),
                            tooltip: isFavorite
                                ? (fa ? 'حذف از علاقه‌مندی‌ها' : 'Unfavorite')
                                : (fa ? 'افزودن به علاقه‌مندی‌ها' : 'Favorite'),
                            icon: Icons.star_outline_rounded,
                            selectedIcon: Icons.star_rounded,
                            onPressed: () => saveFlag(
                              (b) => b.toggleFavorite(DateTime.now().toUtc()),
                            ),
                          ),
                        ],
                      ),
                    ],
                  );

                  if (!isWide) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Center(child: coverWidget),
                        const SizedBox(height: 18),
                        detailsWidget,
                      ],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      coverWidget,
                      const SizedBox(width: 22),
                      Expanded(child: detailsWidget),
                    ],
                  );
                },
              ),
            ),
            const SizedBox(height: 16),

            // Progress & Study Time summary card
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: theme.dividerColor),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    fa ? 'خلاصهٔ مطالعهٔ شما' : 'Your reading summary',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 12),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final isCompact = constraints.maxWidth < 360;
                      final cards = [
                        _MetricTile(
                          icon: Icons.menu_book_outlined,
                          label: fa ? 'موقعیت فعلی' : 'Position',
                          value: totalPages != null
                              ? (fa
                                    ? 'صفحه ${n(resumePage)} از ${n(totalPages)}'
                                    : 'Page $resumePage of $totalPages')
                              : (fa
                                    ? 'صفحه ${n(resumePage)}'
                                    : 'Page $resumePage'),
                        ),
                        _MetricTile(
                          icon: Icons.schedule_rounded,
                          label: fa ? 'زمان مطالعه' : 'Study time',
                          value: _formatDuration(totalStudyMs, fa),
                        ),
                        _MetricTile(
                          icon: Icons.sticky_note_2_outlined,
                          label: fa ? 'گزیده و یادداشت' : 'Saved items',
                          value: fa
                              ? '${n(bookQuotes.length)} مورد'
                              : '${bookQuotes.length} items',
                        ),
                      ];
                      if (isCompact) {
                        return Column(
                          children: [
                            for (var i = 0; i < cards.length; i++) ...[
                              cards[i],
                              if (i < cards.length - 1)
                                const SizedBox(height: 8),
                            ],
                          ],
                        );
                      }
                      return Row(
                        children: [
                          for (var i = 0; i < cards.length; i++) ...[
                            Expanded(child: cards[i]),
                            if (i < cards.length - 1) const SizedBox(width: 8),
                          ],
                        ],
                      );
                    },
                  ),
                  if (totalPages != null &&
                      remaining != null &&
                      pct != null) ...[
                    const SizedBox(height: 14),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        minHeight: 8,
                        value: progress!.positionFraction,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 12,
                      runSpacing: 4,
                      children: [
                        Text(
                          fa ? '${n(pct)}٪ پیشرفت' : '$pct% progress',
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: theme.colorScheme.primary,
                          ),
                        ),
                        Text(
                          fa
                              ? '${n(remaining)} صفحه باقی‌مانده'
                              : '$remaining pages remaining',
                          style: theme.textTheme.bodySmall,
                        ),
                        if (viewedPages > 0)
                          Text(
                            fa
                                ? '${n(viewedPages)} صفحه مشاهده‌شده'
                                : '$viewedPages viewed',
                            style: theme.textTheme.bodySmall,
                          ),
                      ],
                    ),
                  ],
                  if (progress != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      fa
                          ? 'آخرین مطالعه: ${_formatLastRead(progress.updatedAtUtc, true)}'
                          : 'Last read: ${_formatLastRead(progress.updatedAtUtc, false)}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 18),

            // Highlights & Notes section for this specific PDF
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                Text(
                  fa ? 'هایلایت‌ها و یادداشت‌ها' : 'Highlights & notes',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (bookQuotes.isNotEmpty)
                  TextButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => HighlightsTab(
                          initialDocumentId: docId,
                          showBackButton: true,
                        ),
                      ),
                    ),
                    child: Text(fa ? 'مشاهدهٔ همه' : 'See all'),
                  ),
              ],
            ),
            if (bookQuotes.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                fa
                    ? '${n(highlightCount)} هایلایت • ${n(noteCount)} یادداشت • ${n(bookmarkCount)} نشانک'
                    : '$highlightCount highlights • $noteCount notes • $bookmarkCount bookmarks',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: 10),
            if (previewQuotes.isEmpty)
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: theme.dividerColor),
                ),
                child: Text(
                  fa
                      ? 'هنوز هایلایت یا یادداشتی برای این کتاب ثبت نشده است.'
                      : 'No highlights or notes saved for this book yet.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              )
            else
              for (final item in previewQuotes) ...[
                _SummaryQuoteTile(
                  item: item,
                  kindLabel: _kindLabel(item.kind, fa),
                  kindIcon: _kindIcon(item.kind),
                  pageText: totalPages != null && totalPages >= item.pageNumber
                      ? (fa
                            ? 'صفحه ${n(item.pageNumber)} از ${n(totalPages)}'
                            : 'Page ${item.pageNumber} of $totalPages')
                      : (fa
                            ? 'صفحه ${n(item.pageNumber)}'
                            : 'Page ${item.pageNumber}'),
                  regionText: _regionLabel(item.pageRegionKey, fa),
                  fa: fa,
                  onJump: () {
                    final rects = item.targetRects
                        .map(
                          (r) =>
                              Rect.fromLTRB(r.left, r.top, r.right, r.bottom),
                        )
                        .toList(growable: false);
                    _openReader(
                      context,
                      page: item.pageNumber,
                      anchorRects: rects.isEmpty ? null : rects,
                      anchorText: item.text.trim().isEmpty
                          ? null
                          : item.text.trim(),
                    );
                  },
                  onShare: () => showHighlightCardSheet(
                    context: context,
                    initialText: item.text,
                    documentTitle: displayTitle,
                    pageNumber: item.pageNumber,
                  ),
                ),
                const SizedBox(height: 10),
              ],
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            border: Border(top: BorderSide(color: theme.dividerColor)),
          ),
          child: Row(
            children: [
              if (resumePage > 1) ...[
                OutlinedButton(
                  key: const ValueKey('book_summary_start_over'),
                  onPressed: () => _openReader(context, page: 1),
                  child: Text(fa ? 'از صفحه ۱' : 'From page 1'),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: FilledButton.icon(
                  key: const ValueKey('book_summary_open_reader'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(50),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: () => _openReader(context, page: resumePage),
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: Text(
                    resumePage > 1
                        ? (fa
                              ? 'ادامهٔ مطالعه از صفحه ${n(resumePage)}'
                              : 'Resume from page $resumePage')
                        : (fa ? 'شروع مطالعه' : 'Start reading'),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InfoPill extends StatelessWidget {
  const _InfoPill({
    required this.label,
    required this.icon,
    this.highlighted = false,
  });

  final String label;
  final IconData icon;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: highlighted
            ? theme.colorScheme.primaryContainer
            : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 14,
            color: highlighted
                ? theme.colorScheme.primary
                : theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 4),
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: highlighted
                  ? theme.colorScheme.primary
                  : theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _QuickActionIcon extends StatelessWidget {
  const _QuickActionIcon({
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
    final fg = selectedColor ?? theme.colorScheme.primary;
    final bg = selectedColor != null
        ? selectedColor!.withValues(alpha: 0.16)
        : theme.colorScheme.primaryContainer;
    return IconButton(
      tooltip: tooltip,
      isSelected: selected,
      onPressed: onPressed,
      constraints: const BoxConstraints(minWidth: 42, minHeight: 42),
      style: IconButton.styleFrom(
        backgroundColor: selected
            ? bg
            : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
        foregroundColor: selected ? fg : theme.colorScheme.onSurfaceVariant,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: selected ? fg.withValues(alpha: 0.45) : theme.dividerColor,
          ),
        ),
      ),
      icon: Icon(icon, size: 19),
      selectedIcon: Icon(selectedIcon, size: 19),
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: theme.colorScheme.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            value,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryQuoteTile extends StatelessWidget {
  const _SummaryQuoteTile({
    required this.item,
    required this.kindLabel,
    required this.kindIcon,
    required this.pageText,
    required this.regionText,
    required this.fa,
    required this.onJump,
    required this.onShare,
  });

  final SavedQuoteEntry item;
  final String kindLabel;
  final IconData kindIcon;
  final String pageText;
  final String? regionText;
  final bool fa;
  final VoidCallback onJump;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final badgeColor = Color(item.badgeColorValue);
    final softBg = Color.lerp(badgeColor, Colors.white, 0.25) ?? badgeColor;
    return Material(
      color: theme.colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onJump,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: theme.dividerColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: softBg,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  item.text,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'Vazirmatn',
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF0F172A),
                    height: 1.45,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(kindIcon, size: 14, color: theme.colorScheme.primary),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      regionText != null
                          ? '$kindLabel • $pageText • $regionText'
                          : '$kindLabel • $pageText',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: fa ? 'اشتراک کارت نقل‌قول' : 'Share quote',
                    onPressed: onShare,
                    icon: const Icon(Icons.share_outlined, size: 18),
                  ),
                  TextButton.icon(
                    onPressed: onJump,
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    icon: const Icon(Icons.open_in_new_rounded, size: 15),
                    label: Text(fa ? 'برو' : 'Open'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
