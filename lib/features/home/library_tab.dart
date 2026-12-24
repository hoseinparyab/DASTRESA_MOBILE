import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/localization/app_strings.dart';
import '../../app/providers.dart';
import '../../core/models/app_settings.dart';
import '../../core/utils/persian_text.dart';
import '../pdf_reader/reader_screen.dart';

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
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['pdf'],
      );
      final path = files.isEmpty ? null : files.first.path;
      if (path == null || path.isEmpty || !mounted) return;
      await _openDocument(path);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(context.strings['home_choose_pdf_failed'])),
        );
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _openDocument(String path, {int initialPage = 1}) async {
    if (!kIsWeb && !File(path).existsSync()) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(context.strings['home_file_missing'])),
        );
      return;
    }
    final name = path.split(RegExp(r'[/\\]')).last;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ReaderScreen(
          path: path,
          title: name,
          initialPage: initialPage,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _removeRecent(RecentDocument doc) async {
    final strings = context.strings;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        final scheme = Theme.of(context).colorScheme;
        return AlertDialog(
          title: Text(strings['home_remove']),
          content: Text(doc.title),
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
      await ref.read(settingsControllerProvider.notifier).removeRecent(doc.path);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final settings = ref.watch(settingsControllerProvider);
    final fa = settings.language == AppLanguage.fa;
    final theme = Theme.of(context);
    final allDocs = settings.recentDocuments;
    final q = _query.trim().toLowerCase();
    final docs = q.isEmpty
        ? allDocs
        : allDocs.where((d) => d.title.toLowerCase().contains(q)).toList();

    return Scaffold(
      body: SafeArea(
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
                    strings['library_tab'],
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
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
                  ),
                  icon: Icon(
                    Icons.note_add_outlined,
                    color: theme.colorScheme.primary,
                  ),
                  label: Text(strings['home_open_pdf']),
                ),
              ],
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _searchController,
              onChanged: (v) => setState(() => _query = v),
              decoration: InputDecoration(
                hintText: strings['home_search_hint'],
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: strings['home_search_clear'],
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _query = '');
                        },
                        icon: const Icon(Icons.close_rounded),
                      ),
              ),
            ),
            const SizedBox(height: 20),
            if (allDocs.isEmpty)
              Container(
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
              )
            else if (docs.isEmpty)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  strings['home_search_empty'],
                  textAlign: TextAlign.center,
                ),
              )
            else
              for (final doc in docs) ...[
                ListTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  leading: Container(
                    width: 46,
                    height: 52,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: theme.dividerColor),
                    ),
                    child: Icon(
                      Icons.menu_book_outlined,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                  title: Text(
                    doc.title.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), ''),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    '${strings['home_last_read']}: ${fa ? toPersianDigits('${doc.lastPage}') : '${doc.lastPage}'}',
                  ),
                  trailing: IconButton(
                    tooltip: strings['home_remove'],
                    onPressed: () => _removeRecent(doc),
                    icon: const Icon(Icons.delete_outline_rounded),
                  ),
                  onTap: () => _openDocument(doc.path, initialPage: doc.lastPage),
                ),
                Divider(height: 1, color: theme.dividerColor),
              ],
          ],
        ),
      ),
    );
  }
}
