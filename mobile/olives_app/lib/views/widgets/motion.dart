import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Motion kit — every animation in the app comes from here, so timing feels the same everywhere.
/// All of these are StatelessWidgets built on Flutter's implicit animations
/// (TweenAnimationBuilder / AnimatedFoo): they animate once when they first appear,
/// and again only when their target value changes. No controllers, no StatefulWidgets.
class Motion {
  static const fast = Duration(milliseconds: 200);
  static const medium = Duration(milliseconds: 380);
  static const slow = Duration(milliseconds: 700);
  static const curve = Curves.easeOutCubic;

  /// Delay step between list items; capped so long lists don't wait forever.
  static const stagger = 55;
  static const maxStaggered = 8;
}

/// Fades and slides its child up into place. [index] staggers items in a list.
class FadeSlideIn extends StatelessWidget {
  const FadeSlideIn({super.key, required this.child, this.index = 0, this.offset = 24, this.duration = Motion.medium});
  final Widget child;
  final int index;
  final double offset;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    // Delay = start the curve later inside a longer animation (no Future / timer needed).
    final delayMs = math.min(index, Motion.maxStaggered) * Motion.stagger;
    final totalMs = duration.inMilliseconds + delayMs;
    final start = delayMs / totalMs;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: totalMs),
      curve: Interval(start, 1, curve: Motion.curve),
      child: child,
      builder: (_, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(offset: Offset(0, (1 - t) * offset), child: child),
      ),
    );
  }
}

/// Pops its child in with a little overshoot — for icons and badges.
class PopIn extends StatelessWidget {
  const PopIn({super.key, required this.child, this.delay = Duration.zero});
  final Widget child;
  final Duration delay;

  @override
  Widget build(BuildContext context) {
    final totalMs = Motion.slow.inMilliseconds + delay.inMilliseconds;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: totalMs),
      curve: Interval(delay.inMilliseconds / totalMs, 1, curve: Curves.elasticOut),
      child: child,
      builder: (_, t, child) => Transform.scale(scale: t, child: Opacity(opacity: t.clamp(0, 1), child: child)),
    );
  }
}

/// A number that counts up to [value] (and animates again when the value changes).
class CountUp extends StatelessWidget {
  const CountUp({super.key, required this.value, required this.format, this.style});
  final double value;
  final String Function(double v) format;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: value),
      duration: const Duration(milliseconds: 1100),
      curve: Curves.easeOutQuart,
      builder: (_, v, __) => Text(format(v), style: style),
    );
  }
}

/// Rounded progress bar that fills smoothly to [value] (0..1).
class AnimatedBar extends StatelessWidget {
  const AnimatedBar({super.key, required this.value, required this.color, required this.background, this.height = 8});
  final double value;
  final Color color;
  final Color background;
  final double height;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: value.clamp(0, 1)),
      duration: const Duration(milliseconds: 1100),
      curve: Curves.easeOutQuart,
      builder: (_, v, __) => ClipRRect(
        borderRadius: BorderRadius.circular(height),
        child: LinearProgressIndicator(value: v, minHeight: height, backgroundColor: background, color: color),
      ),
    );
  }
}

/// Cross-fades + scales between two states of a small widget (e.g. an unticked / ticked icon).
/// Give each state's child a different [Key].
class SwapIn extends StatelessWidget {
  const SwapIn({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: Motion.fast + const Duration(milliseconds: 80),
      switchInCurve: Curves.easeOutBack,
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (c, a) => ScaleTransition(scale: a, child: FadeTransition(opacity: a, child: c)),
      child: child,
    );
  }
}

/// Soft translucent circles for the gradient headers (login, dashboard hero).
class DecorCircles extends StatelessWidget {
  const DecorCircles({super.key});

  @override
  Widget build(BuildContext context) {
    Widget circle(double size, int alpha) => Container(
          width: size,
          height: size,
          decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withAlpha(alpha)),
        );
    return IgnorePointer(
      child: Stack(clipBehavior: Clip.none, children: [
        Positioned(top: -60, right: -40, child: circle(180, 18)),
        Positioned(bottom: -50, left: -30, child: circle(130, 12)),
        Positioned(top: 30, left: 60, child: circle(36, 14)),
      ]),
    );
  }
}

/// Page transition for every MaterialPageRoute: the new page fades in while sliding up a little;
/// the page underneath drifts back slightly. Set once in the theme.
class SmoothPageTransitionsBuilder extends PageTransitionsBuilder {
  const SmoothPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final inCurve = CurvedAnimation(parent: animation, curve: Motion.curve, reverseCurve: Curves.easeInCubic);
    final outCurve = CurvedAnimation(parent: secondaryAnimation, curve: Motion.curve);
    return SlideTransition(
      position: Tween(begin: Offset.zero, end: const Offset(-0.06, 0)).animate(outCurve),
      child: FadeTransition(
        opacity: inCurve,
        child: SlideTransition(
          position: Tween(begin: const Offset(0, 0.05), end: Offset.zero).animate(inCurve),
          child: child,
        ),
      ),
    );
  }
}
