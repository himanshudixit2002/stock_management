import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../config/motion.dart';
import '../config/theme.dart';
import '../utils/unit_conversion.dart';
import 'animations.dart';
import 'brand/toy_block.dart';

class QuantityStepper extends StatefulWidget {
  final TextEditingController controller;
  final String? label;
  final String? Function(String?)? validator;
  final int unitsPerPack;
  final String packUnit;
  final String baseUnit;

  const QuantityStepper({
    super.key,
    required this.controller,
    this.label,
    this.validator,
    this.unitsPerPack = 1,
    this.packUnit = 'box',
    this.baseUnit = 'pcs',
  });

  @override
  State<QuantityStepper> createState() => _QuantityStepperState();
}

class _QuantityStepperState extends State<QuantityStepper> {
  late final TextEditingController _packController;
  late final TextEditingController _pieceController;

  /// Drives a brief scale bounce on the value field when changed via controls.
  bool _bump = false;
  Timer? _bumpTimer;

  /// While a box or a piece is typed, the total written for it must not come
  /// back and split the pieces again: "15" turned into "1 box 5" under the
  /// cursor, and the next figure went in front of it.
  bool _typing = false;

  bool get _isMixed => widget.unitsPerPack > 1;

  void _triggerBump() {
    if (!mounted) return;
    _bumpTimer?.cancel();
    setState(() => _bump = true);
    _bumpTimer = Timer(const Duration(milliseconds: 130), () {
      if (mounted) setState(() => _bump = false);
    });
  }

  void _increment(int amount) {
    final current = int.tryParse(widget.controller.text) ?? 0;
    final newVal = current + amount;
    if (newVal >= 0) {
      _put(widget.controller, '$newVal');
      _triggerBump();
    }
  }

