import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/localization/app_strings.dart';
import '../../core/utils/solar_date.dart';
import '../../app/providers.dart';
import '../../core/models/accessibility_profile.dart';
import '../../core/models/app_settings.dart';
import '../../core/widgets/adaptive_content.dart';
import '../../core/widgets/dastresa_logo.dart';
import '../magnifier/magnifier_screen.dart';
import '../pdf_reader/reader_screen.dart';
import '../settings/settings_screen.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({
    super.key,
    this.onOpenMagnifier,
    this.onOpenSettings,
    this.onOpenMenu,
  });

  final VoidCallback? onOpenMagnifier;
  final VoidCallback? onOpenSettings;
  final VoidCallback? onOpenMenu;

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  bool _picking = false;
  StreamSubscription<List<SharedMediaFile>>? _shareSubscription;

  @override
  void initState() {
    super.initState();
    _initShareSheet();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _shareSubscription?.cancel();
    super.dispose();
  }

  void _initShareSheet() {
    if (kIsWeb || (!Platform.isAndroid && !Platform.isIOS)) return;
    try {
      _shareSubscription = ReceiveSharingIntent.instance
          .getMediaStream()
          .listen(_handleSharedFiles, onError: (_) {});
      ReceiveSharingIntent.instance
          .getInitialMedia()
          .then((files) {
            if (files.isNotEmpty) {
              _handleSharedFiles(files);
              ReceiveSharingIntent.instance.reset();
            }
          })
          .catchError((_) {});
    } catch (_) {
      // Ignore on unsupported hosts or tests.
    }
  }

  Future<void> _handleSharedFiles(List<SharedMediaFile> files) async {
    if (!mounted || files.isEmpty) return;
    final pdf = files.cast<SharedMediaFile?>().firstWhere(
      (f) =>
          f != null &&
          (f.path.toLowerCase().endsWith('.pdf') ||
              f.mimeType == 'application/pdf' ||
              f.type == SharedMediaType.file),
      orElse: () => null,
    );
    if (pdf == null || pdf.path.isEmpty) return;
    await _openDocument(pdf.path);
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
      if (path == null || path.isEmpty) return;
      if (!mounted) return;
      await _openDocument(path);
    } catch (_) {
      if (!mounted) return;
      _showMessage(context.strings['home_choose_pdf_failed']);
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _openDocument(String path, {int initialPage = 1}) async {
    if (!File(path).existsSync()) {
      _showMessage(context.strings['home_file_missing']);
      return;
    }
    final name = path.split(Platform.pathSeparator).last;
    _showMessage('${context.strings['home_file_opened']} $name');
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            ReaderScreen(path: path, title: name, initialPage: initialPage),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _callContact(QuickContact contact) async {
    final uri = Uri(scheme: 'tel', path: contact.phone);
    try {
      final launched = await launchUrl(uri);
      if (!launched && mounted) {
        _showMessage(context.strings['home_dial_failed']);
      }
    } catch (_) {
      if (mounted) _showMessage(context.strings['home_dial_failed']);
    }
  }

  Future<String?> _persistContactPhoto(String sourcePath, String id) async {
    try {
      final support = await getApplicationSupportDirectory();
      final dir = Directory(
        '${support.path}${Platform.pathSeparator}contact_photos',
      );
      if (!dir.existsSync()) dir.createSync(recursive: true);
      final dot = sourcePath.lastIndexOf('.');
      final ext = dot > 0 ? sourcePath.substring(dot) : '.jpg';
      final target = File('${dir.path}${Platform.pathSeparator}$id$ext');
      await File(sourcePath).copy(target.path);
      return target.path;
    } catch (_) {
      return sourcePath;
    }
  }

  Future<void> _addContact() async {
    final strings = context.strings;
    final nameController = TextEditingController();
    final phoneController = TextEditingController();
    String? pickedPhotoPath;
    final result = await showDialog<QuickContact>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(strings['home_add_contact']),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameController,
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(
                    labelText: strings['home_contact_name'],
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: phoneController,
                  keyboardType: TextInputType.phone,
                  textDirection: TextDirection.ltr,
                  decoration: InputDecoration(
                    labelText: strings['home_contact_phone'],
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    if (!kIsWeb &&
                        pickedPhotoPath != null &&
                        File(pickedPhotoPath!).existsSync())
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 12),
                        child: CircleAvatar(
                          radius: 22,
                          backgroundImage: FileImage(File(pickedPhotoPath!)),
                        ),
                      ),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final files = await FilePicker.pickFiles(
                            type: FileType.image,
                          );
                          final path = files.isEmpty ? null : files.first.path;
                          if (path != null && path.isNotEmpty) {
                            setDialogState(() => pickedPhotoPath = path);
                          }
                        },
                        icon: const Icon(Icons.photo_camera_back_rounded),
                        label: Text(
                          strings['home_contact_photo'],
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    if (pickedPhotoPath != null)
                      IconButton(
                        tooltip: strings['home_contact_photo_clear'],
                        onPressed: () =>
                            setDialogState(() => pickedPhotoPath = null),
                        icon: const Icon(Icons.close_rounded),
                      ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(strings['cancel']),
            ),
            FilledButton(
              onPressed: () {
                final name = nameController.text.trim();
                final phone = phoneController.text.trim();
                if (name.isEmpty || phone.isEmpty) return;
                Navigator.pop(
                  context,
                  QuickContact(
                    id: DateTime.now().microsecondsSinceEpoch.toString(),
                    name: name,
                    phone: phone,
                    photoPath: pickedPhotoPath,
                  ),
                );
              },
              child: Text(strings['save']),
            ),
          ],
        ),
      ),
    );
    nameController.dispose();
    phoneController.dispose();
    if (result != null) {
      var contact = result;
      if (result.photoPath != null) {
        final stored = await _persistContactPhoto(result.photoPath!, result.id);
        contact = QuickContact(
          id: result.id,
          name: result.name,
          phone: result.phone,
          photoPath: stored,
        );
      }
      await ref.read(settingsControllerProvider.notifier).addContact(contact);
      if (mounted) {
        _showMessage(
          '${context.strings['home_contact_added']} ${contact.name}',
        );
      }
    }
  }

  Future<void> _removeContact(QuickContact contact) async {
    final strings = context.strings;
    final confirmed = await _confirm(
      title: strings['home_remove'],
      body: contact.name,
      action: strings['home_remove'],
      destructive: true,
    );
    if (confirmed == true) {
      await ref
          .read(settingsControllerProvider.notifier)
          .removeContact(contact.id);
      if (mounted) {
        _showMessage('${strings['home_contact_removed']} ${contact.name}');
      }
    }
  }

  Future<void> _removeRecent(RecentDocument document) async {
    final strings = context.strings;
    final confirmed = await _confirm(
      title: strings['home_remove'],
      body: document.title,
      action: strings['home_remove'],
      destructive: true,
    );
    if (confirmed == true) {
      await ref
          .read(settingsControllerProvider.notifier)
          .removeRecent(document.path);
      if (mounted) {
        _showMessage(strings['home_recent_removed']);
      }
    }
  }

  Future<bool?> _confirm({
    required String title,
    required String body,
    required String action,
    bool destructive = false,
  }) {
    return showDialog<bool>(
      context: context,
      builder: (context) {
        final scheme = Theme.of(context).colorScheme;
        return AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(context.strings['cancel']),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              style: destructive
                  ? FilledButton.styleFrom(
                      backgroundColor: scheme.error,
                      foregroundColor: scheme.onError,
                    )
                  : null,
              child: Text(action),
            ),
          ],
        );
      },
    );
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final settings = ref.watch(settingsControllerProvider);
    final fa = settings.language == AppLanguage.fa;
    final theme = Theme.of(context);
    final allRecent = settings.recentDocuments;
    final query = _searchQuery.trim().toLowerCase();
    final recent = query.isEmpty
        ? allRecent
        : allRecent
              .where((doc) => doc.title.toLowerCase().contains(query))
              .toList();
    final controller = ref.read(settingsControllerProvider.notifier);
    final profileBadge = Container(
      constraints: const BoxConstraints(maxWidth: 220),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: theme.colorScheme.secondary.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: theme.colorScheme.secondary.withValues(alpha: 0.6),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.shield_outlined,
            size: 16,
            color: theme.colorScheme.secondary,
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              AccessibilityProfile.byId(settings.profileId).label(fa),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.secondary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
    final actions = <Widget>[
      _HubActionCard(
        icon: Icons.zoom_in_rounded,
        title: strings['home_magnifier'],
        subtitle: strings['home_magnifier_hint'],
        onTap:
            widget.onOpenMagnifier ??
            () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const MagnifierScreen()),
            ),
      ),
      _HubActionCard(
        icon: Icons.tune_rounded,
        title: strings['home_settings'],
        subtitle: strings['home_settings_hint'],
        onTap: widget.onOpenSettings ?? () => openSettingsScreen(context, ref),
      ),
      _HubActionCard(
        icon: Icons.linear_scale_rounded,
        title: strings['reader_ruler'],
        subtitle: settings.showReadingRuler
            ? strings['home_reading_ruler_on']
            : strings['home_ruler_hint'],
        active: settings.showReadingRuler,
        onTap: () async {
          await controller.toggleRuler();
          if (mounted) {
            _showMessage(
              !settings.showReadingRuler
                  ? strings['home_reading_ruler_on']
                  : strings['home_ruler_off'],
            );
          }
        },
      ),
      _HubActionCard(
        icon: Icons.contrast_rounded,
        title: strings['reader_high_contrast'],
        subtitle: settings.highContrastPdf
            ? strings['home_contrast_on']
            : strings['home_contrast_hint'],
        active: settings.highContrastPdf,
        onTap: () async {
          await controller.toggleHighContrastPdf();
          if (mounted) {
            _showMessage(
              !settings.highContrastPdf
                  ? strings['home_contrast_on']
                  : strings['home_contrast_off'],
            );
          }
        },
      ),
    ];

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
          children: [
            Container(
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: theme.dividerColor, width: 1.2),
              ),
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final stackBadge = constraints.maxWidth < 340;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              if (widget.onOpenMenu != null) ...[
                                IconButton.filledTonal(
                                  tooltip: strings['reader_menu'],
                                  onPressed: widget.onOpenMenu,
                                  icon: const Icon(
                                    Icons.menu_rounded,
                                    size: 26,
                                  ),
                                ),
                                const SizedBox(width: 10),
                              ],
                              const DastresaLogo(size: 48),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      strings.appName,
                                      style: theme.textTheme.headlineSmall,
                                    ),
                                    Text(
                                      strings.tagline,
                                      style: theme.textTheme.bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                              if (!stackBadge) ...[
                                const SizedBox(width: 8),
                                profileBadge,
                              ],
                            ],
                          ),
                          if (stackBadge) ...[
                            const SizedBox(height: 12),
                            profileBadge,
                          ],
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 18),
                  if (fa) ...[
                    const TodaySolarDate(),
                    const SizedBox(height: 8),
                  ],
                  Semantics(
                    header: true,
                    child: Text(
                      strings['home_greeting'],
                      style: theme.textTheme.headlineMedium?.copyWith(
                        fontSize: 25,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    strings['home_open_pdf_hint'],
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _picking ? null : _openPdf,
                      icon: _picking
                          ? SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.6,
                                color: theme.colorScheme.onPrimary,
                              ),
                            )
                          : const Icon(Icons.picture_as_pdf_rounded, size: 24),
                      label: Text(strings['home_open_pdf']),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Semantics(
                    textField: true,
                    label: strings['home_search_hint'],
                    child: TextField(
                      controller: _searchController,
                      onChanged: (value) =>
                          setState(() => _searchQuery = value),
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        hintText: strings['home_search_hint'],
                        prefixIcon: const Icon(Icons.search_rounded),
                        suffixIcon: _searchQuery.isEmpty
                            ? null
                            : IconButton(
                                tooltip: strings['home_search_clear'],
                                onPressed: () {
                                  _searchController.clear();
                                  setState(() => _searchQuery = '');
                                },
                                icon: const Icon(Icons.close_rounded),
                              ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            LayoutBuilder(
              builder: (context, constraints) {
                final columns = constraints.maxWidth >= 760
                    ? 4
                    : constraints.maxWidth >= 320
                    ? 2
                    : 1;
                if (columns == 1) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < actions.length; i++) ...[
                        if (i > 0) const SizedBox(height: 12),
                        actions[i],
                      ],
                    ],
                  );
                }
                return Column(
                  children: [
                    for (
                      var start = 0;
                      start < actions.length;
                      start += columns
                    ) ...[
                      if (start > 0) const SizedBox(height: 12),
                      IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (
                              var column = 0;
                              column < columns;
                              column++
                            ) ...[
                              if (column > 0) const SizedBox(width: 12),
                              Expanded(
                                child: start + column < actions.length
                                    ? actions[start + column]
                                    : const SizedBox.shrink(),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
            const SizedBox(height: 30),
            _SectionTitle(
              title: strings['home_profiles'],
              icon: Icons.person_outline_rounded,
            ),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, constraints) {
                final chips = <Widget>[
                  for (final profile in AccessibilityProfile.all)
                    Semantics(
                      button: true,
                      selected: settings.profileId == profile.id,
                      label: profile.label(fa),
                      child: ChoiceChip(
                        showCheckmark: false,
                        label: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(profile.label(fa)),
                            if (settings.profileId == profile.id) ...[
                              const SizedBox(width: 6),
                              Icon(
                                Icons.check_circle_rounded,
                                size: 20,
                                color: theme.colorScheme.primary,
                              ),
                            ],
                          ],
                        ),
                        selected: settings.profileId == profile.id,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        avatar: Icon(
                          profile.id == 'lowVision'
                              ? Icons.visibility_rounded
                              : profile.id == 'elderly'
                              ? Icons.elderly_rounded
                              : profile.id == 'focus'
                              ? Icons.menu_book_rounded
                              : Icons.tune_rounded,
                          size: 22,
                        ),
                        onSelected: (_) async {
                          await ref
                              .read(settingsControllerProvider.notifier)
                              .applyProfile(profile.id);
                          if (mounted) {
                            _showMessage(
                              '${strings['home_profile_changed']} ${profile.label(fa)}',
                            );
                          }
                        },
                      ),
                    ),
                ];
                if (constraints.maxWidth >= kCompactBreakpoint) {
                  return Wrap(spacing: 10, runSpacing: 10, children: chips);
                }
                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (var i = 0; i < chips.length; i++) ...[
                        if (i > 0) const SizedBox(width: 10),
                        chips[i],
                      ],
                    ],
                  ),
                );
              },
            ),
            if (settings.showReadingRuler) ...[
              const SizedBox(height: 14),
              _Notice(
                icon: Icons.linear_scale_rounded,
                text: strings['home_reading_ruler_on'],
              ),
            ],
            const SizedBox(height: 30),
            _SectionTitle(
              title: strings['home_contacts'],
              icon: Icons.call_rounded,
              actionLabel: strings['home_add_contact'],
              onAction: _addContact,
            ),
            const SizedBox(height: 12),
            if (settings.contacts.isEmpty)
              _EmptyCard(
                icon: Icons.person_add_alt_1_rounded,
                text: strings['home_no_contacts'],
                actionLabel: strings['home_add_contact'],
                actionIcon: Icons.add_rounded,
                onAction: _addContact,
              )
            else
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (
                        var index = 0;
                        index < settings.contacts.length;
                        index++
                      ) ...[
                        if (index > 0) const SizedBox(width: 12),
                        _ContactCard(
                          contact: settings.contacts[index],
                          callLabel: strings['home_call'],
                          removeLabel: strings['home_remove'],
                          onCall: () => _callContact(settings.contacts[index]),
                          onLongPress: () =>
                              _removeContact(settings.contacts[index]),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 30),
            _SectionTitle(
              title: strings['home_recent'],
              icon: Icons.history_rounded,
            ),
            const SizedBox(height: 12),
            if (allRecent.isEmpty)
              _EmptyCard(
                icon: Icons.picture_as_pdf_rounded,
                text: strings['home_no_recent'],
                actionLabel: strings['home_open_first_pdf'],
                actionIcon: Icons.folder_open_rounded,
                onAction: _openPdf,
              )
            else if (recent.isEmpty)
              _EmptyCard(
                icon: Icons.search_off_rounded,
                text: strings['home_search_empty'],
                actionLabel: strings['home_search_clear'],
                actionIcon: Icons.close_rounded,
                onAction: () {
                  _searchController.clear();
                  setState(() => _searchQuery = '');
                },
              )
            else
              for (final document in recent)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _RecentCard(
                    document: document,
                    fa: fa,
                    resumeLabel: strings['home_resume'],
                    lastReadLabel: strings['home_last_read'],
                    pageLabel: strings['page'],
                    removeLabel: strings['home_remove'],
                    onOpen: () => _openDocument(
                      document.path,
                      initialPage: document.lastPage,
                    ),
                    onRemove: () => _removeRecent(document),
                  ),
                ),
            const SizedBox(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.lock_outline_rounded,
                  size: 18,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    strings['privacy_short'],
                    style: theme.textTheme.bodySmall,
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

class _HubActionCard extends StatelessWidget {
  const _HubActionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = theme.colorScheme.primary;
    return Semantics(
      button: true,
      selected: active,
      label: title,
      hint: subtitle,
      child: Card(
        color: active ? accent.withValues(alpha: 0.1) : theme.cardColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(
            color: active ? accent : theme.dividerColor,
            width: active ? 1.8 : 1.2,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: accent, width: 1.8),
                      ),
                      child: Icon(icon, size: 24, color: accent),
                    ),
                    const Spacer(),
                    if (active)
                      Icon(Icons.check_circle_rounded, size: 22, color: accent),
                  ],
                ),
                const SizedBox(height: 14),
                Text(title, style: theme.textTheme.titleMedium),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({
    required this.title,
    required this.icon,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final IconData icon;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final heading = Row(
      children: [
        Icon(icon, size: 24, color: theme.colorScheme.primary),
        const SizedBox(width: 8),
        Expanded(
          child: Semantics(
            header: true,
            child: Text(title, style: theme.textTheme.titleLarge),
          ),
        ),
      ],
    );
    if (actionLabel == null || onAction == null) return heading;
    final action = TextButton.icon(
      onPressed: onAction,
      icon: const Icon(Icons.add_rounded),
      label: Text(actionLabel!),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 420) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [heading, const SizedBox(height: 4), action],
          );
        }
        return Row(
          children: [
            Expanded(child: heading),
            action,
          ],
        );
      },
    );
  }
}

