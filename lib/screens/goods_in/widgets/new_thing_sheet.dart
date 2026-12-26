import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../config/theme.dart';
import '../../../models/category_model.dart';
import '../../../models/product_model.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/category_provider.dart';
import '../../../providers/product_provider.dart';
import '../../../providers/settings_provider.dart';
import '../../../services/goods_from_words.dart';
import '../../../services/unit_conversion_planner.dart';
import '../../../utils/currency.dart';
import '../../../utils/product_hints.dart';
import '../../../utils/product_look.dart';
import '../../../utils/product_search.dart';
import '../../../widgets/animations.dart';
import '../../../widgets/product_visuals.dart';
import '../../pos/widgets/pos_ui.dart';
import 'goods_rows.dart';

/// Makes a product out of what just came off the cart: its name, and what it is
/// sold for. Everything else can wait.
///
/// Gives back the product as it is to be saved, with its id. It is saved together
/// with the delivery, so nothing is left behind when they change their mind.
Future<ProductModel?> showNewThing(
  BuildContext context, {
  required String Function() newId,
  String name = '',
  String barcode = '',
  String next = 'Next, how many came',
}) => showPosPanel<ProductModel>(
  context,
  builder: (context) =>
      _NewThing(newId: newId, name: name, barcode: barcode, next: next),
);

/// A product as it is made while goods come in. Everything that is not said here
/// can wait, and its stock comes with the delivery.
ProductModel newProductOf(
  BuildContext context, {
  required String id,
  required String name,
  CategoryModel? kind,
  String unit = 'pcs',
  double sells = 0,
  double mrp = 0,
  String barcode = '',
}) {
  final settings = context.read<SettingsProvider>();
  final user = context.read<AuthProvider>().currentUser!;
  final now = DateTime.now();
  return withRulePack(
    ProductModel(
      id: id,
      name: name,
      categoryId: kind?.id ?? '',
      categoryName: kind?.name ?? '',
      quantity: 0,
      baseUnit: unit.isEmpty ? 'pcs' : unit,
      lowStockThreshold: settings.lowStockDefault,
      sellingPrice: sells,
      mrp: mrp,
      barcode: barcode,
      createdAt: now,
      updatedAt: now,
      createdBy: user.uid,
      createdByName: user.name,
    ),
    settings.unitConversions,
  );
}

/// For somebody who may not add products: only what it is called.
Future<String?> askName(BuildContext context, {String barcode = ''}) =>
    showPosPanel<String>(
      context,
      builder: (context) => _AskName(barcode: barcode),
    );

/// Which product a helper meant by [name]. One without an id stands for "none of
/// them, it is new".
Future<ProductModel?> showWhatWasIt(
  BuildContext context, {
  required String name,
  required List<ProductModel> products,
  required bool mayAdd,
}) => showPosPanel<ProductModel>(
  context,
  builder: (context) =>
      _WhatWasIt(name: name, products: products, mayAdd: mayAdd),
);

class _WhatWasIt extends StatefulWidget {
  const _WhatWasIt({
    required this.name,
    required this.products,
    required this.mayAdd,
  });

  final String name;
  final List<ProductModel> products;
  final bool mayAdd;

  @override
  State<_WhatWasIt> createState() => _WhatWasItState();
}

