import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../guide/guide_parts.dart';
import '../../../models/billing_settings_model.dart';
import '../../../services/credit_control_service.dart';
import '../../../utils/currency.dart';
import '../../../utils/date_formats.dart';
import '../../../utils/gst_helpers.dart';
import '../../../utils/money_input.dart';
import '../../../utils/upi_payment_helper.dart';
import '../../../widgets/animations.dart';
import '../../../widgets/upi_qr_view.dart';
import '../../pos/widgets/pos_ui.dart';
import '../bill_form.dart';

/// "Is it paid?": the last question of a bill.
///
/// Everything that could stop the bill is said here while one still chooses: what
/// they owe in all, the limit, money of theirs the shop holds, too much cash.
class BillPay extends StatelessWidget {
  const BillPay({
    super.key,
    required this.form,
    required this.settings,
    required this.sentBefore,
    this.onChooseCustomer,
    this.onChangeLimit,
    this.showsQr = true,
  });

  final BillForm form;
  final BillingSettings settings;

  /// Whom they sent for the goods before.
  final List<String> sentBefore;
  final VoidCallback? onChooseCustomer;

  /// Null for somebody who may not change what is agreed with a customer.
  final VoidCallback? onChangeLimit;
  final bool showsQr;

  String get _symbol => Money.symbolOrFallback(settings.currencySymbol);
  String _money(double value) => Money.short(_symbol, value);

