import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../config/motion.dart';
import '../config/theme.dart';

/// Fades + slides a widget in on first build. Pass [index] to stagger many of
/// them (lists/grids). Honors reduce-motion: renders the final state instantly.
class FadeSlideIn extends StatelessWidget {
  final Widget child;
  final int index;
  final Duration? duration;
  final Duration? delay;
  final double slideOffset;
  final Axis direction;

  const FadeSlideIn({
    super.key,
    required this.child,
    this.index = 0,
    this.duration,
    this.delay,
    this.slideOffset = kEntranceSlideOffset,
    this.direction = Axis.vertical,
  });

  @override
  Widget build(BuildContext context) {
    if (reduceMotion(context)) return child;
    final dur = duration ?? kEntranceDuration;
    final effectiveDelay = delay ?? staggerDelay(index);
    final animated = child
        .animate(delay: effectiveDelay)
        .fadeIn(duration: dur, curve: kEntranceCurve);
    return direction == Axis.vertical
        ? animated.moveY(
            begin: slideOffset,
            end: 0,
            duration: dur,
            curve: kEntranceCurve,
          )
        : animated.moveX(
            begin: slideOffset,
            end: 0,
            duration: dur,
            curve: kEntranceCurve,
          );
  }
}

/// Fade + gentle scale-in, ideal for hero headers, icons and FABs.
class ScaleFadeIn extends StatelessWidget {
  final Widget child;
  final Duration? duration;
  final Duration? delay;
  final double beginScale;

  const ScaleFadeIn({
    super.key,
    required this.child,
    this.duration,
    this.delay,
    this.beginScale = 0.96,
  });

  @override
  Widget build(BuildContext context) {
    if (reduceMotion(context)) return child;
    final dur = duration ?? kEntranceDuration;
    return child
        .animate(delay: delay ?? Duration.zero)
        .fadeIn(duration: dur, curve: kEntranceCurve)
        .scale(
          begin: Offset(beginScale, beginScale),
          end: const Offset(1, 1),
          duration: dur,
          curve: Curves.easeOutQuart,
        );
  }
}

/// Animated number that counts up from 0 to [value] on first build.
/// Use [formatter] to control display (currency, decimals, suffixes).
class CountUpText extends StatelessWidget {
  final num value;
  final TextStyle? style;
  final String Function(num value)? formatter;
  final Duration? duration;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;

  const CountUpText(
    this.value, {
    super.key,
    this.style,
    this.formatter,
    this.duration,
    this.textAlign,
    this.maxLines,
    this.overflow,
  });

  @override
  Widget build(BuildContext context) {
    final fmt = formatter ?? (v) => v.round().toString();
    Widget textOf(num v) => Text(
      fmt(v),
      style: style,
      textAlign: textAlign,
      maxLines: maxLines,
      overflow: overflow,
    );
    if (reduceMotion(context) || value == 0) return textOf(value);
    return RepaintBoundary(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: value.toDouble()),
        duration: duration ?? kCountUpDuration,
        curve: Curves.easeOutQuart,
        builder: (context, v, _) => textOf(v),
      ),
    );
  }
}

/// A scaffold-friendly static gradient background.
///
/// Previously animated gradient alignment every frame across `AppScreenScaffold`
/// and every stock/excel screen, burning full-viewport GPU fillrate while idle.
class AnimatedGradientBackground extends StatelessWidget {
  final Widget child;
  final List<Color> colors;
  final Duration period;

  const AnimatedGradientBackground({
    super.key,
    required this.child,
    required this.colors,
    this.period = const Duration(seconds: 12),
  });

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: colors,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: child,
    );
  }
}

/// Wraps any [child] with a tactile press response: a subtle scale-down
/// ([kCardPressScale]) + [HapticFeedback.selectionClick] on tap, plus an
/// optional hover lift on web ([kHoverLiftOffset]). Honors reduce-motion by
/// dropping the scale/lift animation (the tap + haptic still fire).
class PlayfulPressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final BorderRadius? borderRadius;

  /// Lift the child slightly on hover (web only). Defaults to true.
  final bool enableHoverLift;

  const PlayfulPressable({
    super.key,
    required this.child,
    this.onTap,
    this.borderRadius,
    this.enableHoverLift = true,
  });

  @override
  State<PlayfulPressable> createState() => _PlayfulPressableState();
}

class _PlayfulPressableState extends State<PlayfulPressable> {
  bool _pressed = false;
  bool _hovered = false;

