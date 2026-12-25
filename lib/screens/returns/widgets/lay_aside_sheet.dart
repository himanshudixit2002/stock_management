import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../config/theme.dart';
import '../../../guide/guide_parts.dart';
import '../../../models/product_model.dart';
import '../../../models/vendor_model.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/product_provider.dart';
import '../../../providers/return_provider.dart';
import '../../../providers/settings_provider.dart';
import '../../../providers/vendor_provider.dart';
import '../../../services/buy_lists.dart';
import '../../../services/give_back_service.dart';
import '../../../services/who_sells.dart';
import '../../../utils/default_location.dart';
import '../../../utils/dialogs.dart';
import '../../../utils/give_back.dart';
import '../../../utils/back_rights.dart';
import '../../../utils/give_back_ui.dart';
import '../../../utils/needs_internet.dart';
import '../../../widgets/brand/toy_block.dart';
import '../../../widgets/product_picker.dart';
import '../../../widgets/product_visuals.dart';
import '../../../widgets/quantity_stepper.dart';
import '../../../widgets/searchable_picker.dart';
import '../../pos/widgets/pos_ui.dart';
import '../../stock/stock_words.dart';
import 'back_on_shelf.dart';

/// Takes something off its shelf for the next van of a supplier: broken, too old,
/// not what was asked for, or it does not sell.
///
/// Without a [product] it is asked first, and what [supplierId] brings stands in
/// front. Gives how many were laid down, 0 for none. [onBack] is called when that
/// is undone.
Future<int> showLayAside(
  BuildContext context, {
  ProductModel? product,
  String supplierId = '',
  BackWhy? why,
  int quantity = 1,
  String note = '',
  VoidCallback? onBack,
}) async {
  if (!BackRights.of(context, listen: false).lay) {
    showInfoSnackBar(
      context,
      '${context.read<AuthProvider>().askOwner} to take this off the shelf.',
    );
    return 0;
  }
  final chosen =
      product ??
      await showProductPicker(
        context: context,
        title: 'What goes back?',
        products: _theirsFirst(context, supplierId),
      );
  if (chosen == null || !context.mounted) return 0;
  // The page under the message may be closed by then.
  final app = Navigator.of(context).context;
  final done = await showPosPanel<_Laid>(
    context,
    maxWidth: 460,
    builder: (_) => _LayAside(
      product: chosen,
      supplierId: supplierId,
      why: why,
      quantity: quantity,
      note: note,
    ),
  );
  if (done == null) return 0;
  if (app.mounted) {
    offerBackOnShelf(
      app,
      words: done.words,
      supplierId: done.supplier.id,
      supplierName: done.supplier.name,
      lineId: done.lineId,
      pieces: done.pieces,
      onBack: onBack,
    );
  }
  return done.pieces;
}

/// Goods that can leave a shelf, those of [supplierId] in front.
List<ProductModel> _theirsFirst(BuildContext context, String supplierId) {
  final suppliers = context.read<VendorProvider>().getVendorIdMap();
  final (theirs, others) = (<ProductModel>[], <ProductModel>[]);
  for (final p in context.read<ProductProvider>().analyticsProducts) {
    if (p.sellableQuantity <= 0) continue;
    final isTheirs =
        supplierId.isNotEmpty &&
        (BuyLists.supplierOf(p, suppliers) == supplierId ||
            p.vendorPrices.containsKey(supplierId));
    (isTheirs ? theirs : others).add(p);
  }
  return [...theirs, ...others];
}

/// What was laid down, to have it back with one tap.
typedef _Laid = ({
  String lineId,
  int pieces,
  String words,
  VendorModel supplier,
});

class _LayAside extends StatefulWidget {
  const _LayAside({
    required this.product,
    required this.supplierId,
    required this.why,
    required this.quantity,
    required this.note,
  });

  final ProductModel product;
  final String supplierId;
  final BackWhy? why;
  final int quantity;
  final String note;

  @override
  State<_LayAside> createState() => _LayAsideState();
}

class _LayAsideState extends State<_LayAside> {
  late final _many = TextEditingController(text: '${widget.quantity}');
  late final _note = TextEditingController(text: widget.note);

  /// One for this sheet, however often the button is pressed.
  late final _lineId = context.read<ReturnProvider>().newLineId();
  late BackWhy? _why = widget.why;
  late String _supplier = widget.supplierId.isNotEmpty
      ? widget.supplierId
      : BuyLists.supplierOf(
          widget.product,
          context.read<VendorProvider>().getVendorIdMap(),
        );
  late String _place = _startPlace();
  bool _saving = false;
  String? _problem;

  ProductModel get _product =>
      context.read<ProductProvider>().productById(widget.product.id) ??
      widget.product;

  List<String> get _places => [
    for (final place in _product.shelves.keys)
      if (_product.freeAt(place) > 0) place,
  ];

  String _startPlace() {
    final here = defaultStockLocation(context.read<SettingsProvider>());
    final places = _places;
    return places.contains(here) ? here : places.firstOrNull ?? '';
  }

  int get _pieces => int.tryParse(_many.text.trim()) ?? 0;

