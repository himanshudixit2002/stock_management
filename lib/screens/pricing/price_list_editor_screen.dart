import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../models/customer_model.dart';
import '../../models/price_list_model.dart';
import '../../models/product_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/customer_provider.dart';
import '../../providers/price_list_provider.dart';
import '../../providers/product_provider.dart';
import '../../utils/currency.dart';
import '../../utils/dialogs.dart';
import '../../utils/product_look.dart';
import '../../utils/responsive.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/form_section.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/goods_table.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/product_picker.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/records.dart' show FigureCell, TextCell;
import '../../utils/date_formats.dart';
import '../../widgets/show_sheet.dart';
import '../billing/widgets/desk_tools.dart';

/// Creates or edits a price list, including who is on it.
class PriceListEditorScreen extends StatefulWidget {
  const PriceListEditorScreen({super.key, this.list});

  final PriceListModel? list;

  @override
  State<PriceListEditorScreen> createState() => _PriceListEditorScreenState();
}

class _PriceListEditorScreenState extends State<PriceListEditorScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _description = TextEditingController();
  final _defaultDiscount = TextEditingController();

  bool _isActive = true;
  DateTime? _validUntil;
  List<PriceListEntry> _entries = [];

  /// One for each of [_entries], and it stays with it: a row keeps what was
  /// typed into it when the one above is taken away. The product alone will not
  /// do, it can have a second price from ten pieces on.
  final List<Key> _rows = [];

  /// On a computer, for the box with the price of each row.
  final Map<Key, FocusNode> _priceFocus = {};
  final _goodsFocus = FocusNode(debugLabel: 'goods search');
  Set<String> _customerIds = {};

  bool get _isEditing => widget.list != null;

  @override
  void initState() {
    super.initState();
    final list = widget.list;
    if (list != null) {
      _name.text = list.name;
      _description.text = list.description;
      _defaultDiscount.text = list.defaultDiscountPercent == 0
          ? ''
          : '${list.defaultDiscountPercent}';
      _isActive = list.isActive;
      _validUntil = list.validUntil;
      _entries = [...list.entries];
      _rows.addAll([for (final _ in _entries) UniqueKey()]);
      _customerIds = {...list.customerIds};
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _defaultDiscount.dispose();
    _goodsFocus.dispose();
    for (final focus in _priceFocus.values) {
      focus.dispose();
    }
    super.dispose();
  }

  FocusNode _focusOf(Key row) =>
      _priceFocus.putIfAbsent(row, () => FocusNode(debugLabel: 'price'));

  Future<void> _addEntry() async {
    final products = context.read<ProductProvider>().analyticsProducts;
    final picked = await showProductPicker(
      context: context,
      products: products,
      title: 'Price a product',
    );
    if (picked == null || !mounted) return;
    _addProduct(picked, PriceListMode.discountPercent);
  }

  void _addProduct(ProductModel picked, PriceListMode mode) => setState(() {
    _rows.add(UniqueKey());
    _entries = [
      ..._entries,
      PriceListEntry(
        productId: picked.id,
        productName: picked.name,
        mode: mode,
        value: 0,
      ),
    ];
  });

  void _change(int i, PriceListEntry entry) => setState(() {
    final next = [..._entries];
    next[i] = entry;
    _entries = next;
  });

  void _remove(int i) => setState(() {
    final next = [..._entries]..removeAt(i);
    _entries = next;
    _priceFocus.remove(_rows.removeAt(i))?.dispose();
  });

  Future<void> _pickValidUntil() async {
    final now = DateTime.now();
    final until = _validUntil;
    final picked = await showDatePicker(
      context: context,
      // The end of an expired list lies before the first day to choose from.
      initialDate: until != null && until.isAfter(now)
          ? until
          : now.add(const Duration(days: 90)),
      firstDate: now,
      lastDate: DateTime(now.year + 10),
      helpText: 'Price list valid until',
    );
    if (picked != null && mounted) setState(() => _validUntil = picked);
  }

  Future<void> _save() async {
    if (!checkForm(_formKey)) return;

    final user = context.read<AuthProvider>().currentUser;
    final provider = context.read<PriceListProvider>();
    final now = DateTime.now();
    final existing = widget.list;

    final list = PriceListModel(
      id: existing?.id ?? '',
      name: _name.text.trim(),
      description: _description.text.trim(),
      defaultDiscountPercent:
          double.tryParse(_defaultDiscount.text.trim()) ?? 0,
      entries: _entries.where((e) => e.productId.isNotEmpty).toList(),
      customerIds: _customerIds.toList(),
      isActive: _isActive,
      validUntil: _validUntil,
      createdBy: existing?.createdBy ?? user?.uid ?? '',
      createdByName: existing?.createdByName ?? user?.name ?? '',
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
    );

    final ok = _isEditing
        ? await provider.update(list)
        : (await provider.add(list)) != null;

    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
      showSuccessSnackBar(
        context,
        _isEditing ? 'Price list updated.' : 'Price list created.',
      );
    } else {
      showErrorSnackBar(context, provider.errorMessage ?? 'Save failed.');
    }
  }

  Future<void> _delete() async {
    final list = widget.list;
    if (list == null) return;
    final confirmed = await showConfirmDialog(
      context,
      title: 'Delete "${list.name}"?',
      message:
          'These customers go back to normal prices. Old invoices keep their '
          'prices.',
    );
    if (!confirmed || !mounted) return;
    final provider = context.read<PriceListProvider>();
    final ok = await provider.remove(list.id);
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
      showSuccessSnackBar(context, 'Price list deleted.');
    } else {
      showErrorSnackBar(context, provider.errorMessage ?? 'Delete failed.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.managePriceLists,
      featureName: 'Price lists',
      child: Builder(builder: _buildContent),
    );
  }

  /// More than these open in the list to tick.
  static const _mostShown = 8;

  /// All customers with a box to tick. They stood in a small box that scrolled
  /// inside the page and ended in the middle of a name.
  Future<void> _chooseCustomers(List<CustomerModel> customers) =>
      showSheet<void>(
        context: context,
        constraints: Responsive.sheetConstraints(context),
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: AppTheme.surface(context),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppTheme.radiusXL),
          ),
        ),
        builder: (_) => _ChooseCustomers(
          customers: customers,
          on: {..._customerIds},
          onTick: (id, on) => setState(
            () => on ? _customerIds.add(id) : _customerIds.remove(id),
          ),
        ),
      );

  Widget _buildContent(BuildContext context) {
    final busy = context.watch<PriceListProvider>().isBusy;
    final customers = context.watch<CustomerProvider>().customers;
    final products = context.watch<ProductProvider>().analyticsProducts;
    final symbol = Money.symbolOf(context);
    final seesCosts =
        context.watch<AuthProvider>().currentUser?.seesCosts ?? false;

    final wide = FormSides.fitsIn(context);
    final chosen = [
      for (final c in customers)
        if (_customerIds.contains(c.id)) c,
    ];
    final name = TextFormField(
      controller: _name,
      decoration: const InputDecoration(
        labelText: 'Name',
        hintText: 'e.g. Shopkeeper rate',
      ),
      validator: (value) =>
          (value ?? '').trim().isEmpty ? 'Name the list' : null,
    );
    final description = TextFormField(
      controller: _description,
      decoration: const InputDecoration(
        labelText: 'Description (optional)',
        alignLabelWithHint: true,
      ),
      maxLines: 2,
    );
    final discount = TextFormField(
      controller: _defaultDiscount,
      decoration: const InputDecoration(
        labelText: 'Discount on all products, in %',
        helperText: 'Not for products with a price of their own below',
      ),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*')),
      ],
    );
    final until = InkWell(
      onTap: _pickValidUntil,
      borderRadius: BorderRadius.circular(AppTheme.radiusMD),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: 'Valid until',
          suffixIcon: _validUntil == null
              ? const Icon(Icons.calendar_today_rounded, size: 18)
              : IconButton(
                  tooltip: 'No end date',
                  onPressed: () => setState(() => _validUntil = null),
                  icon: const Icon(Icons.close_rounded, size: 18),
                ),
        ),
        child: Text(
          _validUntil == null
              ? 'No end date'
              : AppDates.day.format(_validUntil!),
          style: Theme.of(context).textTheme.titleMedium,
        ),
      ),
    );
    final active = SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: const Text('Active'),
      subtitle: const Text('When this is off, everyone pays the normal price'),
      value: _isActive,
      onChanged: (value) => setState(() => _isActive = value),
    );
    final people = FormSection(
      title: 'Customers',
      subtitle: switch (_customerIds.length) {
        0 => 'Nobody is on this list yet',
        1 => '1 customer is on this list',
        final count => '$count customers are on this list',
      },
      icon: Icons.people_rounded,
      index: 2,
      children: [
        if (customers.isEmpty)
          Text(
            'You have no customers yet.',
            style: TextStyle(fontSize: 14, color: AppTheme.textSec(context)),
          )
        else ...[
          for (final customer in chosen.take(_mostShown))
            _OnTheList(
              customer: customer,
              onOff: () => setState(() => _customerIds.remove(customer.id)),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              key: const Key('choose-customers'),
              onPressed: () => _chooseCustomers(customers),
              icon: const Icon(Icons.people_alt_rounded, size: 18),
              label: Text(
                chosen.isEmpty
                    ? 'Choose customers'
                    : chosen.length > _mostShown
                    ? 'See all ${chosen.length}'
                    : 'Add or take off',
              ),
            ),
          ),
        ],
        Text(
          'Put a customer in only one list. If they are in two, the '
          'bigger discount is used.',
          style: TextStyle(
            fontSize: 13,
            height: 1.4,
            color: AppTheme.textSec(context),
          ),
        ),
      ],
    );
    final save = ShimmerButton(
      label: busy ? 'Saving…' : 'Save',
      onPressed: busy ? null : _save,
    );

    return AppScreenScaffold(
      icon: Icons.sell_rounded,
      title: _isEditing ? 'Change a price list' : 'New price list',
      actions: [
        if (_isEditing)
          IconButton(
            onPressed: busy ? null : _delete,
            icon: const Icon(Icons.delete_outline_rounded),
            tooltip: 'Delete',
          ),
      ],
      maxWidth: _widest,
      body: Form(
        key: _formKey,
        child: wide
            ? FormSides(
                maxWidth: _widest,
                sideWidth: 340,
                // One child, so that the name at the top is still asked for when
                // there are many prices under it.
                main: [
                  Column(
                    children: [
                      FormSection(
                        title: 'The list',
                        icon: Icons.sell_rounded,
                        children: [
                          ResponsiveFormRow(children: [name, discount]),
                        ],
                      ),
                      FormSection(
                        title: 'Product prices',
                        subtitle: 'Products with a price of their own',
                        icon: Icons.inventory_2_rounded,
                        index: 1,
                        children: [_buildPriceTable(products, symbol)],
                      ),
                    ],
                  ),
                ],
                side: [
                  save,
                  const SizedBox(height: 16),
                  people,
                  FormSection(
                    title: 'How long',
                    gap: 14,
                    children: [until, active, description],
                  ),
                ],
              )
            : FormColumn(
                button: save,
                children: [
                  FormSection(
                    title: 'The list',
                    icon: Icons.sell_rounded,
                    index: 0,
                    gap: 14,
                    children: [name, description, discount, until, active],
                  ),
                  FormSection(
                    title: 'Product prices',
                    subtitle: 'Products with a price of their own',
                    icon: Icons.inventory_2_rounded,
                    index: 1,
                    gap: 14,
                    children: [
                      for (var i = 0; i < _entries.length; i++) ...[
                        if (i > 0) const Divider(height: 1),
                        _EntryEditor(
                          key: _rows[i],
                          entry: _entries[i],
                          seesCosts: seesCosts,
                          symbol: symbol,
                          product: products
                              .where((p) => p.id == _entries[i].productId)
                              .firstOrNull,
                          onChanged: (entry) => _change(i, entry),
                          onRemove: () => _remove(i),
                        ),
                      ],
                      OutlinedButton.icon(
                        onPressed: _addEntry,
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: Text(
                          _entries.isEmpty
                              ? 'Add a product'
                              : 'Add another product',
                        ),
                      ),
                    ],
                  ),
                  people,
                ],
              ),
      ),
    );
  }

  /// The table of prices has more columns than most forms.
  static const double _widest = PageWidths.list;

  /// A price list to type on a computer: the price of a product, Enter, and the
  /// cursor is on the price of the next. After the last one it waits for the name
  /// of another product.
  Widget _buildPriceTable(List<ProductModel> products, String symbol) {
    final seesCosts =
        context.watch<AuthProvider>().currentUser?.seesCosts ?? false;
    void next(int i) => i + 1 < _rows.length
        ? _focusOf(_rows[i + 1]).requestFocus()
        : _goodsFocus.requestFocus();
    return GoodsTable(
      empty: 'No own prices yet. Type the name of a product below.',
      columns: const [
        GoodsColumn('Product'),
        GoodsColumn('How', width: 168),
        GoodsColumn('Price or %', width: 92, end: true),
        GoodsColumn('From how many', width: 96, end: true),
        GoodsColumn('They pay', width: 92, end: true),
      ],
      count: _entries.length,
      keyOf: (i) => _rows[i],
      onRemove: _remove,
      cells: (context, i) {
        final entry = _entries[i];
        final locked = entry.isLockedFor(seesCosts: seesCosts);
        final product = products
            .where((p) => p.id == entry.productId)
            .firstOrNull;
        final pays = product == null
            ? null
            : entry.priceFor(
                sellingPrice: product.sellingPrice,
                costPrice: product.costPrice,
                quantity: entry.minQuantity > 0 ? entry.minQuantity : 1,
              );
        return [
          GoodsName(
            entry.productName,
            line: product == null
                ? null
                : 'Normal price ${Money.withSymbol(symbol, product.sellingPrice)}',
          ),
          if (locked) ...[
            const TextCell('Set by the owner'),
            const TextCell(''),
            TextCell(entry.minQuantity == 0 ? '' : '${entry.minQuantity}'),
          ] else ...[
            DropdownButtonFormField<PriceListMode>(
              icon: const Icon(Icons.expand_more_rounded),
              initialValue: entry.mode,
              isExpanded: true,
              decoration: const InputDecoration(
                isDense: true,
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 11,
                ),
              ),
              style: TextStyle(fontSize: 14, color: AppTheme.textPri(context)),
              items: [
                for (final mode in PriceListEntry.modesFor(
                  seesCosts: seesCosts,
                ))
                  DropdownMenuItem(
                    value: mode,
                    child: Text(
                      PriceListEntry.modeLabelOf(mode),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (mode) {
                if (mode != null) _change(i, _entries[i].copyWith(mode: mode));
              },
            ),
            DeskNumber(
              initial: entry.value == 0 ? '' : '${entry.value}',
              label: switch (entry.mode) {
                PriceListMode.fixedPrice => 'Price',
                PriceListMode.discountPercent => 'Discount %',
                PriceListMode.marginOverCost => 'Margin %',
              },
              unit: entry.mode == PriceListMode.fixedPrice ? null : '%',
              decimal: true,
              focusNode: _focusOf(_rows[i]),
              onChanged: (value) => _change(
                i,
                _entries[i].copyWith(value: double.tryParse(value) ?? 0),
              ),
              onDone: () => next(i),
            ),
            DeskNumber(
              initial: entry.minQuantity == 0 ? '' : '${entry.minQuantity}',
              label: 'From how many',
              onChanged: (value) => _change(
                i,
                _entries[i].copyWith(minQuantity: int.tryParse(value) ?? 0),
              ),
              onDone: () => next(i),
            ),
          ],
          FigureCell(
            pays == null ? null : Money.withSymbol(symbol, pays),
            color: pays != null && pays > product!.sellingPrice
                ? AppTheme.warning(context)
                : null,
          ),
        ];
      },
      foot: GoodsSearch(
        focusNode: _goodsFocus,
        products: products,
        onPicked: (picked) {
          // Mostly a whole list is written in one way.
          _addProduct(
            picked,
            _entries.lastOrNull?.mode ?? PriceListMode.discountPercent,
          );
          final row = _rows.last;
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => _focusOf(row).requestFocus(),
          );
        },
      ),
    );
  }
}