  @override
  Widget build(BuildContext context) {
    final paid = form.paid;
    final nothing = form.toPay <= 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (form.asksBuyer) ...[
          BillBuyer(form: form, symbol: _symbol),
          const SizedBox(height: 16),
        ],
        if (form.held > 0) ...[_held(context), const SizedBox(height: 12)],
        if (!nothing) ...[
          GuideMark(
            part: GuidePart.isItPaid,
            when: paid == null,
            child: PayBlocks(
              paid: paid,
              onPaid: form.setPaid,
              keyOf: (one) => Key('bill-paid-${one.name}'),
            ),
          ),
          if (!form.saidPaid && paid != null && form.habits.last != null)
            _quiet(context, _asBefore(paid)),
          if (paid == BillPaid.part) ...[
            const SizedBox(height: 14),
            _amount(
              form.partAmount,
              'How much do they give?',
              const Key('bill-part'),
              hint: 'of ${_money(form.toPay)}',
            ),
          ],
          if (paid == BillPaid.full || paid == BillPaid.part) ...[
            const SizedBox(height: 14),
            _ways(),
            if (form.way == BillWay.both) ...[
              const SizedBox(height: 12),
              _amount(
                form.cashPart,
                'How much of it in cash?',
                const Key('bill-cash-part'),
                hint: 'the rest is UPI',
              ),
            ],
            ..._byUpi(context),
            if (form.way != BillWay.cash) ...[
              const SizedBox(height: 12),
              TextField(
                key: const Key('bill-reference'),
                controller: form.reference,
                maxLength: 40,
                onChanged: (_) => form.changed(),
                decoration: InputDecoration(
                  labelText: form.way == BillWay.cheque
                      ? 'Number on the cheque (optional)'
                      : 'Number of the payment (optional)',
                  counterText: '',
                  isDense: true,
                ),
              ),
            ],
          ],
          if (form.cash >= BillForm.mostCash) ...[
            const SizedBox(height: 12),
            const TooMuchCash(),
          ],
          if (paid != null && form.due > 0) ...[
            const SizedBox(height: 14),
            _due(context),
          ],
        ],
      ],
    );
  }

  String _asBefore(BillPaid paid) {
    final last = form.habits.last!;
    final day = AppDates.shortDay.format(last.invoiceDate);
    return paid == BillPaid.full
        ? 'As on $day, when they paid at once.'
        : 'As on $day, when they paid later.';
  }

  Widget _quiet(BuildContext context, String words) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Text(
      words,
      style: TextStyle(fontSize: 13, color: AppTheme.textTer(context)),
    ),
  );

  Widget _held(BuildContext context) => PosNotice(
    form.usesHeld
        ? form.toPay <= 0
              ? 'You hold ${_money(form.held)} of theirs. It pays this bill.'
              : 'You hold ${_money(form.held)} of theirs. It is used first, '
                    '${_money(form.toPay)} is left.'
        : 'You hold ${_money(form.held)} of theirs.',
    tone: PosTone.success,
    actionLabel: form.usesHeld ? 'Keep it for another time' : 'Use it now',
    onAction: () => form.setUsesHeld(!form.usesHeld),
  );

  Widget _ways() => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final way in BillWay.values)
        PosChoice(
          key: Key('bill-way-${way.name}'),
          label: way.label,
          selected: form.way == way,
          onTap: () => form.setWay(way),
        ),
    ],
  );

  Widget _amount(
    TextEditingController field,
    String label,
    Key key, {
    String hint = '',
  }) => TextField(
    key: key,
    controller: field,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    inputFormatters: const [AmountInput()],
    onChanged: (_) => form.changed(),
    decoration: InputDecoration(
      labelText: label,
      floatingLabelBehavior: FloatingLabelBehavior.always,
      prefixText: '$_symbol ',
      hintText: hint,
    ),
  );

  /// The code to scan has exactly what is to be paid by UPI in it.
  List<Widget> _byUpi(BuildContext context) {
    if (!showsQr || (form.way != BillWay.upi && form.way != BillWay.both)) {
      return const [];
    }
    final amount = form.taken - form.cash;
    final uri = UpiPaymentHelper.payloadForCustomerDue(
      settings: settings,
      amount: amount,
      transactionNote: settings.businessName,
    );
    if (uri.isEmpty) return const [];
    return [
      const SizedBox(height: 14),
      Center(child: UpiQrView(data: uri, size: 168)),
      const SizedBox(height: 8),
      Text(
        'They scan it and pay ${_money(amount)}. Save when the money is there.',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 13,
          height: 1.4,
          color: AppTheme.textSec(context),
        ),
      ),
    ];
  }

  // --- What is left owing ------------------------------------------------------

  Widget _due(BuildContext context) {
    final customer = form.customer;
    if (customer == null) {
      return OutlinedButton.icon(
        key: const Key('bill-who-owes'),
        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 50)),
        onPressed: onChooseCustomer,
        icon: const Icon(Icons.person_add_alt_1_rounded),
        label: Text('Who owes ${_money(form.due)}?'),
      );
    }
    final stands = form.credit;
    final blocked = stands?.isBlocked ?? false;
    final all = stands?.outstanding ?? 0;
    final day = form.hasDueDay
        ? ', to pay by ${AppDates.shortDay.format(form.dueDay)}'
        : '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PosNotice(
          [
            '${customer.name} owes ${_money(form.due)} for this bill'
                '${(all - form.due).abs() > 0.01 && all > 0 ? ' and ${_money(all)} in all' : ''}'
                '$day.',
            if (stands != null && stands.reason.isNotEmpty) stands.reason,
            if (blocked && onChangeLimit == null) '${form.askOwner()}.',
          ].join(' '),
          tone: blocked
              ? PosTone.danger
              : stands?.verdict == CreditVerdict.warning
              ? PosTone.warning
              : PosTone.info,
          actionLabel: blocked && onChangeLimit != null
              ? 'Change what is agreed'
              : null,
          onAction: onChangeLimit,
        ),
        if (!blocked) ...[const SizedBox(height: 10), _whoTakesIt(context)],
      ],
    );
  }

  /// "My son took it? I never got it." One tap now settles that quarrel.
  Widget _whoTakesIt(BuildContext context) {
    final names = {
      ...sentBefore.take(4),
      if (form.collectedBy.isNotEmpty) form.collectedBy,
    };
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          'Who takes it?',
          style: TextStyle(fontSize: 14, color: AppTheme.textSec(context)),
        ),
        PosChoice(
          label: 'Themselves',
          selected: form.collectedBy.isEmpty,
          onTap: () => form.setCollectedBy(''),
        ),
        for (final name in names)
          PosChoice(
            label: name,
            selected: form.collectedBy == name,
            onTap: () => form.setCollectedBy(name),
          ),
        PosChoice(
          key: const Key('bill-somebody-else'),
          label: names.isEmpty ? 'Somebody they sent' : 'Somebody else',
          icon: Icons.add_rounded,
          selected: false,
          onTap: () async {
            final name = await _askName(context);
            if (name != null && name.isNotEmpty) form.setCollectedBy(name);
          },
        ),
      ],
    );
  }

  Future<String?> _askName(BuildContext context) => showPosPanel<String>(
    context,
    maxWidth: 400,
    builder: (_) => const _NameSheet(),
  );
}

class _NameSheet extends StatefulWidget {
  const _NameSheet();

  @override
  State<_NameSheet> createState() => _NameSheetState();
}

class _NameSheetState extends State<_NameSheet> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _done() => Navigator.pop(context, _name.text.trim());

  @override
  Widget build(BuildContext context) => PosPanel(
    title: 'Who takes it?',
    footer: ShimmerButton(
      label: 'Write it on the bill',
      fullWidth: false,
      onPressed: _done,
    ),
    child: TextField(
      key: const Key('bill-took-name'),
      controller: _name,
      autofocus: true,
      maxLength: 40,
      textCapitalization: TextCapitalization.words,
      onSubmitted: (_) => _done(),
      decoration: const InputDecoration(
        labelText: 'Name',
        hintText: 'Ramu, their son',
        counterText: '',
      ),
    ),
  );
}