  void _setPressed(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final reduce = reduceMotion(context);
    final interactive = widget.onTap != null;
    final radius = widget.borderRadius ?? BorderRadius.circular(16);

    final hoverLift =
        widget.enableHoverLift && kIsWeb && _hovered && interactive && !reduce
        ? -kHoverLiftOffset
        : 0.0;
    final scale = !reduce && _pressed && interactive ? kCardPressScale : 1.0;

    Widget result = AnimatedScale(
      scale: scale,
      duration: kPressDuration,
      curve: kPressCurve,
      child: AnimatedSlide(
        offset: Offset(0, hoverLift / 100),
        duration: kHoverDuration,
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );

    if (!interactive) return result;

    result = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _setPressed(true),
      onTapUp: (_) => _setPressed(false),
      onTapCancel: () => _setPressed(false),
      onTap: () {
        HapticFeedback.selectionClick();
        widget.onTap!.call();
      },
      child: ClipRRect(borderRadius: radius, child: result),
    );

    if (kIsWeb) {
      return MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: result,
      );
    }
    return result;
  }
}

/// A primary call-to-action button with a subtle hover shimmer sweep on web.
/// Falls back to a normally styled [ElevatedButton] when reduce-motion is on or
/// the platform is not web. Defaults to a 52px-high, full-width primary button.
class ShimmerButton extends StatefulWidget {
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  /// When true, renders [icon] after [label] (natural for directional arrows
  /// like "Get Started Free ->" and "Sign In ->").
  final bool trailingIcon;
  final bool fullWidth;
  final double height;

  const ShimmerButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.trailingIcon = false,
    this.fullWidth = true,
    this.height = 50,
  });

  @override
  State<ShimmerButton> createState() => _ShimmerButtonState();
}

class _ShimmerButtonState extends State<ShimmerButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final reduce = reduceMotion(context);
    final isDark = AppTheme.isDark(context);

    final labelContent = widget.icon != null
        ? Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: widget.trailingIcon
                ? [
                    Flexible(
                      child: Text(
                        widget.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(widget.icon, size: 19),
                  ]
                : [
                    Icon(widget.icon, size: 19),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        widget.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
          )
        : Text(widget.label, maxLines: 1, overflow: TextOverflow.ellipsis);

    final child = ElevatedButton(
      onPressed: widget.onPressed,
      style: ElevatedButton.styleFrom(
        minimumSize: Size(
          widget.fullWidth ? double.infinity : 0,
          widget.height,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 13),
        disabledBackgroundColor: isDark
            ? const Color(0xFF1F2B38)
            : const Color(0xFFD5DDE7),
        disabledForegroundColor: isDark
            ? const Color(0xFF94A3B8)
            : const Color(0xFF526071),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusMD),
        ),
        textStyle: const TextStyle(
          fontFamily: AppTheme.fontFamily,
          fontSize: 15,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.1,
        ),
      ),
      child: labelContent,
    );

    final button = ConstrainedBox(
      constraints: BoxConstraints(
        minHeight: widget.height,
        minWidth: widget.fullWidth ? double.infinity : 0,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppTheme.radiusMD),
          boxShadow: widget.onPressed != null
              ? AppTheme.coloredShadow(
                  isDark ? const Color(0xFF0E7490) : AppTheme.primary(context),
                )
              : const [],
        ),
        child: child,
      ),
    );

    if (!kIsWeb || reduce || widget.onPressed == null) {
      return button;
    }

    final sweep = _hovered
        ? button.animate().shimmer(
            duration: const Duration(milliseconds: 520),
            color: Colors.white.withValues(alpha: 0.22),
          )
        : button;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: sweep,
    );
  }
}

/// A section title preceded by a small gradient accent bar, with an optional
/// [subtitle]. Wrapped in [FadeSlideIn] unless [animate] is false (or
/// reduce-motion is on, which [FadeSlideIn] already respects).
class SectionHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final bool animate;
  final EdgeInsetsGeometry padding;

  const SectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.animate = true,
    this.padding = const EdgeInsets.symmetric(vertical: 8),
  });

  @override
  Widget build(BuildContext context) {
    final content = Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 5,
            height: subtitle != null ? 34 : 18,
            margin: const EdgeInsets.only(top: 2, right: 10),
            decoration: BoxDecoration(
              color: AppTheme.coralGlow(context),
              borderRadius: BorderRadius.circular(AppTheme.radiusPill),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textPri(context),
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: AppTheme.textSec(context),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );

    if (!animate) return content;
    return FadeSlideIn(child: content);
  }
}

