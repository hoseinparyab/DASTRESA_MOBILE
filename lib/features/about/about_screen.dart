import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/localization/app_strings.dart';
import '../../app/providers.dart';
import '../../core/config/app_config.dart';
import '../../core/models/app_settings.dart';
import '../../core/utils/persian_text.dart';
import '../../core/widgets/adaptive_content.dart';
import '../../core/widgets/dastresa_logo.dart';
import '../beta/beta_feedback_sheet.dart';
import '../onboarding/app_tour_screen.dart';

/// About Dastresa page explaining app permissions, accessibility features,
/// and linking to the official dastresa.ir website.
class AboutScreen extends ConsumerWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final fa = ref.watch(
      settingsControllerProvider.select((s) => s.language == AppLanguage.fa),
    );
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final versionLabel = fa
        ? toPersianDigits(AppConfig.appVersion)
        : AppConfig.appVersion;

    final permissions = <({IconData icon, String title, String body})>[
      (
        icon: Icons.picture_as_pdf_outlined,
        title: strings['about_perm_files_title'],
        body: strings['about_perm_files_body'],
      ),
      (
        icon: Icons.photo_camera_outlined,
        title: strings['about_perm_camera_title'],
        body: strings['about_perm_camera_body'],
      ),
      (
        icon: Icons.language_rounded,
        title: strings['about_perm_network_title'],
        body: strings['about_perm_network_body'],
      ),
      (
        icon: Icons.headphones_rounded,
        title: strings['about_perm_audio_title'],
        body: strings['about_perm_audio_body'],
      ),
      (
        icon: Icons.lock_outline_rounded,
        title: strings['about_perm_privacy_title'],
        body: strings['about_perm_privacy_body'],
      ),
    ];

    return Scaffold(
      appBar: AppBar(title: Text(strings['about_title'])),
      body: SafeArea(
        child: AdaptiveContent(
          maxWidth: kContentMaxWidth,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
            children: [
              _AboutCard(
                child: Column(
                  children: [
                    const DastresaLogo(size: 88),
                    const SizedBox(height: 16),
                    Text(
                      strings.appName,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      strings.tagline,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: colors.primaryContainer,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '${strings['settings_version']}: $versionLabel',
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: colors.onPrimaryContainer,
                            ),
                          ),
                        ),
                        if (AppConfig.isBeta) BetaBadge(fa: fa),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text(
                      strings['about_intro'],
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyLarge?.copyWith(height: 1.7),
                    ),
                    const SizedBox(height: 16),
                    OutlinedButton.icon(
                      key: const ValueKey('about_start_app_tour'),
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          fullscreenDialog: true,
                          builder: (_) => const AppTourScreen(),
                        ),
                      ),
                      icon: const Icon(Icons.explore_outlined),
                      label: Text(
                        fa ? 'شروع تور آشنایی با برنامه' : 'Start app tour',
                      ),
                    ),
                  ],
                ),
              ),
              if (AppConfig.isBeta) ...[
                const SizedBox(height: 16),
                _AboutCard(
                  highlighted: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.favorite_outline_rounded,
                            color: colors.primary,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              fa
                                  ? 'تشکر از آزمایش‌کنندگان نسخهٔ بتا'
                                  : 'Thank You, Beta Testers',
                              style: theme.textTheme.titleLarge?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          BetaBadge(fa: fa, compact: true),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        fa
                            ? 'از اینکه با آزمایش این نسخهٔ بتا، گزارش خطاها و ثبت پیشنهادها در بهترشدن دسترسا کنار تیم ناجینو هستید، صمیمانه سپاسگزاریم.'
                            : 'Thank you warmly for testing this Beta build and helping the Najino team make Dastresa calmer, faster, and more accessible.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          height: 1.65,
                        ),
                      ),
                      const SizedBox(height: 14),
                      FilledButton.icon(
                        key: const ValueKey('about_send_beta_feedback'),
                        onPressed: () => showBetaFeedbackSheet(context, fa: fa),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(double.infinity, 50),
                        ),
                        icon: const Icon(Icons.feedback_outlined),
                        label: Text(
                          fa ? 'ارسال بازخورد نسخهٔ بتا' : 'Send Beta Feedback',
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              _AboutCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.verified_user_outlined,
                          color: colors.primary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            strings['about_permissions_title'],
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      strings['about_permissions_subtitle'],
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                        height: 1.6,
                      ),
                    ),
                    const SizedBox(height: 16),
                    for (var i = 0; i < permissions.length; i++) ...[
                      _PermissionRow(
                        icon: permissions[i].icon,
                        title: permissions[i].title,
                        body: permissions[i].body,
                      ),
                      if (i < permissions.length - 1)
                        Divider(height: 24, color: theme.dividerColor),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
              _AboutCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.accessibility_new_rounded,
                          color: colors.primary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            strings['about_accessibility_title'],
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      strings['about_accessibility_body'],
                      style: theme.textTheme.bodyMedium?.copyWith(height: 1.7),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              _AboutCard(
                highlighted: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.public_rounded, color: colors.primary),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            strings['about_website_title'],
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      strings['about_website_desc'],
                      style: theme.textTheme.bodyMedium?.copyWith(height: 1.65),
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: () => _openExternalUrl(
                        context,
                        AppConfig.websiteUrl,
                        strings['about_open_link_failed'],
                      ),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(double.infinity, 52),
                      ),
                      icon: const Icon(Icons.open_in_new_rounded),
                      label: Text(strings['about_open_website']),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: () => _openExternalUrl(
                        context,
                        AppConfig.privacyPolicyUrl,
                        strings['about_open_link_failed'],
                      ),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(double.infinity, 48),
                      ),
                      icon: const Icon(Icons.privacy_tip_outlined),
                      label: Text(strings['settings_privacy']),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openExternalUrl(
    BuildContext context,
    String rawUrl,
    String errorMessage,
  ) async {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null || uri.scheme != 'https') {
      _showError(context, errorMessage);
      return;
    }
    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched && context.mounted) {
        _showError(context, errorMessage);
      }
    } catch (_) {
      if (context.mounted) {
        _showError(context, errorMessage);
      }
    }
  }

  void _showError(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

class _AboutCard extends StatelessWidget {
  const _AboutCard({required this.child, this.highlighted = false});

  final Widget child;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: highlighted
            ? colors.surfaceContainerHigh
            : colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: highlighted
              ? colors.primary.withValues(alpha: 0.45)
              : theme.dividerColor,
          width: highlighted ? 1.4 : 1,
        ),
      ),
      child: child,
    );
  }
}

class _PermissionRow extends StatelessWidget {
  const _PermissionRow({
    required this.icon,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExcludeSemantics(
          child: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: colors.primaryContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: colors.onPrimaryContainer, size: 22),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                body,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                  height: 1.65,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
