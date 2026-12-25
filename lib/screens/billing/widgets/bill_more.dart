import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../config/theme.dart';
import '../../../models/billing_settings_model.dart';
import '../../../models/pos_cart.dart' show PosDiscount;
import '../../../utils/currency.dart';
import '../../../utils/date_formats.dart';
import '../../../utils/money_input.dart';
import '../../pos/widgets/pos_ui.dart';
import '../bill_form.dart';

/// What most bills do not need, in one line: "Day, discount, note, transport". What
/// was set there it says instead.
String billMoreWords(BillForm form, String symbol) {
  final said = [
    if (form.discount.value > 0)
      form.discount.isPercent
          ? '${plainNumber(form.discount.value)}% off'
          : '${Money.short(symbol, form.discount.value)} off',
    if (!DateUtils.isSameDay(form.date, DateTime.now()))
      'made on ${AppDates.shortDay.format(form.date)}',
    if (form.isSale && form.saidDueDay)
      'pay by ${AppDates.shortDay.format(form.dueDay)}',
    if (form.hasOwnNotes) 'with a note',
    if (form.vehicle.text.trim().isNotEmpty)
      form.vehicle.text.trim().toUpperCase(),
  ];
  return said.isEmpty ? 'Discount, day, note, transport' : said.join(', ');
}

/// The one quiet row that hides the rest.
class BillMoreRow extends StatelessWidget {
  const BillMoreRow({
    super.key,
    required this.words,
    required this.onTap,
    this.isOpen = false,
  });

  final String words;
  final bool isOpen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    expanded: isOpen,
    child: InkWell(
      key: const Key('bill-more'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTheme.radiusSM),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 46),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            children: [
              Icon(
                Icons.tune_rounded,
                size: 19,
                color: AppTheme.iconMute(context),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  words,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: AppTheme.textSec(context),
                  ),
                ),
              ),
              Icon(
                isOpen ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                size: 22,
                color: AppTheme.iconMute(context),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// The fields behind that row.
class BillMore extends StatelessWidget {
  const BillMore({super.key, required this.form, required this.settings});

  final BillForm form;
  final BillingSettings settings;

  @override
  Widget build(BuildContext context) {
    final symbol = Money.symbolOrFallback(settings.currencySymbol);
    final gst = (form.customer?.gstin ?? '').trim().isNotEmpty;
    const gap = SizedBox(height: 14);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (settings.enableDiscounts) ...[
          _Discount(form: form, symbol: symbol),
          if (form.discountProblem case final no?)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: PosNotice(no, tone: PosTone.warning),
            ),
          gap,
        ],
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: BillDay(
                label: 'Day of the bill',
                day: form.date,
                onPicked: form.setDate,
                // A bill of tomorrow is no bill yet.
                last: DateTime.now(),
              ),
            ),
            if (form.isSale) ...[
              const SizedBox(width: 10),
              Expanded(
                child: BillDay(
                  label: 'To pay by',
                  day: form.dueDay,
                  words: form.hasDueDay ? null : 'no day agreed',
                  first: form.date,
                  onPicked: form.setDueDay,
                ),
              ),
            ],
          ],
        ),
        gap,
        TextField(
          key: const Key('bill-note'),
          controller: form.notes,
          maxLines: 3,
          minLines: 1,
          textCapitalization: TextCapitalization.sentences,
          onChanged: (_) => form.changed(),
          decoration: const InputDecoration(
            labelText: 'A note, printed on the bill',
          ),
        ),
        gap,
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const Key('bill-vehicle'),
                controller: form.vehicle,
                textCapitalization: TextCapitalization.characters,
                inputFormatters: [LengthLimitingTextInputFormatter(16)],
                onChanged: (_) => form.changed(),
                decoration: const InputDecoration(
                  labelText: 'Vehicle number',
                  hintText: 'MH 12 AB 1234',
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                key: const Key('bill-transporter'),
                controller: form.transporter,
                textCapitalization: TextCapitalization.words,
                onChanged: (_) => form.changed(),
                decoration: const InputDecoration(labelText: 'Transport'),
              ),
            ),
          ],
        ),
        if (settings.enableTax && form.isSale && form.total >= _onTheRoad)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Goods worth ${Money.short(symbol, _onTheRoad)} or more need an '
              'e-way bill on the road. Its number goes on the page of the bill.',
              style: TextStyle(
                fontSize: 13,
                height: 1.4,
                color: AppTheme.textSec(context),
              ),
            ),
          ),
        if (settings.enableTax && gst && form.isSale)
          CheckboxListTile(
            value: form.reverseCharge,
            onChanged: (on) {
              form.reverseCharge = on ?? false;
              form.changed();
            },
            title: Text(
              'They pay the GST themselves (reverse charge)',
              style: TextStyle(fontSize: 14, color: AppTheme.textPri(context)),
            ),
            controlAffinity: ListTileControlAffinity.leading,
            dense: true,
            contentPadding: EdgeInsets.zero,
          ),
      ],
    );
  }

  /// From this value on goods travel with an e-way bill.
  static const double _onTheRoad = 50000;
}

