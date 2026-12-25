import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../models/customer_model.dart';
import '../../models/invoice_model.dart';
import '../../models/product_model.dart';
import '../../models/recurring_invoice_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/customer_provider.dart';
import '../../providers/price_list_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/recurring_invoice_provider.dart';
import '../../utils/bill_sums.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/dialogs.dart';
import '../../utils/product_look.dart';
import '../../utils/responsive.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/entity_picker_field.dart';
import '../../widgets/form_section.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/goods_table.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/product_picker.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/records.dart' show FigureCell;
import '../../widgets/searchable_picker.dart';
import 'widgets/desk_tools.dart';
import 'widgets/schedule_shop.dart';

/// Creates or edits a recurring billing schedule.
class RecurringInvoiceEditorScreen extends StatefulWidget {
  const RecurringInvoiceEditorScreen({super.key, this.schedule});

  final RecurringInvoiceModel? schedule;

  @override
  State<RecurringInvoiceEditorScreen> createState() =>
      _RecurringInvoiceEditorScreenState();
}

class _RecurringInvoiceEditorScreenState
    extends State<RecurringInvoiceEditorScreen> {
  final _formKey = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _notes = TextEditingController();
  final _paymentTerms = TextEditingController(text: '15');

  String _customerId = '';
  String _customerName = '';
  String _customerPhone = '';
  String _customerAddress = '';
  RecurrenceCadence _cadence = RecurrenceCadence.monthly;
  RecurringInvoiceStatus _status = RecurringInvoiceStatus.active;
  InvoiceStatus _issueStatus = InvoiceStatus.draft;
  DateTime _startDate = DateTime.now();
  DateTime? _endDate;
  DateTime? _nextRunAt;
  List<InvoiceItem> _items = [];

  /// One for each of [_items], and it stays with it: a row keeps what was typed
  /// into it when the one above is taken away. The product alone will not do,
  /// it can be here twice.
  final List<Key> _rows = [];

  /// On a computer, for the box with how many of each row.
  final Map<Key, FocusNode> _countFocus = {};
  final _goodsFocus = FocusNode(debugLabel: 'goods search');

  bool get _isEditing => widget.schedule != null;

  @override
  void initState() {
    super.initState();
    final schedule = widget.schedule;
    if (schedule != null) {
      _title.text = schedule.title;
      _notes.text = schedule.notes;
      _paymentTerms.text = '${schedule.paymentTermDays}';
      _customerId = schedule.customerId;
      _customerName = schedule.customerName;
      _customerPhone = schedule.customerPhone;
      _customerAddress = schedule.customerAddress;
      _cadence = schedule.cadence;
      _status = schedule.status;
      _issueStatus = schedule.issueStatus;
      _startDate = schedule.startDate;
      _endDate = schedule.endDate;
      _nextRunAt = schedule.nextRunAt;
      _items = [...schedule.items];
      _rows.addAll([for (final _ in _items) UniqueKey()]);
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _notes.dispose();
    _paymentTerms.dispose();
    _goodsFocus.dispose();
    for (final focus in _countFocus.values) {
      focus.dispose();
    }
    super.dispose();
  }

  FocusNode _focusOf(Key row) =>
      _countFocus.putIfAbsent(row, () => FocusNode(debugLabel: 'how many'));

  Future<void> _pickCustomer() async {
    final customers = context.read<CustomerProvider>().customers;
    final selected = await showSearchablePicker(
      context: context,
      title: 'Bill to',
      selectedValue: _customerId.isEmpty ? null : _customerId,
      items: [
        for (final CustomerModel customer in customers)
          PickerItem(
            value: customer.id,
            label: customer.name,
            subtitle: customer.phone,
            leading: LetterBlock(customer.name, size: 36),
          ),
      ],
    );
    if (selected == null || !mounted) return;
    final customer = customers.where((c) => c.id == selected).firstOrNull;
    if (customer == null) return;
    setState(() {
      _items = [for (final item in _items) _pricedFor(customer.id, item)];
      _customerId = customer.id;
      _customerName = customer.name;
      _customerPhone = customer.phone;
      _customerAddress = customer.address;
    });
  }

  double _priceOf(ProductModel product, String customerId, int many) => context
      .read<PriceListProvider>()
      .priceFor(product: product, customerId: customerId, quantity: many)
      .unitPrice;

  /// [item] at the price [customerId] pays, unless somebody typed another one.
  InvoiceItem _pricedFor(String customerId, InvoiceItem item) {
    final product = context
        .read<ProductProvider>()
        .analyticsProducts
        .where((p) => p.id == item.productId)
        .firstOrNull;
    if (product == null) return item;
    final usual = _priceOf(product, _customerId, item.quantity);
    if ((item.unitPrice - usual).abs() > 0.004) return item;
    return item.copyWith(
      unitPrice: _priceOf(product, customerId, item.quantity),
    );
  }

  Future<void> _addItem() async {
    final products = context.read<ProductProvider>().analyticsProducts;
    final picked = await showProductPicker(
      context: context,
      products: products,
      title: 'Add a product',
    );
    if (picked == null || !mounted) return;
    _addProduct(picked);
  }

  void _addProduct(ProductModel picked) {
    final bs = context.read<BillingSettingsProvider>().settings;
    setState(() {
      _rows.add(UniqueKey());
      _items = [
        ..._items,
        InvoiceItem(
          productId: picked.id,
          productName: picked.name,
          quantity: 1,
          unit: picked.baseUnit,
          unitPrice: _priceOf(picked, _customerId, 1),
          taxRate: gstRateOf(picked, bs),
          hsnCode: picked.hsnCode,
        ),
      ];
    });
  }

  void _change(int i, InvoiceItem item) => setState(() {
    final next = [..._items];
    next[i] = item;
    _items = next;
  });

  void _remove(int i) => setState(() {
    final next = [..._items]..removeAt(i);
    _items = next;
    _countFocus.remove(_rows.removeAt(i))?.dispose();
  });

  Future<void> _pickDate({required bool start}) async {
    final now = DateTime.now();
    final initial = start ? _startDate : (_endDate ?? _startDate);
    final earliest = DateTime(now.year - 1);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      // A schedule can be older than that, and then its own date is the first.
      firstDate: initial.isBefore(earliest) ? initial : earliest,
      lastDate: DateTime(now.year + 10),
      helpText: start ? 'First bill date' : 'Stop after',
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (start) {
        _startDate = picked;
        // A schedule that has never run bills first on its start date. One
        // that has already issued invoices keeps its place in the cycle.
        if (widget.schedule == null || widget.schedule!.generatedCount == 0) {
          _nextRunAt = picked;
        }
      } else {
        _endDate = picked;
      }
    });
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (_customerId.isEmpty) {
      showErrorSnackBar(context, 'Choose who this bills.');
      return;
    }
    final items = _items.where((i) => i.quantity > 0).toList();
    if (items.isEmpty) {
      showErrorSnackBar(context, 'Add at least one product to bill.');
      return;
    }

    final user = context.read<AuthProvider>().currentUser;
    final provider = context.read<RecurringInvoiceProvider>();
    final now = DateTime.now();
    final existing = widget.schedule;

    final schedule = RecurringInvoiceModel(
      id: existing?.id ?? '',
      title: _title.text.trim(),
      customerId: _customerId,
      customerName: _customerName,
      customerPhone: _customerPhone,
      customerAddress: _customerAddress,
      items: items,
      taxLabel: context.read<BillingSettingsProvider>().settings.taxLabel,
      notes: _notes.text.trim(),
      paymentTermDays: int.tryParse(_paymentTerms.text.trim()) ?? 15,
      issueStatus: _issueStatus,
      cadence: _cadence,
      status: _status,
      startDate: _startDate,
      endDate: _endDate,
      nextRunAt: _nextRunAt ?? _startDate,
      lastRunAt: existing?.lastRunAt,
      generatedCount: existing?.generatedCount ?? 0,
      generatedInvoiceIds: existing?.generatedInvoiceIds ?? const [],
      createdBy: existing?.createdBy ?? user?.uid ?? '',
      createdByName: existing?.createdByName ?? user?.name ?? '',
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
    );

    final ok = _isEditing
        ? await provider.update(schedule)
        : (await provider.add(schedule)) != null;

    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
      showSuccessSnackBar(
        context,
        _isEditing ? 'Schedule updated.' : 'Schedule created.',
      );
    } else {
      showErrorSnackBar(context, provider.errorMessage ?? 'Save failed.');
    }
  }

  Future<void> _delete() async {
    final schedule = widget.schedule;
    if (schedule == null) return;
    final confirmed = await showConfirmDialog(
      context,
      title: 'Delete this schedule?',
      message:
          'Bills already made stay as they are. Only the repeat is deleted.',
    );
    if (!confirmed || !mounted) return;
    final provider = context.read<RecurringInvoiceProvider>();
    final ok = await provider.remove(schedule.id);
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
      showSuccessSnackBar(context, 'Schedule deleted.');
    } else {
      showErrorSnackBar(context, provider.errorMessage ?? 'Delete failed.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.manageRecurringInvoices,
      featureName: 'Bills that repeat',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final busy = context.watch<RecurringInvoiceProvider>().isBusy;
    final symbol = Money.symbolOf(context);
    final preview = RecurringInvoiceProvider.totalOf(
      RecurringInvoiceModel(
        id: '',
        customerId: _customerId,
        items: _items,
        startDate: _startDate,
        nextRunAt: _nextRunAt ?? _startDate,
        createdAt: _startDate,
        updatedAt: _startDate,
      ),
      scheduleShopOf(context),
    );

    final title = TextFormField(
      controller: _title,
      decoration: const InputDecoration(
        labelText: 'Schedule name',
        hintText: 'e.g. Acme, monthly fee',
      ),
      validator: (value) =>
          (value ?? '').trim().isEmpty ? 'Name the schedule' : null,
    );
    final customer = EntityPickerField(
      label: 'Bill to',
      icon: Icons.person_rounded,
      value: _customerName.isEmpty ? null : _customerName,
      placeholder: 'Choose a customer',
      detail: _customerPhone.isEmpty ? null : _customerPhone,
      leading: LetterBlock(_customerName, size: 36),
      onTap: _pickCustomer,
    );
    final notes = TextFormField(
      controller: _notes,
      decoration: const InputDecoration(
        labelText: 'Notes on each bill',
        alignLabelWithHint: true,
      ),
      maxLines: 3,
    );
    final often = FormSection(
      title: 'How often',
      icon: Icons.autorenew_rounded,
      index: 2,
      gap: 14,
      children: [
        DropdownButtonFormField<RecurrenceCadence>(
          initialValue: _cadence,
          decoration: const InputDecoration(labelText: 'Repeats'),
          items: [
            for (final cadence in RecurrenceCadence.values)
              DropdownMenuItem(
                value: cadence,
                child: Text(RecurringInvoiceModel.cadenceLabelOf(cadence)),
              ),
          ],
          onChanged: (value) {
            if (value != null) setState(() => _cadence = value);
          },
        ),
        ResponsiveFormRow(
          stackedSpacing: 14,
          children: [
            _DateField(
              label: 'First bill',
              value: AppDates.day.format(_startDate),
              onTap: () => _pickDate(start: true),
            ),
            _DateField(
              label: 'Stop after',
              value: _endDate == null
                  ? 'No end date'
                  : AppDates.day.format(_endDate!),
              onTap: () => _pickDate(start: false),
              onClear: _endDate == null
                  ? null
                  : () => setState(() => _endDate = null),
            ),
          ],
        ),
        if (_nextRunAt != null && _isEditing)
          Text(
            'Next bill on ${AppDates.day.format(_nextRunAt!)}',
            style: TextStyle(fontSize: 13, color: AppTheme.textSec(context)),
          ),
        TextFormField(
          controller: _paymentTerms,
          decoration: const InputDecoration(labelText: 'Days to pay each bill'),
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        ),
        DropdownButtonFormField<InvoiceStatus>(
          initialValue: _issueStatus,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'A new bill is'),
          items: const [
            DropdownMenuItem(
              value: InvoiceStatus.draft,
              child: Text('Draft, to check first'),
            ),
            DropdownMenuItem(
              value: InvoiceStatus.sent,
              child: Text('Sent, it counts right away'),
            ),
          ],
          onChanged: (value) {
            if (value != null) setState(() => _issueStatus = value);
          },
        ),
        DropdownButtonFormField<RecurringInvoiceStatus>(
          initialValue: _status,
          decoration: const InputDecoration(labelText: 'Status'),
          items: [
            for (final status in RecurringInvoiceStatus.values)
              DropdownMenuItem(
                value: status,
                child: Text(switch (status) {
                  RecurringInvoiceStatus.active => 'Active',
                  RecurringInvoiceStatus.paused => 'Paused',
                  RecurringInvoiceStatus.ended => 'Ended',
                }),
              ),
          ],
          onChanged: (value) {
            if (value != null) setState(() => _status = value);
          },
        ),
      ],
    );
    final save = [
      ShimmerButton(
        label: busy
            ? 'Saving…'
            : _isEditing
            ? 'Save changes'
            : 'Create schedule',
        onPressed: busy ? null : _save,
      ),
      const SizedBox(height: 10),
      Text(
        'Press Make to make the bills. The app does not make them by '
        'itself when it is closed.',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 12.5,
          height: 1.4,
          color: AppTheme.textSec(context),
        ),
      ),
    ];

    return AppScreenScaffold(
      icon: Icons.event_repeat_rounded,
      title: _isEditing ? 'Edit Schedule' : 'New Schedule',
      // On a computer it stands beside the goods.
      subtitle: preview > 0 && !FormSides.fitsIn(context)
          ? '${Money.withSymbol(symbol, preview)} each time'
          : null,
      actions: [
        if (_isEditing)
          IconButton(
            onPressed: busy ? null : _delete,
            icon: const Icon(Icons.delete_outline_rounded),
            tooltip: 'Delete',
          ),
      ],
      maxWidth: FormSides.widest,
      body: Form(
        key: _formKey,
        child: FormSides.fitsIn(context)
            ? FormSides(
                // One child, so that the name at the top is still asked for when
                // there are many goods under it.
                main: [
                  Column(
                    children: [
                      FormSection(
                        title: 'Who to bill',
                        icon: Icons.person_rounded,
                        gap: 14,
                        children: [customer, title],
                      ),
                      FormSection(
                        title: 'What to bill',
                        icon: Icons.receipt_long_rounded,
                        index: 1,
                        gap: 16,
                        children: [_buildGoodsTable(symbol), notes],
                      ),
                    ],
                  ),
                ],
                side: [
                  _buildTotal(symbol, preview),
                  const SizedBox(height: 14),
                  ...save,
                  const SizedBox(height: 16),
                  often,
                ],
              )
            : ResponsiveCenter(
                maxWidth: 720,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                  children: [
                    FormSection(
                      title: 'Who to bill',
                      icon: Icons.person_rounded,
                      index: 0,
                      gap: 14,
                      children: [title, customer],
                    ),
                    FormSection(
                      title: 'What to bill',
                      icon: Icons.receipt_long_rounded,
                      index: 1,
                      gap: 14,
                      children: [
                        for (var i = 0; i < _items.length; i++) ...[
                          if (i > 0) const Divider(height: 1),
                          _ItemEditor(
                            key: _rows[i],
                            item: _items[i],
                            symbol: symbol,
                            onChanged: (item) => _change(i, item),
                            onRemove: () => _remove(i),
                          ),
                        ],
                        OutlinedButton.icon(
                          onPressed: _addItem,
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: Text(
                            _items.isEmpty
                                ? 'Add a product'
                                : 'Add another product',
                          ),
                        ),
                        notes,
                      ],
                    ),
                    often,
                    const SizedBox(height: 4),
                    ...save,
                  ],
                ),
              ),
      ),
    );
  }

  Widget _buildTotal(String symbol, double total) => GlassPanel(
    useContentVariant: true,
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Each time', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 6),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            Money.withSymbol(symbol, total),
            style: AppTheme.display(30, color: AppTheme.textPri(context)),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'With tax. ${RecurringInvoiceModel.cadenceLabelOf(_cadence)}, '
          'from ${AppDates.day.format(_startDate)}.',
          style: TextStyle(fontSize: 13, color: AppTheme.textSec(context)),
        ),
      ],
    ),
  );

  /// The goods to type on a computer: a name, Enter, how many, Enter, and the
  /// next.
  Widget _buildGoodsTable(String symbol) => GoodsTable(
    columns: const [
      GoodsColumn('Product'),
      GoodsColumn('How many', width: 116, end: true),
      GoodsColumn('Price', width: 110, end: true),
      GoodsColumn('Before tax', width: 116, end: true),
    ],
    count: _items.length,
    keyOf: (i) => _rows[i],
    onRemove: _remove,
    cells: (context, i) {
      final item = _items[i];
      return [
        GoodsName(item.productName),
        DeskNumber(
          initial: '${item.quantity}',
          label: 'How many',
          unit: item.unit,
          focusNode: _focusOf(_rows[i]),
          onChanged: (value) => _change(
            i,
            _items[i].copyWith(quantity: int.tryParse(value) ?? 0),
          ),
          onDone: _goodsFocus.requestFocus,
        ),
        DeskNumber(
          initial: item.unitPrice.toStringAsFixed(2),
          label: 'Price',
          decimal: true,
          onChanged: (value) => _change(
            i,
            _items[i].copyWith(unitPrice: double.tryParse(value) ?? 0),
          ),
          onDone: _goodsFocus.requestFocus,
        ),
        FigureCell(Money.withSymbol(symbol, item.lineTaxable)),
      ];
    },
    foot: GoodsSearch(
      focusNode: _goodsFocus,
      products: context.watch<ProductProvider>().analyticsProducts,
      onPicked: (picked) {
        _addProduct(picked);
        final row = _rows.last;
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _focusOf(row).requestFocus(),
        );
      },
    ),
  );
}

