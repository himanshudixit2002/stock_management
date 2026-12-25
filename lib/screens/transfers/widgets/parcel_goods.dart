import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../models/product_model.dart';
import '../../../models/transfer_order_model.dart';
import '../../../utils/parcel_way.dart';
import '../../../utils/parcel_words.dart';
import '../../../widgets/animations.dart';
import '../../../widgets/pack_quantity_field.dart';
import '../../../widgets/product_visuals.dart';
import '../../orders/widgets/order_kit.dart';
import '../../pos/widgets/pos_ui.dart';

/// "12 pcs in Godown", and how many of them stay for somebody. True when more is
/// asked for than can leave.
(String words, bool tooMany) packedWords(
  TransferOrderLine line,
  ProductModel? product,
  String from,
) {
  if (product == null) return ('Not in your products now', true);
  if (from.isEmpty) return ('', false);
  final here = product.shelves[from] ?? 0;
  final free = product.availableAtLocation(from);
  if (here <= 0) return ('None in $from', true);
  final kept = here - free;
  final words = [
    '${product.formatQuantity(here)} in $from',
    if (kept > 0) '${product.formatQuantity(kept)} kept aside',
  ].join(', ');
  return line.quantity > free ? ('Only $words', true) : (words, false);
}

/// One thing in a parcel or in a bundle, on a phone: a tap more, a tap less, or a
/// tap on the number to type it.
class PackedLine extends StatelessWidget {
  const PackedLine({
    super.key,
    required this.line,
    required this.product,
    required this.free,
    required this.words,
    this.tooMany = false,
    required this.onChanged,
  });

  final TransferOrderLine line;
  final ProductModel? product;

  /// How many of it can be packed.
  final int free;

  /// How many there are, under the name. Red when it is [tooMany].
  final String words;
  final bool tooMany;

  /// The new number. With none left it comes out again.
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final stepper = PackedStepper(
      line: line,
      product: product,
      free: free,
      words: words,
      onChanged: onChanged,
    );
    final under =
        PackedStepper.labelOf(line, product).length > 6 ||
        orderTight(context, under: 380);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OrderLine(
          name: line.productName,
          words: words,
          wordsColor: tooMany ? AppTheme.danger(context) : null,
          trailing: under
              ? null
              : Padding(
                  padding: const EdgeInsets.only(left: 10),
                  child: stepper,
                ),
        ),
        if (under)
          Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.only(top: 6),
              child: stepper,
            ),
          ),
      ],
    );
  }
}

/// How many are packed: a box or a piece more, one less, or typed.
class PackedStepper extends StatelessWidget {
  const PackedStepper({
    super.key,
    required this.line,
    required this.product,
    required this.free,
    required this.words,
    required this.onChanged,
  });

  final TransferOrderLine line;
  final ProductModel? product;
  final int free;

  /// How many there are, for whoever types the number.
  final String words;
  final ValueChanged<int> onChanged;

  static String labelOf(TransferOrderLine line, ProductModel? product) =>
      product != null && product.hasPackUnit
      ? product.formatQuantity(line.quantity)
      : '${line.quantity}';

  @override
  Widget build(BuildContext context) {
    final step = stepFor(product, line.quantity, free);
    return PosStepper(
      label: labelOf(line, product),
      itemName: line.productName,
      // The bin stands where the last tap takes it out, also when that is a box.
      quantity: line.quantity <= step ? 1 : line.quantity,
      onChange: (way) => onChanged(line.quantity + way * step),
      onTapCount: () async {
        final many = await askHowMany(
          context,
          name: line.productName,
          words: words,
          quantity: line.quantity,
          all: free,
          product: product,
          unit: line.unit,
        );
        if (many != null) onChanged(many);
      },
    );
  }
}

/// Asks how many, with boxes and loose pieces for what comes in boxes. Null when
/// they changed their mind.
Future<int?> askHowMany(
  BuildContext context, {
  required String name,
  required int quantity,
  String words = '',
  String label = 'How many',
  int all = 0,
  ProductModel? product,
  String unit = '',
}) => showPosPanel<int>(
  context,
  maxWidth: 420,
  builder: (_) => _HowMany(
    name: name,
    words: words,
    label: label,
    quantity: quantity,
    all: all,
    product: product,
    unit: unit,
  ),
);

class _HowMany extends StatefulWidget {
  const _HowMany({
    required this.name,
    required this.words,
    required this.label,
    required this.quantity,
    required this.all,
    required this.product,
    required this.unit,
  });

  final String name;
  final String words;
  final String label;
  final int quantity;
  final int all;
  final ProductModel? product;
  final String unit;

  @override
  State<_HowMany> createState() => _HowManyState();
}