class _ContactCard extends StatelessWidget {
  const _ContactCard({
    required this.contact,
    required this.callLabel,
    required this.removeLabel,
    required this.onCall,
    required this.onLongPress,
  });

  final QuickContact contact;
  final String callLabel;
  final String removeLabel;
  final VoidCallback onCall;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final initial = contact.name.isEmpty ? '?' : contact.name.substring(0, 1);
    return Semantics(
      button: true,
      label: '${contact.name}، $callLabel',
      hint: removeLabel,
      onLongPress: onLongPress,
      child: SizedBox(
        width: 150,
        child: Card(
          child: InkWell(
            onTap: onCall,
            onLongPress: onLongPress,
            borderRadius: BorderRadius.circular(22),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  CircleAvatar(
                    radius: 32,
                    backgroundColor: theme.colorScheme.primary.withValues(
                      alpha: 0.16,
                    ),
                    backgroundImage:
                        contact.photoPath != null &&
                            File(contact.photoPath!).existsSync()
                        ? FileImage(File(contact.photoPath!))
                        : null,
                    child:
                        contact.photoPath != null &&
                            File(contact.photoPath!).existsSync()
                        ? null
                        : Text(
                            initial,
                            style: theme.textTheme.headlineSmall?.copyWith(
                              color: theme.colorScheme.primary,
                            ),
                          ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    contact.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(fontSize: 17),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.call_rounded,
                        size: 18,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        callLabel,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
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

class _RecentCard extends StatelessWidget {
  const _RecentCard({
    required this.document,
    required this.fa,
    required this.resumeLabel,
    required this.lastReadLabel,
    required this.pageLabel,
    required this.removeLabel,
    required this.onOpen,
    required this.onRemove,
  });

  final RecentDocument document;
  final bool fa;
  final String resumeLabel;
  final String lastReadLabel;
  final String pageLabel;
  final String removeLabel;
  final VoidCallback onOpen;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final localizations = MaterialLocalizations.of(context);
    final thumbnail = Container(
      width: 52,
      height: 62,
      decoration: BoxDecoration(
        color: theme.colorScheme.primary.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(Icons.menu_book_rounded, color: theme.colorScheme.primary),
    );
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          document.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 4),
        Text(
          '$lastReadLabel: $pageLabel ${document.lastPage} · '
          '${fa ? formatSolarDate(document.lastOpenedAt, compact: true) : localizations.formatShortDate(document.lastOpenedAt)}',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
    final openButton = IconButton(
      onPressed: onOpen,
      tooltip: resumeLabel,
      icon: const Icon(Icons.play_arrow_rounded, size: 28),
    );
    final removeButton = IconButton(
      onPressed: onRemove,
      tooltip: removeLabel,
      icon: const Icon(Icons.delete_outline_rounded),
    );
    return Semantics(
      button: true,
      label: document.title,
      hint: resumeLabel,
      child: Card(
        child: InkWell(
          onTap: onOpen,
          borderRadius: BorderRadius.circular(22),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final stacked = constraints.maxWidth < 300;
                if (stacked) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          thumbnail,
                          const SizedBox(width: 14),
                          Expanded(child: details),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [openButton, removeButton],
                      ),
                    ],
                  );
                }
                return Row(
                  children: [
                    thumbnail,
                    const SizedBox(width: 14),
                    Expanded(child: details),
                    openButton,
                    removeButton,
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyCard extends StatelessWidget {
  const _EmptyCard({
    required this.text,
    this.icon,
    this.actionLabel,
    this.actionIcon,
    this.onAction,
  });

  final String text;
  final IconData? icon;
  final String? actionLabel;
  final IconData? actionIcon;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: theme.colorScheme.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: 26, color: theme.colorScheme.primary),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Text(
                  text,
                  style: theme.textTheme.bodyMedium?.copyWith(height: 1.6),
                ),
              ),
            ],
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 14),
            FilledButton.tonalIcon(
              onPressed: onAction,
              icon: Icon(actionIcon ?? Icons.add_rounded, size: 22),
              label: Text(actionLabel!),
            ),
          ],
        ],
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: theme.colorScheme.primary.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(icon, size: 20, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: theme.textTheme.bodySmall)),
        ],
      ),
    );
  }
}
