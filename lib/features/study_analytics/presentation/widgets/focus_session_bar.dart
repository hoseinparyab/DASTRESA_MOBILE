import 'package:material_ui/material_ui.dart';

import '../../../../app/theme/app_theme.dart';
import '../../../../core/utils/persian_text.dart';
import '../../domain/services/study_session_tracker.dart';

String _formatClock(int ms, {required bool fa}) {
  final totalSeconds = ms ~/ 1000;
  final mins = totalSeconds ~/ 60;
  final secs = totalSeconds % 60;
  final raw =
      '${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
  return fa ? toPersianDigits(raw) : raw;
}

/// Discreet accessible timer strip shown inside [ReaderScreen] when Focus Mode
/// is active or when a gentle inactivity confirmation prompt appears.
class FocusSessionBar extends StatelessWidget {
  const FocusSessionBar({
    super.key,
    required this.snapshot,
    required this.palette,
    required this.fa,
    required this.onPauseResume,
    required this.onEndFocus,
    required this.onConfirmContinue,
    this.dndSilenced = false,
  });

  final StudyTrackerSnapshot snapshot;
  final ReaderPalette palette;
  final bool fa;
  final VoidCallback onPauseResume;
  final VoidCallback onEndFocus;
  final VoidCallback onConfirmContinue;
  final bool dndSilenced;

  @override
  Widget build(BuildContext context) {
    if (snapshot.inactivityPromptVisible) {
      return Material(
        color: palette.surface,
        elevation: 4,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: palette.accent, width: 1.3),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 6,
            children: [
              Text(
                fa
                    ? 'ثبت زمان به‌دلیل مکث طولانی متوقف شد. هنوز مطالعه می‌کنید؟'
                    : 'Timer paused after inactivity. Still reading?',
                style: TextStyle(color: palette.text, fontSize: 13.5),
              ),
              FilledButton.tonal(
                onPressed: onConfirmContinue,
                child: Text(fa ? 'ادامه مطالعه' : 'Continue'),
              ),
            ],
          ),
        ),
      );
    }

    if (!snapshot.isFocusActive) return const SizedBox.shrink();

    final elapsed = _formatClock(snapshot.elapsedMs, fa: fa);
    final goal = snapshot.focusGoalMinutes;
    final goalText = goal != null
        ? (fa ? ' / ${toPersianDigits('$goal')}:۰۰' : ' / $goal:00')
        : '';

    return Material(
      color: palette.surface.withValues(alpha: 0.94),
      elevation: 3,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(999),
        side: BorderSide(color: palette.accent, width: 1.2),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.timer_outlined, size: 18, color: palette.accent),
            if (dndSilenced) ...[
              const SizedBox(width: 4),
              Tooltip(
                message: fa
                    ? 'اعلان‌ها در طول تمرکز بی‌صدا هستند'
                    : 'Notifications silenced during focus',
                child: Icon(
                  Icons.notifications_off_outlined,
                  size: 16,
                  color: palette.accent,
                ),
              ),
            ],
            const SizedBox(width: 6),
            Text(
              '$elapsed$goalText',
              style: TextStyle(
                fontFamily: 'Vazirmatn',
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: palette.text,
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: snapshot.isPaused
                  ? (fa ? 'ادامه تمرکز' : 'Resume focus')
                  : (fa ? 'مکث تمرکز' : 'Pause focus'),
              onPressed: onPauseResume,
              icon: Icon(
                snapshot.isPaused
                    ? Icons.play_arrow_rounded
                    : Icons.pause_rounded,
                size: 20,
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: fa ? 'پایان تمرکز' : 'End focus',
              onPressed: onEndFocus,
              icon: const Icon(Icons.stop_rounded, size: 20),
            ),
          ],
        ),
      ),
    );
  }
}
