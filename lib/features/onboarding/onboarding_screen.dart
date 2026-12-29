import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/localization/app_strings.dart';
import '../../app/providers.dart';
import '../../core/models/accessibility_profile.dart';
import '../../core/models/app_settings.dart';
import '../../core/platform/screen_security_service.dart';
import '../../core/widgets/dastresa_logo.dart';
import '../../superwall_setup.dart';
import '../accessibility/accessibility_preset_ui.dart';
import '../settings/pin_field.dart';

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final PageController _pageController = PageController();
  final TextEditingController _pinController = TextEditingController();
  final TextEditingController _pinConfirmController = TextEditingController();

  int _page = 0;
  String _pinError = '';
  bool _saving = false;
  bool _secureLockActive = false;

  @override
  void initState() {
    super.initState();
    final current = ref.read(settingsControllerProvider);
    _selectedProfile = AccessibilityProfile.byId(current.profileId).id;
    _combinedProfiles = List<String>.of(current.combinedProfileIds);
  }

  late String _selectedProfile;
  late List<String> _combinedProfiles;

  void _syncLockScreenSecurity(int page) {
    final shouldSecure = page == 2;
    if (shouldSecure == _secureLockActive) return;
    _secureLockActive = shouldSecure;
    if (shouldSecure) {
      ScreenSecurityService.acquire();
    } else {
      ScreenSecurityService.release();
    }
  }

  @override
  void dispose() {
    if (_secureLockActive) {
      _secureLockActive = false;
      ScreenSecurityService.release();
    }
    _pageController.dispose();
    _pinController.dispose();
    _pinConfirmController.dispose();
    super.dispose();
  }

  bool get _isLastPage => _page == 2;

  Future<void> _goNext() async {
    if (!_isLastPage) {
      if (MediaQuery.disableAnimationsOf(context)) {
        _pageController.jumpToPage(_page + 1);
      } else {
        await _pageController.nextPage(
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
        );
      }
      return;
    }
    await _finish();
  }

  Future<void> _finish() async {
    final strings = context.strings;
    final pin = _pinController.text.trim();
    final confirm = _pinConfirmController.text.trim();

    if (pin.isNotEmpty || confirm.isNotEmpty) {
      if (pin.length != 4) {
        setState(() => _pinError = strings['settings_pin_len']);
        return;
      }
      if (pin != confirm) {
        setState(() => _pinError = strings['settings_pin_mismatch']);
        return;
      }
    }

    setState(() {
      _saving = true;
      _pinError = '';
    });

    try {
      if (pin.length == 4) {
        await ref.read(secureConfigStoreProvider).setSettingsPin(pin);
      }
      final current = ref.read(settingsControllerProvider);
      final updated = AccessibilityProfile.applyCombinationTo(
        current,
        primaryId: _selectedProfile,
        combinedIds: _combinedProfiles,
      );
      await ref
          .read(settingsControllerProvider.notifier)
          .completeOnboarding(updated);
      unawaited(recordOnboardingCompleted());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _goBack() {
    if (_page == 0) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _pageController.jumpToPage(_page - 1);
    } else {
      _pageController.previousPage(
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final settings = ref.watch(settingsControllerProvider);

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(
              children: [
                _StepHeader(
                  page: _page,
                  strings: strings,
                  onSkipLock: _isLastPage ? _finish : null,
                ),
                Expanded(
                  child: PageView(
                    controller: _pageController,
                    physics: const NeverScrollableScrollPhysics(),
                    onPageChanged: (index) {
                      _syncLockScreenSecurity(index);
                      setState(() => _page = index);
                    },
                    children: [
                      _WelcomePage(
                        settings: settings,
                        onLanguage: (language) => ref
                            .read(settingsControllerProvider.notifier)
                            .setLanguage(language),
                      ),
                      _ProfilePage(
                        fa: settings.language == AppLanguage.fa,
                        selected: _selectedProfile,
                        combined: _combinedProfiles,
                        onSelected: (id) {
                          final normalized = AccessibilityProfile.byId(id).id;
                          setState(() {
                            _selectedProfile = normalized;
                            _combinedProfiles.remove(normalized);
                          });
                          ref
                              .read(settingsControllerProvider.notifier)
                              .applyProfiles(
                                primaryId: normalized,
                                combinedIds: _combinedProfiles,
                              );
                        },
                        onToggleCombine: (id) {
                          final normalized = AccessibilityProfile.byId(id).id;
                          if (normalized == _selectedProfile ||
                              normalized == 'custom') {
                            return;
                          }
                          setState(() {
                            if (_combinedProfiles.contains(normalized)) {
                              _combinedProfiles.remove(normalized);
                            } else {
                              _combinedProfiles.add(normalized);
                            }
                          });
                          ref
                              .read(settingsControllerProvider.notifier)
                              .applyProfiles(
                                primaryId: _selectedProfile,
                                combinedIds: _combinedProfiles,
                              );
                        },
                      ),
                      _LockPage(
                        pinController: _pinController,
                        confirmController: _pinConfirmController,
                        error: _pinError,
                        onChanged: (_) {
                          if (_pinError.isNotEmpty) {
                            setState(() => _pinError = '');
                          }
                        },
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
                  child: Row(
                    children: [
                      if (_page > 0)
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _saving ? null : _goBack,
                            icon: const Icon(Icons.arrow_back_rounded),
                            label: Text(strings['back']),
                          ),
                        ),
                      if (_page > 0) const SizedBox(width: 12),
                      Expanded(
                        flex: 2,
                        child: FilledButton.icon(
                          onPressed: _saving ? null : _goNext,
                          icon: _saving
                              ? const SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.5,
                                  ),
                                )
                              : Icon(
                                  _isLastPage
                                      ? Icons.check_rounded
                                      : Icons.arrow_forward_rounded,
                                ),
                          label: Text(
                            _isLastPage
                                ? strings['finish']
                                : strings['next'],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StepHeader extends StatelessWidget {
  const _StepHeader({
    required this.page,
    required this.strings,
    this.onSkipLock,
  });

  final int page;
  final AppStrings strings;
  final VoidCallback? onSkipLock;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 18, 24, 8),
      child: Column(
        children: [
          Row(
            children: [
              const DastresaLogo(size: 36),
              const SizedBox(width: 10),
              Text(
                strings.appName,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const Spacer(),
              if (onSkipLock != null)
                TextButton(
                  onPressed: onSkipLock,
                  child: Text(strings['onboarding_skip_pin']),
                )
              else
                Text(
                  '${strings['onboarding_step']} ${page + 1} / 3',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: (page + 1) / 3,
              minHeight: 8,
              semanticsLabel: '${strings['onboarding_step']} ${page + 1}',
            ),
          ),
        ],
      ),
    );
  }
}

class _WelcomePage extends StatelessWidget {
  const _WelcomePage({required this.settings, required this.onLanguage});

  final AppSettings settings;
  final ValueChanged<AppLanguage> onLanguage;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
      children: [
        Container(
          width: 84,
          height: 84,
          decoration: BoxDecoration(
            color: theme.colorScheme.primary.withValues(alpha: 0.14),
            shape: BoxShape.circle,
          ),
          child: Icon(
            Icons.menu_book_rounded,
            size: 46,
            color: theme.colorScheme.primary,
          ),
        ),
        const SizedBox(height: 28),
        Semantics(
          header: true,
          child: Text(
            strings['onboarding_welcome_title'],
            style: theme.textTheme.displaySmall,
          ),
        ),
        const SizedBox(height: 16),
        Text(
          strings['onboarding_welcome_body'],
          style: theme.textTheme.bodyLarge?.copyWith(fontSize: 19, height: 1.8),
        ),
        const SizedBox(height: 32),
        Semantics(
          header: true,
          child: Text(
            strings['onboarding_language_title'],
            style: theme.textTheme.titleLarge,
          ),
        ),
        const SizedBox(height: 10),
        Text(strings['onboarding_language_body'],
            style: theme.textTheme.bodyMedium),
        const SizedBox(height: 20),
        SegmentedButton<AppLanguage>(
          segments: const [
            ButtonSegment<AppLanguage>(
              value: AppLanguage.fa,
              label: Text('فارسی (RTL)'),
              icon: Icon(Icons.translate_rounded),
            ),
            ButtonSegment<AppLanguage>(
              value: AppLanguage.en,
              label: Text('English (LTR)'),
              icon: Icon(Icons.language_rounded),
            ),
          ],
          selected: {settings.language},
          onSelectionChanged: (selection) => onLanguage(selection.first),
        ),
        const SizedBox(height: 28),
        Row(
          children: [
            Icon(Icons.lock_outline_rounded,
                size: 22, color: theme.colorScheme.primary),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                strings['privacy_short'],
                style: theme.textTheme.bodyMedium,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _ProfilePage extends StatelessWidget {
  const _ProfilePage({
    required this.fa,
    required this.selected,
    required this.combined,
    required this.onSelected,
    required this.onToggleCombine,
  });

  final bool fa;
  final String selected;
  final List<String> combined;
  final ValueChanged<String> onSelected;
  final ValueChanged<String> onToggleCombine;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final theme = Theme.of(context);
    final profiles = [
      ...AccessibilityProfile.coreProfiles,
      ...AccessibilityProfile.advancedProfiles,
      AccessibilityProfile.custom,
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
      children: [
        Semantics(
          header: true,
          child: Text(
            strings['a11y_selector_title'],
            style: theme.textTheme.displaySmall?.copyWith(fontSize: 30),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          strings['a11y_selector_disclaimer'],
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 20),
        for (final profile in profiles)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Semantics(
              button: true,
              selected: selected == profile.id || combined.contains(profile.id),
              label: profile.label(fa),
              hint: profile.description(fa),
              child: InkWell(
                onTap: () => onSelected(profile.id),
                borderRadius: BorderRadius.circular(18),
                child: AnimatedContainer(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: (selected == profile.id || combined.contains(profile.id))
                        ? theme.colorScheme.primary.withValues(alpha: 0.12)
                        : theme.cardColor,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: (selected == profile.id || combined.contains(profile.id))
                          ? theme.colorScheme.primary
                          : theme.colorScheme.outlineVariant,
                      width: (selected == profile.id || combined.contains(profile.id))
                          ? 2.0
                          : 1.0,
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: (selected == profile.id ||
                                  combined.contains(profile.id))
                              ? theme.colorScheme.primary
                              : theme.colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Icon(
                          profile.icon,
                          size: 24,
                          color: (selected == profile.id ||
                                  combined.contains(profile.id))
                              ? theme.colorScheme.onPrimary
                              : theme.colorScheme.onSurface,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              profile.shortLabel(fa),
                              style: theme.textTheme.titleMedium,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              profile.description(fa),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      if (selected != 'custom' &&
                          profile.id != selected &&
                          !profile.isCustom)
                        IconButton(
                          tooltip: combined.contains(profile.id)
                              ? strings['a11y_combined_badge']
                              : strings['a11y_combine_action'],
                          onPressed: () => onToggleCombine(profile.id),
                          icon: Icon(
                            combined.contains(profile.id)
                                ? Icons.check_circle_rounded
                                : Icons.add_circle_outline_rounded,
                            color: combined.contains(profile.id)
                                ? theme.colorScheme.primary
                                : theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _LockPage extends StatelessWidget {
  const _LockPage({
    required this.pinController,
    required this.confirmController,
    required this.error,
    required this.onChanged,
  });

  final TextEditingController pinController;
  final TextEditingController confirmController;
  final String error;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
      children: [
        Icon(Icons.shield_outlined,
            size: 54, color: theme.colorScheme.primary),
        const SizedBox(height: 20),
        Semantics(
          header: true,
          child: Text(
            strings['onboarding_lock_title'],
            style: theme.textTheme.displaySmall?.copyWith(fontSize: 32),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          strings['onboarding_lock_body'],
          style: theme.textTheme.bodyLarge?.copyWith(height: 1.8),
        ),
        const SizedBox(height: 28),
        PinField(
          label: strings['onboarding_pin_title'],
          controller: pinController,
          onChanged: onChanged,
          semanticLabel: strings['onboarding_pin_title'],
        ),
        const SizedBox(height: 14),
        PinField(
          label: strings['onboarding_pin_confirm'],
          controller: confirmController,
          onChanged: onChanged,
          onSubmitted: (_) => onChanged(''),
          semanticLabel: strings['onboarding_pin_confirm'],
        ),
        if (error.isNotEmpty) ...[
          const SizedBox(height: 12),
          Semantics(
            liveRegion: true,
            child: Text(
              error,
              style: TextStyle(
                color: theme.colorScheme.error,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
        const SizedBox(height: 24),
        Text(
          strings['onboarding_skip_pin'],
          style: theme.textTheme.bodySmall?.copyWith(fontSize: 15),
        ),
      ],
    );
  }
}
