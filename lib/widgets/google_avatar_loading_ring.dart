import 'dart:math' as math;

import 'package:flutter/material.dart';

/// A Google-colour segmented ring that frames an avatar without covering it.
class GoogleAvatarLoadingRing extends StatefulWidget {
  const GoogleAvatarLoadingRing({
    super.key,
    required this.isLoading,
    this.size = 88,
    this.avatar,
  });

  final bool isLoading;
  final double size;
  final Widget? avatar;

  @override
  State<GoogleAvatarLoadingRing> createState() =>
      _GoogleAvatarLoadingRingState();
}

class _GoogleAvatarLoadingRingState extends State<GoogleAvatarLoadingRing>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );
  bool _reduceMotion = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_reduceMotion == reduceMotion) return;
    _reduceMotion = reduceMotion;
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant GoogleAvatarLoadingRing oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isLoading != widget.isLoading) _syncAnimation();
  }

  void _syncAnimation() {
    if (widget.isLoading && !_reduceMotion) {
      _controller.repeat();
    } else {
      _controller.stop();
      _controller.value = 0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final semanticsLabel = widget.isLoading ? '正在登录，头像加载中' : '校园账号头像';
    return Semantics(
      container: true,
      liveRegion: widget.isLoading,
      label: semanticsLabel,
      child: SizedBox.square(
        dimension: widget.size,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, child) => CustomPaint(
            painter: _GoogleRingPainter(
              rotation: _controller.value * math.pi * 2,
              active: widget.isLoading,
              colorScheme: Theme.of(context).colorScheme,
            ),
            child: child,
          ),
          child: Padding(
            // A 56px ring leaves a 48px avatar inside it, so the spinner
            // stays outside the portrait instead of covering it.
            padding: const EdgeInsets.all(4),
            child:
                widget.avatar ??
                CircleAvatar(
                  backgroundColor: Theme.of(
                    context,
                  ).colorScheme.primaryContainer.withValues(alpha: .72),
                  child: Icon(
                    Icons.person_rounded,
                    size: widget.size * .31,
                    color: Theme.of(context).colorScheme.onPrimaryContainer,
                  ),
                ),
          ),
        ),
      ),
    );
  }
}

class _GoogleRingPainter extends CustomPainter {
  const _GoogleRingPainter({
    required this.rotation,
    required this.active,
    required this.colorScheme,
  });

  final double rotation;
  final bool active;
  final ColorScheme colorScheme;

  static const _colors = <Color>[
    Color(0xFF4285F4),
    Color(0xFF34A853),
    Color(0xFFFBBC05),
    Color(0xFFEA4335),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - 3.5;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = active ? 3.25 : 2.4
      ..strokeCap = StrokeCap.round;
    const slot = math.pi / 2;
    const gap = .12;
    final sweep = active ? .76 : slot - gap;

    for (var i = 0; i < _colors.length; i++) {
      final color = active
          ? _colors[i]
          : Color.lerp(_colors[i], colorScheme.surface, .44)!;
      final start = -math.pi / 2 + rotation + i * slot + gap / 2;
      if (active) {
        // A restrained halo adds depth at small sizes; the foreground stroke
        // remains sharp so the ring feels polished rather than neon-heavy.
        canvas.drawArc(
          rect,
          start,
          sweep,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 5.5
            ..strokeCap = StrokeCap.round
            ..color = color.withValues(alpha: .13)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5),
        );
      }
      paint.color = color;
      canvas.drawArc(rect, start, sweep, false, paint);
    }
  }

  @override
  bool shouldRepaint(_GoogleRingPainter oldDelegate) =>
      oldDelegate.rotation != rotation ||
      oldDelegate.active != active ||
      oldDelegate.colorScheme != colorScheme;
}
