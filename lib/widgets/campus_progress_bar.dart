import 'package:flutter/material.dart';

import '../models/motion_settings.dart';

/// Shared determinate progress treatment. Value changes settle smoothly so
/// progress does not jump when data arrives in chunks.
class CampusProgressBar extends StatelessWidget {
  const CampusProgressBar({
    super.key,
    required this.value,
    this.minHeight = 4,
    this.backgroundColor,
    this.color,
    this.semanticsLabel,
    this.borderRadius,
    this.valueAnimationDuration = const Duration(milliseconds: 240),
  });

  final double? value;
  final double minHeight;
  final Color? backgroundColor;
  final Color? color;
  final String? semanticsLabel;
  final BorderRadius? borderRadius;

  /// Duration used to settle changes to a known progress value.
  final Duration valueAnimationDuration;

  @override
  Widget build(BuildContext context) {
    if (value == null) {
      return _CampusIndeterminateProgressBar(
        minHeight: minHeight,
        backgroundColor: backgroundColor,
        color: color,
        semanticsLabel: semanticsLabel,
        borderRadius: borderRadius,
      );
    }
    final colors = Theme.of(context).colorScheme;
    final reduceMotion = MotionSettings.of(context).reduced(context);
    final target = value!.clamp(0.0, 1.0);
    return Semantics(
      label: semanticsLabel,
      value: '${(target * 100).round()}%',
      child: _CampusDeterminateProgressBar(
        value: target,
        reduceMotion: reduceMotion,
        minHeight: minHeight,
        backgroundColor: backgroundColor ?? colors.surfaceContainerHighest,
        color: color ?? colors.primary,
        borderRadius: borderRadius ?? BorderRadius.circular(minHeight),
        valueAnimationDuration: valueAnimationDuration,
      ),
    );
  }
}

class _CampusDeterminateProgressBar extends StatefulWidget {
  const _CampusDeterminateProgressBar({
    required this.value,
    required this.reduceMotion,
    required this.minHeight,
    required this.backgroundColor,
    required this.color,
    required this.borderRadius,
    required this.valueAnimationDuration,
  });

  final double value;
  final bool reduceMotion;
  final double minHeight;
  final Color backgroundColor;
  final Color color;
  final BorderRadius borderRadius;
  final Duration valueAnimationDuration;

  @override
  State<_CampusDeterminateProgressBar> createState() =>
      _CampusDeterminateProgressBarState();
}

class _CampusDeterminateProgressBarState
    extends State<_CampusDeterminateProgressBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.valueAnimationDuration,
  );
  late Animation<double> _animation;

  @override
  void initState() {
    super.initState();
    _animation = AlwaysStoppedAnimation(widget.reduceMotion ? widget.value : 0);
    if (!widget.reduceMotion) _animateFromCurrent(widget.value);
  }

  @override
  void didUpdateWidget(covariant _CampusDeterminateProgressBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.valueAnimationDuration != widget.valueAnimationDuration) {
      _controller.duration = widget.valueAnimationDuration;
    }
    if (widget.reduceMotion) {
      _controller.stop();
      _animation = AlwaysStoppedAnimation(widget.value);
    } else {
      if (oldWidget.reduceMotion) {
        _animateFromCurrent(widget.value);
      } else if (oldWidget.value != widget.value) {
        _animateFromCurrent(widget.value);
      }
    }
  }

  void _animateFromCurrent(double target) {
    final current = _animation.value;
    _controller
      ..stop()
      ..value = 0;
    _animation = Tween<double>(
      begin: current,
      end: target,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: widget.borderRadius,
      child: SizedBox(
        height: widget.minHeight,
        child: ColoredBox(
          color: widget.backgroundColor,
          child: AnimatedBuilder(
            animation: _animation,
            builder: (context, _) => RepaintBoundary(
              child: CustomPaint(
                painter: _ProgressSurfacePainter(
                  progress: _animation.value,
                  color: widget.color,
                ),
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ProgressSurfacePainter extends CustomPainter {
  const _ProgressSurfacePainter({required this.progress, required this.color});

  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width * progress;
    if (width <= 0 || size.height <= 0) return;
    final fill = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 0, width, size.height),
      Radius.circular(size.height / 2),
    );
    canvas.drawRRect(fill, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _ProgressSurfacePainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}

class _CampusIndeterminateProgressBar extends StatefulWidget {
  const _CampusIndeterminateProgressBar({
    required this.minHeight,
    required this.backgroundColor,
    required this.color,
    required this.semanticsLabel,
    required this.borderRadius,
  });

  final double minHeight;
  final Color? backgroundColor;
  final Color? color;
  final String? semanticsLabel;
  final BorderRadius? borderRadius;

  @override
  State<_CampusIndeterminateProgressBar> createState() =>
      _CampusIndeterminateProgressBarState();
}

class _CampusIndeterminateProgressBarState
    extends State<_CampusIndeterminateProgressBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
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
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      label: widget.semanticsLabel ?? '正在加载',
      child: ClipRRect(
        borderRadius:
            widget.borderRadius ?? BorderRadius.circular(widget.minHeight),
        child: SizedBox(
          height: widget.minHeight,
          child: LayoutBuilder(
            builder: (context, constraints) => ColoredBox(
              color: widget.backgroundColor ?? colors.surfaceContainerHighest,
              child: AnimatedBuilder(
                animation: _controller,
                builder: (context, _) {
                  final width = constraints.maxWidth;
                  final segmentWidth = width * .28;
                  final progress = _reduceMotion ? .36 : _controller.value;
                  return Transform.translate(
                    offset: Offset(
                      progress * (width + segmentWidth) - segmentWidth,
                      0,
                    ),
                    child: SizedBox(
                      width: segmentWidth,
                      height: widget.minHeight,
                      child: ColoredBox(color: widget.color ?? colors.primary),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
