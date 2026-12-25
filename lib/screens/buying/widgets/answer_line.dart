import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../models/product_model.dart';
import '../../../models/purchase_order_model.dart';
import '../../../services/supplier_answer.dart';
import '../../../utils/currency.dart';
import '../../../utils/money_input.dart';
import '../../../widgets/buying/slip_paper.dart';
import '../../../widgets/pack_quantity_field.dart';
import '../../../widgets/product_visuals.dart';
import '../../orders/widgets/order_kit.dart' show plainNumber;

/// What one piece of [line] cost last time at [supplierId], or null.
double? lastPriceOf(POItem line, ProductModel? product, String supplierId) => [
  product?.vendorPrices[supplierId] ?? 0,
  line.priceBefore ?? line.unitPrice,
  product?.costPrice ?? 0,
].where((price) => price > 0).firstOrNull;

/// `₹149 each, ₹1,788 a box`.
String eachWords(double price, ProductModel? product, String symbol) {
  final box = product == null || product.packUnit.trim().isEmpty
      ? 1
      : product.unitsPerPack;
  return [
    '${Money.short(symbol, price)} each',
    if (box > 1)
      '${Money.short(symbol, price * box)} a ${product!.packUnit.trim()}',
  ].join(', ');
}

/// What the supplier says about one line, as it was read or as somebody put it
/// right.
class Told {
  const Told({
    required this.says,
    required this.quantity,
    this.price,
    this.namesPrice = false,
    this.words = '',
    this.counts = true,
  });

  factory Told.of(AnswerLine line) => Told(
    says: line.says,
    quantity: line.quantity,
    price: line.price,
    namesPrice: line.namesPrice,
    words: line.words,
    counts: line.isSure,
  );

  final TheySay says;

  /// How many come, for [TheySay.another].
  final int quantity;
  final double? price;
  final bool namesPrice;

  /// In their words.
  final String words;

  /// False until somebody has looked at what could mean two things.
  final bool counts;

  Told copyWith({
    TheySay? says,
    int? quantity,
    double? price,
    bool forgetsPrice = false,
    bool? counts,
  }) => Told(
    says: says ?? this.says,
    quantity: quantity ?? this.quantity,
    price: forgetsPrice ? null : price ?? this.price,
    namesPrice: namesPrice,
    words: words,
    counts: counts ?? this.counts,
  );

  /// How many of [line] will come, or null when that stays as it is.
  int? quantityFor(POItem line) => switch (says) {
    TheySay.yes => line.asked,
    TheySay.another => quantity,
    TheySay.no => 0,
    TheySay.nothing || TheySay.later || TheySay.unclear => null,
  };

  /// Whether [line] is another one afterwards.
  bool changes(POItem line) {
    final many = quantityFor(line);
    return many != null && many != line.quantity ||
        price != null && price != line.unitPrice;
  }
}

/// One line of the list with what they say about it. A tap opens it, to put it
/// right.
class AnswerRow extends StatelessWidget {
  const AnswerRow({
    super.key,
    required this.number,
    required this.line,
    required this.product,
    required this.told,
    required this.lastPrice,
    required this.seesCosts,
    required this.symbol,
    required this.isOpen,
    required this.askOwner,
    required this.onTap,
    required this.onTold,
  });

  final int number;
  final POItem line;
  final ProductModel? product;
  final Told? told;
  final double? lastPrice;
  final bool seesCosts;
  final String symbol;
  final bool isOpen;

  /// "Ask Asha", for a price that this person may not see.
  final String askOwner;
  final VoidCallback onTap;

  /// Null takes away what was said.
  final ValueChanged<Told?> onTold;

  String _many(int quantity) =>
      product?.formatQuantity(quantity) ?? '$quantity';

