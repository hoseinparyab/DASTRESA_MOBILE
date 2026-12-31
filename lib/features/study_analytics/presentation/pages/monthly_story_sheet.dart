import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../../core/utils/persian_text.dart';
import '../../domain/entities/study_models.dart';
import '../widgets/monthly_story_card.dart';

Future<void> showMonthlyStorySheet({
  required BuildContext context,
  required MonthStudySummary summary,
  required bool fa,
  int? dailyGoalMinutes,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _MonthlyStorySheet(
      summary: summary,
      fa: fa,
      dailyGoalMinutes: dailyGoalMinutes,
    ),
  );
}

class _MonthlyStorySheet extends StatefulWidget {
  const _MonthlyStorySheet({
    required this.summary,
    required this.fa,
    this.dailyGoalMinutes,
  });

  final MonthStudySummary summary;
  final bool fa;
  final int? dailyGoalMinutes;

  @override
  State<_MonthlyStorySheet> createState() => _MonthlyStorySheetState();
}

class _MonthlyStorySheetState extends State<_MonthlyStorySheet> {
  final GlobalKey _exportKey = GlobalKey();
  final TextEditingController _nicknameController = TextEditingController();
  bool _isDark = true;
  bool _showCompleted = false;
  bool _showGoal = false;
  bool _busy = false;

  @override
  void dispose() {
    _nicknameController.dispose();
    super.dispose();
  }

