import 'dart:math' as math;

import 'package:flutter/material.dart';

/// A compact morphing-shape loader used instead of an indeterminate spinner.
/// It becomes static when the system asks apps to reduce motion.
class CampusLoadingMark extends StatefulWidget {
  const CampusLoadingMark({super.key, this.color, this.size = 34});

  final Color? color;
  final double size;

  @override
  State<CampusLoadingMark> createState() => _CampusLoadingMarkState();
}

class _CampusLoadingMarkState extends State<CampusLoadingMark>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );
  bool _reduceMotion = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_reduceMotion == reduceMotion) return;
    _reduceMotion = reduceMotion;
    if (reduceMotion) {
      _controller.stop();
    } else {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.color ?? Theme.of(context).colorScheme.primary;
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: Semantics(
        label: '正在加载',
        liveRegion: true,
        child: CustomPaint(
          painter: _MorphingLoadingPainter(
            animation: _controller,
            color: color,
            phase: _reduceMotion ? .12 : null,
          ),
        ),
      ),
    );
  }
}

class _MorphingLoadingPainter extends CustomPainter {
  const _MorphingLoadingPainter({
    required this.animation,
    required this.color,
    required this.phase,
  }) : super(repaint: animation);

  final Animation<double> animation;
  final Color color;
  final double? phase;

  @override
  void paint(Canvas canvas, Size size) {
    final shortestSide = math.min(size.width, size.height);
    if (shortestSide <= 0) return;
    final center = Offset(size.width / 2, size.height / 2);
    final t = phase ?? animation.value;
    final haloRadius = shortestSide * .46;
    canvas.drawCircle(
      center,
      haloRadius,
      Paint()..color = color.withValues(alpha: .16),
    );

    final baseRadius = shortestSide * .31;
    final rotation = t * math.pi * 2;
    const pointCount = 12;
    final points = List<Offset>.generate(pointCount, (index) {
      final angle = index / pointCount * math.pi * 2 + rotation;
      final organicShape =
          1 +
          .16 * math.sin(angle * 3 + t * math.pi * 2) +
          .07 * math.sin(angle * 5 - t * math.pi * 4);
      final radius = baseRadius * organicShape;
      return center +
          Offset(math.cos(angle) * radius, math.sin(angle) * radius);
    });

    final path = Path();
    final firstMidpoint = _midpoint(points.last, points.first);
    path.moveTo(firstMidpoint.dx, firstMidpoint.dy);
    for (var index = 0; index < points.length; index++) {
      final current = points[index];
      final next = points[(index + 1) % points.length];
      final midpoint = _midpoint(current, next);
      path.quadraticBezierTo(current.dx, current.dy, midpoint.dx, midpoint.dy);
    }
    path.close();
    canvas.drawPath(path, Paint()..color = color);
  }

  Offset _midpoint(Offset first, Offset second) =>
      Offset((first.dx + second.dx) / 2, (first.dy + second.dy) / 2);

  @override
  bool shouldRepaint(covariant _MorphingLoadingPainter oldDelegate) =>
      oldDelegate.animation != animation ||
      oldDelegate.color != color ||
      oldDelegate.phase != phase;
}
