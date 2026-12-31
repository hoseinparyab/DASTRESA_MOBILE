import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';

import '../../app/localization/app_strings.dart';
import '../../app/providers.dart';
import '../../core/contracts/saved_quote_repository.dart';
import '../../core/models/accessibility_profile.dart';
import '../../core/models/app_settings.dart';
import '../../core/utils/hash_utils.dart';
import '../../core/utils/persian_text.dart';
import '../accessibility/accessibility_preset_ui.dart';
import '../accessibility/preset_selector_sheet.dart';
import '../highlight/highlight_card_sheet.dart';
import '../magnifier/magnifier_screen.dart';
import '../pdf_reader/pdf_cover_thumbnail.dart';
import '../pdf_reader/pdf_document_launcher.dart';
import '../reading_progress/domain/entities/reading_progress.dart';
import '../settings/settings_screen.dart';
import 'highlights_tab.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({
    super.key,
    this.onOpenMagnifier,
    this.onOpenLibrary,
    this.onOpenSettings,
    this.onOpenHighlights,
    this.onOpenMenu,
  });

  final VoidCallback? onOpenMagnifier;
  final VoidCallback? onOpenLibrary;
  final VoidCallback? onOpenSettings;
  final VoidCallback? onOpenHighlights;
  final VoidCallback? onOpenMenu;

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  bool _picking = false;
  StreamSubscription<List<SharedMediaFile>>? _shareSubscription;

  @override
  void initState() {
    super.initState();
    _initShareSheet();
  }

  @override
  void dispose() {
    _shareSubscription?.cancel();
    super.dispose();
  }

  void _initShareSheet() {
    if (kIsWeb || (!Platform.isAndroid && !Platform.isIOS)) return;
    try {
      _shareSubscription = ReceiveSharingIntent.instance
          .getMediaStream()
          .listen(_handleSharedFiles, onError: (_) {});
      ReceiveSharingIntent.instance
          .getInitialMedia()
          .then((files) {
            if (files.isNotEmpty) {
              _handleSharedFiles(files);
              ReceiveSharingIntent.instance.reset();
            }
          })
          .catchError((_) {});
    } catch (_) {}
  }

  Future<void> _handleSharedFiles(List<SharedMediaFile> files) async {
    if (!mounted || files.isEmpty) return;
    final pdf = files.cast<SharedMediaFile?>().firstWhere(
      (f) =>
          f != null &&
          (f.path.toLowerCase().endsWith('.pdf') ||
              f.mimeType?.toLowerCase() == 'application/pdf'),
      orElse: () => null,
    );
    if (pdf == null || pdf.path.isEmpty) return;
    await _openDocument(pdf.path);
  }

  Future<void> _openPdf() async {
    if (_picking) return;
    setState(() => _picking = true);
    try {
      await PdfDocumentLauncher.pickAndOpenPdf(context, showOpenedBanner: true);
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _openDocument(
    String path, {
    int initialPage = 1,
    List<Rect>? initialAnchorRects,
    String? initialAnchorText,
  }) => PdfDocumentLauncher.openDocument(
    context,
    path: path,
    initialPage: initialPage,
    initialAnchorRects: initialAnchorRects,
    initialAnchorText: initialAnchorText,
    showOpenedBanner: true,
  );

  void _jumpToQuote(SavedQuoteEntry item) {
    final path = item.documentPath;
    if (path == null || path.isEmpty) return;
    final rects = item.targetRects
        .map((r) => Rect.fromLTRB(r.left, r.top, r.right, r.bottom))
        .toList(growable: false);
    final trimmed = item.text.trim();
    unawaited(
      _openDocument(
        path,
        initialPage: item.pageNumber < 1 ? 1 : item.pageNumber,
        initialAnchorRects: rects.isEmpty ? null : rects,
        initialAnchorText: trimmed.isEmpty ? null : trimmed,
      ),
    );
  }

  Future<void> _showProfilePicker() async {
    final strings = context.strings;
    final settings = ref.read(settingsControllerProvider);
    final controller = ref.read(settingsControllerProvider.notifier);
    final fa = settings.language == AppLanguage.fa;

    await showPresetSelectorSheet(
      context: context,
      initialSettings: settings,
      strings: strings,
      canUndo: controller.canUndo,
      onApply: (primaryId, combinedIds, previewSettings) async {
        await controller.update(
          previewSettings.copyWith(
            profileId: primaryId,
            combinedProfileIds: combinedIds,
          ),
          recordUndo: true,
        );
        if (mounted) {
          final label = AccessibilityProfile.byId(primaryId).label(fa);
          _showMessage('${strings['home_profile_changed']} $label');
        }
      },
      onUndo: controller.undoLastChange,
      onReset: controller.resetReadingSettings,
    );
  }

  void _showAllHighlights(List<SavedQuoteEntry> highlights) {
    final strings = context.strings;
    final fa = ref.read(settingsControllerProvider).language == AppLanguage.fa;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.72,
          minChildSize: 0.4,
          maxChildSize: 0.92,
          builder: (context, scrollController) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                child: Text(
                  strings['home_my_highlights'],
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: highlights.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            strings['home_no_highlights'],
                            textAlign: TextAlign.center,
                          ),
                        ),
                      )
                    : ListView.separated(
                        controller: scrollController,
                        padding: const EdgeInsets.all(20),
                        itemCount: highlights.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 12),
                        itemBuilder: (context, index) {
                          final item = highlights[index];
                          return _HighlightCard(
                            item: item,
                            pageWord: strings['page'],
                            fa: fa,
                            onJump: item.documentPath?.isNotEmpty == true
                                ? () {
                                    Navigator.pop(sheetContext);
                                    _jumpToQuote(item);
                                  }
                                : null,
                            onTap: () {
                              Navigator.pop(sheetContext);
                              showHighlightCardSheet(
                                context: this.context,
                                initialText: item.text,
                                documentTitle: _readableDocTitle(
                                  item.documentTitle,
                                  fa,
                                ),
                                pageNumber: item.pageNumber,
                              );
                            },
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _markActiveBookCompleted(
    RecentDocument doc,
    ReadingProgress progress,
    bool fa,
  ) async {
    final repo = ref.read(readingProgressRepositoryProvider);
    final next = progress.markCompleted(DateTime.now().toUtc());
    await repo.save(next);
    if (!mounted) return;
    _showMessage(
      fa
          ? 'کتاب «${_cleanBookTitle(doc.title)}» در قفسهٔ خوانده‌شده ثبت شد.'
          : 'Marked "${_cleanBookTitle(doc.title)}" as completed.',
    );
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final settings = ref.watch(settingsControllerProvider);
    final highlights =
        ref.watch(savedQuotesProvider).valueOrNull ?? const <SavedQuoteEntry>[];
    final progressRepo = ref.watch(readingProgressRepositoryProvider);
    ref.watch(readingProgressRevisionProvider);
    final fa = settings.language == AppLanguage.fa;
    final theme = Theme.of(context);
    final recent = settings.recentDocuments;
    final heroDoc = recent.isNotEmpty ? recent.first : null;
    final heroProgress = heroDoc != null
        ? progressRepo.findByPathSync(heroDoc.path)
        : null;
    final heroDocId = heroDoc != null
        ? (heroProgress?.documentId ?? sha256Hex(heroDoc.path))
        : null;

    bool isFinished(ReadingProgress? p) {
      if (p == null) return false;
      return p.status == ReadingStatus.completed ||
          (p.hasKnownPageCount && p.remainingAfterCurrent == 0);
    }

    final heroMarkedCompleted = heroProgress?.status == ReadingStatus.completed;
    final heroFinished = isFinished(heroProgress);

    // Pick next unfinished book when active book is completed or at 100%,
    // preferring the user's Reading Queue shelf first.
    RecentDocument? nextSuggestedDoc;
    ReadingProgress? nextSuggestedProgress;
    var nextFromQueue = false;
    if (heroDoc != null && heroFinished) {
      for (final d in recent) {
        if (d.path == heroDoc.path) continue;
        final p = progressRepo.findByPathSync(d.path);
        if (p?.inReadingQueue == true && !isFinished(p)) {
          nextSuggestedDoc = d;
          nextSuggestedProgress = p;
          nextFromQueue = true;
          break;
        }
      }
      if (nextSuggestedDoc == null) {
        for (final d in recent) {
          if (d.path == heroDoc.path) continue;
          final p = progressRepo.findByPathSync(d.path);
          if (!isFinished(p)) {
            nextSuggestedDoc = d;
            nextSuggestedProgress = p;
            break;
          }
        }
      }
    }

    // Strictly scope Home highlights to the currently active book; once the
    // active book is explicitly checked off as completed, clear the Home
    // preview so it waits for highlights from the next book (saved quotes
    // stay intact in HighlightsTab).
    final currentBookHighlights = heroMarkedCompleted
        ? const <SavedQuoteEntry>[]
        : heroDoc == null
        ? highlights
        : highlights
              .where((item) {
                if (item.documentPath != null &&
                    item.documentPath == heroDoc.path) {
                  return true;
                }
                if (heroDocId != null && item.documentId == heroDocId) {
                  return true;
                }
                return false;
              })
              .toList(growable: false);
    final previewHighlights = currentBookHighlights.length > 3
        ? currentBookHighlights.sublist(0, 3)
        : currentBookHighlights;
    final heroTitle = heroDoc != null ? _cleanBookTitle(heroDoc.title) : null;
    final baseProfile = AccessibilityProfile.byId(settings.profileId);
    final profileLabel = settings.combinedProfileIds.isEmpty
        ? baseProfile.shortLabel(fa)
        : '${baseProfile.shortLabel(fa)} +${fa ? toPersianDigits('${settings.combinedProfileIds.length}') : settings.combinedProfileIds.length}';

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 18, 24, 32),
          children: [
            // Top header: focused "خانه" title + Profile dropdown + "+ باز کردن PDF"
            LayoutBuilder(
              builder: (context, constraints) {
                final textScale = MediaQuery.textScalerOf(context).scale(1);
                final stackActions =
                    constraints.maxWidth < 430 || textScale > 1.25;

                final titleGroup = Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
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
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Semantics(
                            header: true,
                            child: Text(
                              fa ? 'خانه' : 'Home',
                              key: const ValueKey('home_header_title'),
                              style: theme.textTheme.headlineMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          InkWell(
                            onTap: _showProfilePicker,
                            borderRadius: BorderRadius.circular(10),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 2,
                                vertical: 4,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    baseProfile.icon,
                                    size: 18,
                                    color: theme.colorScheme.primary,
                                  ),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      '${strings['home_profile_prefix']} $profileLabel',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.bodyMedium
                                          ?.copyWith(
                                            color: theme
                                                .colorScheme
                                                .onSurfaceVariant,
                                          ),
                                    ),
                                  ),
                                  const SizedBox(width: 2),
                                  Icon(
                                    Icons.keyboard_arrow_down_rounded,
                                    size: 18,
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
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
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 14,
                    ),
                  ),
                  icon: _picking
                      ? SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: theme.colorScheme.primary,
                          ),
                        )
                      : Icon(
                          Icons.note_add_outlined,
                          color: theme.colorScheme.primary,
                          size: 22,
                        ),
                  label: Text(
                    strings['home_open_pdf'],
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                );

                if (stackActions) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      titleGroup,
                      const SizedBox(height: 12),
                      openButton,
                    ],
                  );
                }

                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: titleGroup),
                    const SizedBox(width: 12),
                    openButton,
                  ],
                );
              },
            ),
            const SizedBox(height: 22),

            // Hero "Continue Reading" card focused on the active book
            _ContinueReadingCard(
              document: heroDoc,
              progress: heroProgress,
              suggestedNext: nextSuggestedDoc,
              suggestedNextProgress: nextSuggestedProgress,
              suggestedFromQueue: nextFromQueue,
              pageWord: strings['page'],
              resumeLabel: strings['home_resume'],
              openFirstLabel: strings['home_open_first_pdf'],
              emptyText: strings['home_no_recent'],
              fa: fa,
              onResume: heroDoc == null
                  ? _openPdf
                  : () => _openDocument(
                      heroDoc.path,
                      initialPage: heroDoc.lastPage,
                    ),
              onOpenSuggestedNext: nextSuggestedDoc == null
                  ? null
                  : () => _openDocument(
                      nextSuggestedDoc!.path,
                      initialPage:
                          nextSuggestedProgress?.safeCurrentPage ??
                          nextSuggestedDoc.lastPage,
                    ),
              onMarkCompleted:
                  heroDoc != null &&
                      heroProgress != null &&
                      heroFinished &&
                      heroProgress.status != ReadingStatus.completed
                  ? () => _markActiveBookCompleted(heroDoc, heroProgress, fa)
                  : null,
              onOpenLibrary: widget.onOpenLibrary ?? _openPdf,
              onOpenBookNotes: heroDocId == null
                  ? null
                  : () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => HighlightsTab(
                          initialDocumentId: heroDocId,
                          showBackButton: true,
                        ),
                      ),
                    ),
            ),
            const SizedBox(height: 28),

            // "گزیده‌های این کتاب" / "گزیده‌های من" section with exact source info
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                Text(
                  heroDoc != null
                      ? (fa ? 'گزیده‌های این کتاب' : 'Current book highlights')
                      : strings['home_my_highlights'],
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (highlights.isNotEmpty)
                  TextButton.icon(
                    onPressed:
                        widget.onOpenHighlights ??
                        () => _showAllHighlights(highlights),
                    iconAlignment: IconAlignment.end,
                    icon: const Icon(Icons.navigate_next_rounded, size: 22),
                    label: Text(strings['home_all_highlights']),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (previewHighlights.isEmpty)
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: theme.dividerColor),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.bookmark_border_rounded,
                      size: 26,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        heroMarkedCompleted
                            ? (fa
                                  ? 'این کتاب خوانده شده است؛ با شروع کتاب جدید، گزیده‌های آن همین‌جا نمایش داده می‌شوند.'
                                  : 'This book is marked completed. Start a new book to see its highlights here.')
                            : heroTitle != null
                            ? (fa
                                  ? 'هنوز گزیده‌ای برای «$heroTitle» ثبت نکرده‌اید. در کتاب متن را انتخاب کنید یا هایلایت بزنید تا همین‌جا نمایش داده شود.'
                                  : 'No highlights saved for "$heroTitle" yet. Select or highlight text inside it to see them here.')
                            : strings['home_no_highlights'],
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          height: 1.6,
                        ),
                      ),
                    ),
                  ],
                ),
              )
            else
              for (final item in previewHighlights) ...[
                _HighlightCard(
                  item: item,
                  pageWord: strings['page'],
                  fa: fa,
                  onJump: item.documentPath?.isNotEmpty == true
                      ? () => _jumpToQuote(item)
                      : null,
                  onTap: () => showHighlightCardSheet(
                    context: context,
                    initialText: item.text,
                    documentTitle: _readableDocTitle(item.documentTitle, fa),
                    pageNumber: item.pageNumber,
                  ),
                ),
                const SizedBox(height: 12),
              ],

            // Subtle quick links when running outside AppShell (standalone)
            if (widget.onOpenMagnifier == null &&
                widget.onOpenSettings == null) ...[
              const SizedBox(height: 16),
              Wrap(
                spacing: 12,
                children: [
                  TextButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const MagnifierScreen(),
                      ),
                    ),
                    icon: const Icon(Icons.zoom_in_rounded),
                    label: Text(strings['home_magnifier']),
                  ),
                  TextButton.icon(
                    onPressed: () => openSettingsScreen(context, ref),
                    icon: const Icon(Icons.settings_outlined),
                    label: Text(strings['settings']),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

String _cleanBookTitle(String raw) =>
    raw.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '');