  @override
  void dispose() {
    _many.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final supplier = context.read<VendorProvider>().getVendorById(_supplier);
    final user = context.read<AuthProvider>().currentUser;
    setState(() {
      _problem = _places.isEmpty
          ? 'Nothing of it is on a shelf now.'
          : _pieces <= 0
          ? 'Write how many.'
          : _pieces > _product.freeAt(_place)
          ? 'Only ${_product.formatQuantity(_product.freeAt(_place))} can leave '
                '$_place.'
          : _why == null
          ? 'Say what is wrong with it.'
          : supplier == null
          ? 'Choose who takes it back.'
          : null;
    });
    if (_problem != null || user == null || supplier == null) return;
    if (isWithoutInternet(context)) return;
    setState(() => _saving = true);
    final returns = context.read<ReturnProvider>();
    final laid = await returns.layDown(
      supplierId: supplier.id,
      supplierName: supplier.name,
      things: [
        ToGiveBack(
          id: _lineId,
          productId: _product.id,
          name: _product.name,
          quantity: _pieces,
          why: _why!,
          note: _note.text,
          place: _place,
          unit: _product.baseUnit,
        ),
      ],
      startPlace: mainStockLocation(context.read<SettingsProvider>()),
      userId: user.uid,
      userName: user.name,
    );
    if (!mounted) return;
    if (!laid) {
      setState(() {
        _saving = false;
        _problem = returns.errorMessage ?? 'Could not write this down.';
      });
      return;
    }
    unawaited(HapticFeedback.mediumImpact());
    showStockAfter(context);
    Navigator.pop<_Laid>(context, (
      lineId: _lineId,
      pieces: _pieces,
      words: '${_product.formatQuantity(_pieces)} of ${_product.name}',
      supplier: supplier,
    ));
  }

  Future<void> _other() async {
    final chosen = await showSearchablePicker(
      context: context,
      title: 'Who takes it back?',
      selectedValue: _supplier.isEmpty ? null : _supplier,
      items: [
        for (final v in context.read<VendorProvider>().activeVendors)
          PickerItem(
            value: v.id,
            label: v.name,
            leading: LetterBlock(v.name, size: 36),
          ),
      ],
    );
    if (chosen != null && mounted) setState(() => _supplier = chosen);
  }

  @override
  Widget build(BuildContext context) {
    final product = _product;
    final places = _places;
    final label = TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w600,
      color: AppTheme.textSec(context),
    );
    return PopScope(
      canPop: !_saving,
      child: PosPanel(
        title: 'For their next van',
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_problem case final problem?) ...[
              PosNotice(problem, tone: PosTone.danger),
              const SizedBox(height: 12),
            ],
            FilledButton(
              key: const Key('lay-aside'),
              style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
              onPressed: _saving ? null : _save,
              child: Text(_saving ? 'Saving…' : 'Take it off the shelf'),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                ProductAvatar.of(product, size: 48),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        product.name,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(
                        '${product.formatQuantity(product.availableQuantity)} '
                        'now',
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
            const SizedBox(height: 14),
            QuantityStepper(
              key: GuidePart.howMany,
              controller: _many,
              unitsPerPack: product.unitsPerPack,
              packUnit: product.packUnit.isEmpty ? 'box' : product.packUnit,
              baseUnit: product.baseUnit,
            ),
            const SizedBox(height: 14),
            Text('What is wrong with it?', style: label),
            const SizedBox(height: 6),
            GuideMark(
              part: GuidePart.reasons,
              when: _why == null,
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final why in BackWhy.onTheShelf)
                    PosChoice(
                      label: why.label,
                      selected: _why == why,
                      onTap: () => setState(() {
                        _why = why;
                        _problem = null;
                      }),
                    ),
                ],
              ),
            ),
            if (places.length > 1) ...[
              const SizedBox(height: 14),
              Text('Where does it lie?', style: label),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final place in places)
                    PosChoice(
                      label: '$place, ${product.freeAt(place)}',
                      selected: _place == place,
                      onTap: () => setState(() => _place = place),
                    ),
                ],
              ),
            ],
            if (widget.supplierId.isEmpty) ...[
              const SizedBox(height: 14),
              Text('Who takes it back?', style: label),
              const SizedBox(height: 6),
              _suppliers(context, product),
            ],
            const SizedBox(height: 14),
            TextField(
              controller: _note,
              textCapitalization: TextCapitalization.sentences,
              maxLength: 80,
              decoration: InputDecoration(
                labelText: 'A word about it (optional)',
                counterText: '',
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _suppliers(BuildContext context, ProductModel product) {
    final vendors = context.watch<VendorProvider>();
    final known = vendors.getVendorIdMap();
    final likely = likelySuppliers(
      product,
      context.read<ProductProvider>().analyticsProducts,
      known,
    );
    final shown = [
      ?known[_supplier],
      for (final v in likely)
        if (v.id != _supplier) v,
    ];
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final v in shown.take(3))
          PosChoice(
            label: v.name,
            selected: v.id == _supplier,
            onTap: () => setState(() {
              _supplier = v.id;
              _problem = null;
            }),
          ),
        PosChoice(label: 'Somebody else', selected: false, onTap: _other),
      ],
    );
  }
}