/// An icon centered inside a tinted circular badge, entering with a gentle
/// bounce ([ScaleFadeIn] / easeOutBack). Honors reduce-motion via [ScaleFadeIn].
class AnimatedIconBadge extends StatelessWidget {
  final IconData icon;
  final Color color;
  final double size;

  const AnimatedIconBadge({
    super.key,
    required this.icon,
    required this.color,
    this.size = 44,
  });

  @override
  Widget build(BuildContext context) {
    final adapted = AppTheme.adaptiveAccent(context, color);
    return ScaleFadeIn(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: AppTheme.tint(context, adapted),
          shape: BoxShape.circle,
        ),
        child: Icon(icon, color: adapted, size: size * 0.5),
      ),
    );
  }
}

/// A small live indicator that gently pulses (alerts / notifications / offline).
/// Renders a static dot when reduce-motion is on.
class PulsingDot extends StatefulWidget {
  final Color color;
  final double size;

  const PulsingDot({
    super.key,
    this.color = AppTheme.dangerColor,
    this.size = 10,
  });

  @override
  State<PulsingDot> createState() => _PulsingDotState();
}

class _PulsingDotState extends State<PulsingDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: kPulseDuration,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (reduceMotion(context)) {
      _controller.stop();
      _controller.value = 0;
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Widget _dot(Color color) => Container(
    width: widget.size,
    height: widget.size,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );

  @override
  Widget build(BuildContext context) {
    final color = AppTheme.adaptiveAccent(context, widget.color);
    if (reduceMotion(context)) {
      return SizedBox(
        width: widget.size * 2,
        height: widget.size * 2,
        child: Center(child: _dot(color)),
      );
    }
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          final t = Curves.easeInOut.transform(_controller.value);
          return SizedBox(
            width: widget.size * 2,
            height: widget.size * 2,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Opacity(
                  opacity: (1 - t) * 0.4,
                  child: Container(
                    width: widget.size + widget.size * t,
                    height: widget.size + widget.size * t,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                child!,
              ],
            ),
          );
        },
        child: _dot(color),
      ),
    );
  }
}

/// A consistent bottom-sheet content wrapper: rounds the top corners (28px),
/// paints a themed surface + grab handle, and slides up with the spring curve
/// ([kSpringCurve]). Honors reduce-motion (renders in place). This is a content
/// wrapper only — it does not change how the sheet itself is presented.
class SlideUpSheet extends StatelessWidget {
  final Widget child;
  final String? title;
  final String? subtitle;
  final bool showCloseButton;

  /// When false, only the surface + handle styling is applied (no entrance).
  final bool animate;

  const SlideUpSheet({
    super.key,
    required this.child,
    this.title,
    this.subtitle,
    this.showCloseButton = true,
    this.animate = true,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final borderColor = AppTheme.dividerC(context);
    final surface = Container(
      decoration: BoxDecoration(
        color: AppTheme.surface(context),
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppTheme.radiusXL),
        ),
        border: Border.all(
          color: borderColor.withValues(alpha: isDark ? 0.95 : 0.65),
          width: isDark ? 1 : 0.8,
        ),
        boxShadow: isDark
            ? const []
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.14),
                  blurRadius: 24,
                  offset: const Offset(0, -6),
                ),
              ],
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 10),
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppTheme.dividerStrongC(context),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            if (title != null) ...[
              Padding(
                padding: EdgeInsets.fromLTRB(
                  20,
                  10,
                  showCloseButton ? 10 : 20,
                  subtitle != null ? 4 : 0,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            title!,
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.textPri(context),
                              letterSpacing: -0.2,
                            ),
                          ),
                          if (subtitle != null && subtitle!.trim().isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(
                                subtitle!,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: AppTheme.textSec(context),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (showCloseButton)
                      IconButton(
                        tooltip: 'Close',
                        constraints: const BoxConstraints(
                          minWidth: 44,
                          minHeight: 44,
                        ),
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: Icon(
                          Icons.close_rounded,
                          size: 20,
                          color: AppTheme.textSec(context),
                        ),
                      ),
                  ],
                ),
              ),
            ],
            Flexible(child: child),
          ],
        ),
      ),
    );

    if (!animate || reduceMotion(context)) return surface;
    return surface
        .animate()
        .fadeIn(duration: kSheetDuration)
        .moveY(
          begin: 24,
          end: 0,
          duration: kSheetDuration,
          curve: kSpringCurve,
        );
  }
}
