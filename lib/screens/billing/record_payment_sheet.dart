import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import '../../config/theme.dart';
import '../../models/invoice_model.dart';
import '../../providers/billing_provider.dart';
import '../../utils/dialogs.dart';
import '../../widgets/animations.dart';
import '../../widgets/success_overlay.dart';
import '../../utils/currency.dart';

class RecordPaymentSheet extends StatefulWidget {
  final String invoiceId;
  final String? invoiceNumber;
  final double amountDue;
  final String currencySymbol;

  const RecordPaymentSheet({
    super.key,
    required this.invoiceId,
    this.invoiceNumber,
    required this.amountDue,
    this.currencySymbol = Money.fallbackSymbol,
  });

  @override
  State<RecordPaymentSheet> createState() => _RecordPaymentSheetState();
}

class _RecordPaymentSheetState extends State<RecordPaymentSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _amountCtrl;
  final _refCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  String _method = 'cash';
  DateTime _date = DateTime.now();
  bool _isSaving = false;

  static const _methods = [
    ('cash', 'Cash', Icons.payments_rounded),
    ('upi', 'UPI', Icons.phone_android_rounded),
    ('card', 'Card', Icons.credit_card_rounded),
    ('bank', 'Bank Transfer', Icons.account_balance_rounded),
    ('cheque', 'Cheque', Icons.description_rounded),
  ];

  @override
  void initState() {
    super.initState();
    _amountCtrl = TextEditingController(
      text: widget.amountDue.toStringAsFixed(2),
    );
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _refCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final amount = double.tryParse(_amountCtrl.text) ?? 0;
    if (amount <= 0) return;
    if (amount > widget.amountDue + 0.01) {
      showInfoSnackBar(context, 'Cannot be more than the amount left to pay');
      return;
    }

    setState(() => _isSaving = true);

    final payment = PaymentRecord(
      id: const Uuid().v4(),
      amount: amount,
      date: _date,
      method: _method,
      referenceNumber: _refCtrl.text.trim(),
      notes: _notesCtrl.text.trim(),
    );

    final billing = context.read<BillingProvider>();
    final ok = await billing.recordPayment(widget.invoiceId, payment);
    if (!mounted) return;
    setState(() => _isSaving = false);

    if (ok) {
      await showSuccessOverlay(
        context,
        message:
            'Payment of ${Money.withSymbol(widget.currencySymbol, amount)} recorded',
      );
    } else {
      showErrorSnackBar(context, billing.errorMessage ?? 'Payment failed');
    }
  }

  @override
  Widget build(BuildContext context) {
    final sym = Money.symbolOrFallback(widget.currencySymbol);
    final primary = AppTheme.primary(context);
    final onPrimary = Theme.of(context).colorScheme.onPrimary;
    return SlideUpSheet(
      title: 'Record Payment',
      subtitle: widget.invoiceNumber?.trim().isNotEmpty == true
          ? '${widget.invoiceNumber!} · Due ${Money.withSymbol(sym, widget.amountDue)}'
          : 'Amount due: ${Money.withSymbol(sym, widget.amountDue)}',
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.fromLTRB(
            20,
            12,
            20,
            MediaQuery.viewInsetsOf(context).bottom + 20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextFormField(
                controller: _amountCtrl,
                textInputAction: TextInputAction.next,
                scrollPadding: const EdgeInsets.only(bottom: 120),
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.textPri(context),
                  fontFeatures: AppTheme.tabular,
                ),
                decoration: InputDecoration(
                  labelText: 'Amount',
                  prefixText: '$sym ',
                ),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                validator: (v) {
                  final amt = double.tryParse(v ?? '');
                  if (amt == null || amt <= 0) return 'Enter a valid amount';
                  if (amt > widget.amountDue + 0.01) {
                    return 'Cannot be more than the amount left to pay';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  ActionChip(
                    label: Text(
                      'Full (${Money.withSymbol(sym, widget.amountDue)})',
                      style: const TextStyle(fontFeatures: AppTheme.tabular),
                    ),
                    onPressed: () => setState(
                      () => _amountCtrl.text = widget.amountDue.toStringAsFixed(
                        2,
                      ),
                    ),
                  ),
                  ActionChip(
                    label: Text(
                      '50% (${Money.withSymbol(sym, widget.amountDue / 2)})',
                      style: const TextStyle(fontFeatures: AppTheme.tabular),
                    ),
                    onPressed: () => setState(
                      () => _amountCtrl.text = (widget.amountDue / 2)
                          .toStringAsFixed(2),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                'Payment Method',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textSec(context),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _methods.map((m) {
                  final selected = _method == m.$1;
                  return ChoiceChip(
                    showCheckmark: false,
                    label: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          m.$3,
                          size: 16,
                          color: selected
                              ? onPrimary
                              : AppTheme.textSec(context),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          m.$2,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: selected
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: selected
                                ? onPrimary
                                : AppTheme.textPri(context),
                          ),
                        ),
                      ],
                    ),
                    selected: selected,
                    selectedColor: primary,
                    onSelected: (_) => setState(() => _method = m.$1),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),
              // Stretched to one height: the date box was a few pixels shorter
              // than the reference field beside it.
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _refCtrl,
                        textInputAction: TextInputAction.next,
                        scrollPadding: const EdgeInsets.only(bottom: 120),
                        decoration: const InputDecoration(
                          labelText: 'Reference # (optional)',
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    InkWell(
                      borderRadius: BorderRadius.circular(AppTheme.radiusMD),
                      onTap: () async {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: _date,
                          firstDate: DateTime(2020),
                          lastDate: DateTime.now(),
                        );
                        if (picked != null && mounted) {
                          setState(() => _date = picked);
                        }
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.inputFill(context),
                          border: Border.all(
                            color: AppTheme.inputBorder(context),
                          ),
                          borderRadius: BorderRadius.circular(
                            AppTheme.radiusMD,
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.calendar_today_rounded,
                              size: 16,
                              color: AppTheme.primary(context),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              DateFormat('dd MMM').format(_date),
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.textPri(context),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _notesCtrl,
                textInputAction: TextInputAction.done,
                scrollPadding: const EdgeInsets.only(bottom: 120),
                onFieldSubmitted: (_) => _isSaving ? null : _save(),
                decoration: const InputDecoration(
                  labelText: 'Notes (optional)',
                ),
              ),
              const SizedBox(height: 20),
              ShimmerButton(
                label: _isSaving ? 'Recording…' : 'Record Payment',
                icon: Icons.check_circle_rounded,
                onPressed: _isSaving ? null : _save,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