  /// Leaves the cursor behind the last figure. Setting only the text loses it,
  /// and what is typed next lands in front.
  static void _put(TextEditingController controller, String text) {
    if (controller.text == text) return;
    controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  @override
  void initState() {
    super.initState();
    _packController = TextEditingController();
    _pieceController = TextEditingController();
    widget.controller.addListener(_syncFromTotal);
    _syncFromTotal();
  }

  @override
  void didUpdateWidget(covariant QuantityStepper oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_syncFromTotal);
      widget.controller.addListener(_syncFromTotal);
      _syncFromTotal();
    } else if (oldWidget.unitsPerPack != widget.unitsPerPack) {
      // Another product picked, or a conversion in Settings: the total stands
      // and only the pack/piece split was stale.
      _syncFromTotal();
    }
  }

  @override
  void dispose() {
    _bumpTimer?.cancel();
    widget.controller.removeListener(_syncFromTotal);
    _packController.dispose();
    _pieceController.dispose();
    super.dispose();
  }

  void _syncFromTotal() {
    if (!_isMixed || _typing) return;
    final total = int.tryParse(widget.controller.text) ?? 0;
    final split = splitBaseQuantity(
      baseQuantity: total,
      unitsPerPack: widget.unitsPerPack,
    );
    // Nothing is an empty field with a grey 0, so a figure typed into it does
    // not have to share it with one.
    _put(_packController, split.packs == 0 ? '' : '${split.packs}');
    _put(_pieceController, split.pieces == 0 ? '' : '${split.pieces}');
  }

  void _updateTotalFromMixed() {
    final packs = int.tryParse(_packController.text) ?? 0;
    final pieces = int.tryParse(_pieceController.text) ?? 0;
    final total = toBaseQuantity(
      packs: packs,
      pieces: pieces,
      unitsPerPack: widget.unitsPerPack,
    );
    _typing = true;
    _put(
      widget.controller,
      _packController.text.isEmpty && _pieceController.text.isEmpty
          ? ''
          : '$total',
    );
    _typing = false;
  }

  /// Wraps [child] in a quick scale bounce when the value changes via the
  /// controls. Honors reduce-motion (no scaling).
  Widget _bounce(BuildContext context, Widget child) {
    if (reduceMotion(context)) return child;
    return AnimatedScale(
      scale: _bump ? 1.06 : 1.0,
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOut,
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.label != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              _isMixed
                  ? '${widget.label!} (${widget.packUnit} + ${widget.baseUnit})'
                  : widget.label!,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppTheme.textSec(context),
              ),
            ),
          ),
        if (_isMixed)
          LayoutBuilder(
            builder: (context, box) {
              final parts = Row(
                spacing: 10,
                children: [
                  Expanded(
                    child: _part(
                      _packController,
                      widget.packUnit,
                      TextInputAction.next,
                    ),
                  ),
                  Expanded(
                    child: _part(
                      _pieceController,
                      widget.baseUnit,
                      TextInputAction.done,
                    ),
                  ),
                ],
              );
              // On a small phone, or with large letters, two numbers do not fit
              // between the buttons. Then they stand above them.
              final roomy =
                  box.maxWidth >= MediaQuery.textScalerOf(context).scale(260);
              final total = _total(
                context,
                roomy ? 'Total (${widget.baseUnit})' : 'Total',
              );
              return Column(
                spacing: 8,
                children: [
                  if (!roomy) parts,
                  _between(
                    roomy
                        ? Column(spacing: 8, children: [parts, total])
                        : total,
                  ),
                ],
              );
            },
          )
        else
          _between(
            _bounce(
              context,
              Semantics(
                label: widget.label ?? 'How many',
                child: TextFormField(
                  controller: widget.controller,
                  keyboardType: TextInputType.number,
                  textAlign: TextAlign.center,
                  style: AppTheme.display(28, color: AppTheme.textPri(context)),
                  decoration: const InputDecoration(
                    contentPadding: EdgeInsets.symmetric(vertical: 14),
                  ),
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  validator: widget.validator,
                ),
              ),
            ),
          ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final v
                in _isMixed
                    ? [
                        widget.unitsPerPack,
                        widget.unitsPerPack * 2,
                        widget.unitsPerPack * 5,
                      ]
                    : const [5, 10, 25, 50, 100])
              ActionChip(
                label: Text('+$v'),
                labelPadding: const EdgeInsets.symmetric(horizontal: 3),
                onPressed: () {
                  HapticFeedback.selectionClick();
                  _increment(v);
                },
              ),
          ],
        ),
      ],
    );
  }

  /// [child] between the button that takes away and the one that adds.
  Widget _between(Widget child) => Row(
    spacing: 12,
    children: [
      _StepperButton(
        icon: Icons.remove_rounded,
        label: 'One less',
        onTap: () => _increment(-1),
        onLongPress: () => _increment(-(_isMixed ? widget.unitsPerPack : 10)),
      ),
      Expanded(child: child),
      _StepperButton(
        icon: Icons.add_rounded,
        label: 'One more',
        adds: true,
        onTap: () => _increment(1),
        onLongPress: () => _increment(_isMixed ? widget.unitsPerPack : 10),
      ),
    ],
  );

  /// The boxes, or the loose pieces.
  Widget _part(
    TextEditingController controller,
    String unit,
    TextInputAction action,
  ) => TextFormField(
    controller: controller,
    keyboardType: TextInputType.number,
    textInputAction: action,
    textAlign: TextAlign.center,
    decoration: InputDecoration(
      labelText: unit,
      floatingLabelBehavior: FloatingLabelBehavior.always,
      hintText: '0',
      contentPadding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
    ),
    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
    onChanged: (_) => _updateTotalFromMixed(),
  );

  Widget _total(BuildContext context, String label) => _bounce(
    context,
    TextFormField(
      controller: widget.controller,
      readOnly: true,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: AppTheme.textSec(context),
      ),
      decoration: InputDecoration(
        labelText: label,
        contentPadding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
      ),
      validator: widget.validator,
    ),
  );
}

/// A painted block with a foot, big enough for a thumb. Held down, it goes ten
/// at a time (or a whole pack).
class _StepperButton extends StatelessWidget {
  const _StepperButton({
    required this.icon,
    required this.label,
    required this.onTap,
    required this.onLongPress,
    this.adds = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final bool adds;

  static const double _size = 52;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    // PlayfulPressable owns the tap (press scale + haptic). A wrapping
    // GestureDetector keeps the long press; the two still compete correctly in
    // the shared pointer arena.
    child: GestureDetector(
      onLongPress: () {
        HapticFeedback.selectionClick();
        onLongPress();
      },
      child: PlayfulPressable(
        onTap: onTap,
        borderRadius: BorderRadius.circular(_size * .28),
        child: ToyBlock(
          icon: icon,
          size: _size,
          color: adds ? AppTheme.leaf : AppTheme.peacockLit,
        ),
      ),
    ),
  );
}