class _HowManyState extends State<_HowMany> {
  late final _many = TextEditingController(text: '${widget.quantity}')
    ..selection = TextSelection(
      baseOffset: 0,
      extentOffset: '${widget.quantity}'.length,
    );

  @override
  void dispose() {
    _many.dispose();
    super.dispose();
  }

  void _done() => Navigator.pop(context, int.tryParse(_many.text.trim()) ?? 0);

  @override
  Widget build(BuildContext context) {
    final product = widget.product;
    return PosPanel(
      title: widget.name,
      footer: ShimmerButton(label: 'Done', onPressed: _done),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.words.isNotEmpty) ...[
            OrderSmallPrint(widget.words),
            const SizedBox(height: 14),
          ],
          PackQuantityField(
            controller: _many,
            unitsPerPack: product?.unitsPerPack ?? 1,
            packUnit: product?.packUnit ?? '',
            baseUnit: product?.baseUnit ?? widget.unit,
            label: widget.label,
            autofocus: true,
            onDone: _done,
          ),
          if (widget.all > 0) ...[
            const SizedBox(height: 12),
            PosChoice(
              label: 'All ${parcelAmount(widget.all, widget.unit, product)}',
              selected: false,
              onTap: () => Navigator.pop(context, widget.all),
            ),
          ],
        ],
      ),
    );
  }
}

/// What one would most likely pack, one tap each.
class LikelyGoods extends StatelessWidget {
  const LikelyGoods({
    super.key,
    required this.runOut,
    required this.often,
    required this.to,
    required this.onTap,
  });

  final List<ProductModel> runOut;
  final List<ProductModel> often;
  final String to;
  final ValueChanged<ProductModel> onTap;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 12,
    children: [
      if (runOut.isNotEmpty) _group(context, 'None left in $to', runOut),
      if (often.isNotEmpty) _group(context, 'Often goes to $to', often),
    ],
  );

  Widget _group(
    BuildContext context,
    String title,
    List<ProductModel> products,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 8,
    children: [
      Text(
        title,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: AppTheme.textSec(context),
        ),
      ),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [for (final p in products) _chip(context, p)],
      ),
    ],
  );

  Widget _chip(BuildContext context, ProductModel product) => Semantics(
    button: true,
    label: 'Put ${product.name} in the parcel',
    onTap: () => onTap(product),
    excludeSemantics: true,
    child: Material(
      color: AppTheme.card(context),
      clipBehavior: Clip.antiAlias,
      shape: StadiumBorder(
        side: BorderSide(color: AppTheme.dividerStrongC(context)),
      ),
      child: InkWell(
        onTap: () => onTap(product),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44, maxWidth: 260),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 5, 12, 5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: [
                ProductAvatar.of(product, size: 30),
                Flexible(
                  child: Text(
                    product.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.2,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                ),
                Icon(
                  Icons.add_rounded,
                  size: 18,
                  color: AppTheme.primaryText(context),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// Whether the goods are on a cart now, or stand at the other place already.
///
/// The one question that decides whether anybody can sell them: what is on a cart
/// stands on no shelf until somebody there has counted it.
class HowItGoes extends StatelessWidget {
  const HowItGoes({
    super.key,
    required this.there,
    required this.to,
    required this.onChanged,
  });

  final bool there;
  final String to;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final place = to.isEmpty ? 'there' : 'in $to';
    final options = [
      _option(
        context,
        icon: Icons.local_shipping_rounded,
        title: 'It goes now',
        words: 'On the way until somebody opens it $place.',
        chosen: !there,
        onTap: () => onChanged(false),
      ),
      _option(
        context,
        icon: Icons.done_all_rounded,
        title: 'It is there already',
        words: 'On the shelf $place at once.',
        chosen: there,
        onTap: () => onChanged(true),
      ),
    ];
    if (orderTight(context, under: 340)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: options,
      );
    }
    // Both as high as the one with more words.
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [for (final option in options) Expanded(child: option)],
      ),
    );
  }

  Widget _option(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String words,
    required bool chosen,
    required VoidCallback onTap,
  }) => Semantics(
    button: true,
    selected: chosen,
    child: Material(
      color: chosen ? AppTheme.primaryTint(context) : AppTheme.card(context),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
        side: BorderSide(
          color: chosen
              ? AppTheme.primary(context)
              : AppTheme.dividerC(context),
          width: chosen ? 2 : 1,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                icon,
                size: 22,
                color: chosen
                    ? AppTheme.primaryText(context)
                    : AppTheme.iconMute(context),
              ),
              const SizedBox(height: 6),
              Text(
                title,
                style: TextStyle(
                  fontSize: 14.5,
                  height: 1.25,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.textPri(context),
                ),
              ),
              const SizedBox(height: 2),
              OrderSmallPrint(words),
            ],
          ),
        ),
      ),
    ),
  );
}
