import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../config/theme.dart';
import '../../../models/billing_settings_model.dart';
import '../../../models/pos_cart.dart';
import '../../../models/product_model.dart';
import '../../../utils/goods_count.dart';
import '../../../widgets/animations.dart';
import '../../../widgets/product_tax_rate_field.dart';
import '../pos_controller.dart';
import 'line_editor.dart';
import 'pos_ui.dart';

/// Money off the whole bill.
class PosBillDiscountSheet extends StatefulWidget {
  const PosBillDiscountSheet({
    super.key,
    required this.pos,
    required this.symbol,
  });

  final PosController pos;
  final String symbol;

  @override
  State<PosBillDiscountSheet> createState() => _PosBillDiscountSheetState();
}

class _PosBillDiscountSheetState extends State<PosBillDiscountSheet> {
  late PosDiscount _discount = widget.pos.cart.discount;

  @override
  Widget build(BuildContext context) {
    final totals = widget.pos.cart
        .copyWith(discount: _discount)
        .totals(widget.pos.settings());
    return PosPanel(
      title: 'Discount on the bill',
      footer: ShimmerButton(
        key: const Key('pos-bill-discount-apply'),
        label: 'Done, ${fullMoney(widget.symbol, totals.grandTotal)}',
        fullWidth: false,
        onPressed: () {
          widget.pos.setDiscount(_discount);
          Navigator.pop(context);
        },
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PosDiscountField(
            initial: widget.pos.cart.discount,
            symbol: widget.symbol,
            autofocus: true,
            onChanged: (value) => setState(() => _discount = value),
          ),
          const SizedBox(height: 16),
          PosAmountRow(
            label: 'Off this bill',
            value: fullMoney(widget.symbol, totals.invoiceDiscount),
          ),
        ],
      ),
    );
  }
}

class PosNoteSheet extends StatefulWidget {
  const PosNoteSheet({super.key, required this.pos});

  final PosController pos;

  @override
  State<PosNoteSheet> createState() => _PosNoteSheetState();
}

class _PosNoteSheetState extends State<PosNoteSheet> {
  late final _note = TextEditingController(text: widget.pos.cart.note);

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PosPanel(
    title: 'Note on the bill',
    footer: ShimmerButton(
      label: 'Save',
      fullWidth: false,
      onPressed: () {
        widget.pos.setNote(_note.text);
        Navigator.pop(context);
      },
    ),
    child: TextField(
      controller: _note,
      autofocus: true,
      maxLines: 3,
      maxLength: 300,
      textCapitalization: TextCapitalization.sentences,
      decoration: const InputDecoration(
        hintText: 'Delivery at 5 pm, table 4, bring own bag',
      ),
    ),
  );
}

/// Something that is not in the product list, sold by name and price.
class PosOtherItemSheet extends StatefulWidget {
  const PosOtherItemSheet({
    super.key,
    required this.pos,
    required this.symbol,
    this.initialName = '',
  });

  final PosController pos;
  final String symbol;
  final String initialName;

  @override
  State<PosOtherItemSheet> createState() => _PosOtherItemSheetState();
}

class _PosOtherItemSheetState extends State<PosOtherItemSheet> {
  late final _name = TextEditingController(text: widget.initialName);
  final _price = TextEditingController();
  final _quantity = TextEditingController(text: '1');
  late double _rate = widget.pos.settings().defaultTaxRate;
  String? _problem;

  @override
  void dispose() {
    _name.dispose();
    _price.dispose();
    _quantity.dispose();
    super.dispose();
  }

