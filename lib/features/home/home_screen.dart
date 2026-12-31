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
import '../../core/utils/persian_text.dart';
import '../accessibility/accessibility_preset_ui.dart';
import '../accessibility/preset_selector_sheet.dart';
import '../highlight/highlight_card_sheet.dart';
import '../magnifier/magnifier_screen.dart';
import '../pdf_reader/pdf_document_launcher.dart';
import '../reading_progress/domain/entities/reading_progress.dart';
import '../settings/settings_screen.dart';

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

  Future<void> _openDocument(String path, {int initialPage = 1}) =>
      PdfDocumentLauncher.openDocument(
        context,
        path: path,
        initialPage: initialPage,
        showOpenedBanner: true,
      );

  Future<void> _removeRecent(RecentDocument document) =>
      PdfDocumentLauncher.confirmAndRemoveRecent(
        context,
        ref,
        document,
        showRemovedBanner: true,
      );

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
                            onTap: () {
                              Navigator.pop(sheetContext);
                              showHighlightCardSheet(
                                context: this.context,
                                initialText: item.text,
                                documentTitle: item.documentTitle,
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
    final listDocs = recent.length > 1 ? recent.sublist(1) : recent;
    final previewHighlights = highlights.length > 2
        ? highlights.sublist(0, 2)
        : highlights;
    final baseProfile = AccessibilityProfile.byId(settings.profileId);
    final profileLabel = settings.combinedProfileIds.isEmpty
        ? baseProfile.shortLabel(fa)
        : '${baseProfile.shortLabel(fa)} +${fa ? toPersianDigits('${settings.combinedProfileIds.length}') : settings.combinedProfileIds.length}';

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 18, 24, 32),
          children: [
            // Top header: "کتابخانه من" + Profile dropdown + "+ باز کردن PDF"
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
                              strings['home_my_library'],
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

            // Hero "Continue Reading" card (guides to Library when finished)
            _ContinueReadingCard(
              document: heroDoc,
              progress: heroProgress,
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
              onOpenLibrary: widget.onOpenLibrary ?? _openPdf,
            ),
            const SizedBox(height: 28),

            // "اسناد اخیر" minimalist list
            Text(
              strings['home_recent'],
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 10),
            if (listDocs.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  strings['home_no_recent'],
                  style: theme.textTheme.bodySmall,
                ),
              )
            else
              Column(
                children: [
                  for (var i = 0; i < listDocs.length; i++) ...[
                    _RecentListRow(
                      document: listDocs[i],
                      onTap: () => _openDocument(
                        listDocs[i].path,
                        initialPage: listDocs[i].lastPage,
                      ),
                      onLongPress: () => _removeRecent(listDocs[i]),
                    ),
                    Divider(height: 1, color: theme.dividerColor),
                  ],
                ],
              ),
            const SizedBox(height: 30),

            // "گزیده‌های من" section
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                Text(
                  strings['home_my_highlights'],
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
                        strings['home_no_highlights'],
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
                  onTap: () => showHighlightCardSheet(
                    context: context,
                    initialText: item.text,
                    documentTitle: item.documentTitle,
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
  });

  final RecentDocument? document;
  final ReadingProgress? progress;
  final String pageWord;
  final String resumeLabel;
  final String openFirstLabel;
  final String emptyText;
  final bool fa;
  final VoidCallback onResume;
  final VoidCallback onOpenLibrary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final doc = document;
    final isCompleted = progress?.status == ReadingStatus.completed;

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
                final isWide = constraints.maxWidth >= 500;
                final title = doc.title.replaceAll(
                  RegExp(r'\.pdf$', caseSensitive: false),
                  '',
                );
                final info = Row(
                  children: [
                    Container(
                      width: 64,
                      height: 74,
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primaryContainer,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(
                        Icons.task_alt_rounded,
                        size: 36,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                    const SizedBox(width: 16),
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
                          const SizedBox(height: 6),
                          Text(
                            fa
                                ? 'برای انتخاب کتاب جدید یا دیدن صف خواندن، به کتابخانه سر بزنید.'
                                : 'Visit the library to pick a new book or check your reading queue.',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                              height: 1.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );

                final actions = Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    FilledButton.icon(
                      key: const ValueKey('home_completed_open_library'),
                      onPressed: onOpenLibrary,
                      icon: const Icon(Icons.menu_book_rounded),
                      label: Text(fa ? 'رفتن به کتابخانه' : 'Go to library'),
                    ),
                    TextButton(
                      onPressed: onResume,
                      child: Text(fa ? 'بازخوانی' : 'Read again'),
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
                      Center(child: actions),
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
                    Container(
                      width: 68,
                      height: 80,
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: theme.colorScheme.onSurface.withValues(
                            alpha: 0.7,
                          ),
                          width: 1.5,
                        ),
                      ),
                      child: Icon(
                        Icons.menu_book_rounded,
                        size: 34,
                        color: theme.colorScheme.onSurface,
                      ),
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
                            const SizedBox(height: 12),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(999),
                              child: LinearProgressIndicator(
                                value: progress!.positionFraction,
                                minHeight: 7,
                                backgroundColor: theme.dividerColor,
                                color: theme.colorScheme.primary,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                );

                final cta = FilledButton(
                  onPressed: onResume,
                  style: FilledButton.styleFrom(
                    backgroundColor: theme.colorScheme.primary,
                    foregroundColor: theme.colorScheme.onPrimary,
                    minimumSize: const Size(168, 52),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: Text(
                    resumeLabel,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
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
                      Center(child: cta),
                    ],
                  ),
                );
              },
            ),
    );
  }
}

class _RecentListRow extends StatelessWidget {
  const _RecentListRow({
    required this.document,
    required this.onTap,
    required this.onLongPress,
  });

  final RecentDocument document;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final title = document.title.replaceAll(
      RegExp(r'\.pdf$', caseSensitive: false),
      '',
    );
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 14),
        child: Row(
          children: [
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Icon(
              Icons.menu_book_outlined,
              size: 24,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}

class _HighlightCard extends StatelessWidget {
  const _HighlightCard({
    required this.item,
    required this.pageWord,
    required this.fa,
    required this.onTap,
  });

  final SavedQuoteEntry item;
  final String pageWord;
  final bool fa;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pageNum = fa
        ? toPersianDigits('${item.pageNumber}')
        : '${item.pageNumber}';
    final badgeColor = Color(item.badgeColorValue);
    final softBg = Color.lerp(badgeColor, Colors.white, 0.25) ?? badgeColor;

    return Material(
      color: theme.colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: theme.dividerColor, width: 1.1),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: softBg,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        item.text,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'Vazirmatn',
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF0F172A),
                          height: 1.5,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${item.documentTitle}  •  $pageWord $pageNum',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              Icon(
                Icons.bookmark_border_rounded,
                size: 26,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
