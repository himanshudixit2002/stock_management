import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../config/motion.dart';
import '../config/theme.dart';
import '../providers/theme_provider.dart';

/// Machined, recessed inset well for inputs, segmented tracks, and toggles.
/// Uses subtle clipped shading + a crisp hairline rim (never thick muddy blur)
/// and isolates [child] in its own [RepaintBoundary] so animations stay cheap.
class NeumorphicWell extends StatelessWidget {
  final Widget child;
  final double borderRadius;
  final EdgeInsetsGeometry? padding;
  final Color? color;
  final Color? borderColor;
  final double depth;

  const NeumorphicWell({
    super.key,
    required this.child,
    this.borderRadius = AppTheme.radiusMD,
    this.padding,
    this.color,
    this.borderColor,
    this.depth = 1.0,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final fill = color ?? AppTheme.well(context);
    final rim =
        borderColor ??
        (isDark
            ? const Color(0xFF1F2B38)
            : const Color(0xFFCFD8E3).withValues(alpha: 0.95));

    return RepaintBoundary(
      child: CustomPaint(
        painter: _InnerShadowPainter(
          fillColor: fill,
          rimColor: rim,
          borderRadius: borderRadius,
          topShadow: isDark
              ? Colors.black.withValues(alpha: (0.48 * depth).clamp(0.0, 1.0))
              : const Color(
                  0xFF0F172A,
                ).withValues(alpha: (0.08 * depth).clamp(0.0, 1.0)),
          bottomHighlight: isDark
              ? const Color(
                  0xFF334155,
                ).withValues(alpha: (0.28 * depth).clamp(0.0, 1.0))
              : Colors.white.withValues(alpha: (0.85 * depth).clamp(0.0, 1.0)),
        ),
        child: Padding(
          padding: padding ?? EdgeInsets.zero,
          child: RepaintBoundary(child: child),
        ),
      ),
    );
  }
}

class _InnerShadowPainter extends CustomPainter {
  final Color fillColor;
  final Color rimColor;
  final double borderRadius;
  final Color topShadow;
  final Color bottomHighlight;

  const _InnerShadowPainter({
    required this.fillColor,
    required this.rimColor,
    required this.borderRadius,
    required this.topShadow,
    required this.bottomHighlight,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(borderRadius));
    canvas.save();
    canvas.clipRRect(rrect);

    canvas.drawRRect(rrect, Paint()..color = fillColor);

    // Dual gradient bevels simulate recessed depth without MaskFilter.blur
    // shader passes during scrolling or transitions.
    final shadowPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [topShadow, topShadow.withValues(alpha: 0)],
        stops: const [0.0, 0.55],
      ).createShader(rect);
    canvas.drawRRect(rrect.deflate(1.0).shift(const Offset(0.5, 0.5)), shadowPaint);

    final highlightPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [bottomHighlight.withValues(alpha: 0), bottomHighlight],
        stops: const [0.45, 1.0],
      ).createShader(rect);
    canvas.drawRRect(rrect.deflate(1.0).shift(const Offset(-0.5, -0.5)), highlightPaint);

    canvas.restore();

    canvas.drawRRect(
      rrect.deflate(0.5),
      Paint()
        ..color = rimColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );
  }

  @override
  bool shouldRepaint(covariant _InnerShadowPainter oldDelegate) =>
      oldDelegate.fillColor != fillColor ||
      oldDelegate.rimColor != rimColor ||
      oldDelegate.borderRadius != borderRadius ||
      oldDelegate.topShadow != topShadow ||
      oldDelegate.bottomHighlight != bottomHighlight;
}

/// Crisp machined sun/moon pill switch bound to [ThemeProvider].
/// Clear rim border keeps it visible on both porcelain light and carbon dark,
/// with a >=44dp accessible hit box.
class NeumorphicThemeToggle extends StatelessWidget {
  final double width;
  final double height;
  final VoidCallback? onToggle;

