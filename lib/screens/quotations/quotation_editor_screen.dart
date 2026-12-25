import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../models/customer_model.dart';
import '../../models/product_model.dart';
import '../../models/quotation_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/customer_provider.dart';
import '../../providers/price_list_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/quotation_provider.dart';
import '../../utils/bill_sums.dart';
import '../../utils/currency.dart';
import '../../utils/dialogs.dart';
import '../../utils/responsive.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/custom_text_field.dart';
import '../../widgets/form_section.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/goods_table.dart';
import '../../widgets/pack_quantity_field.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/product_picker.dart';
import '../../widgets/records.dart' show FigureCell;
import '../../widgets/searchable_picker.dart';
import '../orders/widgets/order_kit.dart';

/// Writes or edits a quotation.
class QuotationEditorScreen extends StatefulWidget {
  const QuotationEditorScreen({super.key, this.quotation});

  final QuotationModel? quotation;

  @override
  State<QuotationEditorScreen> createState() => _QuotationEditorScreenState();
}

class _QuotationEditorScreenState extends State<QuotationEditorScreen> {
  final _formKey = GlobalKey<FormState>();
  final _quoteNumber = TextEditingController();
  final _notes = TextEditingController();
  final _terms = TextEditingController();

  String _customerId = '';
  String _customerName = '';
  String _customerPhone = '';
  DateTime? _validUntil;
  List<QuotationLine> _lines = [];
  final _cursor = OrderCursor();

  bool get _isEditing => widget.quotation != null;

  @override
  void initState() {
    super.initState();
    final quotation = widget.quotation;
    if (quotation != null) {
      _quoteNumber.text = quotation.quoteNumber;
      _notes.text = quotation.notes;
      _terms.text = quotation.termsText;
      _customerId = quotation.customerId;
      _customerName = quotation.customerName;
      _customerPhone = quotation.customerPhone;
      _validUntil = quotation.validUntil;
      _lines = [...quotation.lines];
    } else {
      // Two weeks is the default nobody has to think about, and it is the
      // reason a quote can lapse at all: a quote with no date is a price
      // promised forever.
      _validUntil = _endOf(DateTime.now().add(const Duration(days: 14)));
      _terms.text = context
          .read<BillingSettingsProvider>()
          .settings
          .invoiceFooter;
    }
  }

  @override
  void dispose() {
    _quoteNumber.dispose();
    _notes.dispose();
    _terms.dispose();
    _cursor.dispose();
    super.dispose();
  }

  static List<PickerItem> _choices(List<CustomerModel> customers) => [
    for (final c in customers)
      PickerItem(
        value: c.id,
        label: c.name,
        subtitle: c.phone.isEmpty ? c.company : c.phone,
        leading: LetterBlock(c.name, size: 36),
      ),
  ];

  Future<void> _pickCustomer() async {
    final selected = await showSearchablePicker(
      context: context,
      title: 'Choose a customer',
      selectedValue: _customerId.isEmpty ? null : _customerId,
      items: _choices(context.read<CustomerProvider>().customers),
    );
    if (selected == null || !mounted) return;
    _setCustomer(selected);
  }

  void _setCustomer(String selected) {
    final customers = context.read<CustomerProvider>().customers;
    final customer = customers.firstWhere(
      (c) => c.id == selected,
      orElse: () => CustomerModel(
        id: selected,
        name: '',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ),
    );
    setState(() {
      _customerId = customer.id;
      _customerName = customer.name;
      _customerPhone = customer.phone;
      _repriceLines();
    });
    _cursor.toGoods();
  }

  /// Re-applies the customer's price list to every line.
  ///
  /// Choosing the customer after the lines are keyed in is the normal order of
  /// events, so the quote is repriced rather than left on whatever the first
  /// pick happened to use — the same rule Fast POS follows at the counter.
  void _repriceLines() {
    final products = context.read<ProductProvider>().analyticsProducts;
    final pricing = context.read<PriceListProvider>();
    _lines = [
      for (final line in _lines)
        () {
          final idx = products.indexWhere((p) => p.id == line.productId);
          if (idx == -1) return line;
          final priced = pricing.priceFor(
            product: products[idx],
            customerId: _customerId,
            quantity: line.quantity,
          );
          return line.copyWith(unitPrice: priced.unitPrice);
        }(),
    ];
  }