class _ContinueReadingCard extends StatelessWidget {
  const _ContinueReadingCard({
    required this.document,
    required this.progress,
    required this.pageWord,
    required this.resumeLabel,
    required this.openFirstLabel,
    required this.emptyText,
    required this.fa,
    required this.onResume,
    required this.onOpenLibrary,
    this.suggestedNext,
    this.suggestedNextProgress,
    this.suggestedFromQueue = false,
    this.onOpenSuggestedNext,
    this.onMarkCompleted,
    this.onOpenBookNotes,
  });

  final RecentDocument? document;
  final ReadingProgress? progress;
  final RecentDocument? suggestedNext;
  final ReadingProgress? suggestedNextProgress;
  final bool suggestedFromQueue;
  final String pageWord;
  final String resumeLabel;
  final String openFirstLabel;
  final String emptyText;
  final bool fa;
  final VoidCallback onResume;
  final VoidCallback onOpenLibrary;
  final VoidCallback? onOpenSuggestedNext;
  final VoidCallback? onMarkCompleted;
  final VoidCallback? onOpenBookNotes;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final doc = document;
    final isMarkedCompleted = progress?.status == ReadingStatus.completed;
    final isAtHundredPercent =
        progress != null &&
        progress!.hasKnownPageCount &&
        progress!.remainingAfterCurrent == 0;
    final isCompleted = isMarkedCompleted || isAtHundredPercent;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isCompleted ? theme.colorScheme.primary : theme.dividerColor,
          width: isCompleted ? 1.5 : 1.2,
        ),
      ),
      child: doc == null
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  emptyText,
                  style: theme.textTheme.bodyLarge?.copyWith(height: 1.6),
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: onResume,
                  icon: const Icon(Icons.folder_open_rounded),
                  label: Text(openFirstLabel),
                ),
              ],
            )
          : isCompleted
          ? LayoutBuilder(
              builder: (context, constraints) {
                final isWide = constraints.maxWidth >= 560;
                final title = _cleanBookTitle(doc.title);
                final nextDoc = suggestedNext;
                final nextTitle = nextDoc != null
                    ? _cleanBookTitle(nextDoc.title)
                    : null;
                final nextPage =
                    suggestedNextProgress?.safeCurrentPage ??
                    nextDoc?.lastPage ??
                    1;
                final nextTotal =
                    suggestedNextProgress?.hasKnownPageCount == true
                    ? suggestedNextProgress!.sourcePageCount!
                    : null;

                final info = Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 60,
                          height: 68,
                          decoration: BoxDecoration(
                            color: theme.colorScheme.primaryContainer,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Icon(
                            Icons.task_alt_rounded,
                            size: 34,
                            color: theme.colorScheme.primary,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                fa
                                    ? 'مطالعه «$title» تمام شد!'
                                    : 'You finished "$title"!',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleLarge?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                nextDoc != null
                                    ? (fa
                                          ? '۱۰۰٪ مطالعه شده — کتاب بعدی آماده است یا از کتابخانه کتاب تازه‌ای انتخاب کنید.'
                                          : '100% read — start your next book or browse the library.')
                                    : (fa
                                          ? 'برای انتخاب کتاب جدید یا دیدن صف خواندن، به کتابخانه سر بزنید.'
                                          : 'Visit the library to pick a new book or check your reading queue.'),
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                  height: 1.45,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (nextDoc != null && nextTitle != null) ...[
                      const SizedBox(height: 14),
                      InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: onOpenSuggestedNext,
                        child: Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surface,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: theme.dividerColor),
                          ),
                          child: Row(
                            children: [
                              PdfCoverThumbnail(
                                path: nextDoc.path,
                                width: 42,
                                height: 56,
                                borderRadius: 8,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      suggestedFromQueue
                                          ? (fa
                                                ? 'پیشنهاد بعدی از صف خواندن'
                                                : 'Up next in your queue')
                                          : (fa
                                                ? 'پیشنهاد کتاب بعدی'
                                                : 'Suggested next book'),
                                      style: theme.textTheme.labelSmall
                                          ?.copyWith(
                                            color: theme.colorScheme.primary,
                                            fontWeight: FontWeight.w700,
                                          ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      nextTitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.titleSmall
                                          ?.copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                    ),
                                    Text(
                                      nextTotal != null
                                          ? (fa
                                                ? '$pageWord ${toPersianDigits('$nextPage')} از ${toPersianDigits('$nextTotal')}'
                                                : '$pageWord $nextPage of $nextTotal')
                                          : (fa
                                                ? '$pageWord ${toPersianDigits('$nextPage')}'
                                                : '$pageWord $nextPage'),
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(
                                            color: theme
                                                .colorScheme
                                                .onSurfaceVariant,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                              Icon(
                                Icons.chevron_right_rounded,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                );

                final actions = Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (nextDoc != null && onOpenSuggestedNext != null) ...[
                      FilledButton.icon(
                        key: const ValueKey('home_start_next_book'),
                        onPressed: onOpenSuggestedNext,
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: Text(fa ? 'شروع کتاب بعدی' : 'Start next book'),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        key: const ValueKey('home_completed_open_library'),
                        onPressed: onOpenLibrary,
                        icon: const Icon(Icons.menu_book_rounded),
                        label: Text(fa ? 'رفتن به کتابخانه' : 'Go to library'),
                      ),
                    ] else
                      FilledButton.icon(
                        key: const ValueKey('home_completed_open_library'),
                        onPressed: onOpenLibrary,
                        icon: const Icon(Icons.menu_book_rounded),
                        label: Text(fa ? 'رفتن به کتابخانه' : 'Go to library'),
                      ),
                    const SizedBox(height: 4),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 4,
                      children: [
                        if (onMarkCompleted != null)
                          TextButton(
                            key: const ValueKey('home_mark_completed'),
                            onPressed: onMarkCompleted,
                            child: Text(
                              fa ? 'ثبت خوانده‌شده' : 'Mark completed',
                            ),
                          ),
                        TextButton(
                          onPressed: onResume,
                          child: Text(fa ? 'بازخوانی' : 'Read again'),
                        ),
                      ],
                    ),
                  ],
                );

                if (!isWide) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [info, const SizedBox(height: 16), actions],
                  );
                }

                return IntrinsicHeight(
                  child: Row(
                    children: [
                      Expanded(child: info),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: VerticalDivider(
                          width: 1,
                          thickness: 1,
                          color: theme.dividerColor,
                        ),
                      ),
                      SizedBox(width: 196, child: Center(child: actions)),
                    ],
                  ),
                );
              },
            )
          : LayoutBuilder(
              builder: (context, constraints) {
                final isWide = constraints.maxWidth >= 500;
                final currentPage = progress?.safeCurrentPage ?? doc.lastPage;
                final totalPages = progress?.hasKnownPageCount == true
                    ? progress!.sourcePageCount!
                    : null;
                final pageNum = fa
                    ? toPersianDigits('$currentPage')
                    : '$currentPage';
                final totalNum = totalPages != null
                    ? (fa ? toPersianDigits('$totalPages') : '$totalPages')
                    : null;
                final pageLabel = totalNum != null
                    ? (fa
                          ? '$pageWord $pageNum از $totalNum'
                          : '$pageWord $pageNum of $totalNum')
                    : '$pageWord $pageNum';
                final title = doc.title.replaceAll(
                  RegExp(r'\.pdf$', caseSensitive: false),
                  '',
                );

                final info = Row(
                  children: [
                    PdfCoverThumbnail(
                      path: doc.path,
                      width: 68,
                      height: 92,
                      borderRadius: 12,
                    ),
                    const SizedBox(width: 18),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            pageLabel,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          if (totalPages != null) ...[
                            const SizedBox(height: 10),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(999),
                              child: LinearProgressIndicator(
                                value: progress!.positionFraction,
                                minHeight: 7,
                                backgroundColor: theme.dividerColor,
                                color: theme.colorScheme.primary,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 10,
                              runSpacing: 2,
                              children: [
                                if (progress!.remainingAfterCurrent != null)
                                  Text(
                                    fa
                                        ? '${toPersianDigits('${progress!.remainingAfterCurrent}')} صفحه باقی‌مانده'
                                        : '${progress!.remainingAfterCurrent} pages left',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                Text(
                                  fa
                                      ? '${toPersianDigits('${progress!.positionPercent.round()}')}٪ مطالعه شده'
                                      : '${progress!.positionPercent.round()}% read',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    color: theme.colorScheme.primary,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                );

                final cta = Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FilledButton.icon(
                      onPressed: onResume,
                      style: FilledButton.styleFrom(
                        backgroundColor: theme.colorScheme.primary,
                        foregroundColor: theme.colorScheme.onPrimary,
                        minimumSize: const Size(168, 52),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      icon: const Icon(Icons.play_arrow_rounded),
                      label: Text(
                        resumeLabel,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (onOpenBookNotes != null) ...[
                      const SizedBox(height: 6),
                      TextButton.icon(
                        onPressed: onOpenBookNotes,
                        icon: const Icon(
                          Icons.sticky_note_2_outlined,
                          size: 18,
                        ),
                        label: Text(fa ? 'یادداشت‌های این کتاب' : 'Book notes'),
                      ),
                    ],
                  ],
                );

                if (!isWide) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [info, const SizedBox(height: 18), cta],
                  );
                }

                return IntrinsicHeight(
                  child: Row(
                    children: [
                      Expanded(child: info),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: VerticalDivider(
                          width: 1,
                          thickness: 1,
                          color: theme.dividerColor,
                        ),
                      ),
                      SizedBox(width: 184, child: Center(child: cta)),
                    ],
                  ),
                );
              },
            ),
    );
  }
}

final RegExp _rawHexHashPattern = RegExp(r'^[a-fA-F0-9]{24,}$');

String _readableDocTitle(String raw, bool fa) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty || _rawHexHashPattern.hasMatch(trimmed)) {
    return fa ? 'سند ذخیره‌شده' : 'Saved document';
  }
  return trimmed;
}

