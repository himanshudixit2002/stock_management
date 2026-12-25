import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../config/motion.dart';
import '../config/theme.dart';
import 'brand/toy_block.dart';
import 'desk/marigold_key.dart';
import 'show_sheet.dart';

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

/// The one next thing to do on a screen: a painted marigold block with a
/// darker foot, which goes down when it is pressed.
///
/// There is at most one in view. Everything else is an ordinary button, and
/// that is what makes this one easy to find.
class ShimmerButton extends StatefulWidget {
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  /// When true, [icon] stands after [label].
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
    this.height = 54,
  }) : child = null;

  /// With something of its own in it: an amount, the name of a key.
  const ShimmerButton.child({
    super.key,
    required Widget this.child,
    required this.onPressed,
    this.fullWidth = true,
    this.height = 54,
  }) : label = '',
       icon = null,
       trailingIcon = false;

  final Widget? child;

  @override
  State<ShimmerButton> createState() => _ShimmerButtonState();
}

class _ShimmerButtonState extends State<ShimmerButton>
    implements MarigoldTarget {
  static const double _foot = 4;
  bool _down = false;

  @override
  ModalRoute<dynamic>? route;

  @override
  bool get canPress =>
      mounted &&
      widget.onPressed != null &&
      (route?.isCurrent ?? true) &&
      // Not on a tab that is behind another one.
      TickerMode.valuesOf(context).enabled;

  @override
  void press() => widget.onPressed?.call();

  @override
  void initState() {
    super.initState();
    MarigoldKey.add(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    route = ModalRoute.of(context);
  }

  @override
  void dispose() {
    MarigoldKey.remove(this);
    super.dispose();
  }

  void _press(bool down) {
    if (_down != down) setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    final off = AppTheme.dividerC(context);
    final offInk = AppTheme.textTer(context);
    final radius = BorderRadius.circular(16);
    final icon = widget.icon == null ? null : Icon(widget.icon, size: 20);
    final foot = _down && enabled ? 1.0 : _foot;

    return Listener(
      onPointerDown: (_) => _press(true),
      onPointerUp: (_) => _press(false),
      onPointerCancel: (_) => _press(false),
      child: AnimatedContainer(
        duration: reduceMotion(context)
            ? Duration.zero
            : const Duration(milliseconds: 70),
        margin: EdgeInsets.only(top: _foot - foot),
        padding: EdgeInsets.only(bottom: foot),
        decoration: BoxDecoration(
          color: enabled ? AppTheme.marigoldFoot : Colors.transparent,
          borderRadius: radius,
        ),
        child: ElevatedButton(
          onPressed: widget.onPressed,
          style: ElevatedButton.styleFrom(
            backgroundColor: AppTheme.marigold,
            foregroundColor: AppTheme.toyInk,
            disabledBackgroundColor: off,
            disabledForegroundColor: offInk,
            minimumSize: Size(
              widget.fullWidth ? double.infinity : 0,
              widget.height - _foot,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 10),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            shape: RoundedRectangleBorder(borderRadius: radius),
            textStyle: AppTheme.display(
              17,
              weight: FontWeight.w700,
              height: 1.2,
            ),
          ),
          child:
              widget.child ??
              // Smaller where it does not fit, and never cut: "Change 2
              // produc…" does not say what a tap will do.
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 8,
                  children: [
                    if (icon != null && !widget.trailingIcon) icon,
                    Text(widget.label, maxLines: 1),
                    if (icon != null && widget.trailingIcon) icon,
                  ],
                ),
              ),
        ),
      ),
    );
  }
}

/// A section title with an optional [subtitle]. The size of the letters says it
/// is a heading; it needs no bar beside it. Wrapped in [FadeSlideIn] unless [animate] is false (or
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
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: AppTheme.display(
                    18,
                    weight: FontWeight.w700,
                    height: 1.2,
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
    return ScaleFadeIn(
      child: ToyBlock(icon: icon, color: color, size: size),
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
    final inMiddle = SheetInMiddle.isHere(context);
    final surface = Container(
      decoration: BoxDecoration(
        color: AppTheme.surface(context),
        // In the middle of a computer's window the window has an edge already.
        borderRadius: inMiddle
            ? null
            : const BorderRadius.vertical(
                top: Radius.circular(AppTheme.radiusXL),
              ),
        border: inMiddle
            ? null
            : Border.all(
                color: borderColor.withValues(alpha: isDark ? 0.95 : 0.65),
                width: isDark ? 1 : 0.8,
              ),
        boxShadow: isDark || inMiddle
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
            const Center(child: SheetHandle()),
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
                            style: AppTheme.display(
                              19,
                              color: AppTheme.textPri(context),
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
            // Its own Material: without one the ripple of a row in the sheet
            // was painted behind the sheet.
            Flexible(
              child: Material(type: MaterialType.transparency, child: child),
            ),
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
