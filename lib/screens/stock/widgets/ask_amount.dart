import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../utils/currency.dart';
import '../../../widgets/animations.dart';
import '../../pos/widgets/pos_ui.dart';

/// Asks for a sum of money. Null when they changed their mind.
Future<double?> askAmount(
  BuildContext context, {
  required String title,
  required String label,
  double amount = 0,
}) => showPosPanel<double>(
  context,
  maxWidth: 420,
  builder: (_) => _AskAmount(title: title, label: label, amount: amount),
);

class _AskAmount extends StatefulWidget {
  const _AskAmount({
    required this.title,
    required this.label,
    required this.amount,
  });

  final String title;
  final String label;
  final double amount;

  @override
  State<_AskAmount> createState() => _AskAmountState();
}

class _AskAmountState extends State<_AskAmount> {
  late final _typed = TextEditingController(
    text: widget.amount > 0 ? plainNumber(widget.amount) : '',
  );

  @override
  void initState() {
    super.initState();
    _typed.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _typed.text.length,
    );
  }

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  void _done() =>
      Navigator.pop(context, double.tryParse(_typed.text.trim()) ?? 0);

  @override
  Widget build(BuildContext context) => PosPanel(
    title: widget.title,
    footer: ShimmerButton(label: 'Done', onPressed: _done),
    child: TextField(
      controller: _typed,
      autofocus: true,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      textInputAction: TextInputAction.done,
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp(r'^\d{0,8}(\.\d{0,2})?')),
      ],
      onSubmitted: (_) => _done(),
      decoration: InputDecoration(
        labelText: widget.label,
        prefixText: '${Money.symbolOf(context)} ',
      ),
    ),
  );
}
