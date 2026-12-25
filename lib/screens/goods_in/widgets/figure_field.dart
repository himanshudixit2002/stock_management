import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../config/theme.dart';
import '../../../widgets/goods_table.dart' show ScanCatcher;

/// A number in the table of a delivery, for somebody who types and never looks for
/// the mouse.
///
/// [text] is what the list says. The field follows it when something else changed
/// it, and leaves "12." alone while somebody is on the way to 12.50.
class FigureField extends StatefulWidget {
  const FigureField({
    super.key,
    required this.text,
    required this.label,
    required this.onChanged,
    required this.focusNode,
    this.hint = '',
    this.unit = '',
    this.decimal = false,
    this.enabled = true,
    this.onEnter,
    this.onPlus,
    this.onMove,
    this.onCode,
    this.color,
    this.large = false,
  });

  final String text;

  /// Read out, not drawn: the head of the table says it.
  final String label;
  final ValueChanged<String> onChanged;
  final FocusNode focusNode;

  /// Grey, where nothing is typed: the price of the last time.
  final String hint;

  /// Small behind the number: "box".
  final String unit;
  final bool decimal;
  final bool enabled;
  final VoidCallback? onEnter;

  /// "10+1" are ten and a free one.
  final VoidCallback? onPlus;

  /// Up or down, to the same field of the line above or below.
  final ValueChanged<int>? onMove;

  /// A scanner typed a whole code in here.
  final ValueChanged<String>? onCode;
  final Color? color;
  final bool large;

  @override
  State<FigureField> createState() => _FigureFieldState();
}

class _FigureFieldState extends State<FigureField> {
  late final _text = TextEditingController(text: widget.text);
  final _scan = ScanCatcher();

  @override
  void initState() {
    super.initState();
    widget.focusNode
      ..addListener(_mark)
      ..onKeyEvent = _onKey;
  }

  @override
  void didUpdateWidget(FigureField old) {
    super.didUpdateWidget(old);
    if (old.focusNode != widget.focusNode) {
      old.focusNode.removeListener(_mark);
      widget.focusNode
        ..addListener(_mark)
        ..onKeyEvent = _onKey;
    }
    if (widget.text != old.text && !_same(widget.text, _text.text)) {
      _text.text = widget.text;
      if (widget.focusNode.hasFocus) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _mark();
        });
      }
    }
  }

  @override
  void dispose() {
    widget.focusNode.removeListener(_mark);
    _text.dispose();
    super.dispose();
  }

  static bool _same(String a, String b) =>
      (double.tryParse(a) ?? 0) == (double.tryParse(b) ?? 0);

  /// All of it is marked, so the next figure takes its place.
  void _mark() {
    // An empty field says what it is for until the cursor is in it.
    setState(() {});
    if (!widget.focusNode.hasFocus) return;
    _scan.begin(_text.text);
    _text.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _text.text.length,
    );
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    if (event.character == '+' && widget.onPlus != null) {
      widget.onPlus!();
      return KeyEventResult.handled;
    }
    final by = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowUp => -1,
      LogicalKeyboardKey.arrowDown => 1,
      _ => 0,
    };
    if (by == 0 || widget.onMove == null) return KeyEventResult.ignored;
    widget.onMove!(by);
    return KeyEventResult.handled;
  }

  void _done() {
    final code = _scan.caught;
    if (code != null && widget.onCode != null) {
      _scan.begin(_text.text);
      widget.onCode!(code);
      return;
    }
    widget.onEnter?.call();
  }

  @override
  Widget build(BuildContext context) {
    final style = widget.large
        ? AppTheme.display(24, color: AppTheme.textPri(context))
        : TextStyle(
            fontSize: 14,
            fontFeatures: AppTheme.tabular,
            color: widget.color ?? AppTheme.textPri(context),
          );
    return Semantics(
      label: widget.label,
      child: TextField(
        controller: _text,
        focusNode: widget.focusNode,
        enabled: widget.enabled,
        textAlign: widget.large ? TextAlign.start : TextAlign.end,
        keyboardType: TextInputType.numberWithOptions(decimal: widget.decimal),
        // Enter goes where the page sends it, and not to the next field.
        onEditingComplete: () {},
        onSubmitted: (_) => _done(),
        onChanged: widget.onChanged,
        inputFormatters: [
          FilteringTextInputFormatter.allow(
            RegExp(widget.decimal ? r'^\d*\.?\d{0,2}' : r'\d'),
          ),
          _scan,
        ],
        style: style,
        decoration: InputDecoration(
          isDense: true,
          hintText: widget.hint.isNotEmpty
              ? widget.hint
              : widget.focusNode.hasFocus
              ? ''
              : widget.unit.isEmpty
              ? '–'
              : widget.unit,
          hintStyle: style.copyWith(color: AppTheme.textMute(context)),
          // Room is kept for it also where it does not show, and the hint has none.
          suffixText:
              widget.unit.isEmpty ||
                  _text.text.isEmpty && !widget.focusNode.hasFocus
              ? null
              : ' ${widget.unit}',
          suffixStyle: TextStyle(
            fontSize: 12,
            color: AppTheme.textTer(context),
          ),
          contentPadding: EdgeInsets.symmetric(
            horizontal: 10,
            vertical: widget.large ? 12 : 11,
          ),
        ),
      ),
    );
  }
}
