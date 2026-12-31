import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/localization/app_strings.dart';
import '../../app/providers.dart';
import '../../app/theme/app_theme.dart';
import '../../core/config/app_config.dart';
import '../../core/models/accessibility_profile.dart';
import '../../core/models/app_secrets.dart';
import '../../core/models/app_settings.dart';
import '../../core/network/url_validator.dart';
import '../../core/platform/launcher_service.dart';
import '../../core/platform/screen_security_service.dart';
import '../../core/settings/secure_config_store.dart';
import '../../core/widgets/adaptive_content.dart';
import '../about/about_screen.dart';
import '../accessibility/accessibility_preset_ui.dart';
import '../accessibility/preset_selector_sheet.dart';
import 'pin_field.dart';

/// Verifies the optional caregiver PIN before opening or switching to Settings.
Future<bool> unlockSettingsGate(BuildContext context, WidgetRef ref) async {
  final store = ref.read(secureConfigStoreProvider);
  final hasPin = await store.hasSettingsPin();
  if (!context.mounted) return false;
  if (!hasPin) return true;

  final unlocked = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _PinGateDialog(store: store),
  );
  return unlocked == true;
}

/// Opens Settings behind the optional caregiver PIN.
Future<void> openSettingsScreen(BuildContext context, WidgetRef ref) async {
  final unlocked = await unlockSettingsGate(context, ref);
  if (!unlocked || !context.mounted) return;

  await Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen()));
}

class _PinGateDialog extends StatefulWidget {
  const _PinGateDialog({required this.store});

  final SecureConfigStore store;

  @override
  State<_PinGateDialog> createState() => _PinGateDialogState();
}