  Future<Uint8List> _renderPngBytes() async {
    await WidgetsBinding.instance.endOfFrame;
    final boundary =
        _exportKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) {
      throw StateError('Story preview boundary is not mounted');
    }
    final image = await boundary.toImage(pixelRatio: 1.0);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw StateError('PNG encoding failed');
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    } finally {
      image.dispose();
    }
  }

  Future<void> _shareImage() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final bytes = await _renderPngBytes();
      final XFile file;
      if (kIsWeb) {
        file = XFile.fromData(
          bytes,
          mimeType: 'image/png',
          name: 'dastresa-monthly-story.png',
        );
      } else {
        final tempDir = await getTemporaryDirectory();
        final cutoff = DateTime.now().subtract(const Duration(minutes: 10));
        await for (final entity in tempDir.list()) {
          if (entity is File &&
              entity.path
                  .split(Platform.pathSeparator)
                  .last
                  .startsWith('dastresa-story-') &&
              entity.path.endsWith('.png')) {
            try {
              if ((await entity.stat()).modified.isBefore(cutoff)) {
                await entity.delete();
              }
            } catch (_) {}
          }
        }
        final outFile = File(
          '${tempDir.path}${Platform.pathSeparator}dastresa-story-${DateTime.now().millisecondsSinceEpoch}.png',
        );
        await outFile.writeAsBytes(bytes, flush: true);
        file = XFile(outFile.path, mimeType: 'image/png');
      }
      await SharePlus.instance.share(
        ShareParams(files: [file], text: _textRecap()),
      );
    } catch (_) {
      _notify(
        widget.fa
            ? 'ساخت تصویر استوری انجام نشد. دوباره تلاش کنید.'
            : 'Could not export story image. Please retry.',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveImage() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final bytes = await _renderPngBytes();
      final result = await FilePicker.saveFile(
        dialogTitle: widget.fa ? 'ذخیره تصویر استوری' : 'Save Story Image',
        fileName: 'dastresa-${widget.summary.year}-${widget.summary.month}.png',
        bytes: bytes,
      );
      if (result != null && mounted) {
        _notify(widget.fa ? 'تصویر استوری ذخیره شد.' : 'Story image saved.');
      }
    } catch (_) {
      _notify(
        widget.fa
            ? 'ذخیره تصویر انجام نشد. دوباره تلاش کنید.'
            : 'Could not save story image. Please retry.',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _shareTextOnly() async {
    try {
      await SharePlus.instance.share(ShareParams(text: _textRecap()));
    } catch (_) {
      _notify(
        widget.fa
            ? 'اشتراک‌گذاری متنی انجام نشد.'
            : 'Could not share text recap.',
      );
    }
  }

  String _textRecap() {
    final s = widget.summary;
    final fa = widget.fa;
    final duration = formatStudyDuration(s.totalMs, fa: fa);
    final focus = formatStudyDuration(s.focusMs, fa: fa);
    final activeDays = fa
        ? toPersianDigits('${s.activeDays}')
        : '${s.activeDays}';
    final buf = StringBuffer()
      ..writeln(
        fa
            ? 'گزارش ماهانه مطالعه — دسترسا'
            : 'Monthly Reading Recap — Dastresa',
      )
      ..writeln(s.dateRangeLabel)
      ..writeln(
        fa ? 'زمان مطالعه فعال: $duration' : 'Active reading: $duration',
      )
      ..writeln(fa ? 'زمان تمرکز: $focus' : 'Focus time: $focus')
      ..writeln(fa ? 'روزهای فعال: $activeDays' : 'Active days: $activeDays');
    if (_showCompleted) {
      final done = fa
          ? toPersianDigits('${s.completedDocsCount}')
          : '${s.completedDocsCount}';
      buf.writeln(fa ? 'اسناد تکمیل‌شده: $done' : 'Completed documents: $done');
    }
    return buf.toString().trim();
  }

  void _notify(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final fa = widget.fa;
    final theme = Theme.of(context);
    final hasGoal = (widget.dailyGoalMinutes ?? 0) > 0;

    return SafeArea(
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.9,
        minChildSize: 0.55,
        maxChildSize: 0.95,
        builder: (context, scrollController) => SingleChildScrollView(
          controller: scrollController,
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                fa
                    ? 'استوری ماهانه مطالعه (۱۰۸۰×۱۹۲۰)'
                    : 'Monthly Story Recap (1080×1920)',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                fa
                    ? 'نام کتاب‌ها و متن اسناد به‌صورت پیش‌فرض پنهان است.'
                    : 'Book titles and document text are hidden by default.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 14),
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 380),
                  child: AspectRatio(
                    aspectRatio: 9 / 16,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: FittedBox(
                        fit: BoxFit.contain,
                        child: RepaintBoundary(
                          key: _exportKey,
                          child: MonthlyStoryCard(
                            summary: widget.summary,
                            fa: fa,
                            isDark: _isDark,
                            showCompletedCount: _showCompleted,
                            showGoal: _showGoal && hasGoal,
                            dailyGoalMinutes: widget.dailyGoalMinutes,
                            nickname: _nicknameController.text,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilterChip(
                    label: Text(fa ? 'پوسته تیره' : 'Dark theme'),
                    selected: _isDark,
                    onSelected: (v) => setState(() => _isDark = v),
                  ),
                  FilterChip(
                    label: Text(
                      fa ? 'نمایش تعداد تکمیل‌شده' : 'Show completed',
                    ),
                    selected: _showCompleted,
                    onSelected: (v) => setState(() => _showCompleted = v),
                  ),
                  if (hasGoal)
                    FilterChip(
                      label: Text(fa ? 'نمایش هدف' : 'Show goal'),
                      selected: _showGoal,
                      onSelected: (v) => setState(() => _showGoal = v),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _nicknameController,
                onChanged: (_) => setState(() {}),
                maxLength: 32,
                decoration: InputDecoration(
                  labelText: fa ? 'نام مستعار اختیاری' : 'Optional nickname',
                  counterText: '',
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  FilledButton.icon(
                    onPressed: _busy ? null : _shareImage,
                    icon: const Icon(Icons.share_rounded),
                    label: Text(fa ? 'اشتراک تصویر' : 'Share image'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _busy ? null : _saveImage,
                    icon: const Icon(Icons.download_rounded),
                    label: Text(fa ? 'ذخیره PNG' : 'Save PNG'),
                  ),
                  TextButton.icon(
                    onPressed: _busy ? null : _shareTextOnly,
                    icon: const Icon(Icons.text_snippet_outlined),
                    label: Text(fa ? 'اشتراک متنی' : 'Share text'),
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
