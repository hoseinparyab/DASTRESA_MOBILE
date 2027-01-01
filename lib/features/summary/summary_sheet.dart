import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../app/localization/app_strings.dart';
import '../../core/contracts/summary_provider.dart';

Future<void> showSummarySheet(
  BuildContext context, {
  required String title,
  required Future<String> Function() summarize,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 640),
    builder: (_) => _SummarySheet(title: title, summarize: summarize),
  );
}

class _SummarySheet extends StatefulWidget {
  const _SummarySheet({required this.title, required this.summarize});

  final String title;
  final Future<String> Function() summarize;

  @override
  State<_SummarySheet> createState() => _SummarySheetState();
}

class _SummarySheetState extends State<_SummarySheet> {
  late Future<String> _future;

  @override
  void initState() {
    super.initState();
    _future = widget.summarize();
  }

  String _errorText(SummaryException error) {
    final strings = context.strings;
    switch (error.code) {
      case 'rate_limited':
        return strings['summary_rate_limited'];
      case 'insufficient_balance':
        return strings['summary_insufficient_balance'];
      case 'text_too_short':
        return strings['summary_too_short'];
      case 'network':
        return strings['summary_network'];
      case 'invalid_json':
      case 'server_misconfigured':
      case 'summary_failed':
      default:
        return strings['summary_failed'];
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(
        left: 22,
        right: 22,
        bottom: MediaQuery.viewInsetsOf(context).bottom + 24,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.82,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.summarize_rounded, color: theme.colorScheme.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      strings['summary_title'],
                      style: theme.textTheme.headlineSmall,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  tooltip: strings['close'],
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            Text(
              widget.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 16),
            Flexible(
              child: FutureBuilder<String>(
                future: _future,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 36),
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const CircularProgressIndicator(),
                            const SizedBox(height: 18),
                            Text(strings['summary_loading']),
                          ],
                        ),
                      ),
                    );
                  }

                  if (snapshot.hasError) {
                    final error = snapshot.error;
                    final message = error is SummaryException
                        ? _errorText(error)
                        : strings['summary_failed'];
                    return SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.error_outline_rounded,
                            color: theme.colorScheme.error,
                            size: 44,
                          ),
                          const SizedBox(height: 12),
                          Text(message, style: theme.textTheme.bodyLarge),
                          const SizedBox(height: 20),
                          FilledButton.icon(
                            onPressed: () =>
                                setState(() => _future = widget.summarize()),
                            icon: const Icon(Icons.refresh_rounded),
                            label: Text(strings['retry']),
                          ),
                        ],
                      ),
                    );
                  }

                  final summary = (snapshot.data ?? '').trim();
                  final direction = _isRtl(summary)
                      ? TextDirection.rtl
                      : TextDirection.ltr;
                  return SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Directionality(
                          textDirection: direction,
                          child: SelectableText(
                            summary,
                            style: theme.textTheme.bodyLarge?.copyWith(
                              fontSize: 19,
                              height: 1.9,
                            ),
                          ),
                        ),
                        const SizedBox(height: 18),
                        Text(
                          strings['summary_disclaimer'],
                          style: theme.textTheme.bodySmall,
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            OutlinedButton.icon(
                              onPressed: () async {
                                await Clipboard.setData(
                                  ClipboardData(text: summary),
                                );
                                if (!context.mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text(strings['saved'])),
                                );
                              },
                              icon: const Icon(Icons.copy_rounded),
                              label: Text(strings['copy']),
                            ),
                          ],
                        ),
                      ],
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

  bool _isRtl(String text) {
    var rtl = 0;
    var ltr = 0;
    for (final rune in text.runes) {
      if (rune >= 0x0600 && rune <= 0x06FF) {
        rtl++;
      } else if ((rune >= 0x41 && rune <= 0x5A) ||
          (rune >= 0x61 && rune <= 0x7A)) {
        ltr++;
      }
    }
    return rtl >= ltr;
  }
}