class _PinGateDialogState extends State<_PinGateDialog> {
  final TextEditingController _controller = TextEditingController();
  String? _error;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    ScreenSecurityService.acquire();
  }

  @override
  void dispose() {
    ScreenSecurityService.release();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    if (_checking) return;
    final remaining = await widget.store.getPinLockoutRemainingSeconds();
    if (!mounted) return;
    if (remaining > 0) {
      final fa = Localizations.localeOf(context).languageCode != 'en';
      setState(() {
        _error = fa
            ? 'تعداد تلاش بیش از حد است. $remaining ثانیه صبر کنید.'
            : 'Too many attempts. Wait $remaining seconds.';
      });
      return;
    }

    final pin = _controller.text.trim();
    if (pin.length != 4) return;
    setState(() => _checking = true);
    final valid = await widget.store.verifySettingsPin(pin);
    if (!mounted) return;
    setState(() => _checking = false);
    if (valid) {
      await widget.store.resetPinLockout();
      if (mounted) Navigator.pop(context, true);
    } else {
      final lockSeconds = await widget.store.recordFailedPinAttempt();
      if (!mounted) return;
      if (lockSeconds > 0) {
        final fa = Localizations.localeOf(context).languageCode != 'en';
        setState(() {
          _error = fa
              ? 'تعداد تلاش بیش از حد است. $lockSeconds ثانیه صبر کنید.'
              : 'Too many attempts. Wait $lockSeconds seconds.';
        });
      } else {
        setState(() => _error = context.strings['settings_pin_wrong']);
      }
      _controller.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    return AlertDialog(
      title: Text(strings['lock_title']),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(strings['lock_body']),
            const SizedBox(height: 18),
            PinField(
              label: strings['settings_enter_pin'],
              controller: _controller,
              autofocus: true,
              onSubmitted: (_) => _verify(),
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.error,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(strings['cancel']),
        ),
        FilledButton(
          onPressed: _checking ? null : _verify,
          child: _checking
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2.4),
                )
              : Text(strings['lock_unlock']),
        ),
      ],
    );
  }
}

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key, this.onOpenMenu});

  final VoidCallback? onOpenMenu;

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final _baseUrlController = TextEditingController();
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  final _summaryUrlController = TextEditingController();
  final _summaryKeyController = TextEditingController();
  final _geminiKeyController = TextEditingController();

  AppSecrets? _secrets;
  bool _showPassword = false;
  bool _showSummaryKey = false;
  bool _showGeminiKey = false;
  bool _savingTts = false;
  bool _testingTts = false;
  bool _savingSummary = false;
  bool _savingGemini = false;
  bool _hasPin = false;
  bool _launcherEnabled = false;
  int _cacheBytes = 0;

  @override
  void initState() {
    super.initState();
    ScreenSecurityService.acquire();
    _load();
  }

  Future<void> _load() async {
    final store = ref.read(secureConfigStoreProvider);
    final cache = ref.read(ttsCacheProvider);
    final results = await Future.wait<Object>([
      store.load(),
      store.loadUserGeminiApiKey(),
      store.hasSettingsPin(),
      AndroidLauncherService.isEnabled(),
      cache.totalBytes(),
    ]);
    if (!mounted) return;
    final secrets = results[0] as AppSecrets;
    final userGeminiKey = results[1] as String;
    final hasPin = results[2] as bool;
    final launcherEnabled = results[3] as bool;
    final cacheBytes = results[4] as int;
    setState(() {
      _secrets = secrets;
      _hasPin = hasPin;
      _launcherEnabled = launcherEnabled;
      _cacheBytes = cacheBytes;
      _baseUrlController.text = secrets.ttsCredentials.baseUrl;
      _usernameController.text = secrets.ttsCredentials.username;
      _passwordController.text = secrets.ttsCredentials.password;
      _summaryUrlController.text = secrets.summaryBaseUrl;
      _summaryKeyController.text = secrets.summaryApiKey;
      _geminiKeyController.text = userGeminiKey;
    });
  }

  @override
  void dispose() {
    ScreenSecurityService.release();
    _baseUrlController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    _summaryUrlController.dispose();
    _summaryKeyController.dispose();
    _geminiKeyController.dispose();
    super.dispose();
  }

  bool _isValidHttpsUrl(String raw) =>
      UrlValidator.parseSafeHttpsBaseUrl(raw) != null;

  Future<void> _openHttpsLink(String rawUrl) async {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null || uri.scheme.toLowerCase() != 'https') {
      _showMessage(context.strings['error']);
      return;
    }
    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched && mounted) {
        _showMessage(context.strings['error']);
      }
    } catch (_) {
      if (mounted) _showMessage(context.strings['error']);
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _saveTts() async {
    final strings = context.strings;
    final baseUrl = _baseUrlController.text.trim();
    final username = _usernameController.text.trim();
    final password = _passwordController.text;
    if (baseUrl.isEmpty || username.isEmpty || password.isEmpty) {
      _showMessage(strings['settings_tts_missing']);
      return;
    }
    if (!_isValidHttpsUrl(baseUrl)) {
      _showMessage(
        Localizations.localeOf(context).languageCode == 'en'
            ? 'Server URL must start with https://'
            : 'نشانی سرور باید با https:// شروع شود.',
      );
      return;
    }
    setState(() => _savingTts = true);
    try {
      await ref
          .read(secureConfigStoreProvider)
          .saveTtsCredentials(
            TtsCredentials(
              baseUrl: baseUrl,
              username: username,
              password: password,
            ),
          );
      _showMessage(strings['saved']);
    } finally {
      if (mounted) setState(() => _savingTts = false);
    }
  }

  Future<void> _testTts() async {
    final strings = context.strings;
    final baseUrl = _baseUrlController.text.trim();
    final username = _usernameController.text.trim();
    final password = _passwordController.text;
    if (baseUrl.isEmpty || username.isEmpty || password.isEmpty) {
      _showMessage(strings['settings_tts_missing']);
      return;
    }
    if (!_isValidHttpsUrl(baseUrl)) {
      _showMessage(
        Localizations.localeOf(context).languageCode == 'en'
            ? 'Server URL must start with https://'
            : 'نشانی سرور باید با https:// شروع شود.',
      );
      return;
    }
    setState(() => _testingTts = true);
    try {
      await ref
          .read(secureConfigStoreProvider)
          .saveTtsCredentials(
            TtsCredentials(
              baseUrl: baseUrl,
              username: username,
              password: password,
            ),
          );
      await ref.read(ttsClientProvider).testSynthesis();
      _showMessage(strings['settings_tts_ok']);
    } catch (_) {
      _showMessage(strings['settings_tts_fail']);
    } finally {
      if (mounted) setState(() => _testingTts = false);
    }
  }

  Future<void> _saveSummary() async {
    final strings = context.strings;
    final summaryUrl = _summaryUrlController.text.trim();
    final apiKey = _summaryKeyController.text.trim();
    if (summaryUrl.isNotEmpty && !_isValidHttpsUrl(summaryUrl)) {
      _showMessage(
        Localizations.localeOf(context).languageCode == 'en'
            ? 'Summary URL must start with https://'
            : 'نشانی سرویس خلاصه باید با https:// شروع شود.',
      );
      return;
    }
    if (RegExp(r'[\x00-\x1F\x7F]').hasMatch(apiKey)) {
      _showMessage(strings['error']);
      return;
    }
    setState(() => _savingSummary = true);
    try {
      await ref
          .read(secureConfigStoreProvider)
          .saveSummaryConfig(baseUrl: summaryUrl, apiKey: apiKey);
      _showMessage(strings['saved']);
    } finally {
      if (mounted) setState(() => _savingSummary = false);
    }
  }

  Future<void> _saveGeminiKey() async {
    final strings = context.strings;
    final apiKey = _geminiKeyController.text.trim();
    if (apiKey.isNotEmpty && RegExp(r'[\x00-\x1F\x7F\s]').hasMatch(apiKey)) {
      _showMessage(strings['settings_gemini_key_invalid']);
      return;
    }
    setState(() => _savingGemini = true);
    try {
      await ref.read(secureConfigStoreProvider).saveGeminiApiKey(apiKey);
      _showMessage(strings['saved']);
    } on FormatException {
      _showMessage(strings['settings_gemini_key_invalid']);
    } finally {
      if (mounted) setState(() => _savingGemini = false);
    }
  }

  Future<String?> _askNewPin() async {
    final strings = context.strings;
    return showDialog<String>(
      context: context,
      builder: (_) => _NewPinDialog(strings: strings),
    );
  }

  Future<void> _setPin() async {
    final pin = await _askNewPin();
    if (pin == null) return;
    await ref.read(secureConfigStoreProvider).setSettingsPin(pin);
    if (!mounted) return;
    setState(() => _hasPin = true);
    _showMessage(context.strings['onboarding_pin_saved']);
  }

  Future<void> _removePin() async {
    final strings = context.strings;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        final scheme = Theme.of(context).colorScheme;
        return AlertDialog(
          title: Text(strings['settings_remove_pin']),
          content: Text(strings['settings_pin_desc']),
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
              child: Text(strings['settings_remove_pin']),
            ),
          ],
        );
      },
    );
    if (confirmed != true) return;
    await ref.read(secureConfigStoreProvider).setSettingsPin('');
    if (!mounted) return;
    setState(() => _hasPin = false);
    _showMessage(strings['saved']);
  }

  Future<void> _clearCache() async {
    await ref.read(ttsCacheProvider).clear();
    if (!mounted) return;
    setState(() => _cacheBytes = 0);
    _showMessage(context.strings['settings_cache_cleared']);
  }

  Future<void> _reset() async {
    final strings = context.strings;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        final scheme = Theme.of(context).colorScheme;
        return AlertDialog(
          title: Text(strings['settings_reset']),
          content: Text(strings['settings_reset_confirm']),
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
              child: Text(strings['settings_reset']),
            ),
          ],
        );
      },
    );
    if (confirmed != true) return;
    await ref
        .read(settingsControllerProvider.notifier)
        .resetToDefaults(keepLanguage: true);
    if (mounted) _showMessage(context.strings['saved']);
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    final mb = bytes / (1024 * 1024);
    return '${mb.toStringAsFixed(mb < 10 ? 1 : 0)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final settings = ref.watch(settingsControllerProvider);
    final controller = ref.read(settingsControllerProvider.notifier);
    final fa = settings.language == AppLanguage.fa;
    final theme = Theme.of(context);
    final palette = ReaderPalette.of(settings.themeId);

    final sectionBuilders = <WidgetBuilder>[
      (_) => _Section(
        title: strings['settings_profiles'],
        icon: Icons.accessibility_new_rounded,
        children: [
          MinimalPresetIconGrid(
            profiles: [
              ...AccessibilityProfile.coreProfiles,
              AccessibilityProfile.custom,
            ],
            settings: settings,
            onSelect: controller.applyProfile,
          ),
          const SizedBox(height: 12),
          Text(
            AccessibilityProfile.byId(settings.profileId).description(fa),
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              FilledButton.tonalIcon(
                onPressed: () => showPresetSelectorSheet(
                  context: context,
                  initialSettings: settings,
                  strings: strings,
                  canUndo: controller.canUndo,
                  onApply: (primaryId, combinedIds, previewSettings) async {
                    await controller.update(
                      previewSettings.copyWith(
                        profileId: primaryId,
                        combinedProfileIds: combinedIds,
                      ),
                      recordUndo: true,
                    );
                    _showMessage(strings['saved']);
                  },
                  onUndo: controller.undoLastChange,
                  onReset: controller.resetReadingSettings,
                ),
                icon: const Icon(Icons.tune_rounded),
                label: Text(strings['a11y_selector_title']),
              ),
              if (controller.canUndo)
                OutlinedButton.icon(
                  onPressed: () async {
                    final undone = await controller.undoLastChange();
                    if (undone) _showMessage(strings['saved']);
                  },
                  icon: const Icon(Icons.undo_rounded),
                  label: Text(strings['a11y_undo']),
                ),
            ],
          ),
        ],
      ),
      (_) => _Section(
        title: strings['settings_appearance'],
        icon: Icons.format_size_rounded,
        children: [
          Text(strings['settings_theme'], style: theme.textTheme.titleMedium),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final id in ReaderThemeId.values)
                ChoiceChip(
                  label: Text(_themeLabel(strings, id)),
                  selected: settings.themeId == id,
                  onSelected: (_) => controller.setTheme(id),
                ),
            ],
          ),
          const SizedBox(height: 10),
          _PreviewText(settings: settings, palette: palette),
          const SizedBox(height: 18),
          _SliderTile(
            label: strings['settings_font_size'],
            value: settings.fontScale,
            min: 1.0,
            max: 2.6,
            divisions: 32,
            valueLabel: '${(settings.fontScale * 100).round()}%',
            onChanged: (value) =>
                controller.setReaderTypography(fontScale: value),
          ),
          _SliderTile(
            label: strings['settings_line_height'],
            value: settings.lineHeight,
            min: 1.3,
            max: 2.6,
            divisions: 26,
            valueLabel: settings.lineHeight.toStringAsFixed(1),
            onChanged: (value) =>
                controller.setReaderTypography(lineHeight: value),
          ),
          _SliderTile(
            label: strings['settings_paragraph_spacing'],
            value: settings.paragraphSpacing,
            min: 0,
            max: 44,
            divisions: 22,
            valueLabel: settings.paragraphSpacing.round().toString(),
            onChanged: (value) =>
                controller.setReaderTypography(paragraphSpacing: value),
          ),
          _SliderTile(
            label: strings['settings_margin'],
            value: settings.readerMargin,
            min: 8,
            max: 48,
            divisions: 20,
            valueLabel: settings.readerMargin.round().toString(),
            onChanged: (value) =>
                controller.setReaderTypography(readerMargin: value),
          ),
          _SliderTile(
            label: strings['a11y_width_factor'],
            value: settings.readerWidthFactor,
            min: 0.55,
            max: 1.0,
            divisions: 9,
            valueLabel: '${(settings.readerWidthFactor * 100).round()}%',
            onChanged: (value) =>
                controller.setReaderTypography(readerWidthFactor: value),
          ),
        ],
      ),
      (_) => _Section(
        title: strings['settings_reading_tools'],
        icon: Icons.linear_scale_rounded,
        children: [
          _SwitchTile(
            title: strings['settings_ruler'],
            value: settings.showReadingRuler,
            onChanged: (_) => controller.toggleRuler(),
          ),
          if (settings.showReadingRuler) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: SegmentedButton<int>(
                segments: [
                  ButtonSegment<int>(
                    value: 1,
                    label: Text('${strings['a11y_ruler_lines']}: 1'),
                  ),
                  ButtonSegment<int>(
                    value: 3,
                    label: Text('${strings['a11y_ruler_lines']}: 3'),
                  ),
                ],
                selected: {settings.rulerLines},
                onSelectionChanged: (sel) =>
                    controller.setRulerConfig(lines: sel.first),
              ),
            ),
            _SliderTile(
              label: strings['a11y_ruler_dim'],
              value: settings.rulerDimAmount,
              min: 0.15,
              max: 0.65,
              divisions: 10,
              valueLabel: '${(settings.rulerDimAmount * 100).round()}%',
              onChanged: (value) => controller.setRulerConfig(dimAmount: value),
            ),
          ],
          _SwitchTile(
            title: strings['settings_invert_pdf'],
            value: settings.invertPdf,
            onChanged: (_) => controller.toggleInvertPdf(),
          ),
          _SwitchTile(
            title: strings['settings_contrast_pdf'],
            value: settings.highContrastPdf,
            onChanged: (_) => controller.toggleHighContrastPdf(),
          ),
          _SwitchTile(
            title: strings['a11y_preserve_images'],
            value: settings.preserveOriginalImagesInPdf,
            onChanged: controller.setPreserveOriginalImagesInPdf,
          ),
          _SwitchTile(
            title: strings['a11y_color_distinction'],
            value: settings.colorDistinctionMode,
            onChanged: controller.setColorDistinctionMode,
          ),
          _SwitchTile(
            title: strings['paper_mode'],
            subtitle: strings['paper_mode_hint'],
            value: settings.paperMode,
            onChanged: controller.setPaperMode,
          ),
          _SwitchTile(
            title: strings['a11y_focus_mode'],
            value: settings.focusMode,
            onChanged: controller.setFocusMode,
          ),
          _SwitchTile(
            title: strings['a11y_reduce_motion'],
            value: settings.reduceMotion,
            onChanged: controller.setReduceMotion,
          ),
          _SwitchTile(
            title: strings['a11y_one_handed'],
            value: settings.oneHandedControls,
            onChanged: controller.setOneHandedControls,
          ),
          const SizedBox(height: 8),
          Text(strings['a11y_break_timer'], style: theme.textTheme.bodyLarge),
          const SizedBox(height: 8),
          SegmentedButton<int>(
            segments: [
              ButtonSegment<int>(
                value: 0,
                label: Text(strings['a11y_break_off']),
              ),
              ButtonSegment<int>(
                value: 15,
                label: Text(strings['a11y_break_15']),
              ),
              ButtonSegment<int>(
                value: 25,
                label: Text(strings['a11y_break_25']),
              ),
            ],
            selected: {
              settings.studyBreakMinutes == 15 ||
                      settings.studyBreakMinutes == 25
                  ? settings.studyBreakMinutes
                  : 0,
            },
            onSelectionChanged: (sel) =>
                controller.setStudyBreakMinutes(sel.first),
          ),
          const SizedBox(height: 8),
          _SwitchTile(
            title: strings['settings_auto_advance'],
            value: settings.autoAdvancePages,
            onChanged: (value) =>
                controller.patch((s) => s.copyWith(autoAdvancePages: value)),
          ),
          _SwitchTile(
            title: strings['settings_tts_preload'],
            value: settings.ttsPreload,
            onChanged: (value) =>
                controller.patch((s) => s.copyWith(ttsPreload: value)),
          ),
        ],
      ),
      (_) => _Section(
        title: strings['settings_tts'],
        icon: Icons.record_voice_over_rounded,
        children: [
          Text(strings['settings_tts_desc'], style: theme.textTheme.bodySmall),
          const SizedBox(height: 16),
          TextField(
            controller: _baseUrlController,
            keyboardType: TextInputType.url,
            enableSuggestions: false,
            autocorrect: false,
            enableIMEPersonalizedLearning: false,
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(
              labelText: strings['settings_base_url'],
              hintText: 'https://tts.example.com',
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _usernameController,
            enableSuggestions: false,
            autocorrect: false,
            enableIMEPersonalizedLearning: false,
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(
              labelText: strings['settings_username'],
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _passwordController,
            obscureText: !_showPassword,
            enableSuggestions: false,
            autocorrect: false,
            enableIMEPersonalizedLearning: false,
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(
              labelText: strings['settings_password'],
              suffixIcon: IconButton(
                onPressed: () => setState(() => _showPassword = !_showPassword),
                tooltip: _showPassword
                    ? strings['settings_hide_password']
                    : strings['settings_show_password'],
                icon: Icon(
                  _showPassword
                      ? Icons.visibility_off_rounded
                      : Icons.visibility_rounded,
                ),
              ),
            ),
          ),
          const SizedBox(height: 18),
          LayoutBuilder(
            builder: (context, constraints) {
              final saveButton = OutlinedButton(
                onPressed: _savingTts || _testingTts ? null : _saveTts,
                child: _savingTts
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2.4),
                      )
                    : Text(strings['save']),
              );
              final testButton = ElevatedButton(
                onPressed: _savingTts || _testingTts ? null : _testTts,
                child: _testingTts
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2.4),
                      )
                    : Text(strings['settings_test_tts']),
              );
              if (constraints.maxWidth < 420) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    saveButton,
                    const SizedBox(height: 12),
                    testButton,
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: saveButton),
                  const SizedBox(width: 12),
                  Expanded(child: testButton),
                ],
              );
            },
          ),
        ],
      ),
      (_) => _Section(
        title: strings['settings_summary'],
        icon: Icons.summarize_rounded,
        children: [
          Text(
            strings['settings_summary_desc'],
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _summaryUrlController,
            keyboardType: TextInputType.url,
            enableSuggestions: false,
            autocorrect: false,
            enableIMEPersonalizedLearning: false,
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(
              labelText: strings['settings_summary_url'],
              hintText: AppConfig.summaryBaseUrl,
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _summaryKeyController,
            obscureText: !_showSummaryKey,
            enableSuggestions: false,
            autocorrect: false,
            enableIMEPersonalizedLearning: false,
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(
              labelText: strings['settings_summary_key'],
              suffixIcon: IconButton(
                onPressed: () =>
                    setState(() => _showSummaryKey = !_showSummaryKey),
                tooltip: _showSummaryKey
                    ? strings['settings_hide_password']
                    : strings['settings_show_password'],
                icon: Icon(
                  _showSummaryKey
                      ? Icons.visibility_off_rounded
                      : Icons.visibility_rounded,
                ),
              ),
            ),
          ),
          const SizedBox(height: 18),
          OutlinedButton(
            onPressed: _savingSummary ? null : _saveSummary,
            child: _savingSummary
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2.4),
                  )
                : Text(strings['save']),
          ),
        ],
      ),
      (_) => _Section(
        title: strings['settings_dictionary'],
        icon: Icons.menu_book_rounded,
        children: [
          Text(
            strings['settings_dictionary_desc'],
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _geminiKeyController,
            obscureText: !_showGeminiKey,
            enableSuggestions: false,
            autocorrect: false,
            enableIMEPersonalizedLearning: false,
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(
              labelText: strings['settings_gemini_key'],
              hintText: 'AIza... / AQ....',
              suffixIcon: IconButton(
                onPressed: () =>
                    setState(() => _showGeminiKey = !_showGeminiKey),
                tooltip: _showGeminiKey
                    ? strings['settings_hide_password']
                    : strings['settings_show_password'],
                icon: Icon(
                  _showGeminiKey
                      ? Icons.visibility_off_rounded
                      : Icons.visibility_rounded,
                ),
              ),
            ),
          ),
          const SizedBox(height: 18),
          OutlinedButton(
            onPressed: _savingGemini ? null : _saveGeminiKey,
            child: _savingGemini
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2.4),
                  )
                : Text(strings['save']),
          ),
        ],
      ),
      (_) => _Section(
        title: strings['settings_security'],
        icon: Icons.shield_outlined,
        children: [
          _SwitchTile(
            title: strings['settings_pin'],
            subtitle: strings['settings_pin_desc'],
            value: _hasPin,
            onChanged: (value) {
              if (value) {
                _setPin();
              } else {
                _removePin();
              }
            },
          ),
          if (_hasPin)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: _setPin,
                icon: const Icon(Icons.password_rounded),
                label: Text(strings['settings_set_pin']),
              ),
            ),
          if (_hasPin)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: _removePin,
                icon: const Icon(Icons.lock_open_rounded),
                label: Text(strings['settings_remove_pin']),
              ),
            ),
        ],
      ),
      if (AndroidLauncherService.isSupported)
        (_) => _Section(
          title: strings['settings_launcher'],
          icon: Icons.home_rounded,
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(strings['settings_launcher_toggle']),
              subtitle: Text(strings['settings_launcher_desc']),
              value: _launcherEnabled,
              onChanged: (value) async {
                final updated = await AndroidLauncherService.setEnabled(value);
                if (mounted) {
                  setState(() => _launcherEnabled = updated);
                }
              },
            ),
            if (_launcherEnabled) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: AndroidLauncherService.openHomeSettings,
                icon: const Icon(Icons.open_in_new_rounded),
                label: Text(strings['settings_launcher_choose']),
              ),
            ],
          ],
        ),
      (_) => _Section(
        title: strings['settings_storage'],
        icon: Icons.storage_rounded,
        children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.audiotrack_rounded),
            title: Text(strings['settings_clear_cache']),
            subtitle: Text(_formatBytes(_cacheBytes)),
            trailing: TextButton(
              onPressed: _clearCache,
              child: Text(strings['settings_clear_cache']),
            ),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _reset,
            icon: const Icon(Icons.restart_alt_rounded),
            label: Text(strings['settings_reset']),
          ),
        ],
      ),
      (_) => _Section(
        title: strings['settings_about'],
        icon: Icons.info_outline_rounded,
        children: [
          Text(
            strings['settings_about_body'],
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 12),
          Text(
            '${strings['settings_version']}: ${AppConfig.appVersion}',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const AboutScreen(),
                    ),
                  );
                },
                icon: const Icon(Icons.verified_user_outlined),
                label: Text(strings['settings_open_about']),
              ),
              FilledButton.tonalIcon(
                onPressed: () => _openHttpsLink(AppConfig.websiteUrl),
                icon: const Icon(Icons.public_rounded),
                label: Text(strings['about_open_website']),
              ),
              TextButton.icon(
                onPressed: () => _openHttpsLink(AppConfig.privacyPolicyUrl),
                icon: const Icon(Icons.open_in_new_rounded),
                label: Text(strings['settings_privacy']),
              ),
            ],
          ),
        ],
      ),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(strings['settings_title']),
        leading: Navigator.of(context).canPop()
            ? IconButton(
                onPressed: () => Navigator.of(context).maybePop(),
                tooltip: strings['close'],
                icon: const Icon(Icons.close_rounded),
              )
            : (widget.onOpenMenu != null
                  ? IconButton(
                      onPressed: widget.onOpenMenu,
                      tooltip: strings['reader_menu'],
                      icon: const Icon(Icons.menu_rounded),
                    )
                  : null),
      ),
      body: _secrets == null
          ? const Center(child: CircularProgressIndicator())
          : AdaptiveContent(
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 36),
                itemCount: sectionBuilders.length,
                itemBuilder: (context, index) =>
                    sectionBuilders[index](context),
              ),
            ),
    );
  }

  String _themeLabel(AppStrings strings, ReaderThemeId id) {
    switch (id) {
      case ReaderThemeId.light:
        return strings['settings_theme_light'];
      case ReaderThemeId.paper:
        return strings['a11y_theme_paper'];
      case ReaderThemeId.sepia:
        return strings['settings_theme_sepia'];
      case ReaderThemeId.cool:
        return strings['a11y_theme_cool'];
      case ReaderThemeId.warmGray:
        return strings['a11y_theme_warm_gray'];
      case ReaderThemeId.dark:
        return strings['settings_theme_dark'];
      case ReaderThemeId.amberDark:
        return strings['a11y_theme_amber_dark'];
      case ReaderThemeId.pureHigh:
        return strings['a11y_theme_pure_high'];
      case ReaderThemeId.highContrast:
        return strings['settings_theme_highcontrast'];
    }
  }
}