  @override
  Widget build(BuildContext context) {
    final told = this.told;
    final many = told == null || !told.counts ? null : told.quantityFor(line);
    final isOther = many != null && many != line.asked;
    final looks = told != null && !told.counts && !isOpen;
    return SlipLine(
      number: number,
      height: 56,
      onTap: onTap,
      color: looks ? SlipPaint.look : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: told == null
                  ? CrossAxisAlignment.center
                  : CrossAxisAlignment.start,
              children: [
                product == null
                    ? const SizedBox(width: 36)
                    : ProductAvatar.of(product!, size: 36),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        line.productName,
                        style: const TextStyle(
                          fontSize: 14.5,
                          height: 1.25,
                          fontWeight: FontWeight.w600,
                          color: SlipPaint.ink,
                        ),
                      ),
                      if (told != null) ..._means(told),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  _many(line.asked),
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: isOther ? SlipPaint.quiet : SlipPaint.pen,
                    decoration: isOther ? TextDecoration.lineThrough : null,
                    decorationColor: SlipPaint.crossed,
                    decorationThickness: 2,
                  ),
                ),
              ],
            ),
            if (looks) _look(told),
            if (isOpen)
              _PutRight(
                line: line,
                product: product,
                told: told,
                lastPrice: lastPrice,
                seesCosts: seesCosts,
                symbol: symbol,
                onTold: onTold,
                onDone: onTap,
              ),
          ],
        ),
      ),
    );
  }

  List<Widget> _means(Told told) {
    final (words, color) = switch (told.says) {
      TheySay.yes => ('They have it', SlipPaint.came),
      TheySay.no => ('They do not have it', SlipPaint.crossed),
      TheySay.another when told.quantity > line.asked => (
        'They would bring ${_many(told.quantity)}',
        SlipPaint.fewer,
      ),
      TheySay.another => ('Only ${_many(told.quantity)}', SlipPaint.fewer),
      TheySay.later => ('It comes later', SlipPaint.quiet),
      TheySay.nothing ||
      TheySay.unclear => ('Read this one yourself', SlipPaint.quiet),
    };
    final before = lastPrice;
    return [
      const SizedBox(height: 2),
      Text(
        words,
        style: TextStyle(
          fontSize: 14,
          height: 1.4,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
      if (told.price case final price?)
        Text(
          [
            eachWords(price, product, symbol),
            if (before != null && before != price)
              'before ${Money.short(symbol, before)}',
          ].join(', '),
          style: TextStyle(
            fontSize: 14,
            height: 1.4,
            fontWeight: FontWeight.w600,
            color: before != null && price > before
                ? SlipPaint.fewer
                : SlipPaint.pen,
          ),
        )
      else if (told.namesPrice && !seesCosts)
        Text(
          'They wrote a price. $askOwner to look at it.',
          style: const TextStyle(
            fontSize: 13.5,
            height: 1.4,
            color: SlipPaint.quiet,
          ),
        ),
      if (told.words.isNotEmpty)
        Text(
          '“${told.words}”',
          style: const TextStyle(
            fontSize: 13.5,
            height: 1.4,
            fontStyle: FontStyle.italic,
            color: SlipPaint.quiet,
          ),
        ),
    ];
  }

  /// It could mean something else, so it does not count yet.
  Widget _look(Told told) => Padding(
    padding: const EdgeInsets.only(left: 46, top: 4),
    child: Wrap(
      spacing: 14,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (told.says != TheySay.unclear)
          TextButton(
            style: _small,
            onPressed: () => onTold(told.copyWith(counts: true)),
            child: const Text('Yes, that is right'),
          ),
        TextButton(
          style: _small,
          onPressed: onTap,
          child: Text(
            told.says == TheySay.unclear
                ? 'Say what it means'
                : 'No, change it',
          ),
        ),
      ],
    ),
  );

  static final _small = TextButton.styleFrom(
    padding: EdgeInsets.zero,
    minimumSize: const Size(0, 44),
    foregroundColor: SlipPaint.pen,
    textStyle: const TextStyle(
      fontFamily: AppTheme.fontFamily,
      fontSize: 14,
      fontWeight: FontWeight.w600,
    ),
  );
}

/// "They have it", "Another number", "They do not have it", and what it costs now.
class _PutRight extends StatefulWidget {
  const _PutRight({
    required this.line,
    required this.product,
    required this.told,
    required this.lastPrice,
    required this.seesCosts,
    required this.symbol,
    required this.onTold,
    required this.onDone,
  });

  final POItem line;
  final ProductModel? product;
  final Told? told;
  final double? lastPrice;
  final bool seesCosts;
  final String symbol;
  final ValueChanged<Told?> onTold;
  final VoidCallback onDone;

  @override
  State<_PutRight> createState() => _PutRightState();
}

class _PutRightState extends State<_PutRight> {
  late final _many = TextEditingController(
    text: '${widget.told?.quantity ?? widget.line.asked}',
  );
  late final _price = TextEditingController(
    text: switch (widget.told?.price) {
      final price? => plainNumber(price),
      null => '',
    },
  );

  Told get _told =>
      widget.told ??
      Told(says: TheySay.nothing, quantity: widget.line.asked, counts: true);

  @override
  void dispose() {
    _many.dispose();
    _price.dispose();
    super.dispose();
  }

  void _say(TheySay says) => widget.onTold(
    _told.copyWith(
      says: says,
      quantity: int.tryParse(_many.text) ?? widget.line.asked,
      counts: true,
    ),
  );

  void _typedPrice(String typed) {
    final price = double.tryParse(typed.trim());
    final told = _told;
    widget.onTold(
      told.copyWith(
        // Whoever has a price for it has it.
        says: told.says == TheySay.nothing || told.says == TheySay.unclear
            ? TheySay.yes
            : told.says,
        price: price != null && price > 0 ? price : null,
        forgetsPrice: price == null || price <= 0,
        counts: true,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final says = _told.says;
    final product = widget.product;
    return Padding(
      padding: const EdgeInsets.only(left: 46, top: 10, bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            children: [
              for (final (value, words) in const [
                (TheySay.yes, 'They have it'),
                (TheySay.another, 'Another number'),
                (TheySay.no, 'They do not have it'),
              ])
                ChoiceChip(
                  label: Text(words),
                  selected: says == value,
                  onSelected: (_) => _say(value),
                ),
            ],
          ),
          if (says == TheySay.another) ...[
            const SizedBox(height: 12),
            PackQuantityField(
              controller: _many,
              unitsPerPack: product?.unitsPerPack ?? 1,
              packUnit: product?.packUnit ?? '',
              baseUnit: product?.baseUnit ?? 'pcs',
              label: 'How many come',
              onChanged: (many) => widget.onTold(
                _told.copyWith(quantity: many, counts: many >= 0),
              ),
            ),
          ],
          if (widget.seesCosts && says != TheySay.no) ...[
            const SizedBox(height: 12),
            TextField(
              key: const Key('told-price'),
              controller: _price,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: const [AmountInput()],
              onChanged: _typedPrice,
              decoration: InputDecoration(
                labelText: 'What one ${product?.baseUnit ?? 'piece'} costs now',
                prefixText: '${widget.symbol} ',
                helperText: switch (widget.lastPrice) {
                  final last? =>
                    'Last time ${Money.short(widget.symbol, last)}',
                  null => null,
                },
              ),
            ),
          ],
          const SizedBox(height: 6),
          Wrap(
            spacing: 14,
            children: [
              TextButton(
                style: AnswerRow._small,
                onPressed: widget.onDone,
                child: const Text('Done'),
              ),
              if (widget.told != null)
                TextButton(
                  style: AnswerRow._small,
                  onPressed: () {
                    widget.onTold(null);
                    widget.onDone();
                  },
                  child: const Text('They said nothing about it'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
