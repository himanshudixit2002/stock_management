import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../config/theme.dart';

/// A pad for the six digits of a key, as on a phone. The number keys of a
/// computer work as well.
class DigitPad extends StatefulWidget {
  const DigitPad({
    super.key,
    required this.value,
    required this.onChanged,
    this.length = 6,
    this.enabled = true,
  });

  final String value;
  final ValueChanged<String> onChanged;
  final int length;
  final bool enabled;

  @override
  State<DigitPad> createState() => _DigitPadState();
}

class _DigitPadState extends State<DigitPad> {
  final _focus = FocusNode(debugLabel: 'digits');

  /// What is typed, also before the page was drawn again: two quick keys used to
  /// count as one.
  late String _now = widget.value;

  @override
  void didUpdateWidget(DigitPad old) {
    super.didUpdateWidget(old);
    _now = widget.value;
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _type(String digit) {
    if (!widget.enabled || _now.length >= widget.length) return;
    HapticFeedback.selectionClick();
    widget.onChanged(_now += digit);
  }

  void _back() {
    if (!widget.enabled || _now.isEmpty) return;
    HapticFeedback.selectionClick();
    widget.onChanged(_now = _now.substring(0, _now.length - 1));
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.backspace) {
      _back();
      return KeyEventResult.handled;
    }
    // "4", and "Numpad 4" where the keyboard sends no sign along.
    final sign = event.character ?? event.logicalKey.keyLabel.split(' ').last;
    if (!RegExp(r'^\d$').hasMatch(sign)) {
      return KeyEventResult.ignored;
    }
    _type(sign);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final short = MediaQuery.sizeOf(context).height < 700;
    final height = short ? 48.0 : 56.0;
    Widget row(List<Widget> keys) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        spacing: 8,
        children: [for (final key in keys) Expanded(child: key)],
      ),
    );
    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final digits in ['123', '456', '789'])
            row([
              for (final digit in digits.split(''))
                _PadKey(
                  height: height,
                  label: digit,
                  onTap: widget.enabled ? () => _type(digit) : null,
                  child: _digit(context, digit),
                ),
            ]),
          row([
            const SizedBox.shrink(),
            _PadKey(
              height: height,
              label: '0',
              onTap: widget.enabled ? () => _type('0') : null,
              child: _digit(context, '0'),
            ),
            _PadKey(
              height: height,
              label: 'Take the last one away',
              quiet: true,
              onTap: widget.enabled && widget.value.isNotEmpty ? _back : null,
              child: Icon(
                Icons.backspace_outlined,
                size: 24,
                color: widget.value.isEmpty
                    ? AppTheme.iconMute(context)
                    : AppTheme.textPri(context),
              ),
            ),
          ]),
        ],
      ),
    );
  }

  Widget _digit(BuildContext context, String digit) => Text(
    digit,
    textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.4),
    style: AppTheme.display(28, color: AppTheme.textPri(context)),
  );
}

class _PadKey extends StatelessWidget {
  const _PadKey({
    required this.height,
    required this.label,
    required this.child,
    required this.onTap,
    this.quiet = false,
  });

  final double height;
  final String label;
  final Widget child;
  final VoidCallback? onTap;
  final bool quiet;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    onTap: onTap,
    child: Material(
      color: quiet ? Colors.transparent : AppTheme.well(context),
      borderRadius: BorderRadius.circular(AppTheme.radiusMD),
      child: InkWell(
        // The keyboard belongs to the digits, not to one of these.
        canRequestFocus: false,
        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
        onTap: onTap,
        child: SizedBox(
          height: height,
          child: Center(child: child),
        ),
      ),
    ),
  );
}