  void _add() {
    final price = posAmountOf(_price);
    final quantity = int.tryParse(_quantity.text.trim()) ?? 0;
    if (price <= 0) {
      setState(() => _problem = 'Enter a price.');
      return;
    }
    if (quantity <= 0) {
      setState(() => _problem = 'Enter how many.');
      return;
    }
    widget.pos.addCustom(
      name: _name.text,
      price: price,
      quantity: quantity,
      taxRate: _rate,
    );
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final settings = widget.pos.settings();
    return PosPanel(
      title: 'Other item',
      footer: ShimmerButton(
        key: const Key('pos-other-add'),
        label: 'Add to bill',
        fullWidth: false,
        onPressed: _add,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_problem != null) ...[
            PosNotice(_problem!, tone: PosTone.danger),
            const SizedBox(height: 12),
          ],
          TextField(
            key: const Key('pos-other-name'),
            controller: _name,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: 'Name',
              hintText: 'Gift wrap',
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  key: const Key('pos-other-price'),
                  controller: _price,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: posDecimalInput,
                  onSubmitted: (_) => _add(),
                  decoration: InputDecoration(
                    labelText: 'Price each',
                    prefixText: '${widget.symbol} ',
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: TextField(
                  controller: _quantity,
                  keyboardType: TextInputType.number,
                  onSubmitted: (_) => _add(),
                  decoration: const InputDecoration(labelText: 'Quantity'),
                ),
              ),
            ],
          ),
          if (settings.enableTax) ...[
            const SizedBox(height: 12),
            PosTaxRateField(
              label: '${settings.taxLabel} rate',
              rate: _rate,
              defaultRate: settings.defaultTaxRate,
              onChanged: (rate) =>
                  setState(() => _rate = rate ?? settings.defaultTaxRate),
            ),
          ],
          const SizedBox(height: 12),
          Text(
            'This is not taken from your stock.',
            style: TextStyle(fontSize: 13, color: AppTheme.textTer(context)),
          ),
        ],
      ),
    );
  }
}

/// Picks a GST rate from the ones in use, plus the workspace's own default.
class PosTaxRateField extends StatelessWidget {
  const PosTaxRateField({
    super.key,
    required this.label,
    required this.rate,
    required this.defaultRate,
    required this.onChanged,
  });

  final String label;
  final double rate;
  final double defaultRate;
  final ValueChanged<double?> onChanged;

  @override
  Widget build(BuildContext context) {
    final options = {...gstRates, defaultRate, rate}.toList()..sort();
    return DropdownButtonFormField<double>(
      icon: const Icon(Icons.expand_more_rounded),
      initialValue: rate,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [
        for (final option in options)
          DropdownMenuItem(
            value: option,
            child: Text(
              option == defaultRate
                  ? '${plainNumber(option)}% (usual)'
                  : '${plainNumber(option)}%',
            ),
          ),
      ],
      onChanged: onChanged,
    );
  }
}

/// Where this counter sells from, or where one item should come from.
class PosPlaceSheet extends StatelessWidget {
  const PosPlaceSheet({
    super.key,
    required this.title,
    required this.places,
    this.selected = '',
    this.describe,
  });

  final String title;
  final List<String> places;
  final String selected;
  final String Function(String place)? describe;

  @override
  Widget build(BuildContext context) => PosPanel(
    title: title,
    padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
    child: Column(
      children: [
        for (final place in places)
          ListTile(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTheme.radiusSM),
            ),
            leading: const Icon(Icons.storefront_rounded),
            title: Text(place),
            subtitle: describe == null ? null : Text(describe!(place)),
            trailing: place == selected
                ? Icon(Icons.check_rounded, color: AppTheme.primary(context))
                : null,
            onTap: () => Navigator.pop(context, place),
          ),
      ],
    ),
  );
}

/// Bills that were put down, waiting for their customer to come back.
class PosHeldBillsSheet extends StatelessWidget {
  const PosHeldBillsSheet({
    super.key,
    required this.pos,
    required this.symbol,
    required this.settings,
  });

  final PosController pos;
  final String symbol;
  final BillingSettings settings;

  static final _time = DateFormat('h:mm a');
  static final _day = DateFormat('d MMM, h:mm a');

  /// The same for a bill that may have nothing on it.
  static String nameOr(PosCart bill) =>
      bill.isEmpty ? bill.customerName : nameOf(bill);

