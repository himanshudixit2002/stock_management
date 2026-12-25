import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../config/theme.dart';
import '../../../models/pos_cart.dart';
import '../../../widgets/finished_button.dart';
import '../../../widgets/pack_quantity_field.dart';
import '../pos_controller.dart';
import 'pos_ui.dart';

final posDecimalInput = [
  FilteringTextInputFormatter.allow(RegExp(r'^\d{0,8}\.?\d{0,2}')),
];

double posAmountOf(TextEditingController controller) =>
    double.tryParse(controller.text.trim()) ?? 0;

/// A discount as a number and what it is a number of.
class PosDiscountField extends StatefulWidget {
  const PosDiscountField({
    super.key,
    required this.initial,
    required this.symbol,
    required this.onChanged,
    this.autofocus = false,
  });

  final PosDiscount initial;
  final String symbol;
  final ValueChanged<PosDiscount> onChanged;
  final bool autofocus;

  @override
  State<PosDiscountField> createState() => _PosDiscountFieldState();
}

class _PosDiscountFieldState extends State<PosDiscountField> {
  late bool _percent = widget.initial.isPercent;
  late final _value = TextEditingController(
    text: widget.initial.isNone ? '' : plainNumber(widget.initial.value),
  );

  @override
  void dispose() {
    _value.dispose();
    super.dispose();
  }

  void _report() {
    final value = posAmountOf(_value);
    widget.onChanged(
      _percent
          ? PosDiscount.percent(value > 100 ? 100 : value)
          : PosDiscount.amount(value),
    );
    setState(() {});
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Expanded(
            child: TextField(
              key: const Key('pos-discount-value'),
              controller: _value,
              autofocus: widget.autofocus,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: posDecimalInput,
              onChanged: (_) => _report(),
              decoration: const InputDecoration(labelText: 'Discount'),
            ),
          ),
          const SizedBox(width: 8),
          PosChoice(
            label: '%',
            selected: _percent,
            onTap: () {
              _percent = true;
              _report();
            },
          ),
          const SizedBox(width: 6),
          PosChoice(
            label: widget.symbol,
            selected: !_percent,
            onTap: () {
              _percent = false;
              _report();
            },
          ),
        ],
      ),
      if (_percent) ...[
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final step in const [5, 10, 15, 20])
              PosChoice(
                label: '$step%',
                selected: posAmountOf(_value) == step,
                onTap: () {
                  _value.text = '$step';
                  _report();
                },
              ),
          ],
        ),
      ],
    ],
  );
}

/// Quantity, price, discount and place of one line.
class PosLineEditor extends StatefulWidget {
  const PosLineEditor({
    super.key,
    required this.pos,
    required this.lineId,
    required this.symbol,
    required this.onRemoved,
    this.showCost = false,
  });

  final PosController pos;
  final String lineId;
  final String symbol;
  final ValueChanged<String> onRemoved;

  /// Only for people who may see what goods cost.
  final bool showCost;

  @override
  State<PosLineEditor> createState() => _PosLineEditorState();
}

class _PosLineEditorState extends State<PosLineEditor> {
  late final PosLine _line = widget.pos.cart.lineById(widget.lineId)!;
  late final _quantity = TextEditingController(text: '${_line.quantity}');

  /// Opened because the product has no price: that is the thing to type.
  late final bool _needsPrice = _line.unitPrice <= 0;
  late final _price = TextEditingController(
    text: _needsPrice ? '' : plainNumber(_line.unitPrice),
  );
  final _spend = TextEditingController();
  late PosDiscount _discount = _line.discount;
  late String _place = _line.location;
  String? _problem;

  /// Sold by weight or volume in a small unit, so "50 rupees' worth" is how
  /// customers ask for it.
  bool get _byAmount => const {
    'g',
    'gm',
    'gms',
    'gram',
    'grams',
    'ml',
    'cm',
  }.contains(_line.baseUnit.trim().toLowerCase());

  @override
  void dispose() {
    _quantity.dispose();
    _price.dispose();
    _spend.dispose();
    super.dispose();
  }

  void _fillFromSpend(String _) {
    final price = posAmountOf(_price);
    final spend = posAmountOf(_spend);
    if (price <= 0 || spend <= 0) return;
    setState(() => _quantity.text = '${(spend / price).round()}');
  }

