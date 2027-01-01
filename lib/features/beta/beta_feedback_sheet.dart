import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/config/app_config.dart';
import '../../core/utils/persian_text.dart';
import '../../core/widgets/dastresa_logo.dart';

enum BetaFeedbackCategory { bug, feature, ux, other }

String _categoryLabel(BetaFeedbackCategory category, bool fa) =>
    switch (category) {
      BetaFeedbackCategory.bug => fa ? 'گزارش خطا' : 'Bug report',
      BetaFeedbackCategory.feature => fa ? 'پیشنهاد قابلیت' : 'Feature request',
      BetaFeedbackCategory.ux => fa ? 'تجربهٔ کاربری' : 'UX / Design',
      BetaFeedbackCategory.other => fa ? 'سایر' : 'Other',
    };

/// Builds a clean, privacy-safe feedback text payload. Never includes document
/// names, file paths, highlights, notes, or API keys.
String buildBetaFeedbackPayload({
  required BetaFeedbackCategory category,
  required String message,
  required bool includeVersionInfo,
  required bool fa,
}) {
  final buffer = StringBuffer();
  final header = fa ? 'بازخورد نسخهٔ بتای دسترسا' : 'Dastresa Beta Feedback';
  buffer.writeln(header);
  buffer.writeln(
    fa
        ? 'دسته: ${_categoryLabel(category, true)}'
        : 'Category: ${_categoryLabel(category, false)}',
  );
  if (includeVersionInfo) {
    final platform = kIsWeb ? 'web' : defaultTargetPlatform.name;
    buffer.writeln(
      fa
          ? 'نسخه: ${AppConfig.appVersion} ($platform)'
          : 'Version: ${AppConfig.appVersion} ($platform)',
    );
  }
  buffer.writeln('---');
  final trimmed = message.trim();
  buffer.writeln(
    trimmed.isEmpty
        ? (fa ? '(بدون متن اضافی)' : '(No additional details)')
        : trimmed,
  );
  return buffer.toString().trim();
}

/// Compact pill badge identifying the current build as a Beta release.
class BetaBadge extends StatelessWidget {
  const BetaBadge({super.key, required this.fa, this.compact = false});

  final bool fa;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    if (!AppConfig.isBeta) return const SizedBox.shrink();
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 7 : 10,
        vertical: compact ? 2 : 4,
      ),
      decoration: BoxDecoration(
        color: colors.tertiaryContainer,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: colors.tertiary.withValues(alpha: 0.4),
          width: 0.9,
        ),
      ),
      child: Text(
        fa ? 'بتا' : 'BETA',
        style: TextStyle(
          fontFamily: 'Vazirmatn',
          fontSize: compact ? 10.5 : 11.5,
          fontWeight: FontWeight.w800,
          color: colors.onTertiaryContainer,
          height: 1.2,
        ),
      ),
    );
  }
}

/// One-time welcoming notice shown when entering the Beta app. Thanks testers
/// warmly and offers direct access to the feedback sheet.
Future<bool> showBetaWelcomeDialog(
  BuildContext context, {
  required bool fa,
}) async {
  final openFeedback = await showDialog<bool>(
    context: context,
    barrierDismissible: true,
    builder: (dialogContext) {
      final theme = Theme.of(dialogContext);
      final colors = theme.colorScheme;
      final versionText = fa
          ? toPersianDigits(AppConfig.appVersion)
          : AppConfig.appVersion;
      return AlertDialog(
        contentPadding: const EdgeInsets.fromLTRB(24, 24, 24, 12),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const DastresaLogo(size: 72),
              const SizedBox(height: 14),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  BetaBadge(fa: fa),
                  const SizedBox(width: 8),
                  Text(
                    fa ? 'نسخهٔ $versionText' : 'v$versionText',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                fa
                    ? 'ممنون که همراه نسخهٔ بتای دسترسا هستید'
                    : 'Thank you for testing Dastresa Beta',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                fa
                    ? 'شما یکی از نخستین آزمایش‌کنندگان دسترسا (ساخت ناجینو) هستید. از صبر، حمایت و همراهی شما صمیمانه سپاسگزاریم!\n\nممکن است در نسخهٔ بتا برخی بخش‌ها (مانند خواندن صوتی) هنوز در حال تکمیل باشند. با ارسال نظر یا گزارش خطا کمک می‌کنید نسخهٔ رسمی بسیار دقیق‌تر و کامل‌تر شود.'
                    : 'You are among the first testers of Dastresa (by Najino). Thank you warmly for your support and patience!\n\nSome features (such as neural voice TTS) are deferred until the official release. Your feedback helps us make Dastresa sharper and calmer for everyone.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                  height: 1.65,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            key: const ValueKey('beta_welcome_feedback'),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(fa ? 'ارسال بازخورد' : 'Send feedback'),
          ),
          FilledButton(
            key: const ValueKey('beta_welcome_continue'),
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(fa ? 'شروع استفاده' : 'Start reading'),
          ),
        ],
      );
    },
  );
  return openFeedback == true;
}

/// Opens a privacy-respecting modal bottom sheet letting Beta testers compose
/// and send feedback via Share Sheet, email (`mailto:`), or clipboard.
Future<void> showBetaFeedbackSheet(BuildContext context, {required bool fa}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 640),
    builder: (_) => _BetaFeedbackSheet(fa: fa),
  );
}

class _BetaFeedbackSheet extends StatefulWidget {
  const _BetaFeedbackSheet({required this.fa});

  final bool fa;

  @override
  State<_BetaFeedbackSheet> createState() => _BetaFeedbackSheetState();
}

