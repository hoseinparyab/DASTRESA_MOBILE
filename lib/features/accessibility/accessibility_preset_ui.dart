import 'package:material_ui/material_ui.dart';

import '../../core/models/accessibility_profile.dart';
import '../../core/models/app_settings.dart';

/// Shared icon and short-label mapping for all accessibility presets so the
/// selector grid, settings screen, drawer, and onboarding stay uniform.
extension AccessibilityProfileVisualX on AccessibilityProfile {
  IconData get icon {
    switch (id) {
      case 'focus':
        return Icons.center_focus_strong_rounded;
      case 'lowVision':
        return Icons.visibility_rounded;
      case 'screenReader':
        return Icons.record_voice_over_rounded;
      case 'older':
        return Icons.text_fields_rounded;
      case 'readingEase':
        return Icons.auto_stories_rounded;
      case 'lightMotion':
        return Icons.brightness_medium_rounded;
      case 'calmCognitive':
        return Icons.spa_rounded;
      case 'motor':
        return Icons.pan_tool_alt_rounded;
      case 'colorDistinction':
        return Icons.palette_outlined;
      case 'fieldOfView':
        return Icons.view_column_rounded;
      case 'custom':
      default:
        return Icons.tune_rounded;
    }
  }

  /// Minimal 1–2 word title for compact icon tiles (strips optional clinical
  /// context in parentheses while keeping full labels for semantics/detail).
  String shortLabel(bool fa) {
    final full = label(fa);
    final paren = full.indexOf(RegExp(r'[(\（]'));
    return (paren > 0 ? full.substring(0, paren) : full).trim();
  }
}

/// Minimal iconic wrap/grid used by Settings, Drawer, and Home quick-switchers.
class MinimalPresetIconGrid extends StatelessWidget {
  const MinimalPresetIconGrid({
    super.key,
    required this.profiles,
    required this.settings,
    required this.onSelect,
    this.compact = false,
  });

  final List<AccessibilityProfile> profiles;
  final AppSettings settings;
  final ValueChanged<String> onSelect;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final fa = settings.language == AppLanguage.fa;
    final theme = Theme.of(context);
    final tileWidth = compact ? 92.0 : 104.0;
    final iconSize = compact ? 22.0 : 24.0;

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final profile in profiles)
          Builder(
            builder: (context) {
              final selected = settings.profileId == profile.id ||
                  settings.combinedProfileIds.contains(profile.id);
              return Tooltip(
                message: profile.label(fa),
                child: Semantics(
                  button: true,
                  selected: selected,
                  label: profile.label(fa),
                  hint: profile.description(fa),
                  child: Material(
                    color: selected
                        ? theme.colorScheme.primary.withValues(alpha: 0.14)
                        : theme.colorScheme.surfaceContainerLow,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: BorderSide(
                        color: selected
                            ? theme.colorScheme.primary
                            : theme.colorScheme.outlineVariant,
                        width: selected ? 1.8 : 1.0,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => onSelect(profile.id),
                      child: SizedBox(
                        width: tileWidth,
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: compact ? 10 : 12,
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: compact ? 36 : 42,
                                height: compact ? 36 : 42,
                                decoration: BoxDecoration(
                                  color: selected
                                      ? theme.colorScheme.primary
                                      : theme.colorScheme.surfaceContainerHighest,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Icon(
                                  profile.icon,
                                  size: iconSize,
                                  color: selected
                                      ? theme.colorScheme.onPrimary
                                      : theme.colorScheme.onSurface,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                profile.shortLabel(fa),
                                textAlign: TextAlign.center,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelMedium?.copyWith(
                                  fontWeight: selected
                                      ? FontWeight.w700
                                      : FontWeight.w600,
                                  color: selected
                                      ? theme.colorScheme.primary
                                      : theme.colorScheme.onSurface,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}
