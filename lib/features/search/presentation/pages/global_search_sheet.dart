import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/providers.dart';
import '../../../../core/models/app_settings.dart';
import '../../../../core/utils/hash_utils.dart';
import '../../../../core/utils/persian_text.dart';
import '../../../annotations/domain/entities/hub_item.dart';
import '../../../pdf_reader/pdf_document_launcher.dart';
import '../../domain/entities/search_models.dart';
import '../../domain/persian_search_normalizer.dart';

Future<void> showGlobalSearchSheet(
  BuildContext context, {
  String initialQuery = '',
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _GlobalSearchSheet(initialQuery: initialQuery),
  );
}

enum _SearchTab { all, books, passages, notes }

class _GlobalSearchSheet extends ConsumerStatefulWidget {
  const _GlobalSearchSheet({required this.initialQuery});

  final String initialQuery;

  @override
  ConsumerState<_GlobalSearchSheet> createState() => _GlobalSearchSheetState();
}

class _GlobalSearchSheetState extends ConsumerState<_GlobalSearchSheet> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialQuery,
  );
  final FocusNode _searchFocusNode = FocusNode();
  Timer? _debounce;
  Animation<double>? _routeAnimation;
  bool _focusScheduled = false;
  String _query = '';
  _SearchTab _tab = _SearchTab.all;
  int _passageLimit = 25;
  int _searchToken = 0;
  int _unindexedCount = 0;
  bool _searching = false;
  List<HubItem>? _cachedNotes;
  List<GlobalSearchResult> _books = const [];
  List<GlobalSearchResult> _passages = const [];
  List<GlobalSearchResult> _notes = const [];

  @override
  void initState() {
    super.initState();
    final recents = ref.read(settingsControllerProvider).recentDocuments;
    final indexRepo = ref.read(searchIndexRepositoryProvider);
    final progressRepo = ref.read(readingProgressRepositoryProvider);
    _unindexedCount = recents.where((d) {
      final id =
          progressRepo.findByPathSync(d.path)?.documentId ?? sha256Hex(d.path);
      return indexRepo.indexedPageCount(id) == 0;
    }).length;
    if (widget.initialQuery.trim().isNotEmpty) {
      _query = widget.initialQuery;
      WidgetsBinding.instance.addPostFrameCallback((_) => _runSearch());
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_focusScheduled) return;
    _focusScheduled = true;
    final anim = ModalRoute.of(context)?.animation;
    if (anim == null || anim.status == AnimationStatus.completed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _searchFocusNode.requestFocus();
      });
    } else {
      _routeAnimation = anim;
      anim.addStatusListener(_onRouteAnimationStatus);
    }
  }

  void _onRouteAnimationStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      _routeAnimation?.removeStatusListener(_onRouteAnimationStatus);
      _routeAnimation = null;
      if (mounted) _searchFocusNode.requestFocus();
    }
  }

  @override
  void dispose() {
    _routeAnimation?.removeStatusListener(_onRouteAnimationStatus);
    _debounce?.cancel();
    _searchFocusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    setState(() {
      _query = value;
      _passageLimit = 25;
    });
    if (value.trim().isEmpty) {
      setState(() {
        _books = const [];
        _passages = const [];
        _notes = const [];
        _searching = false;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 260), _runSearch);
  }

  Future<void> _runSearch() async {
    final token = ++_searchToken;
    final rawQuery = _query.trim();
    if (rawQuery.isEmpty) return;

    setState(() => _searching = true);
    // Yield one frame so the loading state / IME frame paints cleanly before
    // scanning offline book titles and indexed passages.
    await Future<void>.delayed(Duration.zero);
    if (!mounted || token != _searchToken) return;

    final settings = ref.read(settingsControllerProvider);
    final progressRepo = ref.read(readingProgressRepositoryProvider);
    final indexRepo = ref.read(searchIndexRepositoryProvider);
    final hubService = ref.read(unifiedNotesHubProvider);
    final deviceFiles = ref.read(deviceLibraryControllerProvider).files;
    final recents = settings.recentDocuments;

    // 1. Books (titles across recent library + discovered device PDFs)
    final bookHits = <GlobalSearchResult>[];
    final seenPaths = <String>{};
    for (final doc in recents) {
      seenPaths.add(doc.path);
      final cleanTitle = doc.title.replaceAll(
        RegExp(r'\.pdf$', caseSensitive: false),
        '',
      );
      final hits = findNormalizedMatches(cleanTitle, rawQuery, maxMatches: 1);
      if (hits.isEmpty) continue;
      final docId =
          progressRepo.findByPathSync(doc.path)?.documentId ??
          sha256Hex(doc.path);
      bookHits.add(
        GlobalSearchResult(
          kind: GlobalSearchResultKind.book,
          documentId: docId,
          documentTitle: cleanTitle,
          documentPath: doc.path,
          snippet: cleanTitle,
          matchStart: hits.first.start,
          matchEnd: hits.first.end,
        ),
      );
    }
    for (final f in deviceFiles) {
      if (!seenPaths.add(f.path)) continue;
      final cleanTitle = f.displayTitle;
      final hits = findNormalizedMatches(cleanTitle, rawQuery, maxMatches: 1);
      if (hits.isEmpty) continue;
      final docId =
          progressRepo.findByPathSync(f.path)?.documentId ?? sha256Hex(f.path);
      bookHits.add(
        GlobalSearchResult(
          kind: GlobalSearchResultKind.book,
          documentId: docId,
          documentTitle: cleanTitle,
          documentPath: f.path,
          snippet: f.folder.isNotEmpty
              ? '$cleanTitle · ${f.folder}'
              : cleanTitle,
          matchStart: hits.first.start,
          matchEnd: hits.first.end,
        ),
      );
    }

    // 2. Indexed passages (digital + OCR already extracted offline)
    String titleForDoc(String docId) {
      final p = progressRepo.findByIdSync(docId);
      for (final d in recents) {
        if (d.path == p?.lastPath || sha256Hex(d.path) == docId) {
          return d.title.replaceAll(
            RegExp(r'\.pdf$', caseSensitive: false),
            '',
          );
        }
      }
      return p?.lastPath.split(RegExp(r'[/\\]')).last ?? docId;
    }

    String pathForDoc(String docId) {
      final p = progressRepo.findByIdSync(docId);
      if (p != null && p.lastPath.isNotEmpty) return p.lastPath;
      for (final d in recents) {
        if (sha256Hex(d.path) == docId) return d.path;
      }
      return '';
    }

    final passageHits = indexRepo.searchPassages(
      rawQuery,
      titleForDoc: titleForDoc,
      pathForDoc: pathForDoc,
      limit: _passageLimit,
    );

    // 3. Notes & Highlights (cached per sheet open to avoid re-hashing PDFs
    // on every search query).
    final allNotes = _cachedNotes ??= await hubService.loadAll(
      recentDocuments: recents,
    );
    if (!mounted || token != _searchToken) return;
    final filteredNotes = applyHubFilterAndSort(
      allNotes,
      HubFilter(searchQuery: rawQuery),
    );
    final noteHits = <GlobalSearchResult>[];
    for (final n in filteredNotes.take(40)) {
      final target =
          n.userText.isNotEmpty &&
              findNormalizedMatches(n.userText, rawQuery).isNotEmpty
          ? n.userText
          : n.originalQuote;
      final hits = findNormalizedMatches(target, rawQuery, maxMatches: 1);
      final snip = hits.isNotEmpty
          ? buildHighlightedSnippet(target, hits.first.start, hits.first.end)
          : (snippet: target, start: 0, end: 0);
      noteHits.add(
        GlobalSearchResult(
          kind: GlobalSearchResultKind.note,
          documentId: n.documentId,
          documentTitle: n.documentTitle,
          documentPath: n.documentPath,
          sourcePage: n.sourcePage,
          snippet: snip.snippet,
          matchStart: snip.start,
          matchEnd: snip.end,
          noteId: n.id,
        ),
      );
    }

    setState(() {
      _books = bookHits;
      _passages = passageHits;
      _notes = noteHits;
      _searching = false;
    });
  }

  TextSpan _buildHighlightedSpan(
    String text,
    int start,
    int end,
    TextStyle base,
    Color highlightBg,
  ) {
    if (start < 0 || end <= start || end > text.length) {
      return TextSpan(text: text, style: base);
    }
    return TextSpan(
      style: base,
      children: [
        if (start > 0) TextSpan(text: text.substring(0, start)),
        TextSpan(
          text: text.substring(start, end),
          style: base.copyWith(
            backgroundColor: highlightBg,
            fontWeight: FontWeight.w800,
          ),
        ),
        if (end < text.length) TextSpan(text: text.substring(end)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final fa = ref.watch(settingsControllerProvider).language == AppLanguage.fa;
    final theme = Theme.of(context);
    final unindexedCount = _unindexedCount;

    final visible = <GlobalSearchResult>[
      if (_tab == _SearchTab.all || _tab == _SearchTab.books) ..._books,
      if (_tab == _SearchTab.all || _tab == _SearchTab.passages) ..._passages,
      if (_tab == _SearchTab.all || _tab == _SearchTab.notes) ..._notes,
    ];

    return SafeArea(
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.88,
        minChildSize: 0.5,
        maxChildSize: 0.96,
        builder: (context, scrollController) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
              child: TextField(
                controller: _controller,
                focusNode: _searchFocusNode,
                onChanged: _onQueryChanged,
                decoration: InputDecoration(
                  hintText: fa
                      ? 'جست‌وجو در کتاب‌ها، متن استخراج‌شده و یادداشت‌ها…'
                      : 'Search books, extracted text, and notes…',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          tooltip: fa ? 'پاک کردن' : 'Clear',
                          onPressed: () {
                            _controller.clear();
                            _onQueryChanged('');
                          },
                          icon: const Icon(Icons.close_rounded),
                        ),
                ),
              ),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  for (final entry in [
                    (_SearchTab.all, fa ? 'همه' : 'All'),
                    (
                      _SearchTab.books,
                      fa
                          ? 'کتاب‌ها (${toPersianDigits('${_books.length}')})'
                          : 'Books (${_books.length})',
                    ),
                    (
                      _SearchTab.passages,
                      fa
                          ? 'متن کتاب‌ها (${toPersianDigits('${_passages.length}')})'
                          : 'Passages (${_passages.length})',
                    ),
                    (
                      _SearchTab.notes,
                      fa
                          ? 'یادداشت‌ها (${toPersianDigits('${_notes.length}')})'
                          : 'Notes (${_notes.length})',
                    ),
                  ])
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: ChoiceChip(
                        label: Text(entry.$2),
                        selected: _tab == entry.$1,
                        onSelected: (_) => setState(() => _tab = entry.$1),
                      ),
                    ),
                ],
              ),
            ),
            if (unindexedCount > 0)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 2),
                child: Text(
                  fa
                      ? 'متن ${toPersianDigits('$unindexedCount')} فایل هنوز استخراج نشده؛ صفحات پس از باز کردن یا OCR در جست‌وجو ظاهر می‌شوند.'
                      : '$unindexedCount file(s) not indexed yet; pages appear after opening or OCR.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            const Divider(height: 16),
            Expanded(
              child: _searching
                  ? const Center(child: CircularProgressIndicator())
                  : _query.trim().isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          fa
                              ? 'جست‌وجوی کاملاً آفلاین بدون خروج هیچ داده‌ای از دستگاه.'
                              : 'Completely offline search. Nothing leaves your device.',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    )
                  : visible.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          fa
                              ? 'نتیجه‌ای پیدا نشد.'
                              : 'No matching results found.',
                          style: theme.textTheme.bodyLarge,
                        ),
                      ),
                    )
                  : ListView.builder(
                      controller: scrollController,
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                      itemCount: visible.length,
                      itemBuilder: (context, idx) {
                        final item = visible[idx];
                        final icon = switch (item.kind) {
                          GlobalSearchResultKind.book =>
                            Icons.menu_book_rounded,
                          GlobalSearchResultKind.passage =>
                            Icons.article_outlined,
                          GlobalSearchResultKind.note =>
                            Icons.sticky_note_2_outlined,
                        };
                        final pageLabel = item.sourcePage != null
                            ? (fa
                                  ? ' · صفحهٔ ${toPersianDigits('${item.sourcePage}')}'
                                  : ' · Page ${item.sourcePage}')
                            : '';
                        return Card(
                          margin: const EdgeInsets.only(bottom: 10),
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                            side: BorderSide(color: theme.dividerColor),
                          ),
                          child: ListTile(
                            leading: Icon(
                              icon,
                              color: theme.colorScheme.primary,
                            ),
                            title: Text(
                              '${item.documentTitle}$pageLabel',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            subtitle: RichText(
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              text: _buildHighlightedSpan(
                                item.snippet,
                                item.matchStart,
                                item.matchEnd,
                                theme.textTheme.bodyMedium!,
                                theme.colorScheme.primaryContainer,
                              ),
                            ),
                            onTap: item.documentPath.isEmpty
                                ? null
                                : () {
                                    Navigator.of(context).pop();
                                    PdfDocumentLauncher.openDocument(
                                      context,
                                      path: item.documentPath,
                                      initialPage: item.sourcePage ?? 1,
                                      initialAnchorText: item.sourcePage != null
                                          ? item.snippet
                                                .replaceAll('…', '')
                                                .trim()
                                          : null,
                                    );
                                  },
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
