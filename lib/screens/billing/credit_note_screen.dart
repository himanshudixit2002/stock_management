import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/theme.dart';
import '../../models/invoice_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/billing_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../utils/credit_note_builder.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/dialogs.dart';
import '../../utils/responsive.dart';
import '../../widgets/animations.dart';
import '../../widgets/success_overlay.dart';
import '../../widgets/app_bar_title_row.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/product_visuals.dart';
import '../../utils/product_look.dart';
import 'widgets/row_amount.dart';

/// Raises a credit note against an invoice, reducing its outstanding balance.
///
/// This is the supported way to unwind money on an invoice that has taken
/// payment: cancelling one is blocked because cancelled documents drop out of
/// both invoiced and received totals, so the cash would vanish from reports.
class CreditNoteScreen extends StatefulWidget {
  const CreditNoteScreen({super.key, required this.invoice});

  final InvoiceModel invoice;

  @override
  State<CreditNoteScreen> createState() => _CreditNoteScreenState();
}

class _CreditNoteScreenState extends State<CreditNoteScreen> {
  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();
  final _reasonController = TextEditingController();
  bool _saving = false;

  /// The most that may be credited: the invoice total less what has already
  /// been paid and less any credit already raised.
  double get _creditable {
    final inv = widget.invoice;
    final left = inv.grandTotal - inv.amountPaid - inv.creditedAmount;
    return left < 0 ? 0 : left;
  }

  @override
  void initState() {
    super.initState();
    _amountController.text = _creditable.toStringAsFixed(2);
  }

  @override
  void dispose() {
    _amountController.dispose();
    _reasonController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final user = context.read<AuthProvider>().currentUser;
    if (user == null) {
      showErrorSnackBar(context, 'You are signed out. Sign in again.');
      return;
    }

    final amount = double.parse(_amountController.text.trim());
    final billing = context.read<BillingProvider>();
    final bs = context.read<BillingSettingsProvider>().settings;

    setState(() => _saving = true);

    final number = await billing.getNextInvoiceNumber(
      '${bs.invoicePrefix}-CN',
      // Its own sequence, so issuing a credit note no longer punches a hole in
      // the sales-invoice series.
      type: InvoiceType.creditNote,
    );
    if (!mounted) return;
    if (number == null) {
      setState(() => _saving = false);
      showErrorSnackBar(
        context,
        billing.errorMessage ?? 'Could not make a credit note number.',
      );
      return;
    }

    final source = widget.invoice;
    final note = buildCreditNote(
      source: source,
      amount: amount,
      number: number,
      reason: _reasonController.text.trim(),
      userId: user.uid,
      userName: user.name,
      now: DateTime.now(),
    );

    final id = await billing.issueCreditNote(
      sourceInvoiceId: source.id,
      creditNote: note,
    );

    if (!mounted) return;
    setState(() => _saving = false);
    if (id == null) {
      showErrorSnackBar(
        context,
        billing.errorMessage ?? 'Could not make the credit note.',
      );
      return;
    }
    await showSuccessOverlay(context, message: 'Credit note $number issued');
  }