class _NewPinDialog extends StatefulWidget {
  const _NewPinDialog({required this.strings});

  final AppStrings strings;

  @override
  State<_NewPinDialog> createState() => _NewPinDialogState();
}

class _NewPinDialogState extends State<_NewPinDialog> {
  final TextEditingController _pin = TextEditingController();
  final TextEditingController _confirm = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _pin.dispose();
    _confirm.dispose();
    super.dispose();
  }

  void _submit() {
    final pin = _pin.text.trim();
    final confirm = _confirm.text.trim();
    if (pin.length != 4) {
      setState(() => _error = widget.strings['settings_pin_len']);
      return;
    }
    if (pin != confirm) {
      setState(() => _error = widget.strings['settings_pin_mismatch']);
      return;
    }
    Navigator.pop(context, pin);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.strings['settings_set_pin']),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            PinField(
              label: widget.strings['onboarding_pin_title'],
              controller: _pin,
              autofocus: true,
              onChanged: (_) => setState(() => _error = null),
            ),
            const SizedBox(height: 12),
            PinField(
              label: widget.strings['onboarding_pin_confirm'],
              controller: _confirm,
              onChanged: (_) => setState(() => _error = null),
              onSubmitted: (_) => _submit(),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.error,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(widget.strings['cancel']),
        ),
        FilledButton(onPressed: _submit, child: Text(widget.strings['save'])),
      ],
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({
    required this.title,
    required this.icon,
    required this.children,
  });

  final String title;
  final IconData icon;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, size: 24, color: theme.colorScheme.primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(title, style: theme.textTheme.titleLarge),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}

