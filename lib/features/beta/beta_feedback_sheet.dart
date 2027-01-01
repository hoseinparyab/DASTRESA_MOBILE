import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/config/app_config.dart';
import '../../core/utils/persian_text.dart';
import '../../core/widgets/dastresa_logo.dart';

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
/// warmly and offers direct access to the feedback form.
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
                    ? 'شما یکی از نخستین آزمایش‌کنندگان دسترسا (ساخت ناجینو) هستید. از صبر، حمایت و همراهی شما صمیمانه سپاسگزاریم!\n\nممکن است در نسخهٔ بتا برخی بخش‌ها (مانند خواندن صوتی) هنوز در حال تکمیل باشند. با ارسال بازخورد کمک می‌کنید نسخهٔ رسمی بسیار دقیق‌تر و کامل‌تر شود.'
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

/// Opens the official HTTPS Google Form for Beta feedback directly.
Future<void> showBetaFeedbackSheet(
  BuildContext context, {
  required bool fa,
}) async {
  final uri = Uri.tryParse(AppConfig.feedbackFormUrl);
  if (uri == null || uri.scheme != 'https') {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              fa
                  ? 'نشانی فرم بازخورد معتبر نیست.'
                  : 'Feedback form URL is invalid.',
            ),
          ),
        );
    }
    return;
  }
  try {
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched && context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              fa
                  ? 'بازکردن فرم بازخورد ممکن نشد.'
                  : 'Could not open feedback form.',
            ),
          ),
        );
    }
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              fa
                  ? 'بازکردن فرم بازخورد ممکن نشد.'
                  : 'Could not open feedback form.',
            ),
          ),
        );
    }
  }
}
