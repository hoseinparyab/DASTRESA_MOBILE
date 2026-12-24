import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/localization/app_strings.dart';
import '../../app/providers.dart';
import '../../core/models/app_settings.dart';
import '../../core/utils/persian_text.dart';
import '../highlight/highlight_card_sheet.dart';
import '../pdf_reader/pdf_highlights.dart';
import '../pdf_reader/region_ocr.dart';

class _QuoteEntry {
  const _QuoteEntry({
    required this.text,
    required this.title,
    required this.page,
    required this.color,
  });

  final String text;
  final String title;
  final int page;
  final Color color;
}

class HighlightsTab extends ConsumerStatefulWidget {
  const HighlightsTab({super.key, this.onOpenMenu});

  final VoidCallback? onOpenMenu;

  @override
  ConsumerState<HighlightsTab> createState() => _HighlightsTabState();
}

class _HighlightsTabState extends ConsumerState<HighlightsTab> {
  List<_QuoteEntry> _items = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  String _cleanTitle(String raw) {
    final name = raw.split(RegExp(r'[/\\]')).last;
    return name.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '');
  }

  Future<void> _load() async {
    final recents = ref.read(settingsControllerProvider).recentDocuments;
    final list = <_QuoteEntry>[];

    try {
      final pdfHighlights = await PdfHighlightStore.loadAll();
      for (final h in pdfHighlights) {
        if (h.text.trim().isEmpty) continue;
        String docTitle = _cleanTitle(h.documentId);
        for (final doc in recents) {
          if (doc.path == h.documentId || doc.title == h.documentId) {
            docTitle = _cleanTitle(doc.title);
            break;
          }
        }
        list.add(
          _QuoteEntry(
            text: h.text.trim(),
            title: docTitle,
            page: h.pageNumber,
            color: Color(h.color),
          ),
        );
      }
    } catch (_) {}

    try {
      final quotes = await RegionQuoteStore.loadAll();
      const colors = [Color(0xFFFDE047), Color(0xFFBBF7D0)];
      for (var i = 0; i < quotes.length; i++) {
        final q = quotes[i];
        if (q.text.trim().isEmpty) continue;
        list.add(
          _QuoteEntry(
            text: q.text.trim(),
            title: _cleanTitle(q.path),
            page: q.page,
            color: colors[i % colors.length],
          ),
        );
      }
    } catch (_) {}

    if (mounted) {
      setState(() {
        _items = list;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final settings = ref.watch(settingsControllerProvider);
    final fa = settings.language == AppLanguage.fa;
    final theme = Theme.of(context);

    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 18, 24, 32),
            children: [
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
                      strings['home_my_highlights'],
                      style: theme.textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              if (_loading)
                const Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: CircularProgressIndicator(),
                  ),
                )
              else if (_items.isEmpty)
                Container(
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
                        size: 32,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          strings['home_no_highlights'],
                          style: theme.textTheme.bodyLarge?.copyWith(height: 1.6),
                        ),
                      ),
                    ],
                  ),
                )
              else
                for (final item in _items) ...[
                  Material(
                    color: theme.colorScheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(16),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => showHighlightCardSheet(
                        context: context,
                        initialText: item.text,
                        documentTitle: item.title,
                        pageNumber: item.page,
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 16,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: theme.dividerColor,
                            width: 1.1,
                          ),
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
                                      color: Color.lerp(
                                            item.color,
                                            Colors.white,
                                            0.25,
                                          ) ??
                                          item.color,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      item.text,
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
                                    '${item.title}  •  ${strings['page']} ${fa ? toPersianDigits('${item.page}') : '${item.page}'}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color:
                                          theme.colorScheme.onSurfaceVariant,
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
                  ),
                  const SizedBox(height: 12),
                ],
            ],
          ),
        ),
      ),
    );
  }
}