  void _apply() {
    final pos = widget.pos;
    final quantity = int.tryParse(_quantity.text.trim());
    if (quantity == null || quantity < 0) {
      setState(() => _problem = 'Enter how many.');
      return;
    }
    if (_price.text.trim().isEmpty) {
      setState(() => _problem = 'Enter a price.');
      return;
    }
    if (quantity == 0) return _remove();

    // The place first: how many there are depends on it.
    if (_place != _line.location) {
      final refused = pos.setLineLocation(_line.id, _place);
      if (refused != null) {
        setState(() => _problem = refused);
        return;
      }
    }
    final id = pos.cart.lineById(_line.id)?.id ?? pos.lastTouched;
    final refused = pos.setQuantity(id, quantity);
    if (refused != null) {
      setState(() => _problem = refused);
      return;
    }
    final price = posAmountOf(_price);
    if ((price - _line.unitPrice).abs() > 0.004) pos.setPrice(id, price);
    if (_discount != _line.discount) pos.setLineDiscount(id, _discount);
    Navigator.pop(context);
  }

  void _remove() {
    widget.pos.removeLine(_line.id);
    Navigator.pop(context);
    widget.onRemoved('${_line.name} removed');
  }

  @override
  Widget build(BuildContext context) {
    final pos = widget.pos;
    final settings = pos.settings();
    final product = pos.productById(_line.productId);
    final places = {
      _line.location,
      if (product != null) ...pos.placesWith(product),
    }.where((p) => p.isNotEmpty).toList();
    final preview = _line.copyWith(
      quantity: int.tryParse(_quantity.text) ?? 0,
      unitPrice: posAmountOf(_price),
      discount: settings.enableDiscounts ? _discount : PosDiscount.none,
    );
    final belowCost =
        widget.showCost &&
        _line.costPrice > 0 &&
        preview.quantity > 0 &&
        preview.unitPrice > 0 &&
        preview.net < preview.quantity * _line.costPrice - 0.004;

    return PosPanel(
      title: _line.name,
      footer: Row(
        children: [
          IconButton.outlined(
            tooltip: 'Remove ${_line.name}',
            style: IconButton.styleFrom(
              minimumSize: const Size(52, 52),
              foregroundColor: AppTheme.danger(context),
              side: BorderSide(color: AppTheme.dividerStrongC(context)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radiusMD),
              ),
            ),
            onPressed: _remove,
            icon: const Icon(Icons.delete_outline_rounded),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: FilledButton(
              key: const Key('pos-line-apply'),
              style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
              onPressed: _apply,
              child: Text('Done, ${shortMoney(widget.symbol, preview.net)}'),
            ),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_problem != null) ...[
            PosNotice(_problem!, tone: PosTone.danger),
            const SizedBox(height: 12),
          ],
          PackQuantityField(
            controller: _quantity,
            unitsPerPack: _line.unitsPerPack,
            packUnit: _line.packUnit,
            baseUnit: _line.baseUnit,
            label: _line.hasPack ? 'Quantity' : 'Quantity (${_line.baseUnit})',
            autofocus: !_needsPrice,
            onChanged: (_) => setState(() => _problem = null),
          ),
          if (product != null) ...[
            const SizedBox(height: 6),
            Text(
              '${product.formatQuantity(pos.freeAt(product, _place) + (_place == _line.location ? _line.quantity : 0))} '
              'in stock at $_place',
              style: TextStyle(
                fontSize: 12.5,
                color: AppTheme.textTer(context),
              ),
            ),
            FinishedButton(product: product),
          ],
          if (_byAmount) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _spend,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: posDecimalInput,
              onChanged: _fillFromSpend,
              decoration: InputDecoration(
                labelText: 'Or sell by amount',
                prefixText: '${widget.symbol} ',
                helperText: 'Works out the ${_line.baseUnit} for you',
              ),
            ),
          ],
          const SizedBox(height: 12),
          TextField(
            key: const Key('pos-line-price'),
            controller: _price,
            autofocus: _needsPrice,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: posDecimalInput,
            onChanged: (_) => setState(() => _problem = null),
            onSubmitted: (_) => _apply(),
            decoration: InputDecoration(
              labelText: 'Price each',
              prefixText: '${widget.symbol} ',
              helperText: _line.listPrice > 0
                  ? 'Usual price ${shortMoney(widget.symbol, _line.listPrice)}'
                  : null,
            ),
          ),
          if (settings.enableDiscounts) ...[
            const SizedBox(height: 12),
            PosDiscountField(
              initial: _line.discount,
              symbol: widget.symbol,
              onChanged: (value) => setState(() => _discount = value),
            ),
          ],
          if (belowCost) ...[
            const SizedBox(height: 12),
            PosNotice(
              'This is below what you paid, '
              '${shortMoney(widget.symbol, _line.costPrice)} each.',
              tone: PosTone.warning,
            ),
          ],
          if (places.length > 1) ...[
            const SizedBox(height: 16),
            Text(
              'Take it from',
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
              children: [
                for (final place in places)
                  PosChoice(
                    label: place,
                    selected: place == _place,
                    onTap: () => setState(() {
                      _place = place;
                      _problem = null;
                    }),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