  Future<void> _addLine() async {
    final products = context.read<ProductProvider>().analyticsProducts;
    final picked = await showProductPicker(
      context: context,
      products: products,
      title: 'Add a product to quote',
    );
    if (picked == null || !mounted) return;
    if (_lines.any((l) => l.productId == picked.id)) {
      showInfoSnackBar(context, '${picked.name} is already on this quote.');
      return;
    }
    _add(picked);
  }

  void _add(ProductModel picked) {
    final bs = context.read<BillingSettingsProvider>().settings;
    final priced = context.read<PriceListProvider>().priceFor(
      product: picked,
      customerId: _customerId,
      quantity: 1,
    );
    setState(() {
      _lines = [
        ..._lines,
        QuotationLine(
          productId: picked.id,
          productName: picked.name,
          unit: picked.baseUnit,
          quantity: 1,
          unitPrice: priced.unitPrice,
          taxRate: gstRateOf(picked, bs),
        ),
      ];
    });
  }

  void _setLine(int at, QuotationLine line) =>
      setState(() => _lines = [..._lines]..[at] = line);

  void _takeLine(int at) => setState(() => _lines = [..._lines]..removeAt(at));

  /// Found by typing on a computer: a new line with one of it, or one more where
  /// it is on the quote already. Then the cursor stands in how many.
  void _put(ProductModel product) {
    var at = _lines.indexWhere((l) => l.productId == product.id);
    if (at == -1) {
      _add(product);
      at = _lines.length - 1;
    } else {
      _setLine(at, _lines[at].copyWith(quantity: _lines[at].quantity + 1));
    }
    _cursor.toMany(at);
  }

  Future<void> _pickValidUntil() async {
    final now = DateTime.now();
    final picked = await pickOrderDay(
      context,
      at: _validUntil ?? now.add(const Duration(days: 14)),
      first: now.subtract(const Duration(days: 1)),
      last: DateTime(now.year + 2),
    );
    if (picked != null && mounted) setState(() => _validUntil = _endOf(picked));
  }

  /// An offer still stands on its last day, so it ends when that day does. From
  /// the calendar comes midnight, and by the morning it had "ended".
  static DateTime _endOf(DateTime day) =>
      DateTime(day.year, day.month, day.day, 23, 59, 59);

