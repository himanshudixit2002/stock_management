import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../config/motion.dart';
import '../config/theme.dart';
import '../utils/responsive.dart';

/// A raised surface panel.
///
/// This used to apply a `BackdropFilter` frosted-glass blur on web (native
/// skipped it to avoid black backdrop artifacts). That was the app's single
/// largest source of web jank: on CanvasKit every `BackdropFilter` forces a
/// `saveLayer` and re-blurs everything painted behind it on each dirty frame,
/// and there are ~155 of these across the app — ten at once on a screen like
/// invoice detail. Web now renders the same opaque surface as native.
class GlassPanel extends StatelessWidget {
  final Widget child;
  final double borderRadius;
  final EdgeInsetsGeometry? padding;
  final Border? border;

  /// When true, uses higher opacity for text-heavy content (WCAG contrast).
  final bool useContentVariant;

  const GlassPanel({
    super.key,
    required this.child,
    this.borderRadius = AppTheme.radiusLG,
    this.padding,
    this.border,
    this.useContentVariant = false,
  });

  @override
  Widget build(BuildContext context) {
    final surface = useContentVariant
        ? AppTheme.glassContent(context)
        : AppTheme.surface(context);
    final defaultBorder = Border.all(
      color: AppTheme.glassBorderCont(context),
      width: 1,
    );

    // Crisp machined porcelain/graphite panel — zero BackdropFilter overhead.
    return RepaintBoundary(
      child: Container(
        padding: padding,
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(borderRadius),
          border: border ?? defaultBorder,
          boxShadow: AppTheme.shadowFor(context, level: 1),
        ),
        // List rows draw their tap ripple on the nearest Material. Without one
        // in here that is the Scaffold's, hidden behind this panel's colour.
        // Material resets the text style, so hand it the one already in force.
        child: Material(
          type: MaterialType.transparency,
          textStyle: DefaultTextStyle.of(context).style,
          child: child,
        ),
      ),
    );
  }
}

/// Glass-style card for list/grid items with InkWell support.
/// Uses content variant by default for text readability.
/// Includes subtle scale-down press feedback when tappable.
class GlassCard extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final double borderRadius;
  final String? semanticLabel;

  /// When true (default), uses higher opacity for text readability.
  final bool useContentVariant;

  const GlassCard({
    super.key,
    required this.child,
    this.onTap,
    this.borderRadius = AppTheme.radiusLG,
    this.useContentVariant = true,
    this.semanticLabel,
  });

  @override
  State<GlassCard> createState() => _GlassCardState();
}

class _GlassCardState extends State<GlassCard> {
  bool _isPressed = false;
  bool _isHovered = false;

  void _handleTapDown(TapDownDetails _) {
    setState(() => _isPressed = true);
  }

  void _handleTapUp(TapUpDetails _) {
    setState(() => _isPressed = false);
  }

  void _handleTapCancel() {
    setState(() => _isPressed = false);
  }

  @override
  Widget build(BuildContext context) {
    final reduce = reduceMotion(context);
    final surface = widget.useContentVariant
        ? AppTheme.glassContent(context)
        : AppTheme.surface(context);
    final hovering = kIsWeb && _isHovered && widget.onTap != null;
    final Border border = hovering
        ? Border.all(
            color: AppTheme.primary(context).withValues(alpha: 0.55),
            width: 1.2,
          )
        : Border.all(color: AppTheme.glassBorderCont(context), width: 1);

    final innerContent = widget.onTap != null
        ? Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: () {
                HapticFeedback.selectionClick();
                widget.onTap!();
              },
              borderRadius: BorderRadius.circular(widget.borderRadius),
              child: widget.child,
            ),
          )
        : widget.child;

    final container = AnimatedContainer(
      duration: reduce ? Duration.zero : const Duration(milliseconds: 140),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(widget.borderRadius),
        border: border,
        boxShadow: hovering
            ? AppTheme.neuShadow(context, level: 2)
            : AppTheme.shadowFor(context, level: _isPressed ? 0 : 1),
      ),
      child: innerContent,
    );

    if (widget.onTap != null) {
      final interactive = Semantics(
        button: true,
        label: widget.semanticLabel,
        child: GestureDetector(
          onTapDown: _handleTapDown,
          onTapUp: _handleTapUp,
          onTapCancel: _handleTapCancel,
          child: AnimatedScale(
            scale: !reduce && _isPressed ? 0.97 : 1.0,
            duration: reduce ? Duration.zero : kPressDuration,
            curve: kPressCurve,
            child: container,
          ),
        ),
      );

      if (kIsWeb) {
        return MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _isHovered = true),
          onExit: (_) => setState(() => _isHovered = false),
          child: interactive,
        );
      }
      return interactive;
    }
    return widget.semanticLabel != null
        ? Semantics(label: widget.semanticLabel, child: container)
        : container;
  }
}

/// Section card with glass effect for Reports, Settings, forms, etc.
class GlassSectionCard extends StatelessWidget {
  final Widget child;
  final String? title;
  final Widget? trailing;
  final IconData? icon;
  final Color? iconColor;

  const GlassSectionCard({
    super.key,
    required this.child,
    this.title,
    this.trailing,
    this.icon,
    this.iconColor,
  });

  @override
  Widget build(BuildContext context) {
    final content = Container(
      decoration: BoxDecoration(
        color: AppTheme.glassContent(context),
        borderRadius: BorderRadius.circular(AppTheme.radiusLG),
        border: Border.all(color: AppTheme.glassBorderCont(context), width: 1),
        boxShadow: AppTheme.shadowFor(context, level: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if ((title != null && title!.isNotEmpty) || trailing != null) ...[
            Padding(
              padding: EdgeInsets.fromLTRB(
                Responsive.cardPadding(context),
                12,
                Responsive.cardPadding(context),
                6,
              ),
              child: Row(
                children: [
                  if (icon != null) ...[
                    Icon(
                      icon,
                      size: 20,
                      color: iconColor == null
                          ? AppTheme.primary(context)
                          : AppTheme.adaptiveAccent(context, iconColor!),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: title != null && title!.isNotEmpty
                        ? Text(
                            title!,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.textPri(context),
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                  if (trailing != null) ...[trailing!],
                ],
              ),
            ),
          ],
          Padding(
            padding: EdgeInsets.all(Responsive.cardPadding(context)),
            child: child,
          ),
        ],
      ),
    );

    // Opaque on web too — see [GlassPanel] for why the BackdropFilter went.
    return content;
  }
}
