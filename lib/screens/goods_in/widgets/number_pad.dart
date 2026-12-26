import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../config/theme.dart';

/// Ten figures for the thumb.
///
/// The phone's own keyboard pushed the page up and down at every line, and hid
/// what was being counted. This one is always in the same place, big enough for
/// one hand, and says nothing it does not mean: there is no minus on it.
class NumberPad extends StatelessWidget {
  const NumberPad({
    super.key,
    required this.onFigure,
    required this.onBack,
    this.corner,
    this.onCorner,
    this.keyHeight = 52,
  });

  final ValueChanged<int> onFigure;
  final VoidCallback onBack;

  /// What the key at the bottom left says: a point, or "+ pcs". Empty without
  /// one.
  final String? corner;
  final VoidCallback? onCorner;
  final double keyHeight;

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    maxScaleFactor: 1.2,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final row in const [
          [1, 2, 3],
          [4, 5, 6],
          [7, 8, 9],
        ])
          Row(
            children: [
              for (final figure in row)
                _Key(
                  '$figure',
                  height: keyHeight,
                  onTap: () => onFigure(figure),
                ),
            ],
          ),
        Row(
          children: [
            _Key(
              corner ?? '',
              height: keyHeight,
              small: (corner ?? '').length > 1,
              onTap: corner == null ? null : onCorner,
            ),
            _Key('0', height: keyHeight, onTap: () => onFigure(0)),
            _Key(
              '',
              height: keyHeight,
              icon: Icons.backspace_outlined,
              label: 'Take the last figure away',
              onTap: onBack,
            ),
          ],
        ),
      ],
    ),
  );
}

class _Key extends StatelessWidget {
  const _Key(
    this.text, {
    required this.height,
    required this.onTap,
    this.icon,
    this.label,
    this.small = false,
  });

  final String text;
  final double height;
  final VoidCallback? onTap;
  final IconData? icon;
  final String? label;
  final bool small;

  @override
  Widget build(BuildContext context) => Expanded(
    child: SizedBox(
      height: height,
      child: onTap == null
          ? null
          : Padding(
              padding: const EdgeInsets.all(3),
              child: Semantics(
                button: true,
                label: label ?? text,
                excludeSemantics: true,
                child: Material(
                  color: AppTheme.well(context),
                  borderRadius: BorderRadius.circular(AppTheme.radiusSM),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    // A finger is quicker than a tap: it counts on the way down.
                    onTapDown: (_) => HapticFeedback.selectionClick(),
                    onTap: onTap,
                    child: Center(
                      child: icon != null
                          ? Icon(
                              icon,
                              size: 24,
                              color: AppTheme.textSec(context),
                            )
                          : FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                text,
                                style: small
                                    ? TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                        color: AppTheme.textSec(context),
                                      )
                                    : AppTheme.display(
                                        24,
                                        color: AppTheme.textPri(context),
                                        height: 1.1,
                                      ),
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

/// Lets a real keyboard type on the pad, where there is one.
class PadByKeyboard extends StatefulWidget {
  const PadByKeyboard({
    super.key,
    required this.child,
    required this.onFigure,
    required this.onBack,
    this.onPoint,
    this.onPlus,
    this.onEnter,
    this.onEscape,
  });

  final Widget child;
  final ValueChanged<int> onFigure;
  final VoidCallback onBack;
  final VoidCallback? onPoint;
  final VoidCallback? onPlus;
  final VoidCallback? onEnter;
  final VoidCallback? onEscape;

  @override
  State<PadByKeyboard> createState() => _PadByKeyboardState();
}

class _PadByKeyboardState extends State<PadByKeyboard> {
  final _focus = FocusNode(debugLabel: 'number pad');

  @override
  void initState() {
    super.initState();
    // Asked for and not left to autofocus: the pad of the line before still has
    // it while it slides away.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: _focus,
    onKeyEvent: (node, event) {
      // What is typed into a field on the panel belongs to that field.
      if (event is KeyUpEvent || !node.hasPrimaryFocus) {
        return KeyEventResult.ignored;
      }
      final key = event.logicalKey;
      if (key == LogicalKeyboardKey.enter ||
          key == LogicalKeyboardKey.numpadEnter) {
        // Held down it would run through the whole list.
        if (event is KeyDownEvent) widget.onEnter?.call();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.escape) {
        widget.onEscape?.call();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.backspace) {
        widget.onBack();
        return KeyEventResult.handled;
      }
      final typed = event.character ?? '';
      final figure = int.tryParse(typed);
      if (figure != null) {
        widget.onFigure(figure);
      } else if (typed == '.' || typed == ',') {
        widget.onPoint?.call();
      } else if (typed == '+') {
        widget.onPlus?.call();
      } else {
        return KeyEventResult.ignored;
      }
      return KeyEventResult.handled;
    },
    child: widget.child,
  );
}