  /// The quotation as it stands on the page, with [lines] on it.
  QuotationModel _written(List<QuotationLine> lines) {
    final user = context.read<AuthProvider>().currentUser;
    final bs = context.read<BillingSettingsProvider>().settings;
    final now = DateTime.now();
    final existing = widget.quotation;
    // Once the customer has seen it, it adds up as it did then.
    final seen = existing != null && existing.status != QuotationStatus.draft
        ? existing
        : null;
    return QuotationModel(
      id: existing?.id ?? '',
      quoteNumber: _quoteNumber.text.trim(),
      customerId: _customerId,
      customerName: _customerName,
      customerPhone: _customerPhone,
      status: existing?.status ?? QuotationStatus.draft,
      lines: lines,
      notes: _notes.text.trim(),
      termsText: _terms.text.trim(),
      validUntil: _validUntil,
      sentAt: existing?.sentAt,
      decidedAt: existing?.decidedAt,
      decisionNote: existing?.decisionNote ?? '',
      convertedSalesOrderId: existing?.convertedSalesOrderId ?? '',
      convertedInvoiceId: existing?.convertedInvoiceId ?? '',
      taxEnabled: seen?.taxEnabled ?? bs.enableTax,
      taxInclusive: seen?.taxInclusive ?? bs.taxInclusive,
      roundsOff: seen?.roundsOff ?? bs.enableRoundOff,
      createdBy: existing?.createdBy ?? user?.uid ?? '',
      createdByName: existing?.createdByName ?? user?.name ?? '',
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
    );
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (_customerId.isEmpty) {
      showErrorSnackBar(context, 'Choose the customer this quote is for.');
      return;
    }
    final lines = _lines.where((l) => l.quantity > 0).toList();
    if (lines.isEmpty) {
      showErrorSnackBar(context, 'Add at least one line to quote.');
      return;
    }

    final provider = context.read<QuotationProvider>();
    final quotation = _written(lines);

    final ok = _isEditing
        ? await provider.updateQuotation(quotation)
        : (await provider.addQuotation(quotation)) != null;

    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
      showSuccessSnackBar(
        context,
        _isEditing ? 'Quotation updated.' : 'Quotation saved as a draft.',
      );
    } else {
      showErrorSnackBar(context, provider.errorMessage ?? 'Save failed.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.manageQuotations,
      featureName: 'Quotations',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final busy = context.watch<QuotationProvider>().isBusy;
    final symbol = Money.symbolOf(context);

    final quote = _written(_lines);
    final QuotationModel(
      :subtotal,
      totalDiscount: discount,
      totalTax: tax,
      grandTotal: total,
    ) = quote;
    final inside = quote.taxInclusive;
    final side = Responsive.horizontalPadding(context);

    final date = OrderDateField(
      label: _validUntil == null ? 'Valid until (optional)' : 'Valid until',
      date: _validUntil,
      onTap: _pickValidUntil,
      onClear: () => setState(() => _validUntil = null),
    );
    final sums = GlassPanel(
      useContentVariant: true,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      child: Column(
        children: [
          if (discount > 0 || (tax > 0 && !inside))
            OrderSum(
              tax > 0 && !inside ? 'Before tax' : 'Goods',
              Money.withSymbol(symbol, subtotal),
            ),
          if (discount > 0)
            OrderSum('Discount', '-${Money.withSymbol(symbol, discount)}'),
          if (tax > 0)
            OrderSum(
              inside ? 'Tax in the price' : 'Tax',
              Money.withSymbol(symbol, tax),
            ),
          if (quote.sums.roundOff.abs() >= 0.005)
            OrderSum(
              'Round off',
              Money.withSymbol(symbol, quote.sums.roundOff),
            ),
          if (discount > 0 || tax > 0) const Divider(height: 17),
          OrderSum('Total', Money.withSymbol(symbol, total), strong: true),
        ],
      ),
    );
    final save = ShimmerButton(
      onPressed: busy ? null : _save,
      icon: Icons.save_rounded,
      label: busy
          ? 'Saving…'
          : _isEditing
          ? 'Save changes'
          : 'Save draft',
    );
    const about = OrderSmallPrint(
      'A quotation does not touch your stock. It becomes an order only '
      'when the customer says yes and you make it one.',
    );

    return AppScreenScaffold(
      icon: Icons.request_quote_rounded,
      title: _isEditing ? 'Edit quotation' : 'New quotation',
      maxWidth: FormSides.widest,
      body: Form(
        key: _formKey,
        child: FormSides(
          sideWidth: orderSideWidth(context),
          main: orderApart([
            OrderPanel(
              children: [
                OrderFieldRow(
                  flex: const [5, 3],
                  children: [
                    OrderFindField(
                      label: 'Customer',
                      icon: Icons.person_rounded,
                      hint: 'Type a name or a phone number',
                      items: _choices(
                        context.watch<CustomerProvider>().customers,
                      ),
                      selected: _customerId,
                      name: _customerName,
                      detail: _customerPhone,
                      autofocus: !_isEditing,
                      onPicked: _setCustomer,
                    ),
                    date,
                  ],
                ),
              ],
            ),
            OrderPanel(title: 'Items', children: [_buildTable(symbol, quote)]),
          ]),
          side: orderApart([
            sums,
            save,
            about,
            OrderPanel(
              title: 'Notes and terms',
              children: [
                TextField(
                  controller: _quoteNumber,
                  decoration: const InputDecoration(
                    labelText: 'Quote number (optional)',
                    hintText: 'Your own reference',
                  ),
                ),
                TextField(
                  controller: _notes,
                  decoration: const InputDecoration(
                    labelText: 'Notes',
                    alignLabelWithHint: true,
                  ),
                  maxLines: 3,
                ),
                TextField(
                  controller: _terms,
                  decoration: const InputDecoration(
                    labelText: 'Terms shown on the quote',
                    alignLabelWithHint: true,
                  ),
                  maxLines: 3,
                ),
              ],
            ),
          ]),
          padding: EdgeInsets.fromLTRB(side, 8, side, 32),
          narrow: [
            FormSection(
              title: 'Who is it for?',
              icon: Icons.person_rounded,
              index: 0,
              children: [
                OrderPickField(
                  label: 'Customer',
                  icon: Icons.person_rounded,
                  name: _customerName,
                  detail: _customerPhone,
                  hint: 'Choose a customer',
                  onTap: _pickCustomer,
                ),
                date,
                CustomTextField(
                  controller: _quoteNumber,
                  label: 'Quote number (optional)',
                  hint: 'Your own reference',
                ),
              ],
            ),
            FormSection(
              title: 'Items',
              icon: Icons.inventory_2_rounded,
              index: 1,
              children: [
                for (var i = 0; i < _lines.length; i++) ...[
                  if (i > 0) const Divider(height: 9),
                  _QuotationLineEditor(
                    key: ValueKey(_lines[i].productId),
                    line: _lines[i],
                    amount: quote.amountOf(_lines[i]),
                    symbol: symbol,
                    onChanged: (line) => _setLine(i, line),
                    onRemove: () => _takeLine(i),
                  ),
                ],
                OutlinedButton.icon(
                  onPressed: _addLine,
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: Text(
                    _lines.isEmpty ? 'Add a product' : 'Add another product',
                  ),
                ),
              ],
            ),
            sums,
            const SizedBox(height: 16),
            FormSection(
              title: 'Notes and terms',
              icon: Icons.notes_rounded,
              index: 2,
              children: [
                CustomTextField(
                  controller: _notes,
                  label: 'Notes',
                  maxLines: 3,
                ),
                CustomTextField(
                  controller: _terms,
                  label: 'Terms shown on the quote',
                  maxLines: 3,
                ),
              ],
            ),
            const SizedBox(height: 4),
            save,
            const SizedBox(height: 12),
            about,
          ],
        ),
      ),
    );
  }

  /// The goods as a table: a product by its name or its code, how many, Enter,
  /// and the next one.
  Widget _buildTable(String symbol, QuotationModel quote) {
    final products = context.watch<ProductProvider>().analyticsProducts;
    final byId = {for (final p in products) p.id: p};
    final packed = _lines.any((l) => byId[l.productId]?.hasPackUnit ?? false);
    final taxed = _lines.any((l) => l.taxRate > 0);
    return OrderTable(
      columns: [
        const OrderColumn.name(),
        OrderCountFields.column(packed: packed),
        const OrderColumn('Price of 1', width: 96),
        const OrderColumn('Disc %', width: 64),
        if (taxed) const OrderColumn('Tax', width: 44, from: 640),
        const OrderColumn('Amount', width: 104, from: 600),
      ],
      count: _lines.length,
      keyOf: (i) => ValueKey('${_lines[i].productId}-$i'),
      onRemove: _takeLine,
      cells: (context, i) {
        final line = _lines[i];
        final product = byId[line.productId];
        return [
          GoodsName(
            line.productName,
            line: product == null
                ? null
                : '${product.formatQuantity(product.quantity)} in stock',
          ),
          OrderCountCell(
            quantity: line.quantity,
            product: product,
            unit: line.unit,
            besidePacks: packed,
            focusNode: _cursor.many(i),
            onChanged: (many) => _setLine(i, line.copyWith(quantity: many)),
            onDone: _cursor.toGoods,
          ),
          OrderNumberCell(
            label: 'Price of 1 ${line.unit}'.trim(),
            value: line.unitPrice,
            onChanged: (price) => _setLine(i, line.copyWith(unitPrice: price)),
            onDone: _cursor.toGoods,
          ),
          OrderNumberCell(
            label: 'Discount %',
            value: line.discountPercent,
            onChanged: (less) =>
                _setLine(i, line.copyWith(discountPercent: less)),
            onDone: _cursor.toGoods,
          ),
          if (taxed)
            FigureCell(
              line.taxRate > 0 ? '${plainNumber(line.taxRate)}%' : null,
              strong: false,
            ),
          FigureCell(Money.withSymbol(symbol, quote.amountOf(line))),
        ];
      },
      foot: GoodsSearch(
        focusNode: _cursor.goods,
        products: products,
        onPicked: _put,
      ),
    );
  }
}

class _QuotationLineEditor extends StatefulWidget {
  const _QuotationLineEditor({
    super.key,
    required this.line,
    required this.amount,
    required this.symbol,
    required this.onChanged,
    required this.onRemove,
  });

