import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/localization/app_strings.dart';
import '../../app/providers.dart';
import '../../core/config/app_config.dart';
import '../../core/models/accessibility_profile.dart';
import '../../core/models/app_settings.dart';
import '../../core/widgets/adaptive_content.dart';
import '../../core/widgets/dastresa_logo.dart';
import '../about/about_screen.dart';
import '../accessibility/accessibility_preset_ui.dart';
import '../beta/beta_feedback_sheet.dart';
import '../magnifier/magnifier_screen.dart';
import '../onboarding/app_tour_screen.dart';
import '../settings/settings_screen.dart';
import 'highlights_tab.dart';
import 'home_screen.dart';
import 'library_tab.dart';

/// Adaptive Material 3 shell matching the Dastresa Library mockup:
/// - Wide (`>= 600`): compact persistent start-edge sidebar with
///   Logo + Hamburger + 4 destinations (Home, Library, Highlights, Settings).
/// - Compact (`< 600`): bottom NavigationBar + modal NavigationDrawer.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell>
    with WidgetsBindingObserver {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final Set<int> _mountedTabs = {0};
  int _index = 0;
  bool _devicePromptOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _initDeviceLibrary());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(deviceLibraryControllerProvider.notifier).refreshStatusAndScan();
    }
  }

  Future<void> _initDeviceLibrary() async {
    if (!mounted) return;
    final initialSettings = ref.read(settingsControllerProvider);
    if (AppConfig.isBeta &&
        initialSettings.onboardingComplete &&
        !initialSettings.betaWelcomeDismissed) {
      final fa = initialSettings.language == AppLanguage.fa;
      final openFeedback = await showBetaWelcomeDialog(context, fa: fa);
      if (!mounted) return;
      await ref
          .read(settingsControllerProvider.notifier)
          .patch((s) => s.copyWith(betaWelcomeDismissed: true));
      if (openFeedback && mounted) {
        await showBetaFeedbackSheet(context, fa: fa);
      }
      if (!mounted) return;
    }
    if (initialSettings.onboardingComplete &&
        !initialSettings.appTourCompleted) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          fullscreenDialog: true,
          builder: (_) => const AppTourScreen(),
        ),
      );
      if (!mounted) return;
    }
    await ref
        .read(deviceLibraryControllerProvider.notifier)
        .refreshStatusAndScan();
    if (!mounted) return;
    final deviceState = ref.read(deviceLibraryControllerProvider);
    final settings = ref.read(settingsControllerProvider);
    if (!deviceState.supported ||
        !deviceState.checked ||
        deviceState.hasPermission ||
        settings.devicePdfPromptDismissed ||
        _devicePromptOpen) {
      return;
    }
    _devicePromptOpen = true;
    final fa = settings.language == AppLanguage.fa;
    final allow = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(Icons.folder_copy_outlined, size: 32),
        title: Text(
          fa ? 'بارگذاری همهٔ PDFهای دستگاه' : 'Load all device PDFs',
        ),
        content: Text(
          fa
              ? 'اگر دسترسی فایل را فعال کنید، همهٔ فایل‌های PDF روی دستگاه به‌صورت کاملاً آفلاین و امن در کتابخانه نمایش داده می‌شوند.\n\nاگر فعلاً دسترسی ندهید، هر زمان می‌توانید از بخش کتابخانه با دکمهٔ «باز کردن PDF» فایل‌ها را یکی‌یکی انتخاب کنید.'
              : 'If you allow file access, all PDF files on your device will appear offline in your library.\n\nIf you skip this now, you can still open individual PDFs anytime using "Open a PDF" in the Library.',
          style: const TextStyle(height: 1.55),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(fa ? 'فعلاً نه' : 'Not now'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(fa ? 'فعال‌سازی دسترسی' : 'Allow access'),
          ),
        ],
      ),
    );
    _devicePromptOpen = false;
    if (!mounted) return;
    await ref
        .read(settingsControllerProvider.notifier)
        .patch((s) => s.copyWith(devicePdfPromptDismissed: true));
    if (allow == true && mounted) {
      await ref
          .read(deviceLibraryControllerProvider.notifier)
          .requestPermissionAndScan();
    }
  }

  void _openDrawer() {
    _scaffoldKey.currentState?.openDrawer();
  }

  Future<void> _selectTab(int next) async {
    if (next == _index) return;
    setState(() {
      _index = next;
      if (next < 3) _mountedTabs.add(next);
    });
  }

  void _openMagnifier() {
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const MagnifierScreen()));
  }

  void _openAbout() {
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const AboutScreen()));
  }

  void _openTour() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => const AppTourScreen(),
      ),
    );
  }

  Widget _buildBody({
    required bool constrainWidth,
    required bool showMenuButton,
  }) {
    final menuCallback = showMenuButton ? _openDrawer : null;
    final Widget stack = _FadeIndexedStack(
      index: _index,
      children: [
        HomeScreen(
          onOpenMagnifier: _openMagnifier,
          onOpenLibrary: () => _selectTab(1),
          onOpenSettings: () => _selectTab(3),
          onOpenHighlights: () => _selectTab(2),
          onOpenMenu: menuCallback,
        ),
        _mountedTabs.contains(1)
            ? LibraryTab(onOpenMenu: menuCallback)
            : const SizedBox.shrink(),
        _mountedTabs.contains(2)
            ? HighlightsTab(onOpenMenu: menuCallback)
            : const SizedBox.shrink(),
        _index == 3
            ? SettingsScreen(onOpenMenu: menuCallback)
            : const SizedBox.shrink(),
      ],
    );

    if (!constrainWidth) return stack;
    return AdaptiveContent(child: stack);
  }

  Widget _buildSidebar(AppStrings strings) {
    final theme = Theme.of(context);
    final items = <({IconData icon, IconData activeIcon, String label})>[
      (
        icon: Icons.home_outlined,
        activeIcon: Icons.home_rounded,
        label: strings['home_tab'],
      ),
      (
        icon: Icons.menu_book_outlined,
        activeIcon: Icons.menu_book_rounded,
        label: strings['library_tab'],
      ),
      (
        icon: Icons.bookmark_border_rounded,
        activeIcon: Icons.bookmark_rounded,
        label: strings['highlights_tab'],
      ),
      (
        icon: Icons.settings_outlined,
        activeIcon: Icons.settings_rounded,
        label: strings['settings'],
      ),
    ];

    return Container(
      width: 96,
      color: theme.colorScheme.surfaceContainerLowest,
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(
            children: [
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const DastresaLogo(size: 36),
                    const SizedBox(width: 4),
                    SizedBox(
                      width: 40,
                      height: 40,
                      child: IconButton(
                        padding: EdgeInsets.zero,
                        tooltip: strings['reader_menu'],
                        onPressed: _openDrawer,
                        icon: const Icon(Icons.menu_rounded, size: 24),
                      ),
                    ),
                  ],
                ),
              ),
              if (AppConfig.isBeta) ...[
                const SizedBox(height: 6),
                BetaBadge(
                  fa:
                      ref.read(settingsControllerProvider).language ==
                      AppLanguage.fa,
                  compact: true,
                ),
              ],
              const SizedBox(height: 22),
              for (var i = 0; i < items.length; i++) ...[
                _SidebarDestinationTile(
                  icon: items[i].icon,
                  activeIcon: items[i].activeIcon,
                  label: items[i].label,
                  selected: _index == i,
                  onTap: () => _selectTab(i),
                ),
                const SizedBox(height: 12),
              ],
              _SidebarDestinationTile(
                icon: Icons.info_outline_rounded,
                activeIcon: Icons.info_rounded,
                label: strings['about_tab'],
                selected: false,
                onTap: _openAbout,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDrawer(AppStrings strings, AppSettings settings) {
    final theme = Theme.of(context);
    final controller = ref.read(settingsControllerProvider.notifier);

    return NavigationDrawer(
      selectedIndex: _index,
      onDestinationSelected: (index) {
        Navigator.of(context).pop();
        _selectTab(index);
      },
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 16),
          child: Row(
            children: [
              const DastresaLogo(size: 50),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            strings.appName,
                            style: theme.textTheme.titleLarge,
                          ),
                        ),
                        if (AppConfig.isBeta) ...[
                          const SizedBox(width: 8),
                          BetaBadge(
                            fa: settings.language == AppLanguage.fa,
                            compact: true,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(strings.tagline, style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
            ],
          ),
        ),
        const Divider(indent: 20, endIndent: 20),
        const SizedBox(height: 8),
        NavigationDrawerDestination(
          icon: const Icon(Icons.home_outlined),
          selectedIcon: const Icon(Icons.home_rounded),
          label: Text(strings['home_tab']),
        ),
        NavigationDrawerDestination(
          icon: const Icon(Icons.menu_book_outlined),
          selectedIcon: const Icon(Icons.menu_book_rounded),
          label: Text(strings['library_tab']),
        ),
        NavigationDrawerDestination(
          icon: const Icon(Icons.bookmark_border_rounded),
          selectedIcon: const Icon(Icons.bookmark_rounded),
          label: Text(strings['highlights_tab']),
        ),
        NavigationDrawerDestination(
          icon: const Icon(Icons.settings_outlined),
          selectedIcon: const Icon(Icons.settings_rounded),
          label: Text(strings['settings']),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 20, vertical: 10),
          child: Divider(),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: ListTile(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            leading: const Icon(Icons.zoom_in_rounded),
            title: Text(strings['home_magnifier']),
            subtitle: Text(strings['home_magnifier_hint']),
            onTap: () {
              Navigator.of(context).pop();
              _openMagnifier();
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: ListTile(
            dense: true,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            leading: const Icon(Icons.explore_outlined),
            title: Text(
              settings.language == AppLanguage.fa
                  ? 'تور آشنایی با برنامه'
                  : 'App tour',
            ),
            onTap: () {
              Navigator.of(context).pop();
              _openTour();
            },
          ),
        ),
        if (AppConfig.isBeta)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: ListTile(
              dense: true,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              leading: const Icon(Icons.feedback_outlined),
              title: Text(
                settings.language == AppLanguage.fa
                    ? 'ارسال بازخورد بتا'
                    : 'Send beta feedback',
              ),
              onTap: () {
                Navigator.of(context).pop();
                showBetaFeedbackSheet(
                  context,
                  fa: settings.language == AppLanguage.fa,
                );
              },
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: ListTile(
            dense: true,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            leading: const Icon(Icons.info_outline_rounded),
            title: Text(strings['settings_open_about']),
            onTap: () {
              Navigator.of(context).pop();
              _openAbout();
            },
          ),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 20, vertical: 10),
          child: Divider(),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
          child: Text(
            strings['home_profiles'],
            style: theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: MinimalPresetIconGrid(
            profiles: AccessibilityProfile.coreProfiles,
            settings: settings,
            compact: true,
            onSelect: controller.applyProfile,
          ),
        ),
        const SizedBox(height: 24),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            children: [
              Icon(
                Icons.lock_outline_rounded,
                size: 18,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  strings['privacy_short'],
                  style: theme.textTheme.bodySmall,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    ref.watch(settingsControllerProvider.select((s) => s.language));
    final theme = Theme.of(context);
    final drawer = Consumer(
      builder: (context, ref, _) =>
          _buildDrawer(strings, ref.watch(settingsControllerProvider)),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= kCompactBreakpoint;
        final body = _buildBody(
          constrainWidth: isWide,
          showMenuButton: !isWide,
        );

        if (isWide) {
          return Scaffold(
            key: _scaffoldKey,
            resizeToAvoidBottomInset: _index == 3,
            drawer: drawer,
            body: Row(
              children: [
                _buildSidebar(strings),
                VerticalDivider(width: 1, color: theme.dividerColor),
                Expanded(child: body),
              ],
            ),
          );
        }

        return Scaffold(
          key: _scaffoldKey,
          resizeToAvoidBottomInset: _index == 3,
          drawer: drawer,
          body: body,
          bottomNavigationBar: DecoratedBox(
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: theme.dividerColor, width: 1),
              ),
            ),
            child: NavigationBar(
              selectedIndex: _index,
              onDestinationSelected: _selectTab,
              labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
              destinations: [
                NavigationDestination(
                  icon: const Icon(Icons.home_outlined),
                  selectedIcon: const Icon(Icons.home_rounded),
                  label: strings['home_tab'],
                ),
                NavigationDestination(
                  icon: const Icon(Icons.menu_book_outlined),
                  selectedIcon: const Icon(Icons.menu_book_rounded),
                  label: strings['library_tab'],
                ),
                NavigationDestination(
                  icon: const Icon(Icons.bookmark_border_rounded),
                  selectedIcon: const Icon(Icons.bookmark_rounded),
                  label: strings['highlights_tab'],
                ),
                NavigationDestination(
                  icon: const Icon(Icons.settings_outlined),
                  selectedIcon: const Icon(Icons.settings_rounded),
                  label: strings['settings'],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _SidebarDestinationTile extends StatelessWidget {
  const _SidebarDestinationTile({
    required this.icon,
    required this.activeIcon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final IconData activeIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = theme.colorScheme.primary;

    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: selected ? accent.withValues(alpha: 0.2) : Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: SizedBox(
            width: 80,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    selected ? activeIcon : icon,
                    size: 28,
                    color: selected ? accent : theme.colorScheme.onSurface,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontSize: 12.5,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Preserves lazy tab state via [IndexedStack] while adding a brief 180ms
/// Material 3 crossfade unless Reduce Motion is enabled.
class _FadeIndexedStack extends StatefulWidget {
  const _FadeIndexedStack({required this.index, required this.children});

  final int index;
  final List<Widget> children;

  @override
  State<_FadeIndexedStack> createState() => _FadeIndexedStackState();
}

class _FadeIndexedStackState extends State<_FadeIndexedStack>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
    value: 1.0,
  );
  late final Animation<double> _opacity = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
  ).drive(Tween<double>(begin: 0.78, end: 1.0));

  @override
  void didUpdateWidget(covariant _FadeIndexedStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.index != oldWidget.index) {
      if (MediaQuery.disableAnimationsOf(context)) {
        _controller.value = 1.0;
      } else {
        _controller.forward(from: 0.0);
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _opacity,
      child: IndexedStack(index: widget.index, children: widget.children),
    );
  }
}
