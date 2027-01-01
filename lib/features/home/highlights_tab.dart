import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/localization/app_strings.dart';
import '../../app/providers.dart';
import '../../core/models/app_settings.dart';
import '../../core/utils/persian_text.dart';
import '../annotations/domain/entities/hub_item.dart';
import '../highlight/highlight_card_sheet.dart';
import '../pdf_reader/pdf_document_launcher.dart';

/// Consolidated Notes, Highlights, OCR Quotes & Bookmarks Hub reusing the
/// existing `HighlightsTab` destination (no extra persistent tab).
class HighlightsTab extends ConsumerStatefulWidget {
  const HighlightsTab({
    super.key,
    this.onOpenMenu,
    this.initialDocumentId,
    this.showBackButton = false,
  });

  final VoidCallback? onOpenMenu;
  final String? initialDocumentId;
  final bool showBackButton;

  @override
  ConsumerState<HighlightsTab> createState() => _HighlightsTabState();
}

class _HighlightsTabState extends ConsumerState<HighlightsTab> {
  final TextEditingController _searchController = TextEditingController();
  final Set<String> _expandedIds = {};
  Timer? _searchDebounce;
  late HubFilter _filter = HubFilter(documentId: widget.initialDocumentId);
  List<HubItem> _items = const [];
  bool _loading = true;
  bool _searchOpen = false;
  StreamSubscription<void>? _annSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _annSub = ref.read(annotationRepositoryProvider).changes.listen((_) {
        unawaited(_reload());
      });
      unawaited(_reload());
    });
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _annSub?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    if (value.isEmpty) {
      if (_filter.searchQuery.isNotEmpty) {
        setState(() => _filter = _filter.copyWith(searchQuery: ''));
      }
      return;
    }
    _searchDebounce = Timer(const Duration(milliseconds: 160), () {
      if (!mounted || _filter.searchQuery == value) return;
      setState(() => _filter = _filter.copyWith(searchQuery: value));
    });
  }

  Future<void> _reload() async {
    final recents = ref.read(settingsControllerProvider).recentDocuments;
    final loaded = await ref
        .read(unifiedNotesHubProvider)
        .loadAll(recentDocuments: recents);
    if (!mounted) return;
    setState(() {
      _items = loaded;
      _loading = false;
    });
  }

  Future<void> _editNote(HubItem item, bool fa) async {
    final controller = TextEditingController(text: item.userText);
    final updated = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(fa ? 'ویرایش یادداشت' : 'Edit note'),
        content: TextField(
          controller: controller,
          maxLines: 5,
          minLines: 2,
          autofocus: true,
          decoration: InputDecoration(
            hintText: fa ? 'متن یادداشت…' : 'Note text…',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(fa ? 'انصراف' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text),
            child: Text(fa ? 'ذخیره' : 'Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (updated == null) return;
    await ref.read(unifiedNotesHubProvider).updateNoteText(item, updated);
    await _reload();
  }

  Future<void> _deleteItem(HubItem item, bool fa) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(fa ? 'حذف مورد' : 'Delete item'),
        content: Text(
          fa
              ? 'این مورد از فهرست و فایل مربوطه حذف می‌شود.'
              : 'This item will be removed from the hub and document.',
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
            child: Text(fa ? 'حذف' : 'Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await ref.read(unifiedNotesHubProvider).deleteItem(item);
    await _reload();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(fa ? 'مورد حذف شد.' : 'Item deleted.')),
      );
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final fa = ref.watch(
      settingsControllerProvider.select((s) => s.language == AppLanguage.fa),
    );
    // Keep highlights & OCR quotes reactive when Reader creates/deletes items.
    ref.listen(savedQuotesProvider, (_, _) {
      unawaited(_reload());
    });

    final theme = Theme.of(context);
    final visible = applyHubFilterAndSort(_items, _filter);
    final docsMap = <String, String>{};
    for (final item in _items) {
      docsMap[item.documentId] = item.documentTitle;
    }
    final colors = <int>{
      for (final item in _items)
        if (item.colorValue != null) item.colorValue!,
    };

    String kindLabel(HubItemKind kind) => switch (kind) {
      HubItemKind.note => fa ? 'یادداشت' : 'Note',
      HubItemKind.highlight => fa ? 'هایلایت' : 'Highlight',
      HubItemKind.ocrQuote => fa ? 'نقل‌قول OCR' : 'OCR Quote',
      HubItemKind.bookmark => fa ? 'نشانک' : 'Bookmark',
    };

    return Scaffold(
      resizeToAvoidBottomInset: false,
      appBar: widget.showBackButton
          ? AppBar(
              title: Text(
                fa ? 'یادداشت‌ها و هایلایت‌ها' : 'Notes & Highlights',
              ),
            )
          : null,
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _reload,
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 32),
            itemCount: (_loading || visible.isEmpty) ? 2 : visible.length + 1,
            itemBuilder: (context, index) {
              if (index == 0) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!widget.showBackButton)
                      Row(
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
                              fa
                                  ? 'یادداشت‌ها و هایلایت‌ها'
                                  : 'Notes & Highlights',
                              style: theme.textTheme.headlineMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: fa ? 'جست‌وجو' : 'Search',
                            onPressed: () =>
                                setState(() => _searchOpen = !_searchOpen),
                            icon: Icon(
                              _searchOpen
                                  ? Icons.close_rounded
                                  : Icons.search_rounded,
                            ),
                          ),
                        ],
                      ),
                    if (_searchOpen || widget.showBackButton) ...[
                      const SizedBox(height: 10),
                      TextField(
                        controller: _searchController,
                        onChanged: _onSearchChanged,
                        decoration: InputDecoration(
                          hintText: fa
                              ? 'جست‌وجو در یادداشت و متن هایلایت…'
                              : 'Search notes and excerpts…',
                          prefixIcon: const Icon(Icons.search_rounded),
                          suffixIcon: _filter.searchQuery.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: fa ? 'پاک کردن' : 'Clear',
                                  onPressed: () {
                                    _searchController.clear();
                                    setState(
                                      () => _filter = _filter.copyWith(
                                        searchQuery: '',
                                      ),
                                    );
                                  },
                                  icon: const Icon(Icons.close_rounded),
                                ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final entry in [
                            (null, fa ? 'همه' : 'All'),
                            (HubItemKind.note, fa ? 'یادداشت‌ها' : 'Notes'),
                            (
                              HubItemKind.highlight,
                              fa ? 'هایلایت‌ها' : 'Highlights',
                            ),
                            (
                              HubItemKind.bookmark,
                              fa ? 'نشانک‌ها' : 'Bookmarks',
                            ),
                          ])
                            Padding(
                              padding: const EdgeInsetsDirectional.only(end: 8),
                              child: ChoiceChip(
                                label: Text(entry.$2),
                                selected: _filter.kind == entry.$1,
                                onSelected: (_) => setState(
                                  () => _filter = _filter.copyWith(
                                    kind: entry.$1,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (docsMap.isNotEmpty)
                          DropdownButton<String?>(
                            value: docsMap.containsKey(_filter.documentId)
                                ? _filter.documentId
                                : null,
                            hint: Text(fa ? 'فیلتر کتاب' : 'Book filter'),
                            onChanged: (v) => setState(
                              () => _filter = _filter.copyWith(documentId: v),
                            ),
                            items: [
                              DropdownMenuItem<String?>(
                                value: null,
                                child: Text(fa ? 'همه کتاب‌ها' : 'All books'),
                              ),
                              for (final e in docsMap.entries)
                                DropdownMenuItem<String?>(
                                  value: e.key,
                                  child: Text(
                                    e.value,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                          ),
                        DropdownButton<HubSortOrder>(
                          value: _filter.sort,
                          onChanged: (v) {
                            if (v != null) {
                              setState(
                                () => _filter = _filter.copyWith(sort: v),
                              );
                            }
                          },
                          items: [
                            DropdownMenuItem(
                              value: HubSortOrder.recent,
                              child: Text(fa ? 'تازه‌ترین' : 'Newest'),
                            ),
                            DropdownMenuItem(
                              value: HubSortOrder.oldest,
                              child: Text(fa ? 'قدیمی‌ترین' : 'Oldest'),
                            ),
                            DropdownMenuItem(
                              value: HubSortOrder.sourceOrder,
                              child: Text(fa ? 'ترتیب صفحه' : 'Source order'),
                            ),
                          ],
                        ),
                        for (final colorVal in colors)
                          GestureDetector(
                            onTap: () => setState(
                              () => _filter = _filter.copyWith(
                                colorValue: _filter.colorValue == colorVal
                                    ? null
                                    : colorVal,
                              ),
                            ),
                            child: Semantics(
                              label: fa ? 'فیلتر رنگ' : 'Color filter',
                              selected: _filter.colorValue == colorVal,
                              child: Container(
                                width: 26,
                                height: 26,
                                decoration: BoxDecoration(
                                  color: Color(colorVal),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: _filter.colorValue == colorVal
                                        ? theme.colorScheme.onSurface
                                        : theme.dividerColor,
                                    width: _filter.colorValue == colorVal
                                        ? 2.4
                                        : 1.0,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        if (_filter.hasActiveFilters)
                          TextButton(
                            onPressed: () {
                              _searchController.clear();
                              setState(
                                () => _filter = HubFilter(sort: _filter.sort),
                              );
                            },
                            child: Text(
                              fa ? 'پاک کردن فیلتر' : 'Clear filters',
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                  ],
                );
              }

              if (_loading) {
                return const Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: CircularProgressIndicator(),
                  ),
                );
              }

              if (visible.isEmpty) {
                return Container(
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: theme.dividerColor),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.bookmark_border_rounded,
                        size: 30,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          _filter.hasActiveFilters
                              ? (fa
                                    ? 'موردی با این فیلترها پیدا نشد.'
                                    : 'No items match the active filters.')
                              : strings['home_no_highlights'],
                          style: theme.textTheme.bodyLarge?.copyWith(
                            height: 1.6,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }

              final item = visible[index - 1];
              final isExpanded = _expandedIds.contains(item.id);
              final pageLabel = fa
                  ? toPersianDigits('${item.sourcePage}')
                  : '${item.sourcePage}';

              return Card(
                margin: const EdgeInsets.only(bottom: 12),
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(color: theme.dividerColor),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          if (item.colorValue != null) ...[
                            Container(
                              width: 10,
                              height: 10,
                              decoration: BoxDecoration(
                                color: Color(item.colorValue!),
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 8),
                          ],
                          Expanded(
                            child: Text(
                              '${item.documentTitle} · ${strings['page']} $pageLabel · ${kindLabel(item.kind)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          PopupMenuButton<String>(
                            tooltip: strings['reader_menu'],
                            onSelected: (action) {
                              if (action == 'edit') {
                                unawaited(_editNote(item, fa));
                              } else if (action == 'card') {
                                unawaited(
                                  showHighlightCardSheet(
                                    context: context,
                                    initialText: item.displayPrimary,
                                    documentTitle: item.documentTitle,
                                    pageNumber: item.sourcePage,
                                  ),
                                );
                              } else if (action == 'delete') {
                                unawaited(_deleteItem(item, fa));
                              }
                            },
                            itemBuilder: (_) => [
                              if (item.kind == HubItemKind.note ||
                                  item.kind == HubItemKind.bookmark)
                                PopupMenuItem(
                                  value: 'edit',
                                  child: Text(
                                    fa ? 'ویرایش یادداشت' : 'Edit note',
                                  ),
                                ),
                              PopupMenuItem(
                                value: 'card',
                                child: Text(
                                  fa
                                      ? 'ساخت کارت نقل‌قول'
                                      : 'Create quote card',
                                ),
                              ),
                              PopupMenuItem(
                                value: 'delete',
                                child: Text(fa ? 'حذف' : 'Delete'),
                              ),
                            ],
                          ),
                        ],
                      ),
                      if (item.originalQuote.trim().isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          '«${item.originalQuote.trim()}»',
                          maxLines: isExpanded ? null : 3,
                          overflow: isExpanded ? null : TextOverflow.ellipsis,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            height: 1.6,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                      if (item.userText.trim().isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          item.userText.trim(),
                          maxLines: isExpanded ? null : 3,
                          overflow: isExpanded ? null : TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                            height: 1.5,
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        alignment: WrapAlignment.spaceBetween,
                        children: [
                          if (item.isLong)
                            TextButton(
                              onPressed: () => setState(() {
                                if (isExpanded) {
                                  _expandedIds.remove(item.id);
                                } else {
                                  _expandedIds.add(item.id);
                                }
                              }),
                              child: Text(
                                isExpanded
                                    ? (fa ? 'بستن' : 'Show less')
                                    : (fa ? 'نمایش کامل' : 'Show more'),
                              ),
                            ),
                          TextButton.icon(
                            onPressed: () {
                              final rects = item.targetRects
                                  .map(
                                    (r) => Rect.fromLTRB(
                                      r.left,
                                      r.top,
                                      r.right,
                                      r.bottom,
                                    ),
                                  )
                                  .toList(growable: false);
                              PdfDocumentLauncher.openDocument(
                                context,
                                path: item.documentPath,
                                initialPage: item.sourcePage,
                                initialAnchorRects: rects.isEmpty
                                    ? null
                                    : rects,
                                initialAnchorText:
                                    item.originalQuote.trim().isEmpty
                                    ? null
                                    : item.originalQuote.trim(),
                              );
                            },
                            icon: const Icon(
                              Icons.open_in_new_rounded,
                              size: 18,
                            ),
                            label: Text(fa ? 'برو به صفحه' : 'Go to page'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