  final QuotationLine line;
  final double amount;
  final String symbol;
  final ValueChanged<QuotationLine> onChanged;
  final VoidCallback onRemove;

  @override
  State<_QuotationLineEditor> createState() => _QuotationLineEditorState();
}

class _QuotationLineEditorState extends State<_QuotationLineEditor> {
  late final TextEditingController _quantity = TextEditingController(
    text: '${widget.line.quantity}',
  );
  late final TextEditingController _price = TextEditingController(
    text: widget.line.unitPrice == 0
        ? ''
        : widget.line.unitPrice.toStringAsFixed(2),
  );
  late final TextEditingController _discount = TextEditingController(
    text: widget.line.discountPercent == 0
        ? ''
        : plainNumber(widget.line.discountPercent),
  );

  @override
  void didUpdateWidget(_QuotationLineEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A reprice from choosing the customer has to reach the field, but typing
    // must not fight the controller. What stands there is compared as a number:
    // "2" is 2.00 already, and becoming "2.00" while it is typed made "25" hard
    // to write.
    final price = widget.line.unitPrice;
    if (price != oldWidget.line.unitPrice &&
        price != (double.tryParse(_price.text) ?? 0)) {
      _price.text = price.toStringAsFixed(2);
    }
  }

  @override
  void dispose() {
    _quantity.dispose();
    _price.dispose();
    _discount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Quoted by the box when the product comes in boxes; the line still holds
    // pieces, which is what the price is per.
    final product = context
        .watch<ProductProvider>()
        .analyticsProducts
        .where((p) => p.id == widget.line.productId)
        .firstOrNull;
    final packed = product != null && product.hasPackUnit;
    final quantity = packed
        ? null
        : TextField(
            controller: _quantity,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: slimField('How many'),
            onChanged: (value) => widget.onChanged(
              widget.line.copyWith(quantity: int.tryParse(value) ?? 0),
            ),
          );
    // Three fields in a row are cut on most phones, their names too.
    final alone = orderTight(context, under: 400);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        OrderLine(
          name: widget.line.productName,
          amount: Money.withSymbol(widget.symbol, widget.amount),
          trailing: IconButton(
            onPressed: widget.onRemove,
            icon: const Icon(Icons.close_rounded, size: 18),
            tooltip: 'Remove',
          ),
        ),
        if (packed)
          PackQuantityField(
            controller: _quantity,
            unitsPerPack: product.unitsPerPack,
            packUnit: product.packUnit,
            baseUnit: product.baseUnit,
            label: 'How many',
            dense: true,
            onChanged: (total) =>
                widget.onChanged(widget.line.copyWith(quantity: total)),
          ),
        if (quantity != null && alone) quantity,
        OrderFieldRow(
          flex: [if (quantity != null && !alone) 3, 4, 3],
          children: [
            if (quantity != null && !alone) quantity,
            TextField(
              controller: _price,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: slimField(
                'Price of 1 ${widget.line.unit}'.trim(),
                before: widget.symbol,
              ),
              onChanged: (value) => widget.onChanged(
                widget.line.copyWith(unitPrice: double.tryParse(value) ?? 0),
              ),
            ),
            TextField(
              controller: _discount,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: slimField('Discount %'),
              onChanged: (value) => widget.onChanged(
                widget.line.copyWith(
                  discountPercent: double.tryParse(value) ?? 0,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
