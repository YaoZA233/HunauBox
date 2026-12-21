import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

/// A scroll-content layer that disappears softly behind a transparent AppBar.
///
/// The scrollable itself must start at the top of the Scaffold (the page should
/// set `extendBodyBehindAppBar: true`) and reserve [topInset] inside its own
/// padding. Keeping the inset inside the viewport is important: it lets items
/// continue scrolling beneath the bar instead of being hard-clipped at its
/// lower edge.
class TopFadeScrollView extends StatelessWidget {
  const TopFadeScrollView({
    super.key,
    required this.child,
    required this.topInset,
    this.fadeExtent = 30,
  });

  final Widget child;
  final double topInset;
  final double fadeExtent;

  @override
  Widget build(BuildContext context) {
    final fadeEnd = topInset + fadeExtent;

    return Stack(
      fit: StackFit.expand,
      children: [
        ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (bounds) {
            final end = fadeEnd.clamp(1.0, bounds.height);
            return LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: const [Colors.transparent, Colors.black],
              stops: [0, end / bounds.height],
            ).createShader(Rect.fromLTWH(0, 0, bounds.width, bounds.height));
          },
          child: child,
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: fadeEnd,
          child: IgnorePointer(
            child: ClipRect(
              child: ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (bounds) =>
                    const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.black, Colors.transparent],
                    ).createShader(
                      Rect.fromLTWH(0, 0, bounds.width, bounds.height),
                    ),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 7, sigmaY: 7),
                  blendMode: BlendMode.srcOver,
                  // Keep this layer transparent: the blur should soften the
                  // wallpaper/content underneath without introducing a visible
                  // gray or white separator beneath the AppBar.
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