/// Off the whole bill, in percent or in rupees.
class _Discount extends StatefulWidget {
  const _Discount({required this.form, required this.symbol});

  final BillForm form;
  final String symbol;

  @override
  State<_Discount> createState() => _DiscountState();
}

class _DiscountState extends State<_Discount> {
  late bool _percent =
      widget.form.discount.isPercent || widget.form.discount.value == 0;
  late final _amount = TextEditingController(
    text: BillLine.figure(widget.form.discount.value),
  );

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  void _typed() {
    final value = readAmount(_amount.text) ?? 0;
    widget.form.setDiscount(
      value <= 0
          ? PosDiscount.none
          : _percent
          ? PosDiscount.percent(value > 100 ? 100 : value)
          : PosDiscount.amount(value),
    );
  }

  void _in({required bool percent}) {
    setState(() => _percent = percent);
    _typed();
  }

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: TextField(
          key: const Key('bill-discount'),
          controller: _amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: const [AmountInput()],
          onChanged: (_) => _typed(),
          decoration: const InputDecoration(labelText: 'Off the whole bill'),
        ),
      ),
      const SizedBox(width: 10),
      PosChoice(
        label: '%',
        selected: _percent,
        onTap: () => _in(percent: true),
      ),
      const SizedBox(width: 6),
      PosChoice(
        label: widget.symbol,
        selected: !_percent,
        onTap: () => _in(percent: false),
      ),
    ],
  );
}

/// A day to choose, looking like the fields around it.
class BillDay extends StatelessWidget {
  const BillDay({
    super.key,
    required this.label,
    required this.day,
    required this.onPicked,
    this.words,
    this.first,
    this.last,
  });

  final String label;
  final DateTime day;

  /// Said instead of [day].
  final String? words;
  final DateTime? first;
  final DateTime? last;
  final ValueChanged<DateTime> onPicked;

  Future<void> _pick(BuildContext context) async {
    final from = first ?? DateTime(2020);
    final to = last ?? DateTime(2100);
    final picked = await showDatePicker(
      context: context,
      initialDate: day.isBefore(from)
          ? from
          : day.isAfter(to)
          ? to
          : day,
      firstDate: DateUtils.dateOnly(from),
      lastDate: to,
    );
    if (picked != null) onPicked(picked);
  }

  @override
  Widget build(BuildContext context) => Material(
    color: AppTheme.inputFill(context),
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppTheme.radiusMD),
      side: BorderSide(color: AppTheme.inputBorder(context)),
    ),
    child: InkWell(
      onTap: () => _pick(context),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 54),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  color: AppTheme.textSec(context),
                ),
              ),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  words ?? AppDates.day.format(day),
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: words == null
                        ? AppTheme.textPri(context)
                        : AppTheme.textTer(context),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
