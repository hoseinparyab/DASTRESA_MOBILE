import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// A movable translucent focus band with dimmed surroundings, a tactile drag
/// handle, and compact single-tap up/down controls.
///
/// The clear reading window itself lets touches pass through so users can
/// select text, highlight, and scroll the PDF while using the ruler.
class ReadingRulerOverlay extends StatelessWidget {
  const ReadingRulerOverlay({
    super.key,
    required this.fraction,
    required this.onChanged,
    this.heightFraction = 0.12,
    this.dimAmount = 0.35,
    this.showStepControls = true,
    this.color = Colors.black,
  });

  /// 0..1 position of the band within the available height.
  final double fraction;
  final ValueChanged<double> onChanged;
  final double heightFraction;
  final double dimAmount;
  final bool showStepControls;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final safeDim = dimAmount.clamp(0.15, 0.70);
    final theme = Theme.of(context);
    final accent = theme.colorScheme.primary;
    final isRtl = Directionality.of(context) == TextDirection.rtl;

    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.maxHeight;
        final bandHeight = (height * heightFraction).clamp(56.0, height * 0.42);
        final travel = (height - bandHeight).clamp(1.0, height);
        final top = fraction.clamp(0.0, 1.0) * travel;

        void dragBy(double dy) {
          final next = (top + dy) / travel;
          onChanged(next.clamp(0.0, 1.0));
        }

        const railHitHeight = 20.0;
        final pillTop = (top + (bandHeight - 44) / 2)
            .clamp(
              8.0,
              math.max(8.0, height - (showStepControls ? 132.0 : 56.0)),
            )
            .toDouble();

        return Stack(
          children: [
            // Top dimmed area (touch-passthrough so PDF scrolling keeps working)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: top,
              child: IgnorePointer(
                child: ColoredBox(color: color.withValues(alpha: safeDim)),
              ),
            ),
            // Bottom dimmed area (touch-passthrough)
            Positioned(
              top: top + bandHeight,
              left: 0,
              right: 0,
              bottom: 0,
              child: IgnorePointer(
                child: ColoredBox(color: color.withValues(alpha: safeDim)),
              ),
            ),
            // Clear reading window border (touch-passthrough for text selection)
            Positioned(
              top: top,
              left: 0,
              right: 0,
              height: bandHeight,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.symmetric(
                      horizontal: BorderSide(
                        color: accent.withValues(alpha: 0.92),
                        width: 2.2,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            // Draggable top rail
            Positioned(
              top: (top - railHitHeight / 2).clamp(0.0, height),
              left: 0,
              right: 0,
              height: railHitHeight,
              child: GestureDetector(
                key: const ValueKey('reading_ruler_top_rail'),
                behavior: HitTestBehavior.opaque,
                onVerticalDragUpdate: (d) => dragBy(d.delta.dy),
                child: const SizedBox.expand(),
              ),
            ),
            // Draggable bottom rail
            Positioned(
              top: (top + bandHeight - railHitHeight / 2).clamp(
                0.0,
                math.max(0.0, height - railHitHeight),
              ),
              left: 0,
              right: 0,
              height: railHitHeight,
              child: GestureDetector(
                key: const ValueKey('reading_ruler_bottom_rail'),
                behavior: HitTestBehavior.opaque,
                onVerticalDragUpdate: (d) => dragBy(d.delta.dy),
                child: const SizedBox.expand(),
              ),
            ),
            // Tactile side handle + optional single-tap up/down controls
            Positioned(
              top: pillTop,
              right: isRtl ? null : 10,
              left: isRtl ? 10 : null,
              child: Material(
                color: theme.colorScheme.surface.withValues(alpha: 0.94),
                elevation: 4,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(color: accent.withValues(alpha: 0.55)),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (showStepControls)
                      IconButton(
                        key: const ValueKey('reading_ruler_up'),
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints(
                          minWidth: 40,
                          minHeight: 36,
                        ),
                        tooltip: isRtl ? 'حرکت خط‌کش به بالا' : 'Move ruler up',
                        onPressed: () =>
                            onChanged((fraction - 0.08).clamp(0.0, 1.0)),
                        icon: const Icon(
                          Icons.keyboard_arrow_up_rounded,
                          size: 20,
                        ),
                      ),
                    GestureDetector(
                      key: const ValueKey('reading_ruler_handle'),
                      behavior: HitTestBehavior.opaque,
                      onVerticalDragUpdate: (d) => dragBy(d.delta.dy),
                      child: SizedBox(
                        width: 40,
                        height: 36,
                        child: Icon(
                          Icons.drag_indicator_rounded,
                          size: 22,
                          color: accent,
                        ),
                      ),
                    ),
                    if (showStepControls)
                      IconButton(
                        key: const ValueKey('reading_ruler_down'),
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints(
                          minWidth: 40,
                          minHeight: 36,
                        ),
                        tooltip: isRtl
                            ? 'حرکت خط‌کش به پایین'
                            : 'Move ruler down',
                        onPressed: () =>
                            onChanged((fraction + 0.08).clamp(0.0, 1.0)),
                        icon: const Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 20,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
