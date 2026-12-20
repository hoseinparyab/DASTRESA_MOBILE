import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'dastresa_logo.dart';

/// Calm, theme-aware loading indicator used during startup and document loading.
class DastresaLoading extends StatefulWidget {
  const DastresaLoading({
    super.key,
    required this.label,
    this.fullScreen = false,
  });
  final String label;
  final bool fullScreen;

  @override
  State<DastresaLoading> createState() => _DastresaLoadingState();
}

class _DastresaLoadingState extends State<DastresaLoading>
    with SingleTickerProviderStateMixin {
  late final AnimationController _motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _motion.stop();
    } else if (!_motion.isAnimating) {
      _motion.repeat();
    }
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final size = widget.fullScreen ? 144.0 : 88.0;
    final content = Semantics(
      liveRegion: true,
      label: widget.label,
      child: ExcludeSemantics(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: size,
              height: size,
              child: AnimatedBuilder(
                animation: _motion,
                builder: (context, _) => CustomPaint(
                  painter: _LoadingRing(
                    _motion.value,
                    colors.primary,
                    colors.outlineVariant,
                  ),
                  child: Center(child: DastresaLogo(size: size * .52)),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              widget.label,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(color: colors.onSurface),
            ),
          ],
        ),
      ),
    );
    return Center(child: content);
  }
}

class _LoadingRing extends CustomPainter {
  const _LoadingRing(this.progress, this.accent, this.track);
  final double progress;
  final Color accent;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide * .43;
    final bounds = Rect.fromCircle(center: center, radius: radius);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.shortestSide * .035
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(center, radius, stroke..color = track);
    final angle = progress * math.pi * 2 - math.pi / 2;
    final sweep = 1.0 + .65 * (1 - math.cos(progress * math.pi * 2));
    canvas.drawArc(bounds, angle, sweep, false, stroke..color = accent);
    canvas.drawArc(
      bounds,
      angle + math.pi,
      .28,
      false,
      stroke..color = accent.withValues(alpha: .65),
    );
    final pulse = .5 + .5 * math.sin(progress * math.pi * 2);
    canvas.drawCircle(
      center,
      radius * .76,
      Paint()..color = accent.withValues(alpha: .035 + .035 * pulse),
    );
  }

  @override
  bool shouldRepaint(_LoadingRing oldDelegate) =>
      progress != oldDelegate.progress ||
      accent != oldDelegate.accent ||
      track != oldDelegate.track;
}
