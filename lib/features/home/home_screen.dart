import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';

import '../../app/localization/app_strings.dart';
import '../../app/providers.dart';
import '../../core/models/accessibility_profile.dart';
import '../../core/models/app_settings.dart';
import '../../core/utils/persian_text.dart';
import '../highlight/highlight_card_sheet.dart';
import '../magnifier/magnifier_screen.dart';
import '../pdf_reader/pdf_highlights.dart';
import '../pdf_reader/reader_screen.dart';
import '../pdf_reader/region_ocr.dart';
import '../settings/settings_screen.dart';

class _SavedHighlightItem {
  const _SavedHighlightItem({
    required this.text,
    required this.documentTitle,
    required this.pageNumber,
    required this.badgeColor,
  });

  final String text;
  final String documentTitle;
  final int pageNumber;
  final Color badgeColor;
}

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({
    super.key,
    this.onOpenMagnifier,
    this.onOpenSettings,
    this.onOpenHighlights,
    this.onOpenMenu,
  });

  final VoidCallback? onOpenMagnifier;
  final VoidCallback? onOpenSettings;
  final VoidCallback? onOpenHighlights;
  final VoidCallback? onOpenMenu;

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  bool _picking = false;
  List<_SavedHighlightItem> _highlights = const [];
  StreamSubscription<List<SharedMediaFile>>? _shareSubscription;

  @override
  void initState() {
    super.initState();
    _initShareSheet();
    _loadHighlights();
    PdfHighlightStore.revision.addListener(_onHighlightsChanged);
    RegionQuoteStore.revision.addListener(_onHighlightsChanged);
  }

  void _onHighlightsChanged() {
    if (!mounted) return;
    unawaited(_loadHighlights());
  }

  @override
  void dispose() {
    PdfHighlightStore.revision.removeListener(_onHighlightsChanged);
    RegionQuoteStore.revision.removeListener(_onHighlightsChanged);
    _shareSubscription?.cancel();
    super.dispose();
  }

  String _titleFromPath(String path) {
    final cleaned = path.split(RegExp(r'[/\\]')).last;
    return cleaned.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '');
  }

  String _titleForDocumentId(String documentId, List<RecentDocument> recents) {
    for (final doc in recents) {
      if (doc.path == documentId || doc.title == documentId) {
        return doc.title.replaceAll(
          RegExp(r'\.pdf$', caseSensitive: false),
          '',
        );
      }
    }
    if (documentId.contains('/') || documentId.contains('\\')) {
      return _titleFromPath(documentId);
    }
    return documentId;
  }

  Future<void> _loadHighlights() async {
    final recents = ref.read(settingsControllerProvider).recentDocuments;
    final items = <_SavedHighlightItem>[];

    try {
      final pdfHighlights = await PdfHighlightStore.loadAll();
      for (final h in pdfHighlights) {
        final trimmed = h.text.trim();
        if (trimmed.isEmpty) continue;
        items.add(
          _SavedHighlightItem(
            text: trimmed,
            documentTitle: _titleForDocumentId(h.documentId, recents),
            pageNumber: h.pageNumber,
            badgeColor: Color(h.color),
          ),
        );
      }
    } catch (_) {}

    try {
      final quotes = await RegionQuoteStore.loadAll();
      const palette = [Color(0xFFFDE047), Color(0xFFBBF7D0)];
      for (var i = 0; i < quotes.length; i++) {
        final q = quotes[i];
        final trimmed = q.text.trim();
        if (trimmed.isEmpty) continue;
        items.add(
          _SavedHighlightItem(
            text: trimmed,
            documentTitle: _titleFromPath(q.path),
            pageNumber: q.page,
            badgeColor: palette[i % palette.length],
          ),
        );
      }
    } catch (_) {}

    if (mounted) {
      setState(() => _highlights = items);
    }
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
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['pdf'],
      );
      final path = files.isEmpty ? null : files.first.path;
      if (path == null || path.isEmpty || !mounted) return;
      await _openDocument(path);
    } catch (_) {
      if (!mounted) return;
      _showMessage(context.strings['home_choose_pdf_failed']);
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _openDocument(String path, {int initialPage = 1}) async {
    if (!kIsWeb && !File(path).existsSync()) {
      _showMessage(context.strings['home_file_missing']);
      return;
    }
    final name = path.split(RegExp(r'[/\\]')).last;
    _showMessage('${context.strings['home_file_opened']} $name');
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            ReaderScreen(path: path, title: name, initialPage: initialPage),
      ),
    );
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _removeRecent(RecentDocument document) async {
    final strings = context.strings;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        final scheme = Theme.of(context).colorScheme;
        return AlertDialog(
          title: Text(strings['home_remove']),
          content: Text(document.title),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(strings['cancel']),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              style: FilledButton.styleFrom(
                backgroundColor: scheme.error,
                foregroundColor: scheme.onError,
              ),
              child: Text(strings['home_remove']),
            ),
          ],
        );
      },
    );
    if (confirmed == true) {
      await ref
          .read(settingsControllerProvider.notifier)
          .removeRecent(document.path);
      if (mounted) {
        _showMessage(strings['home_recent_removed']);
      }
    }
  }

  Future<void> _showProfilePicker() async {
    final strings = context.strings;
    final settings = ref.read(settingsControllerProvider);
    final fa = settings.language == AppLanguage.fa;
    final theme = Theme.of(context);

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(strings['home_profiles'], style: theme.textTheme.titleLarge),
              const SizedBox(height: 12),
              for (final profile in AccessibilityProfile.all)
                ListTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  selected: settings.profileId == profile.id,
                  leading: Icon(
                    profile.id == 'lowVision'
                        ? Icons.visibility_rounded
                        : profile.id == 'elderly'
                        ? Icons.elderly_rounded
                        : profile.id == 'focus'
                        ? Icons.menu_book_rounded
                        : Icons.tune_rounded,
                  ),
                  title: Text(profile.label(fa)),
                  subtitle: Text(profile.description(fa)),
                  trailing: settings.profileId == profile.id
                      ? Icon(
                          Icons.check_circle_rounded,
                          color: theme.colorScheme.primary,
                        )
                      : null,
                  onTap: () async {
                    Navigator.pop(sheetContext);
                    await ref
                        .read(settingsControllerProvider.notifier)
                        .applyProfile(profile.id);
                    if (mounted) {
                      _showMessage(
                        '${strings['home_profile_changed']} ${profile.label(fa)}',
                      );
                    }
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _showAllHighlights() {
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
                child: _highlights.isEmpty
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
                        itemCount: _highlights.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 12),
                        itemBuilder: (context, index) {
                          final item = _highlights[index];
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
    final fa = settings.language == AppLanguage.fa;
    final theme = Theme.of(context);
    final recent = settings.recentDocuments;
    final heroDoc = recent.isNotEmpty ? recent.first : null;
    final listDocs = recent.length > 1 ? recent.sublist(1) : recent;
    final previewHighlights = _highlights.length > 2
        ? _highlights.sublist(0, 2)
        : _highlights;
    final profileLabel = AccessibilityProfile.byId(settings.profileId)
        .label(fa);

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 18, 24, 32),
          children: [
            // Top header: "کتابخانه من" + Profile dropdown + "+ باز کردن PDF"
            Row(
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
                                Icons.settings_outlined,
                                size: 18,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                '${strings['home_profile_prefix']} $profileLabel',
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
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
                const SizedBox(width: 12),
                OutlinedButton.icon(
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
                ),
              ],
            ),
            const SizedBox(height: 22),

            // Hero "Continue Reading" card
            _ContinueReadingCard(
              document: heroDoc,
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
            Row(
              children: [
                Expanded(
                  child: Text(
                    strings['home_my_highlights'],
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (_highlights.isNotEmpty)
                  TextButton.icon(
                    onPressed: widget.onOpenHighlights ?? _showAllHighlights,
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
    required this.pageWord,
    required this.resumeLabel,
    required this.openFirstLabel,
    required this.emptyText,
    required this.fa,
    required this.onResume,
  });

  final RecentDocument? document;
  final String pageWord;
  final String resumeLabel;
  final String openFirstLabel;
  final String emptyText;
  final bool fa;
  final VoidCallback onResume;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final doc = document;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: theme.dividerColor, width: 1.2),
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
          : LayoutBuilder(
              builder: (context, constraints) {
                final isWide = constraints.maxWidth >= 500;
                final pageNum = fa
                    ? toPersianDigits('${doc.lastPage}')
                    : '${doc.lastPage}';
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
                            '$pageWord $pageNum',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 12),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(999),
                            child: LinearProgressIndicator(
                              value: ((doc.lastPage % 10) + 1) / 12,
                              minHeight: 7,
                              backgroundColor: theme.dividerColor,
                              color: theme.colorScheme.primary,
                            ),
                          ),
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

  final _SavedHighlightItem item;
  final String pageWord;
  final bool fa;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pageNum = fa
        ? toPersianDigits('${item.pageNumber}')
        : '${item.pageNumber}';
    final softBg =
        Color.lerp(item.badgeColor, Colors.white, 0.25) ?? item.badgeColor;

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
