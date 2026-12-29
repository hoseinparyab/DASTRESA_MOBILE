import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// A movable translucent focus band with dimmed surroundings and optional
/// single-tap step controls (so dragging is never the sole interaction).
class ReadingRulerOverlay extends StatelessWidget {
  const ReadingRulerOverlay({
    super.key,
    required this.fraction,
    required this.onChanged,
    this.heightFraction = 0.12,
    this.dimAmount = 0.35,
    this.showStepControls = false,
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
    final safeDim = dimAmount.clamp(0.12, 0.70);
    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.maxHeight;
        final bandHeight =
            (height * heightFraction).clamp(56.0, height * 0.4);
        final travel = (height - bandHeight).clamp(1.0, height);
        final top = (fraction.clamp(0.0, 1.0)) * travel;
        final isRtl = Directionality.of(context) == TextDirection.rtl;

        return Stack(
          children: [
            ExcludeSemantics(
              child: Stack(
                children: [
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    height: top,
                    child: IgnorePointer(
                      child: ColoredBox(
                        color: color.withValues(alpha: safeDim),
                      ),
                    ),
                  ),
                  Positioned(
                    top: top + bandHeight,
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: IgnorePointer(
                      child: ColoredBox(
                        color: color.withValues(alpha: safeDim),
                      ),
                    ),
                  ),
                  Positioned(
                    top: top,
                    left: 0,
                    right: 0,
                    height: bandHeight,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onVerticalDragUpdate: (details) {
                        final next = (top + details.delta.dy) / travel;
                        onChanged(next.clamp(0.0, 1.0));
                      },
                      child: Container(
                        decoration: BoxDecoration(
                          border: Border.symmetric(
                            horizontal: BorderSide(
                              color: Theme.of(context)
                                  .colorScheme
                                  .primary
                                  .withValues(alpha: 0.9),
                              width: 2,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (showStepControls)
              Positioned(
                top: (top + (bandHeight - 48) / 2).clamp(8.0, math.max(8.0, height - 104)),
                right: isRtl ? null : 10,
                left: isRtl ? 10 : null,
                child: Material(
                  color: Theme.of(context)
                      .colorScheme
                      .surface
                      .withValues(alpha: 0.92),
                  elevation: 3,
                  borderRadius: BorderRadius.circular(14),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: isRtl ? 'حرکت خط‌کش به بالا' : 'Move ruler up',
                        onPressed: () =>
                            onChanged((fraction - 0.08).clamp(0.0, 1.0)),
                        icon: const Icon(Icons.keyboard_arrow_up_rounded),
                      ),
                      const SizedBox(height: 8),
                      IconButton(
                        tooltip:
                            isRtl ? 'حرکت خط‌کش به پایین' : 'Move ruler down',
                        onPressed: () =>
                            onChanged((fraction + 0.08).clamp(0.0, 1.0)),
                        icon: const Icon(Icons.keyboard_arrow_down_rounded),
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
