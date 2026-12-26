import 'package:flutter/material.dart';

import '../config/theme.dart';

/// Minus, how many, plus: the one way to count something in a row of a list. A
/// form that asks for nothing else has the bigger `QuantityStepper`.
///
/// Each button is a full 44 px target.
class CountStepper extends StatelessWidget {
  const CountStepper({
    super.key,
    required this.label,
    required this.name,
    required this.onLess,
    required this.onMore,
    this.onType,
    this.takesOut = false,
  });

  /// The count as shown: `3`, or `1 box 2 pcs`.
  final String label;

  /// Of what, for whoever hears it instead.
  final String name;

  /// Null at the end of what is possible.
  final VoidCallback? onLess;
  final VoidCallback? onMore;

  /// Types the number, when the count is tapped.
  final VoidCallback? onType;

  /// The next tap on minus takes it out of the list, so there is a bin.
  final bool takesOut;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: AppTheme.primaryTint(context),
      borderRadius: BorderRadius.circular(AppTheme.radiusSM),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _button(
          context,
          takesOut ? Icons.delete_outline_rounded : Icons.remove_rounded,
          takesOut ? 'Remove $name' : 'One less $name',
          onLess,
        ),
        Flexible(
          child: Semantics(
            button: onType != null,
            label: '$label of $name',
            excludeSemantics: true,
            child: InkWell(
              onTap: onType,
              borderRadius: BorderRadius.circular(AppTheme.radiusXS),
              child: Container(
                constraints: const BoxConstraints(minWidth: 32, minHeight: 44),
                alignment: Alignment.center,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      fontFeatures: AppTheme.tabular,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        _button(context, Icons.add_rounded, 'One more $name', onMore),
      ],
    ),
  );

  Widget _button(
    BuildContext context,
    IconData icon,
    String tooltip,
    VoidCallback? onPressed,
  ) => SizedBox.square(
    dimension: 44,
    child: IconButton(
      tooltip: tooltip,
      padding: EdgeInsets.zero,
      onPressed: onPressed,
      icon: Icon(
        icon,
        size: 20,
        color: onPressed == null
            ? AppTheme.iconMute(context)
            : AppTheme.primaryText(context),
      ),
    ),
  );
}