  static String nameOf(PosCart bill) {
    if (bill.label.isNotEmpty) return bill.label;
    if (bill.customerName.isNotEmpty) return bill.customerName;
    final first = bill.lines.first.name;
    final others = bill.lines.length - 1;
    return others == 0 ? first : '$first and $others more';
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: pos,
    builder: (context, _) {
      final now = DateTime.now();
      return PosPanel(
        title: 'Bills to finish',
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
        child: pos.held.isEmpty
            ? Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'No bill waits here.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppTheme.textSec(context)),
                ),
              )
            : Column(
                children: [
                  for (final bill in pos.held)
                    ListTile(
                      key: ValueKey(bill.id),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppTheme.radiusSM),
                      ),
                      title: Text(
                        nameOf(bill),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        '${piecesSaid(bill.unitCount)}, '
                        '${DateUtils.isSameDay(bill.createdAt, now) ? _time.format(bill.createdAt) : _day.format(bill.createdAt)}',
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            fullMoney(symbol, bill.totals(settings).grandTotal),
                            style: posFigures.copyWith(
                              fontSize: 14,
                              color: AppTheme.textPri(context),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Delete this bill',
                            onPressed: () => _discard(context, bill),
                            icon: const Icon(Icons.delete_outline_rounded),
                          ),
                        ],
                      ),
                      onTap: () => Navigator.pop(context, bill.id),
                    ),
                ],
              ),
      );
    },
  );

  Future<void> _discard(BuildContext context, PosCart bill) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this bill?'),
        content: Text('${nameOf(bill)} cannot be brought back.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep it'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 44),
              backgroundColor: AppTheme.dangerColor,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (sure ?? false) pos.discardHeld(bill.id);
  }
}

/// What becomes of a bill whose customer is not ready.
enum PosWait {
  /// The bill waits at this counter. Its goods can be sold.
  bill,

  /// The goods are tied up with a name.
  goods,
}

/// Names a bill while putting it aside. Closes with what it is called, or with
/// [PosWait.goods] when the goods shall be kept for them.
///
/// Both were called "hold", and many thought the goods of such a bill were kept.
class PosHoldSheet extends StatefulWidget {
  const PosHoldSheet({
    super.key,
    required this.suggestion,
    this.mayKeep = false,
  });

  final String suggestion;

  /// Whether this person may tie goods up for somebody.
  final bool mayKeep;

  @override
  State<PosHoldSheet> createState() => _PosHoldSheetState();
}

class _PosHoldSheetState extends State<PosHoldSheet> {
  final _label = TextEditingController();

  @override
  void dispose() {
    _label.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PosPanel(
    title: 'Finish later',
    footer: ShimmerButton(
      key: const Key('pos-hold-confirm'),
      label: 'Put it down, next customer',
      fullWidth: false,
      onPressed: () => Navigator.pop<Object>(context, _label.text),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _label,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          onSubmitted: (value) => Navigator.pop<Object>(context, value),
          decoration: InputDecoration(
            labelText: 'Name it, if that helps',
            hintText: widget.suggestion,
          ),
        ),
        const SizedBox(height: 14),
        Text(
          'Only the bill waits, at this counter. Its goods can still be sold to '
          'others.',
          style: TextStyle(
            fontSize: 14,
            height: 1.4,
            color: AppTheme.textSec(context),
          ),
        ),
        if (widget.mayKeep) ...[
          const SizedBox(height: 10),
          OutlinedButton.icon(
            key: const Key('pos-hold-goods'),
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 50)),
            onPressed: () => Navigator.pop<Object>(context, PosWait.goods),
            icon: const Icon(Icons.sell_rounded, size: 20),
            label: const Text('Keep the goods for them'),
          ),
        ],
      ],
    ),
  );
}

/// What to call a product when asking where it should come from.
String describePlace(PosController pos, ProductModel product, String place) =>
    '${product.formatQuantity(pos.freeAt(product, place))} left';