class _HighlightCard extends StatelessWidget {
  const _HighlightCard({
    required this.item,
    required this.pageWord,
    required this.fa,
    required this.onTap,
    this.onJump,
  });

  final SavedQuoteEntry item;
  final String pageWord;
  final bool fa;
  final VoidCallback onTap;
  final VoidCallback? onJump;

  String _kindLabel() => switch (item.kind) {
    'ocrQuote' => fa ? 'نقل‌قول تصویر' : 'OCR quote',
    'note' => fa ? 'یادداشت' : 'Note',
    'bookmark' => fa ? 'نشانک' : 'Bookmark',
    _ => fa ? 'هایلایت' : 'Highlight',
  };

  IconData _kindIcon() => switch (item.kind) {
    'ocrQuote' => Icons.crop_free_rounded,
    'note' => Icons.sticky_note_2_outlined,
    'bookmark' => Icons.bookmark_rounded,
    _ => Icons.format_quote_rounded,
  };

  String? _regionLabel() => switch (item.pageRegionKey) {
    'top' => fa ? 'بالای صفحه' : 'Top of page',
    'middle' => fa ? 'میانهٔ صفحه' : 'Middle of page',
    'bottom' => fa ? 'پایین صفحه' : 'Bottom of page',
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    String n(int v) => fa ? toPersianDigits('$v') : '$v';
    final pageText =
        item.totalPages != null && item.totalPages! >= item.pageNumber
        ? (fa
              ? '$pageWord ${n(item.pageNumber)} از ${n(item.totalPages!)}'
              : '$pageWord ${item.pageNumber} of ${item.totalPages!}')
        : '$pageWord ${n(item.pageNumber)}';
    final region = _regionLabel();
    final docTitle = _readableDocTitle(item.documentTitle, fa);
    final badgeColor = Color(item.badgeColorValue);
    final softBg = Color.lerp(badgeColor, Colors.white, 0.25) ?? badgeColor;

    return Material(
      color: theme.colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: theme.dividerColor, width: 1.1),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Container(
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
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF0F172A),
                          height: 1.5,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: fa ? 'کارت نقل‌قول و اشتراک' : 'Share quote card',
                    onPressed: onTap,
                    icon: Icon(
                      Icons.share_outlined,
                      size: 20,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              if (item.noteText != null &&
                  item.noteText!.isNotEmpty &&
                  item.noteText != item.text) ...[
                const SizedBox(height: 8),
                Text(
                  item.noteText!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurface,
                    height: 1.45,
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primaryContainer.withValues(
                            alpha: 0.7,
                          ),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _kindIcon(),
                              size: 13,
                              color: theme.colorScheme.primary,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              _kindLabel(),
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.primary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        docTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: theme.colorScheme.onSurface,
                        ),
                      ),
                      Text(
                        region != null ? '$pageText • $region' : pageText,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  if (onJump != null)
                    TextButton.icon(
                      onPressed: onJump,
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      icon: const Icon(Icons.open_in_new_rounded, size: 16),
                      label: Text(fa ? 'برو به صفحه' : 'Go to page'),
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
