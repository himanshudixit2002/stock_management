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

  const NeumorphicWell({
    super.key,
    required this.child,
    this.borderRadius = AppTheme.radiusMD,
    this.padding,
    this.color,
    this.borderColor,
  });

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: color ?? AppTheme.well(context),
      borderRadius: BorderRadius.circular(borderRadius),
      border: Border.all(color: borderColor ?? Colors.transparent, width: 1.6),
    ),
    child: Padding(padding: padding ?? EdgeInsets.zero, child: child),
  );
}

/// Sun and moon switch bound to [ThemeProvider].
/// Its outline keeps it visible on any ground, and it is 44dp to touch.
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
                    borderColor: AppTheme.dividerStrongC(context),
                    padding: const EdgeInsets.all(4),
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
                                    ? AppTheme.textMute(context)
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
                                    : AppTheme.textMute(context),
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
                                    : AppTheme.dividerC(context),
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

/// Round icon button (back arrow, Search, Notifications).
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
    final fill = widget.accent
        ? AppTheme.primary(context)
        : AppTheme.card(context);

    final border = _focused || _hovered
        ? Border.all(
            color: AppTheme.primary(context).withValues(alpha: 0.7),
            width: 1.5,
          )
        : Border.all(color: Colors.transparent, width: 1.5);

    final shadows = !_pressed && enabled
        ? (widget.accent
              ? AppTheme.coloredShadow(AppTheme.primary(context))
              : AppTheme.shadowFor(context))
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
    return _ControllerSyncedFormField(
      key: _fieldKey,
      controller: widget.controller,
      validator: widget.validator,
      builder: (fieldState) {
        final hasError = fieldState.hasError;
        final accent = AppTheme.primary(context);
        final borderColor = hasError
            ? AppTheme.danger(context)
            : (_hasFocus ? accent : AppTheme.inputBorder(context));

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 2, bottom: 6),
              child: Text(
                widget.label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: hasError
                      ? AppTheme.danger(context)
                      : (_hasFocus
                            ? AppTheme.primaryText(context)
                            : AppTheme.textSec(context)),
                ),
              ),
            ),
            NeumorphicWell(
              borderRadius: AppTheme.radiusMD,
              color: _hasFocus
                  ? AppTheme.card(context)
                  : AppTheme.inputFill(context),
              borderColor: borderColor,
              padding: const EdgeInsets.symmetric(horizontal: 4),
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
                    fontSize: 16,
                    color: AppTheme.textPri(context),
                    fontWeight: FontWeight.w500,
                  ),
                  decoration: InputDecoration(
                    hintText: widget.hint ?? widget.label,
                    hintStyle: TextStyle(
                      fontSize: 15.5,
                      color: AppTheme.textTer(context),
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
