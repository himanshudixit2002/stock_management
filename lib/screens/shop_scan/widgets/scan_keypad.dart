import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../config/theme.dart';

/// Digits big enough for a thumb, always in the same place.
///
/// The phone's own keyboard hides half the card, brings autocorrect, and moves
/// everything each time it opens.
class ScanKeypad extends StatelessWidget {
  const ScanKeypad({
    super.key,
    required this.onKey,
    required this.allowPoint,
    this.keyHeight = 52,
  });

  /// A digit, `.`, or [erase].
  final ValueChanged<String> onKey;

  /// Prices have paise; packs are counted whole.
  final bool allowPoint;
  final double keyHeight;

  static const erase = '<';

  @override
  Widget build(BuildContext context) {
    const rows = [
      ['1', '2', '3'],
      ['4', '5', '6'],
      ['7', '8', '9'],
      ['.', '0', erase],
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final row in rows)
          Row(
            children: [
              for (final key in row)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(3),
                    child: SizedBox(
                      height: keyHeight,
                      child: key == '.' && !allowPoint
                          ? null
                          : _Key(label: key, onTap: () => onKey(key)),
                    ),
                  ),
                ),
            ],
          ),
      ],
    );
  }

  /// What [typed] becomes when [key] is pressed.
  static String press(String typed, String key) {
    if (key == erase) {
      return typed.isEmpty ? '' : typed.substring(0, typed.length - 1);
    }
    if (key == '.') {
      if (typed.contains('.')) return typed;
      return typed.isEmpty ? '0.' : '$typed.';
    }
    final point = typed.indexOf('.');
    if (point >= 0 ? typed.length - point > 2 : typed.length >= 6) return typed;
    return typed == '0' ? key : typed + key;
  }
}

class _Key extends StatelessWidget {
  const _Key({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: AppTheme.well(context),
    borderRadius: BorderRadius.circular(AppTheme.radiusMD),
    child: InkWell(
      borderRadius: BorderRadius.circular(AppTheme.radiusMD),
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Center(
        child: label == ScanKeypad.erase
            ? Icon(
                Icons.backspace_outlined,
                size: 22,
                color: AppTheme.textSec(context),
                semanticLabel: 'Erase',
              )
            : Text(
                label,
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                  fontFamily: AppTheme.displayFamily,
                  fontSize: 23,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.textPri(context),
                ),
              ),
      ),
    ),
  );
}
