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
  });

  final double? value;
  final double minHeight;
  final Color? backgroundColor;
  final Color? color;
  final String? semanticsLabel;
  final BorderRadius? borderRadius;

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
  });

  final double value;
  final bool reduceMotion;
  final double minHeight;
  final Color backgroundColor;
  final Color color;
  final BorderRadius borderRadius;

  @override
  State<_CampusDeterminateProgressBar> createState() =>
      _CampusDeterminateProgressBarState();
}

class _CampusDeterminateProgressBarState
    extends State<_CampusDeterminateProgressBar>
    with TickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
  );
  late final AnimationController _waveController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  );
  late Animation<double> _animation;
  bool _tickerEnabled = true;

  @override
  void initState() {
    super.initState();
    _animation = AlwaysStoppedAnimation(widget.reduceMotion ? widget.value : 0);
    if (!widget.reduceMotion) _animateFromCurrent(widget.value);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tickerEnabled = TickerMode.valuesOf(context).enabled;
    _syncWaveAnimation();
  }

  @override
  void didUpdateWidget(covariant _CampusDeterminateProgressBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.reduceMotion) {
      _controller.stop();
      _waveController.stop();
      _animation = AlwaysStoppedAnimation(widget.value);
    } else {
      if (oldWidget.reduceMotion) {
        _animateFromCurrent(widget.value);
      } else if (oldWidget.value != widget.value) {
        _animateFromCurrent(widget.value);
      }
      _syncWaveAnimation();
    }
  }

  void _syncWaveAnimation() {
    if (widget.reduceMotion || !_tickerEnabled || widget.value <= 0) {
      _waveController.stop();
    } else if (!_waveController.isAnimating) {
      _waveController.repeat();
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
    _waveController.dispose();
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
            animation: Listenable.merge([_animation, _waveController]),
            builder: (context, _) => RepaintBoundary(
              child: CustomPaint(
                painter: _ProgressSurfacePainter(
                  progress: _animation.value,
                  wave: _waveController.value,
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
  const _ProgressSurfacePainter({
    required this.progress,
    required this.wave,
    required this.color,
  });

  final double progress;
  final double wave;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width * progress;
    if (width <= 0 || size.height <= 0) return;
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, width, size.height));
    canvas.drawRect(Rect.fromLTWH(0, 0, width, size.height), Paint()..color = color);
    // A barely visible diagonal sheen stays clipped to the confirmed fill.
    final sheen = Paint()..color = color.withValues(alpha: .07);
    final offset = (wave * size.width * 1.5) - size.width;
    canvas.drawRect(
      Rect.fromLTWH(offset, 0, size.width * .18, size.height),
      sheen,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ProgressSurfacePainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.wave != wave || oldDelegate.color != color;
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
