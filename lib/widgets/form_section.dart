import 'package:flutter/material.dart';

import '../config/theme.dart';
import 'animations.dart';
import 'brand/toy_block.dart';
import 'glass_panel.dart';

/// A titled group of form fields.
///
/// The stock forms each hand-rolled one flat `Form > Column` inside a single
/// panel, so a seven-field screen read as an undifferentiated wall. Grouping
/// them into named sections is the difference between a form you scan and a
/// form you wade through.
///
/// Pass [index] when several sections sit in a column so they stagger in.
class FormSection extends StatelessWidget {
  const FormSection({
    super.key,
    required this.title,
    required this.children,
    this.subtitle,
    this.icon,
    this.accent,
    this.trailing,
    this.index = 0,
    this.gap = AppTheme.spacingMD,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;

  /// Colour for the icon chip. Defaults to the brand primary.
  final Color? accent;

  final Widget? trailing;
  final List<Widget> children;
  final int index;

  /// Vertical space inserted between [children].
  final double gap;

  /// Without the spacers that callers put between their fields: the [gap] is
  /// here already, and with both there were three gaps for one.
  Iterable<Widget> get _fields =>
      children.where((child) => !(child is SizedBox && child.child == null));

  /// Whether [context] stands in a section, which spaces its fields itself.
  static bool spaces(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_InSection>() != null;

  @override
  Widget build(BuildContext context) {
    final color = accent ?? AppTheme.primary(context);

    return FadeSlideIn(
      index: index,
      child: Padding(
        padding: const EdgeInsets.only(bottom: AppTheme.spacingLG),
        child: GlassPanel(
          padding: const EdgeInsets.all(AppTheme.spacingLG),
          borderRadius: AppTheme.radiusLG,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (icon != null) ...[
                    ToyBlock(icon: icon!, color: color, size: 36),
                    const SizedBox(width: AppTheme.spacingMD),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        if (subtitle != null)
                          Text(
                            subtitle!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                      ],
                    ),
                  ),
                  // Only the room it needs, at the right edge.
                  if (trailing != null) ...[
                    const SizedBox(width: AppTheme.spacingSM),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 180),
                      child: trailing!,
                    ),
                  ],
                ],
              ),
              const SizedBox(height: AppTheme.spacingLG),
              _InSection(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final (i, child) in _fields.indexed) ...[
                      if (i > 0) SizedBox(height: gap),
                      child,
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InSection extends InheritedWidget {
  const _InSection({required super.child});

  @override
  bool updateShouldNotify(_InSection oldWidget) => false;
}
