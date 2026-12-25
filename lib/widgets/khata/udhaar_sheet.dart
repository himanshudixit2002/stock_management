import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/theme.dart';
import '../../models/customer_model.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/customer_provider.dart';
import '../../services/unsent_changes.dart';
import '../../utils/currency.dart';
import '../../utils/dialogs.dart';
import '../../utils/money_input.dart';
import '../../utils/pay_day.dart';
import '../../utils/responsive.dart';
import '../animations.dart';
import '../show_sheet.dart';

/// What is agreed with [customer] about paying later: by which day, up to how
/// much, or nothing more at all.
Future<void> showUdhaarSheet(BuildContext context, CustomerModel customer) =>
    showSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: Responsive.sheetConstraints(context),
      backgroundColor: Colors.transparent,
      builder: (_) => _UdhaarSheet(customer: customer),
    );

class _UdhaarSheet extends StatefulWidget {
  const _UdhaarSheet({required this.customer});

  final CustomerModel customer;

  @override
  State<_UdhaarSheet> createState() => _UdhaarSheetState();
}

class _UdhaarSheetState extends State<_UdhaarSheet> {
  late int _payDay = widget.customer.payDay;
  late int _days = widget.customer.paymentTermDays;
  late bool _stop = widget.customer.creditHold;
  late final _limit = TextEditingController(
    text: switch (widget.customer.creditLimit) {
      <= 0 => '',
      final v when v == v.roundToDouble() => '${v.round()}',
      final v => v.toStringAsFixed(2),
    },
  );
  bool _busy = false;

  @override
  void dispose() {
    _limit.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() => _busy = true);
    final customers = context.read<CustomerProvider>();
    final saved = await UnsentChanges.instance.keep(
      customers.saveUdhaar(
        widget.customer.id,
        limit: readAmount(_limit.text) ?? 0,
        termDays: _payDay > 0 ? 0 : _days,
        payDay: _payDay,
        stopped: _stop,
      ),
    );
    if (!mounted) return;
    if (!saved) {
      setState(() => _busy = false);
      showErrorSnackBar(
        context,
        customers.errorMessage ?? 'This could not be saved.',
      );
      return;
    }
    unawaited(HapticFeedback.lightImpact());
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final symbol = Money.symbolOf(context);
    final shopDays = context
        .watch<BillingSettingsProvider>()
        .settings
        .defaultPaymentTermDays;
    TextStyle head() => TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w700,
      color: AppTheme.textPri(context),
    );
    void choose({int days = 0, int payDay = 0}) {
      HapticFeedback.selectionClick();
      setState(() {
        _days = days;
        _payDay = payDay;
      });
    }

    final days = {7, 15, 30, if (_days > 0) _days}.toList()..sort();
    return SlideUpSheet(
      title: widget.customer.name,
      subtitle: 'What is agreed about paying later',
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          12,
          20,
          16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('When do they pay?', style: head()),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ChoiceChip(
                  label: Text(
                    shopDays > 0
                        ? 'As everybody, after $shopDays days'
                        : 'No day agreed',
                  ),
                  selected: _payDay == 0 && _days == 0,
                  onSelected: (_) => choose(),
                ),
                for (final n in days)
                  ChoiceChip(
                    label: Text(n == 1 ? 'The next day' : 'After $n days'),
                    selected: _payDay == 0 && _days == n,
                    onSelected: (_) => choose(days: n),
                  ),
                ChoiceChip(
                  key: const Key('pay-day'),
                  label: Text('On the ${nth(_payDay > 0 ? _payDay : 5)}'),
                  selected: _payDay > 0,
                  onSelected: (_) => choose(payDay: _payDay > 0 ? _payDay : 5),
                ),
              ],
            ),
            if (_payDay > 0) ...[
              const SizedBox(height: 12),
              Text(
                'Which day of the month?',
                style: TextStyle(
                  fontSize: 13,
                  color: AppTheme.textSec(context),
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final n in {
                    1,
                    3,
                    5,
                    7,
                    10,
                    15,
                    20,
                    25,
                    _payDay,
                  }.toList()..sort())
                    ChoiceChip(
                      label: Text('$n'),
                      showCheckmark: false,
                      selected: _payDay == n,
                      onSelected: (_) => choose(payDay: n),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 18),
            Text('How much may they owe at most?', style: head()),
            const SizedBox(height: 8),
            TextField(
              key: const Key('udhaar-limit'),
              controller: _limit,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: const [AmountInput()],
              decoration: InputDecoration(
                prefixText: '$symbol ',
                hintText: 'No limit',
                helperText:
                    'A sale on udhaar that goes over it is stopped. Leave it '
                    'empty for no limit.',
                helperMaxLines: 3,
              ),
            ),
            const SizedBox(height: 6),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _stop,
              onChanged: (on) => setState(() => _stop = on),
              title: const Text('No more udhaar'),
              subtitle: const Text('They pay at once until this is off again'),
            ),
            const SizedBox(height: 12),
            ShimmerButton(
              label: _busy ? 'Saving' : 'Save',
              onPressed: _busy ? null : _save,
            ),
          ],
        ),
      ),
    );
  }
}