class _EntryEditor extends StatefulWidget {
  const _EntryEditor({
    super.key,
    required this.entry,
    required this.seesCosts,
    required this.symbol,
    required this.product,
    required this.onChanged,
    required this.onRemove,
  });

  final PriceListEntry entry;
  final bool seesCosts;
  final String symbol;
  final ProductModel? product;
  final ValueChanged<PriceListEntry> onChanged;
  final VoidCallback onRemove;

  @override
  State<_EntryEditor> createState() => _EntryEditorState();
}

class _EntryEditorState extends State<_EntryEditor> {
  late final TextEditingController _value = TextEditingController(
    text: widget.entry.value == 0 ? '' : '${widget.entry.value}',
  );
  late final TextEditingController _minQuantity = TextEditingController(
    text: widget.entry.minQuantity == 0 ? '' : '${widget.entry.minQuantity}',
  );

  @override
  void dispose() {
    _value.dispose();
    _minQuantity.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final product = widget.product;
    // Live preview against the real catalog numbers, so a 30% margin over cost
    // is shown as the price it actually produces.
    final resolved = product == null
        ? null
        : widget.entry.priceFor(
            sellingPrice: product.sellingPrice,
            costPrice: product.costPrice,
            quantity: widget.entry.minQuantity > 0
                ? widget.entry.minQuantity
                : 1,
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            ProductAvatar(
              look: ProductLook.named(widget.entry.productName),
              size: 40,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.entry.productName,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  if (resolved != null && product != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        '${Money.withSymbol(widget.symbol, resolved)} each, '
                        'normal price ${Money.withSymbol(widget.symbol, product.sellingPrice)}',
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.35,
                          color: resolved > product.sellingPrice
                              ? AppTheme.warning(context)
                              : AppTheme.textSec(context),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            IconButton(
              onPressed: widget.onRemove,
              icon: const Icon(Icons.close_rounded, size: 18),
              tooltip: 'Remove',
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (widget.entry.isLockedFor(seesCosts: widget.seesCosts))
          Text(
            'The owner set this price.',
            style: TextStyle(fontSize: 14, color: AppTheme.textSec(context)),
          )
        else ...[
          DropdownButtonFormField<PriceListMode>(
            icon: const Icon(Icons.expand_more_rounded),
            initialValue: widget.entry.mode,
            decoration: const InputDecoration(labelText: 'How', isDense: true),
            items: [
              for (final mode in PriceListEntry.modesFor(
                seesCosts: widget.seesCosts,
              ))
                DropdownMenuItem(
                  value: mode,
                  child: Text(PriceListEntry.modeLabelOf(mode)),
                ),
            ],
            onChanged: (mode) {
              if (mode != null) {
                widget.onChanged(widget.entry.copyWith(mode: mode));
              }
            },
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _value,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*')),
                  ],
                  decoration: InputDecoration(
                    labelText: switch (widget.entry.mode) {
                      PriceListMode.fixedPrice => 'Price (${widget.symbol})',
                      PriceListMode.discountPercent => 'Discount %',
                      PriceListMode.marginOverCost => 'Margin %',
                    },
                    isDense: true,
                  ),
                  onChanged: (value) => widget.onChanged(
                    widget.entry.copyWith(value: double.tryParse(value) ?? 0),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _minQuantity,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'From how many',
                    isDense: true,
                  ),
                  onChanged: (value) => widget.onChanged(
                    widget.entry.copyWith(
                      minQuantity: int.tryParse(value) ?? 0,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Somebody who is on the list, with a cross to take them off.
class _OnTheList extends StatelessWidget {
  const _OnTheList({required this.customer, required this.onOff});

  final CustomerModel customer;
  final VoidCallback onOff;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      LetterBlock(customer.name, size: 40),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              customer.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (customer.phone.isNotEmpty)
              Text(
                customer.phone,
                style: TextStyle(
                  fontSize: 13,
                  color: AppTheme.textSec(context),
                ),
              ),
          ],
        ),
      ),
      IconButton(
        tooltip: 'Take ${customer.name} off the list',
        onPressed: onOff,
        icon: Icon(
          Icons.close_rounded,
          size: 20,
          color: AppTheme.iconMute(context),
        ),
      ),
    ],
  );
}

class _ChooseCustomers extends StatefulWidget {
  const _ChooseCustomers({
    required this.customers,
    required this.on,
    required this.onTick,
  });

  final List<CustomerModel> customers;

  /// Who was on the list when this opened. They stand first.
  final Set<String> on;
  final void Function(String id, bool on) onTick;

  @override
  State<_ChooseCustomers> createState() => _ChooseCustomersState();
}

class _ChooseCustomersState extends State<_ChooseCustomers> {
  late final _on = {...widget.on};
  late final _all = [
    for (final first in const [true, false])
      for (final c in widget.customers)
        if (widget.on.contains(c.id) == first) c,
  ];
  String _words = '';

  @override
  Widget build(BuildContext context) {
    final shown = [
      for (final c in _all)
        if (_words.isEmpty || deskFinds(_words, [c.name, c.phone])) c,
    ];
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .85,
        ),
        child: SafeArea(
          top: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SheetHead(
                'Who gets these prices?',
                below: switch (_on.length) {
                  0 => 'Nobody yet',
                  1 => '1 customer',
                  final n => '$n customers',
                },
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 6),
                child: TextField(
                  autofocus: SheetInMiddle.isHere(context),
                  textInputAction: TextInputAction.search,
                  decoration: const InputDecoration(
                    hintText: 'Find a name',
                    prefixIcon: Icon(Icons.search_rounded, size: 20),
                    isDense: true,
                  ),
                  onChanged: (words) => setState(() => _words = words.trim()),
                ),
              ),
              Expanded(
                child: shown.isEmpty
                    ? Center(
                        child: Text(
                          'Nobody is called "$_words"',
                          style: TextStyle(color: AppTheme.textSec(context)),
                        ),
                      )
                    : ListView.builder(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        itemCount: shown.length,
                        itemBuilder: (context, i) {
                          final customer = shown[i];
                          return CheckboxListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 20,
                            ),
                            value: _on.contains(customer.id),
                            secondary: LetterBlock(customer.name, size: 40),
                            title: Text(customer.name),
                            subtitle: customer.phone.isEmpty
                                ? null
                                : Text(customer.phone),
                            onChanged: (on) {
                              setState(
                                () => on ?? false
                                    ? _on.add(customer.id)
                                    : _on.remove(customer.id),
                              );
                              widget.onTick(customer.id, on ?? false);
                            },
                          );
                        },
                      ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: ShimmerButton(
                  label: 'Done',
                  onPressed: () => Navigator.pop(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