class _SliderTile extends StatelessWidget {
  const _SliderTile({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.valueLabel,
    required this.onChanged,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final String valueLabel;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text(label, style: theme.textTheme.bodyLarge)),
            Text(valueLabel, style: theme.textTheme.bodySmall),
          ],
        ),
        Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          divisions: divisions,
          label: valueLabel,
          onChanged: onChanged,
        ),
      ],
    );
  }
}

class _SwitchTile extends StatelessWidget {
  const _SwitchTile({
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle!),
      value: value,
      onChanged: onChanged,
    );
  }
}

class _PreviewText extends StatelessWidget {
  const _PreviewText({required this.settings, required this.palette});

  final AppSettings settings;
  final ReaderPalette palette;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return AnimatedContainer(
      duration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: palette.background,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: palette.divider),
      ),
      child: Directionality(
        textDirection: settings.isRtl ? TextDirection.rtl : TextDirection.ltr,
        child: Text(
          settings.isRtl
              ? 'خواندن آرام، با متنی بزرگ و روشن. اندازه قلم و فاصله خطوط را با انگشت خود تنظیم کنید.'
              : 'Calm reading with large, clear type. Adjust size and line spacing with a touch.',
          style: palette.bodyStyle(
            fontScale: settings.fontScale.clamp(1.0, 2.0),
            lineHeight: settings.lineHeight,
          ),
        ),
      ),
    );
  }
}