  const NeumorphicThemeToggle({
    super.key,
    this.width = 58,
    this.height = 32,
    this.onToggle,
  });

  void _handleToggle(BuildContext context, bool isDark) {
    HapticFeedback.selectionClick();
    if (onToggle != null) {
      onToggle!();
      return;
    }
    try {
      final provider = Provider.of<ThemeProvider>(context, listen: false);
      provider.setThemeMode(isDark ? ThemeMode.light : ThemeMode.dark);
    } on ProviderNotFoundException {
      // Safe no-op in isolated tests/previews without a ThemeProvider ancestor.
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final reduce = reduceMotion(context);
    final knobSize = height - 8;
    final label = isDark ? 'Switch to light mode' : 'Switch to dark mode';

    return Semantics(
      button: true,
      toggled: isDark,
      label: label,
      child: Tooltip(
        message: isDark ? 'Light mode' : 'Dark mode',
        excludeFromSemantics: true,
        child: FocusableActionDetector(
          mouseCursor: SystemMouseCursors.click,
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) {
                _handleToggle(context, isDark);
                return null;
              },
            ),
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _handleToggle(context, isDark),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: SizedBox(
                  width: width,
                  height: height,
                  child: NeumorphicWell(
                    borderRadius: AppTheme.radiusPill,
                    color: isDark
                        ? const Color(0xFF0E141C)
                        : const Color(0xFFDDE5EE),
                    borderColor: isDark
                        ? const Color(0xFF2B3A4B)
                        : const Color(0xFFBFCBD9),
                    padding: const EdgeInsets.all(4),
                    depth: 0.7,
                    child: Stack(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            SizedBox(
                              width: knobSize,
                              height: knobSize,
                              child: Icon(
                                Icons.wb_sunny_rounded,
                                size: 12,
                                color: isDark
                                    ? const Color(0xFF64748B)
                                    : Colors.transparent,
                              ),
                            ),
                            SizedBox(
                              width: knobSize,
                              height: knobSize,
                              child: Icon(
                                Icons.dark_mode_rounded,
                                size: 12,
                                color: isDark
                                    ? Colors.transparent
                                    : const Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                        AnimatedAlign(
                          duration: reduce
                              ? Duration.zero
                              : const Duration(milliseconds: 200),
                          curve: Curves.easeOutCubic,
                          alignment: isDark
                              ? Alignment.centerRight
                              : Alignment.centerLeft,
                          child: Container(
                            width: knobSize,
                            height: knobSize,
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF1E293B)
                                  : Colors.white,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: isDark
                                    ? AppTheme.primary(
                                        context,
                                      ).withValues(alpha: 0.45)
                                    : const Color(0xFFD5DDE7),
                                width: 0.8,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(
                                    alpha: isDark ? 0.45 : 0.12,
                                  ),
                                  blurRadius: 4,
                                  offset: const Offset(0, 1.5),
                                ),
                              ],
                            ),
                            child: Icon(
                              isDark
                                  ? Icons.dark_mode_rounded
                                  : Icons.wb_sunny_rounded,
                              size: 13,
                              color: AppTheme.primary(context),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Recessed pill track with a crisp raised sliding thumb ("Sign in" | "Join").
class NeumorphicSegmentedPill extends StatelessWidget {
  final List<String> labels;
  final int selectedIndex;
  final ValueChanged<int> onChanged;
  final double height;

  const NeumorphicSegmentedPill({
    super.key,
    required this.labels,
    required this.selectedIndex,
    required this.onChanged,
    this.height = 46,
  }) : assert(labels.length >= 2),
       assert(selectedIndex >= 0 && selectedIndex < labels.length);

  @override
  Widget build(BuildContext context) {
    final reduce = reduceMotion(context);
    final isDark = AppTheme.isDark(context);
    final safeIndex = selectedIndex.clamp(0, labels.length - 1);

    return SizedBox(
      height: height < 44 ? 44 : height,
      child: NeumorphicWell(
        borderRadius: AppTheme.radiusPill,
        padding: const EdgeInsets.all(4),
        depth: 0.65,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final segmentW = constraints.maxWidth / labels.length;
            return Stack(
              children: [
                AnimatedPositioned(
                  duration: reduce
                      ? Duration.zero
                      : const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  left: segmentW * safeIndex,
                  top: 0,
                  bottom: 0,
                  width: segmentW,
                  child: Container(
                    decoration: BoxDecoration(
                      color: AppTheme.card(context),
                      borderRadius: BorderRadius.circular(AppTheme.radiusPill),
                      border: Border.all(
                        color: isDark
                            ? AppTheme.primary(context).withValues(alpha: 0.35)
                            : const Color(0xFFD5DDE7),
                        width: 1,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(
                            alpha: isDark ? 0.35 : 0.08,
                          ),
                          blurRadius: 6,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                  ),
                ),
                Row(
                  children: [
                    for (var i = 0; i < labels.length; i++)
                      Expanded(
                        child: Semantics(
                          button: true,
                          selected: i == safeIndex,
                          label: labels[i],
                          child: ExcludeSemantics(
                            child: FocusableActionDetector(
                              mouseCursor: SystemMouseCursors.click,
                              actions: {
                                ActivateIntent: CallbackAction<ActivateIntent>(
                                  onInvoke: (_) {
                                    if (i == safeIndex) return null;
                                    HapticFeedback.selectionClick();
                                    onChanged(i);
                                    return null;
                                  },
                                ),
                              },
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () {
                                  if (i == safeIndex) return;
                                  HapticFeedback.selectionClick();
                                  onChanged(i);
                                },
                                child: SizedBox.expand(
                                  child: Center(
                                    child: AnimatedDefaultTextStyle(
                                      duration: reduce
                                          ? Duration.zero
                                          : const Duration(milliseconds: 180),
                                      style: TextStyle(
                                        fontFamily: AppTheme.fontFamily,
                                        fontSize: 13.5,
                                        fontWeight: i == safeIndex
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                        color: i == safeIndex
                                            ? AppTheme.primaryText(context)
                                            : AppTheme.textTer(context),
                                      ),
                                      child: Text(
                                        labels[i],
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Precision emblem frame. Defaults to a sleek rounded-square squircle bezel
/// that matches SmartShelfKart's black/cyan warehouse mark with zero awkward
/// triple nesting; pass `circular: true` for circular empty-state icons.
class NeumorphicEmblem extends StatelessWidget {
  final Widget child;
  final double outerSize;
  final double innerSize;
  final bool circular;
  final bool darkCore;

  /// Force dark-surface bezel/shadow styling when mounted on an always-dark
  /// container (e.g. a hero gradient panel) while the app is in light mode.
  final bool onDarkSurface;

  const NeumorphicEmblem({
    super.key,
    required this.child,
    this.outerSize = 88,
    this.innerSize = 68,
    this.circular = true,
    this.darkCore = false,
    this.onDarkSurface = false,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final useDarkOuter = isDark || onDarkSurface;
    final outerRadius = circular ? outerSize / 2 : outerSize * 0.27;
    final innerRadius = circular ? innerSize / 2 : innerSize * 0.25;
    final accent = onDarkSurface
        ? const Color(0xFF22D3EE)
        : AppTheme.primary(context);

    return Container(
      width: outerSize,
      height: outerSize,
      decoration: BoxDecoration(
        color: useDarkOuter
            ? const Color(0xFF0E141C)
            : const Color(0xFFE7EDF4),
        shape: circular ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: circular ? null : BorderRadius.circular(outerRadius),
        border: Border.all(
          color: useDarkOuter
              ? accent.withValues(alpha: 0.28)
              : const Color(0xFFD2DCE8),
          width: 1,
        ),
        boxShadow: useDarkOuter
            ? [
                BoxShadow(
                  color: accent.withValues(alpha: 0.14),
                  blurRadius: 20,
                  spreadRadius: 0,
                ),
                const BoxShadow(
                  color: Color(0x99000000),
                  blurRadius: 14,
                  offset: Offset(0, 6),
                ),
              ]
            : [
                const BoxShadow(
                  color: Color(0xE6FFFFFF),
                  blurRadius: 10,
                  offset: Offset(-3, -3),
                ),
                const BoxShadow(
                  color: Color(0x180F172A),
                  blurRadius: 14,
                  offset: Offset(0, 6),
                ),
              ],
      ),
      alignment: Alignment.center,
      child: Container(
        width: innerSize,
        height: innerSize,
        decoration: BoxDecoration(
          color: darkCore
              ? const Color(0xFF0B0F14)
              : (isDark ? const Color(0xFF1A232E) : Colors.white),
          shape: circular ? BoxShape.circle : BoxShape.rectangle,
          borderRadius: circular ? null : BorderRadius.circular(innerRadius),
          border: Border.all(
            color: darkCore
                ? const Color(0xFF22D3EE).withValues(alpha: 0.25)
                : (isDark
                      ? const Color(0xFF2B3A4B)
                      : const Color(0xFFDCE4EE)),
            width: 1,
          ),
        ),
        alignment: Alignment.center,
        child: child,
      ),
    );
  }
}

/// Crisp machined circular icon button (back arrow, Search, Notifications).
/// Guarantees a >=44dp touch target even when rendered visually smaller.
class NeumorphicCircleButton extends StatefulWidget {
  final Widget child;
  final VoidCallback? onPressed;
  final double size;
  final String? tooltip;
  final bool accent;

  const NeumorphicCircleButton({
    super.key,
    required this.child,
    required this.onPressed,
    this.size = 44,
    this.tooltip,
    this.accent = false,
  });

  @override
  State<NeumorphicCircleButton> createState() => _NeumorphicCircleButtonState();
}

class _NeumorphicCircleButtonState extends State<NeumorphicCircleButton> {
  bool _pressed = false;
  bool _focused = false;
  bool _hovered = false;

  void _activate() {
    if (widget.onPressed == null) return;
    HapticFeedback.selectionClick();
    widget.onPressed!();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    final reduce = reduceMotion(context);
    final isDark = AppTheme.isDark(context);
    final fill = widget.accent
        ? AppTheme.primary(context)
        : (isDark ? const Color(0xFF161F2A) : Colors.white);

    final border = _focused || _hovered
        ? Border.all(
            color: AppTheme.primary(context).withValues(alpha: 0.7),
            width: 1.5,
          )
        : Border.all(
            color: widget.accent
                ? Colors.transparent
                : (isDark
                      ? const Color(0xFF263445)
                      : const Color(0xFFD3DCE7)),
            width: 1,
          );

    final shadows = !_pressed && enabled
        ? (widget.accent
              ? AppTheme.coloredShadow(AppTheme.primary(context))
              : [
                  BoxShadow(
                    color: Colors.black.withValues(
                      alpha: isDark ? 0.35 : 0.08,
                    ),
                    blurRadius: _hovered ? 12 : 8,
                    offset: const Offset(0, 3),
                  ),
                ])
        : const <BoxShadow>[];

    Widget button = FocusableActionDetector(
      enabled: enabled,
      mouseCursor: enabled
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onShowHoverHighlight: (v) {
        if (mounted && _hovered != v) setState(() => _hovered = v);
      },
      onShowFocusHighlight: (v) {
        if (mounted && _focused != v) setState(() => _focused = v);
      },
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            _activate();
            return null;
          },
        ),
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
        onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
        onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
        onTap: enabled ? _activate : null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: AnimatedScale(
              scale: !reduce && _pressed ? 0.94 : 1.0,
              duration: kPressDuration,
              curve: kPressCurve,
              child: Opacity(
                opacity: enabled ? 1.0 : 0.5,
                child: AnimatedContainer(
                  duration: reduce ? Duration.zero : kPressDuration,
                  width: widget.size,
                  height: widget.size,
                  decoration: BoxDecoration(
                    color: fill,
                    shape: BoxShape.circle,
                    boxShadow: shadows,
                    border: border,
                  ),
                  alignment: Alignment.center,
                  child: widget.child,
                ),
              ),
            ),
          ),
        ),
      ),
    );

    if (widget.tooltip != null) {
      button = Tooltip(
        message: widget.tooltip!,
        excludeFromSemantics: true,
        child: button,
      );
    }
    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.tooltip,
      child: button,
    );
  }
}

/// Active accent pill + subtle muted dots for actual multi-step indicators.
class NeumorphicStepDots extends StatelessWidget {
  final int count;
  final int activeIndex;
  final bool decorative;

  const NeumorphicStepDots({
    super.key,
    required this.count,
    required this.activeIndex,
    this.decorative = false,
  });

  @override
  Widget build(BuildContext context) {
    final reduce = reduceMotion(context);
    final inactiveColor = AppTheme.dividerStrongC(context);
    final activeColor = AppTheme.primary(context);
    final clamped = activeIndex.clamp(0, count > 0 ? count - 1 : 0);

    final row = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < count; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          AnimatedContainer(
            duration: reduce ? Duration.zero : const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            width: i == clamped ? 18 : 6,
            height: 6,
            decoration: BoxDecoration(
              color: i == clamped ? activeColor : inactiveColor,
              borderRadius: BorderRadius.circular(AppTheme.radiusPill),
            ),
          ),
        ],
      ],
    );

    if (decorative) return ExcludeSemantics(child: row);
    return Semantics(
      label: 'Step ${clamped + 1} of $count',
      child: row,
    );
  }
}

/// Machined inset text field with crisp border state, subtle cyan focus halo
/// (never double-bordered), persistent label, controller sync, and liveRegion errors.
class NeumorphicTextField extends StatefulWidget {
  final TextEditingController controller;
  final FocusNode? focusNode;
  final String label;
  final String? hint;
  final IconData prefixIcon;
  final Widget? suffix;
  final bool obscureText;
  final TextInputType keyboardType;
  final Iterable<String>? autofillHints;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;
  final String? Function(String?)? validator;

  const NeumorphicTextField({
    super.key,
    required this.controller,
    this.focusNode,
    required this.label,
    this.hint,
    required this.prefixIcon,
    this.suffix,
    this.obscureText = false,
    this.keyboardType = TextInputType.text,
    this.autofillHints,
    this.textInputAction,
    this.onSubmitted,
    this.onChanged,
    this.validator,
  });

  @override
  State<NeumorphicTextField> createState() => _NeumorphicTextFieldState();
}

class _NeumorphicTextFieldState extends State<NeumorphicTextField> {
  FocusNode? _ownedFocusNode;
  FocusNode get _focusNode => widget.focusNode ?? _ownedFocusNode!;
  final GlobalKey<FormFieldState<String>> _fieldKey =
      GlobalKey<FormFieldState<String>>();
  bool _hasFocus = false;

  @override
  void initState() {
    super.initState();
    if (widget.focusNode == null) _ownedFocusNode = FocusNode();
    _focusNode.addListener(_onFocusChange);
    widget.controller.addListener(_onControllerChange);
  }

  @override
  void didUpdateWidget(NeumorphicTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChange);
      widget.controller.addListener(_onControllerChange);
      _onControllerChange();
    }
    if (oldWidget.focusNode != widget.focusNode) {
      oldWidget.focusNode?.removeListener(_onFocusChange);
      _ownedFocusNode?.removeListener(_onFocusChange);
      if (widget.focusNode == null) {
        _ownedFocusNode ??= FocusNode();
      } else {
        _ownedFocusNode?.dispose();
        _ownedFocusNode = null;
      }
      _focusNode.addListener(_onFocusChange);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChange);
    _focusNode.removeListener(_onFocusChange);
    _ownedFocusNode?.dispose();
    super.dispose();
  }

  void _onFocusChange() {
    final focused = _focusNode.hasFocus;
    if (focused != _hasFocus && mounted) {
      setState(() => _hasFocus = focused);
    }
  }

  void _onControllerChange() {
    final state = _fieldKey.currentState;
    if (state != null && state.value != widget.controller.text) {
      state.didChange(widget.controller.text);
    }
  }

  @override
  Widget build(BuildContext context) {
    final reduce = reduceMotion(context);
    final isDark = AppTheme.isDark(context);
    return _ControllerSyncedFormField(
      key: _fieldKey,
      controller: widget.controller,
      validator: widget.validator,
      builder: (fieldState) {
        final hasError = fieldState.hasError;
        final accent = AppTheme.primary(context);
        final borderColor = hasError
            ? AppTheme.danger(context)
            : (_hasFocus
                  ? accent
                  : (isDark
                        ? const Color(0xFF233040)
                        : const Color(0xFFCFD8E3)));

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 2, bottom: 6),
              child: Text(
                widget.label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: hasError
                      ? AppTheme.danger(context)
                      : (_hasFocus
                            ? AppTheme.primaryText(context)
                            : AppTheme.textSec(context)),
                ),
              ),
            ),
            AnimatedContainer(
              duration: reduce
                  ? Duration.zero
                  : const Duration(milliseconds: 150),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(AppTheme.radiusMD),
                boxShadow: _hasFocus && !hasError
                    ? [
                        BoxShadow(
                          color: accent.withValues(alpha: isDark ? 0.20 : 0.16),
                          blurRadius: 10,
                          spreadRadius: 0,
                        ),
                      ]
                    : const [],
              ),
              child: NeumorphicWell(
                borderRadius: AppTheme.radiusMD,
                color: _hasFocus
                    ? (isDark ? const Color(0xFF101720) : Colors.white)
                    : AppTheme.inputFill(context),
                borderColor: borderColor,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                depth: _hasFocus ? 0.35 : 0.75,
                child: Semantics(
                  label: widget.label,
                  child: TextField(
                    controller: widget.controller,
                    focusNode: _focusNode,
                    obscureText: widget.obscureText,
                    keyboardType: widget.keyboardType,
                    autofillHints: widget.autofillHints,
                    textInputAction: widget.textInputAction,
                    onSubmitted: widget.onSubmitted,
                    onChanged: (v) {
                      fieldState.didChange(v);
                      widget.onChanged?.call(v);
                    },
                    style: TextStyle(
                      fontSize: 14.5,
                      color: AppTheme.textPri(context),
                      fontWeight: FontWeight.w500,
                    ),
                    decoration: InputDecoration(
                      hintText: widget.hint ?? widget.label,
                      hintStyle: TextStyle(
                        fontSize: 14,
                        color: AppTheme.textTer(context).withValues(alpha: 0.78),
                      ),
                      prefixIcon: Icon(
                        widget.prefixIcon,
                        size: 18,
                        color: hasError
                            ? AppTheme.danger(context)
                            : (_hasFocus ? accent : AppTheme.textTer(context)),
                      ),
                      suffixIcon: widget.suffix,
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      errorBorder: InputBorder.none,
                      focusedErrorBorder: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 14,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (hasError)
              Semantics(
                liveRegion: true,
                child: Padding(
                  padding: const EdgeInsets.only(left: 4, top: 6),
                  child: Text(
                    fieldState.errorText!,
                    style: TextStyle(
                      color: AppTheme.danger(context),
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _ControllerSyncedFormField extends FormField<String> {
  final TextEditingController controller;

  _ControllerSyncedFormField({
    super.key,
    required this.controller,
    super.validator,
    required super.builder,
  }) : super(initialValue: controller.text);

  @override
  FormFieldState<String> createState() => _ControllerSyncedFormFieldState();
}

class _ControllerSyncedFormFieldState extends FormFieldState<String> {
  _ControllerSyncedFormField get _w => widget as _ControllerSyncedFormField;

  @override
  void reset() {
    _w.controller.clear();
    super.reset();
  }
}
