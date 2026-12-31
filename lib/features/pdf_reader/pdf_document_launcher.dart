import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/localization/app_strings.dart';
import '../../app/providers.dart';
import '../../core/models/app_settings.dart';
import '../../core/security/pdf_file_guard.dart';
import 'book_summary_screen.dart';
import 'reader_screen.dart';

/// Shared application coordinator for picking, opening, and managing PDF documents.
class PdfDocumentLauncher {
  const PdfDocumentLauncher._();

  static void _showMessage(BuildContext context, String message) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  /// Opens the platform PDF file picker and launches [ReaderScreen] for the
  /// chosen document.
  static Future<void> pickAndOpenPdf(
    BuildContext context, {
    bool showOpenedBanner = false,
  }) async {
    final strings = context.strings;
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['pdf'],
      );
      final path = files.isEmpty ? null : files.first.path;
      if (path == null || path.isEmpty || !context.mounted) return;
      await openDocument(
        context,
        path: path,
        showOpenedBanner: showOpenedBanner,
      );
    } catch (_) {
      if (context.mounted) {
        _showMessage(context, strings['home_choose_pdf_failed']);
      }
    }
  }

  /// Validates the target PDF at the trust boundary and opens
  /// [BookSummaryScreen] before launching [ReaderScreen] (unless jumping
  /// directly to a highlight anchor or [skipSummary] is true).
  static Future<void> openDocument(
    BuildContext context, {
    required String path,
    int initialPage = 1,
    List<Rect>? initialAnchorRects,
    String? initialAnchorText,
    bool showOpenedBanner = false,
    bool skipSummary = false,
  }) async {
    final strings = context.strings;
    final validation = await PdfFileGuard.validateLocalFile(path);
    if (!context.mounted) return;
    if (!validation.isValid) {
      _showMessage(context, strings['home_file_missing']);
      return;
    }
    final name = validation.sanitizedTitle;
    final hasAnchorJump =
        (initialAnchorRects != null && initialAnchorRects.isNotEmpty) ||
        (initialAnchorText != null && initialAnchorText.trim().isNotEmpty);
    if (showOpenedBanner && (skipSummary || hasAnchorJump)) {
      _showMessage(context, '${strings['home_file_opened']} $name');
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => (skipSummary || hasAnchorJump)
            ? ReaderScreen(
                path: path,
                title: name,
                initialPage: initialPage,
                initialAnchorRects: initialAnchorRects,
                initialAnchorText: initialAnchorText,
              )
            : BookSummaryScreen(
                path: path,
                title: name,
                initialPage: initialPage,
              ),
      ),
    );
  }

  /// Prompts the user before removing [document] from recent reading history.
  static Future<bool> confirmAndRemoveRecent(
    BuildContext context,
    WidgetRef ref,
    RecentDocument document, {
    bool showRemovedBanner = false,
  }) async {
    final strings = context.strings;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final scheme = Theme.of(dialogContext).colorScheme;
        return AlertDialog(
          title: Text(strings['home_remove']),
          content: Text(document.title),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(strings['cancel']),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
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
    if (confirmed != true) return false;
    await ref
        .read(settingsControllerProvider.notifier)
        .removeRecent(document.path);
    if (showRemovedBanner && context.mounted) {
      _showMessage(context, strings['home_recent_removed']);
    }
    return true;
  }
}