/// A date in the same box as the fields around it.
class _DateField extends StatelessWidget {
  const _DateField({
    required this.label,
    required this.value,
    required this.onTap,
    this.onClear,
  });

  final String label;
  final String value;
  final VoidCallback onTap;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTheme.radiusMD),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          suffixIcon: onClear == null
              ? const Icon(Icons.calendar_today_rounded, size: 18)
              : IconButton(
                  tooltip: 'No end date',
                  onPressed: onClear,
                  icon: const Icon(Icons.close_rounded, size: 18),
                ),
        ),
        child: Text(value, style: Theme.of(context).textTheme.titleMedium),
      ),
    );
  }
}

class _ItemEditor extends StatefulWidget {
  const _ItemEditor({
    super.key,
    required this.item,
    required this.symbol,
    required this.onChanged,
    required this.onRemove,
  });

  final InvoiceItem item;
  final String symbol;
  final ValueChanged<InvoiceItem> onChanged;
  final VoidCallback onRemove;

  @override
  State<_ItemEditor> createState() => _ItemEditorState();
}

class _ItemEditorState extends State<_ItemEditor> {
  late final TextEditingController _quantity = TextEditingController(
    text: '${widget.item.quantity}',
  );
  late final TextEditingController _price = TextEditingController(
    text: widget.item.unitPrice.toStringAsFixed(2),
  );

  @override
  void dispose() {
    _quantity.dispose();
    _price.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            ProductAvatar(
              look: ProductLook.named(widget.item.productName),
              size: 40,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                widget.item.productName,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium,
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
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _quantity,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  labelText: 'How many (${widget.item.unit})',
                  isDense: true,
                ),
                onChanged: (value) => widget.onChanged(
                  widget.item.copyWith(quantity: int.tryParse(value) ?? 0),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                controller: _price,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*')),
                ],
                decoration: InputDecoration(
                  labelText: 'Price of one (${widget.symbol})',
                  isDense: true,
                ),
                onChanged: (value) => widget.onChanged(
                  widget.item.copyWith(unitPrice: double.tryParse(value) ?? 0),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