class _BetaFeedbackSheetState extends State<_BetaFeedbackSheet> {
  final TextEditingController _messageController = TextEditingController();
  BetaFeedbackCategory _category = BetaFeedbackCategory.bug;
  bool _includeVersionInfo = true;
  bool _sending = false;

  @override
  void dispose() {
    _messageController.dispose();
    super.dispose();
  }

  String _payload() => buildBetaFeedbackPayload(
    category: _category,
    message: _messageController.text,
    includeVersionInfo: _includeVersionInfo,
    fa: widget.fa,
  );

  void _notify(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _shareFeedback() async {
    if (_sending) return;
    final text = _messageController.text.trim();
    if (text.isEmpty) {
      _notify(
        widget.fa
            ? 'لطفاً ابتدا توضیح کوتاهی برای بازخورد بنویسید.'
            : 'Please enter a short note before sending.',
      );
      return;
    }
    setState(() => _sending = true);
    try {
      await SharePlus.instance.share(
        ShareParams(
          text: _payload(),
          subject: widget.fa
              ? 'بازخورد نسخهٔ بتای دسترسا'
              : 'Dastresa Beta Feedback',
        ),
      );
    } catch (_) {
      _notify(
        widget.fa
            ? 'بازکردن اشتراک‌گذاری ممکن نشد. می‌توانید متن را کپی کنید.'
            : 'Could not open share sheet. You can copy the feedback instead.',
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _emailFeedback() async {
    if (_sending) return;
    final text = _messageController.text.trim();
    if (text.isEmpty) {
      _notify(
        widget.fa
            ? 'لطفاً ابتدا توضیح کوتاهی برای بازخورد بنویسید.'
            : 'Please enter a short note before sending.',
      );
      return;
    }
    setState(() => _sending = true);
    try {
      final uri = Uri(
        scheme: 'mailto',
        path: AppConfig.feedbackEmail,
        queryParameters: {
          'subject': widget.fa
              ? 'بازخورد نسخهٔ بتای دسترسا (${AppConfig.appVersion})'
              : 'Dastresa Beta Feedback (${AppConfig.appVersion})',
          'body': _payload(),
        },
      );
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched && mounted) {
        _notify(
          widget.fa
              ? 'برنامهٔ ایمیل پیدا نشد؛ از اشتراک‌گذاری یا کپی استفاده کنید.'
              : 'No email app found. Use Share or Copy instead.',
        );
      }
    } catch (_) {
      _notify(
        widget.fa
            ? 'ارسال ایمیل ممکن نشد؛ از اشتراک‌گذاری یا کپی استفاده کنید.'
            : 'Could not open email app. Use Share or Copy instead.',
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _copyFeedback() async {
    await Clipboard.setData(ClipboardData(text: _payload()));
    _notify(
      widget.fa
          ? 'متن بازخورد کپی شد. ممنون از همراهی شما!'
          : 'Feedback copied. Thank you for helping!',
    );
  }

  @override
  Widget build(BuildContext context) {
    final fa = widget.fa;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        bottom: MediaQuery.viewInsetsOf(context).bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.feedback_outlined, color: colors.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    fa ? 'ارسال بازخورد نسخهٔ بتا' : 'Send Beta Feedback',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                BetaBadge(fa: fa),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              fa
                  ? 'از تست‌کردن دسترسا سپاسگزاریم! بازخورد شما فقط با تصمیم خودتان ارسال می‌شود و هیچ نام فایل، متن کتاب یا کلید API ضمیمه نمی‌شود.'
                  : 'Thank you for testing Dastresa! Feedback is sent only when you choose, and never includes file names, book text, or API keys.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
                height: 1.55,
              ),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final cat in BetaFeedbackCategory.values)
                  ChoiceChip(
                    label: Text(_categoryLabel(cat, fa)),
                    selected: _category == cat,
                    onSelected: (_) => setState(() => _category = cat),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            TextField(
              key: const ValueKey('beta_feedback_input'),
              controller: _messageController,
              maxLines: 5,
              minLines: 3,
              maxLength: 1500,
              decoration: InputDecoration(
                labelText: fa
                    ? 'توضیح یا پیشنهاد شما'
                    : 'Your note or suggestion',
                hintText: fa
                    ? 'مثلاً: کدام بخش عالی بود یا چه مشکلی در تبلت/گوشی دیدید؟'
                    : 'e.g. What worked well, or what issue did you hit?',
                alignLabelWithHint: true,
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                fa
                    ? 'افزودن شماره نسخه و نوع سیستم‌عامل'
                    : 'Include app version and platform',
              ),
              subtitle: Text(
                fa
                    ? 'فقط برای تشخیص سریع‌تر خطا (${AppConfig.appVersion})'
                    : 'Helps reproduce bugs faster (${AppConfig.appVersion})',
              ),
              value: _includeVersionInfo,
              onChanged: (v) => setState(() => _includeVersionInfo = v),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              key: const ValueKey('beta_feedback_share'),
              onPressed: _sending ? null : _shareFeedback,
              style: FilledButton.styleFrom(
                minimumSize: const Size(double.infinity, 50),
              ),
              icon: const Icon(Icons.send_rounded),
              label: Text(
                fa ? 'ارسال بازخورد (اشتراک‌گذاری)' : 'Send via Share sheet',
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _sending ? null : _emailFeedback,
                    icon: const Icon(Icons.mail_outline_rounded),
                    label: Text(fa ? 'ایمیل' : 'Email'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _sending ? null : _copyFeedback,
                    icon: const Icon(Icons.copy_rounded),
                    label: Text(fa ? 'کپی متن' : 'Copy text'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