  @override
  Widget build(BuildContext context) {
    final inv = widget.invoice;
    final creditable = _creditable;
    final party = inv.partyName.trim();
    final name = party.isEmpty ? 'No name' : party;

    final bill = GlassPanel(
      useContentVariant: true,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              LetterBlock(party),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${inv.invoiceNumber}, '
                      '${AppDates.day.format(inv.invoiceDate)}',
                      style: TextStyle(
                        fontSize: 13,
                        color: AppTheme.textSec(context),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const Divider(height: 27),
          _Row(label: 'Invoice total', value: inv.grandTotal),
          _Row(label: 'Already paid', value: inv.amountPaid),
          if (inv.creditedAmount > 0)
            _Row(label: 'Already credited', value: inv.creditedAmount),
          _Row(label: 'You can credit', value: creditable, emphasise: true),
        ],
      ),
    );
    final nothingLeft = Text(
      'Nothing is left on this invoice. It is already fully paid or credited.',
      style: Theme.of(
        context,
      ).textTheme.bodyMedium?.copyWith(color: AppTheme.warning(context)),
    );
    final form = GlassPanel(
      useContentVariant: true,
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          TextFormField(
            controller: _amountController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: AppTheme.display(20, color: AppTheme.textPri(context)),
            decoration: InputDecoration(
              labelText: 'Credit amount',
              prefixText: '${Money.symbolOf(context)} ',
            ),
            validator: (v) {
              final parsed = double.tryParse((v ?? '').trim());
              if (parsed == null) return 'Enter a valid amount';
              if (parsed <= 0) {
                return 'Amount must be greater than zero';
              }
              if (parsed > creditable + 0.01) {
                return 'Cannot be more than ${Money.of(context, creditable, listen: false)}';
              }
              return null;
            },
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: _reasonController,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Reason',
              alignLabelWithHint: true,
            ),
            validator: (v) => (v ?? '').trim().isEmpty
                ? 'Give a reason for this credit'
                : null,
          ),
        ],
      ),
    );
    final issue = ShimmerButton(
      label: _saving ? 'Making…' : 'Issue Credit Note',
      onPressed: _saving ? null : _submit,
    );

    return PageScaffold(
      maxWidth: FormSides.widest,
      appBar: AppBar(
        title: const AppBarTitleRow(
          icon: Icons.receipt_rounded,
          color: AppTheme.warningColor,
          title: 'Credit Note',
        ),
      ),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: FormSides.fitsIn(context)
              ? FormSides(
                  main: [
                    creditable <= 0 ? nothingLeft : form,
                    const SizedBox(height: 14),
                    _buildGoods(context),
                  ],
                  side: [
                    bill,
                    if (creditable > 0) ...[const SizedBox(height: 14), issue],
                  ],
                )
              // Capped like the invoice it is raised against; it ran edge to
              // edge on a desktop.
              : Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: Responsive.formMaxWidth(context),
                    ),
                    child: ListView(
                      padding: EdgeInsets.symmetric(
                        horizontal: Responsive.horizontalPadding(context),
                        vertical: 16,
                      ),
                      children: [
                        bill,
                        const SizedBox(height: 16),
                        if (creditable <= 0)
                          nothingLeft
                        else ...[
                          form,
                          const SizedBox(height: 20),
                          issue,
                        ],
                      ],
                    ),
                  ),
                ),
        ),
      ),
    );
  }

  /// What was on the bill, for whoever works out the amount from what came
  /// back. On a phone one went back to the bill for it.
  Widget _buildGoods(BuildContext context) {
    final inv = widget.invoice;
    return GlassPanel(
      useContentVariant: true,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('On the bill', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 4),
          for (final (i, item) in inv.items.indexed) ...[
            if (i > 0) Divider(height: 1, color: AppTheme.dividerC(context)),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  ProductAvatar(
                    look: ProductLook.named(item.productName),
                    size: 36,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      item.productName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    '${item.quantity} ${item.unit} x '
                    '${Money.of(context, item.unitPrice)}',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontFeatures: AppTheme.tabular,
                      color: AppTheme.textSec(context),
                    ),
                  ),
                  SizedBox(
                    width: 120,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: RowAmount(
                        Money.of(context, inv.amountOf(item)),
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          fontFeatures: AppTheme.tabular,
                          color: AppTheme.textPri(context),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.label,
    required this.value,
    this.emphasise = false,
  });

  final String label;
  final double value;
  final bool emphasise;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 14,
                fontWeight: emphasise ? FontWeight.w700 : FontWeight.w400,
                color: emphasise
                    ? AppTheme.textPri(context)
                    : AppTheme.textSec(context),
              ),
            ),
          ),
          const SizedBox(width: 12),
          RowAmount(
            Money.of(context, value),
            share: .5,
            style: emphasise
                ? AppTheme.display(18, color: AppTheme.textPri(context))
                : TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textPri(context),
                    fontFeatures: AppTheme.tabular,
                  ),
          ),
        ],
      ),
    );
  }
}