class _WhatWasItState extends State<_WhatWasIt> {
  final _words = TextEditingController();

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final words = _words.text.trim();
    final found = words.isEmpty
        ? productsFor(widget.name, widget.products)
        : [
            for (final hit in searchProductsRanked(
              widget.products,
              words,
              limit: 8,
            ))
              hit.product,
          ];
    return PosPanel(
      title: 'What is "${widget.name}"?',
      footer: OutlinedButton(
        onPressed: () => Navigator.pop(
          context,
          ProductModel(
            id: '',
            name: widget.name,
            categoryId: '',
            quantity: 0,
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          ),
        ),
        child: Text(
          widget.mayAdd ? 'It is new, add it to my list' : 'It is new',
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _words,
            decoration: const InputDecoration(
              hintText: 'Look in your list',
              prefixIcon: Icon(Icons.search_rounded),
              isDense: true,
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 10),
          if (found.isEmpty)
            Text(
              words.isEmpty
                  ? 'Nothing in your list has a name like this.'
                  : 'Nothing found.',
              style: TextStyle(fontSize: 14, color: AppTheme.textSec(context)),
            )
          else
            GoodsRows(
              children: [
                for (final product in found)
                  FoundRow(
                    product: product,
                    onTap: () => Navigator.pop(context, product),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _NewThing extends StatefulWidget {
  const _NewThing({
    required this.newId,
    required this.name,
    required this.barcode,
    required this.next,
  });

  final String Function() newId;
  final String name;
  final String barcode;

  /// What the button leads to.
  final String next;

  @override
  State<_NewThing> createState() => _NewThingState();
}

class _NewThingState extends State<_NewThing> {
  late final _name = TextEditingController(text: _asName(widget.name));
  final _sell = TextEditingController();
  final _mrp = TextEditingController();
  CategoryModel? _kind;
  bool _choseKind = false;

  @override
  void dispose() {
    _name.dispose();
    _sell.dispose();
    _mrp.dispose();
    super.dispose();
  }

  /// "soap" was typed in a hurry to look for it. A name begins with a capital.
  static String _asName(String typed) => typed.isEmpty
      ? typed
      : typed.characters.first.toUpperCase() + typed.characters.skip(1).string;

  static double _number(TextEditingController field) =>
      double.tryParse(field.text.trim()) ?? 0;

  void _done() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    Navigator.pop(
      context,
      newProductOf(
        context,
        id: widget.newId(),
        name: name,
        kind: _kind,
        sells: _number(_sell),
        mrp: _number(_mrp),
        barcode: widget.barcode,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final name = _name.text.trim();
    final products = context.watch<ProductProvider>().analyticsProducts;
    final categories = context.watch<CategoryProvider>().categories;
    final kinds = likelyCategories(name, products, categories);
    if (!_choseKind) _kind = kinds.firstOrNull;
    final alike = productsLike(name, products);
    final symbol = Money.symbolOf(context);
    final tooMuch = _number(_mrp) > 0 && _number(_sell) > _number(_mrp) + .005;
    InputDecoration price(String label) => InputDecoration(
      labelText: label,
      prefixText: '$symbol ',
      isDense: true,
    );
    return PosPanel(
      title: 'New in your list',
      footer: ShimmerButton(
        key: const Key('new-thing-go'),
        label: widget.next,
        height: 52,
        onPressed: name.isEmpty ? null : _done,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ProductAvatar(look: ProductLook.named(name), size: 48),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  key: const Key('new-thing-name'),
                  controller: _name,
                  autofocus: widget.name.isEmpty,
                  textInputAction: TextInputAction.next,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'What is it?',
                    hintText: 'Maggi Atta 70g',
                    isDense: true,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ],
          ),
          if (alike.isNotEmpty) ...[
            const SizedBox(height: 10),
            PosNotice(
              'You have ${alike.map((p) => p.name).join(', ')} already.',
              tone: PosTone.warning,
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              for (final (i, (field, label)) in [
                (_sell, 'You sell it for'),
                (_mrp, 'MRP on the pack'),
              ].indexed) ...[
                if (i > 0) const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    key: i == 0 ? const Key('new-thing-sells') : null,
                    controller: field,
                    autofocus: i == 0 && widget.name.isNotEmpty,
                    textInputAction: i == 0
                        ? TextInputAction.next
                        : TextInputAction.done,
                    onSubmitted: i == 0 ? null : (_) => _done(),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(
                        RegExp(r'^\d{0,7}\.?\d{0,2}'),
                      ),
                    ],
                    decoration: price(label),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ],
            ],
          ),
          if (tooMuch) ...[
            const SizedBox(height: 10),
            const PosNotice(
              'This is more than the MRP. Selling above MRP is not allowed.',
              tone: PosTone.warning,
            ),
          ],
          if (kinds.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(
              'Where does it belong?',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final kind in kinds)
                  PosChoice(
                    label: kind.name,
                    selected: _kind?.id == kind.id,
                    onTap: () => setState(() {
                      _choseKind = true;
                      _kind = _kind?.id == kind.id ? null : kind;
                    }),
                  ),
              ],
            ),
          ],
          if (widget.barcode.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
              'Barcode ${widget.barcode}. The next scan finds it.',
              style: TextStyle(fontSize: 13, color: AppTheme.textTer(context)),
            ),
          ],
        ],
      ),
    );
  }
}

class _AskName extends StatefulWidget {
  const _AskName({required this.barcode});

  final String barcode;

  @override
  State<_AskName> createState() => _AskNameState();
}

class _AskNameState extends State<_AskName> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _done() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    Navigator.pop(
      context,
      widget.barcode.isEmpty ? name : '$name (${widget.barcode})',
    );
  }

  @override
  Widget build(BuildContext context) => PosPanel(
    title: 'What is it?',
    footer: ShimmerButton(
      label: 'Next, how many came',
      height: 52,
      onPressed: _done,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _name,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            hintText: 'What stands on the pack',
          ),
          onSubmitted: (_) => _done(),
        ),
        const SizedBox(height: 10),
        Text(
          'It is not in the list yet. The owner adds it later.',
          style: TextStyle(fontSize: 13.5, color: AppTheme.textSec(context)),
        ),
      ],
    ),
  );
}