/// "Is it paid?": the three answers, the same at the counter and on "New bill".
class PayBlocks extends StatelessWidget {
  const PayBlocks({
    super.key,
    required this.paid,
    required this.onPaid,
    required this.keyOf,
  });

  /// Null before somebody said it.
  final BillPaid? paid;
  final ValueChanged<BillPaid> onPaid;
  final Key Function(BillPaid) keyOf;

  @override
  Widget build(BuildContext context) => Row(
    spacing: 8,
    children: [
      for (final one in BillPaid.values)
        Expanded(
          child: GuideMark(
            part: GuidePart.payLater,
            when: one == BillPaid.later && paid != one,
            child: PayBlock(
              key: keyOf(one),
              words: switch (one) {
                BillPaid.full => 'Paid',
                BillPaid.later => 'Later',
                BillPaid.part => 'A part',
              },
              icon: switch (one) {
                BillPaid.full => Icons.payments_rounded,
                BillPaid.later => Icons.menu_book_rounded,
                BillPaid.part => Icons.pie_chart_rounded,
              },
              isChosen: paid == one,
              onTap: () => onPaid(one),
            ),
          ),
        ),
    ],
  );
}

/// Section 269ST. The one who takes the cash pays the fine.
class TooMuchCash extends StatelessWidget {
  const TooMuchCash({super.key});

  @override
  Widget build(BuildContext context) => const PosNotice(
    'The law does not allow 2 lakh or more in cash from one person in a day. '
    'Take a part of it by UPI or through the bank.',
    tone: PosTone.warning,
  );
}

/// One of the three answers. The picture says it as well: money, the khata, a
/// part of a cake.
class PayBlock extends StatelessWidget {
  const PayBlock({
    super.key,
    required this.words,
    required this.icon,
    required this.isChosen,
    required this.onTap,
  });

  final String words;
  final IconData icon;
  final bool isChosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ink = isChosen
        ? Theme.of(context).colorScheme.onPrimary
        : AppTheme.textPri(context);
    return Semantics(
      button: true,
      selected: isChosen,
      child: Material(
        color: isChosen ? AppTheme.primary(context) : AppTheme.card(context),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusMD),
          side: BorderSide(
            color: isChosen
                ? AppTheme.primary(context)
                : AppTheme.dividerStrongC(context),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 11),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 24, color: ink),
                const SizedBox(height: 4),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(words, style: AppTheme.display(16, color: ink)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Who somebody is, for a bill of 50,000 and more: the GST rules want it on the
/// paper when the buyer has no GST number.
class BillBuyer extends StatelessWidget {
  const BillBuyer({super.key, required this.form, required this.symbol});

  final BillForm form;
  final String symbol;

  @override
  Widget build(BuildContext context) {
    final customer = form.customer;
    final states = GstHelpers.stateCodes;
    final known = GstHelpers.stateCodeOf(
      form.buyerState.isNotEmpty ? form.buyerState : customer?.state ?? '',
    );
    final asksAddress = (customer?.address ?? '').trim().isEmpty;
    final asksState = GstHelpers.stateCodeOf(customer?.state ?? '').isEmpty;
    if (customer != null && !asksAddress && !asksState) {
      return const SizedBox.shrink();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Who is it for?', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(
          'From ${Money.short(symbol, BillForm.bigBill)} on, a GST bill has to '
          'say who buys and where they live.',
          style: TextStyle(
            fontSize: 14,
            height: 1.4,
            color: AppTheme.textSec(context),
          ),
        ),
        const SizedBox(height: 10),
        if (customer == null) ...[
          TextField(
            key: const Key('bill-buyer-name'),
            controller: form.buyerName,
            textCapitalization: TextCapitalization.words,
            onChanged: (_) => form.changed(),
            decoration: const InputDecoration(labelText: 'Their name'),
          ),
          const SizedBox(height: 10),
        ],
        if (asksAddress) ...[
          TextField(
            key: const Key('bill-buyer-address'),
            controller: form.buyerAddress,
            textCapitalization: TextCapitalization.words,
            onChanged: (_) => form.changed(),
            decoration: const InputDecoration(labelText: 'Their address'),
          ),
          const SizedBox(height: 10),
        ],
        if (asksState)
          DropdownButtonFormField<String>(
            icon: const Icon(Icons.expand_more_rounded),
            key: const Key('bill-buyer-state'),
            initialValue: states.containsKey(known) ? known : null,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Their state'),
            items: [
              for (final MapEntry(key: code, value: name) in states.entries)
                DropdownMenuItem(
                  value: code,
                  child: Text(name, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (code) {
              form.buyerState = code ?? '';
              form.changed();
            },
          ),
      ],
    );
  }
}
