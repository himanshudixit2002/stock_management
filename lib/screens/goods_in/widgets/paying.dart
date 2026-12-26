import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../utils/date_formats.dart';
import '../../pos/widgets/pos_ui.dart';
import '../goods_in_controller.dart';

/// "What did you give them?", as buttons. The amount of "a part" is typed by
/// whoever shows this: on the pad of a phone, or into a field.
class PayingChoices extends StatelessWidget {
  const PayingChoices({
    super.key,
    required this.controller,
    required this.isPart,
    required this.partLabel,
    required this.onPart,
    required this.onWhole,
  });

  final GoodsInController controller;
  final bool isPart;
  final String partLabel;
  final VoidCallback onPart;

  /// Nothing (false) or all of it (true).
  final ValueChanged<bool> onWhole;

  @override
  Widget build(BuildContext context) {
    final draft = controller.draft;
    final paid = draft.paid ?? 0;
    final all = !isPart && paid > 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'What did you give them?',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            PosChoice(
              label: 'Nothing yet',
              selected: !isPart && paid <= 0,
              onTap: () => onWhole(false),
            ),
            PosChoice(
              label: 'All of it',
              selected: all,
              onTap: () => onWhole(true),
            ),
            PosChoice(label: partLabel, selected: isPart, onTap: onPart),
          ],
        ),
        if (paid > 0) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final (id, label) in const [
                ('cash', 'Cash'),
                ('upi', 'UPI'),
                ('bank', 'Bank'),
                ('cheque', 'Cheque'),
              ])
                PosChoice(
                  label: label,
                  selected: draft.method == id,
                  onTap: () => controller.setPaid(paid, method: id),
                ),
            ],
          ),
          if (paid > (draft.total ?? 0) + 0.005)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'That is more than their bill says.',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.danger(context),
                ),
              ),
            ),
        ],
      ],
    );
  }
}

/// The number on their bill and its day. Asked for only by who wants it.
class TheirNumber extends StatefulWidget {
  const TheirNumber({super.key, required this.controller});

  final GoodsInController controller;

  @override
  State<TheirNumber> createState() => _TheirNumberState();
}

class _TheirNumberState extends State<TheirNumber> {
  late final _number = TextEditingController(
    text: widget.controller.draft.billNumber,
  );
  late bool _asks = widget.controller.draft.billNumber.isNotEmpty;
  final _field = FocusNode();

  @override
  void dispose() {
    _number.dispose();
    _field.dispose();
    super.dispose();
  }

  /// The cursor goes along. Left with the pad, the figures of the number would be
  /// money that somebody was given.
  void _ask() {
    setState(() => _asks = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _field.requestFocus();
    });
  }

  Future<void> _pickDay() async {
    final now = DateTime.now();
    final day = await showDatePicker(
      context: context,
      initialDate: widget.controller.draft.billDate ?? now,
      firstDate: now.subtract(const Duration(days: 365)),
      lastDate: now,
      helpText: 'The day on their bill',
    );
    if (day != null) widget.controller.setBill(date: day);
  }

  @override
  Widget build(BuildContext context) {
    if (!_asks) {
      return Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          style: AppTheme.flushText,
          onPressed: _ask,
          child: const Text('Write the number of their bill'),
        ),
      );
    }
    final day = widget.controller.draft.billDate;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _number,
              focusNode: _field,
              decoration: const InputDecoration(
                labelText: 'Number on their bill (optional)',
                isDense: true,
              ),
              onChanged: (text) =>
                  widget.controller.setBill(number: text.trim()),
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            onPressed: _pickDay,
            child: Text(
              day == null ? 'From today' : AppDates.shortDay.format(day),
            ),
          ),
        ],
      ),
    );
  }
}
