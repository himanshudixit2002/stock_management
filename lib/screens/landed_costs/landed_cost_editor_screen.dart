import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../models/landed_cost_model.dart';
import '../../models/purchase_order_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/landed_cost_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/purchase_order_provider.dart';
import '../../services/landed_cost_allocator.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/dialogs.dart';
import '../../utils/responsive.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/custom_text_field.dart';
import '../../widgets/form_section.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/product_picker.dart';
import '../../widgets/record_card.dart';
import '../../widgets/searchable_picker.dart';
import '../orders/purchase_order_list_screen.dart' show PurchaseOrderCard;
import '../orders/widgets/order_kit.dart';
import 'landed_cost_list_screen.dart' show LandedCostCard;

/// Builds a landed cost sheet and applies it to product cost prices.
class LandedCostEditorScreen extends StatefulWidget {
  const LandedCostEditorScreen({super.key, this.sheet});

  final LandedCostModel? sheet;

  @override
  State<LandedCostEditorScreen> createState() => _LandedCostEditorScreenState();
}

class _LandedCostEditorScreenState extends State<LandedCostEditorScreen> {
  final _formKey = GlobalKey<FormState>();
  final _reference = TextEditingController();
  final _notes = TextEditingController();

  String _purchaseOrderId = '';
  String _purchaseOrderNumber = '';
  String _vendorId = '';
  String _vendorName = '';
  DateTime _shipmentDate = DateTime.now();
  List<LandedCostCharge> _charges = [];
  List<LandedCostLine> _lines = [];
  LandedCostStatus _status = LandedCostStatus.draft;

  /// How often an order was chosen. Each time the fields of the goods start
  /// again from what the sheet holds, also for the same order.
  int _filled = 0;

  bool get _isEditing => widget.sheet != null;
  bool get _isLocked => _status != LandedCostStatus.draft;

  @override
  void initState() {
    super.initState();
    final sheet = widget.sheet;
    if (sheet != null) {
      _reference.text = sheet.referenceNumber;
      _notes.text = sheet.notes;
      _purchaseOrderId = sheet.purchaseOrderId;
      _purchaseOrderNumber = sheet.purchaseOrderNumber;
      _vendorId = sheet.vendorId;
      _vendorName = sheet.vendorName;
      _shipmentDate = sheet.shipmentDate;
      _charges = [...sheet.charges];
      _lines = [...sheet.lines];
      _status = sheet.status;
    }
  }

  @override
  void dispose() {
    _reference.dispose();
    _notes.dispose();
    super.dispose();
  }

  /// The sheet as currently edited, with charges allocated across the lines.
  LandedCostModel get _preview {
    final user = context.read<AuthProvider>().currentUser;
    final existing = widget.sheet;
    final now = DateTime.now();
    return LandedCostModel(
      id: existing?.id ?? '',
      referenceNumber: _reference.text.trim(),
      purchaseOrderId: _purchaseOrderId,
      purchaseOrderNumber: _purchaseOrderNumber,
      vendorId: _vendorId,
      vendorName: _vendorName,
      status: _status,
      charges: _charges,
      lines: LandedCostAllocator.allocate(lines: _lines, charges: _charges),
      notes: _notes.text.trim(),
      shipmentDate: _shipmentDate,
      appliedBy: existing?.appliedBy ?? '',
      appliedByName: existing?.appliedByName ?? '',
      appliedAt: existing?.appliedAt,
      createdBy: existing?.createdBy ?? user?.uid ?? '',
      createdByName: existing?.createdByName ?? user?.name ?? '',
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
    );
  }

  /// Pulls the received lines off a purchase order, so a sheet does not have to
  /// be keyed in twice.
  Future<void> _pickPurchaseOrder() async {
    final orders = context.read<PurchaseOrderProvider>().orders;
    final selected = await showSearchablePicker(
      context: context,
      title: 'Which purchase order?',
      selectedValue: _purchaseOrderId.isEmpty ? null : _purchaseOrderId,
      items: [
        for (final PurchaseOrderModel order in orders)
          PickerItem(
            value: order.id,
            label: PurchaseOrderCard.nameOf(order),
            subtitle:
                '${orderNumber('PO', order.id)}, '
                '${PurchaseOrderCard.lineOf(order)}',
            leading: LetterBlock(PurchaseOrderCard.nameOf(order), size: 36),
          ),
      ],
    );
    if (selected == null || !mounted) return;
    final order = orders.where((o) => o.id == selected).firstOrNull;
    if (order == null) return;

    setState(() {
      _filled++;
      _purchaseOrderId = order.id;
      _purchaseOrderNumber = order.id.substring(
        0,
        order.id.length < 8 ? order.id.length : 8,
      );
      _vendorId = order.vendorId;
      _vendorName = order.vendorName;
      _lines = [
        for (final item in order.items)
          LandedCostLine(
            productId: item.productId,
            productName: item.productName,
            // What was actually received where it differs from what was
            // ordered: charges attach to goods that arrived, not to goods that
            // were promised.
            quantity: item.receivedQuantity > 0
                ? item.receivedQuantity
                : item.quantity,
            baseUnitCost: item.unitPrice,
          ),
      ];
    });
  }

  Future<void> _addLine() async {
    final products = context.read<ProductProvider>().analyticsProducts;
    final picked = await showProductPicker(
      context: context,
      products: products,
      title: 'Which product came?',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _lines = [
        ..._lines,
        LandedCostLine(
          productId: picked.id,
          productName: picked.name,
          quantity: 1,
          baseUnitCost: picked.costPrice,
        ),
      ];
    });
  }

  void _addCharge() {
    setState(() {
      _charges = [
        ..._charges,
        const LandedCostCharge(label: 'Freight', amount: 0),
      ];
    });
  }

  Future<void> _pickShipmentDate() async {
    final now = DateTime.now();
    final picked = await pickOrderDay(
      context,
      at: _shipmentDate,
      first: DateTime(now.year - 5),
      last: DateTime(now.year + 1),
      helpText: 'The day the goods came',
    );
    if (picked != null && mounted) setState(() => _shipmentDate = picked);
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (_lines.isEmpty) {
      showErrorSnackBar(context, 'Add at least one product that came.');
      return;
    }
    final provider = context.read<LandedCostProvider>();
    final sheet = _preview;
    if (_isClosedMeanwhile(provider)) return;
    final ok = _isEditing
        ? await provider.update(sheet)
        : (await provider.add(sheet)) != null;

    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
      showSuccessSnackBar(
        context,
        _isEditing ? 'Sheet saved.' : 'Sheet created.',
      );
    } else {
      showErrorSnackBar(context, provider.errorMessage ?? 'Save failed.');
    }
  }

  /// Whether somebody applied this sheet while it was open here. Saving it then
  /// would make it a draft again, and it could be applied a second time.
  bool _isClosedMeanwhile(LandedCostProvider provider) {
    final now = provider.byId(widget.sheet?.id ?? '');
    if (now == null || now.canEdit) return false;
    showErrorSnackBar(
      context,
      'This sheet is already ${now.statusLabel.toLowerCase()}. Go back and '
      'open it again.',
    );
    return true;
  }

  Future<void> _apply({required bool reverse}) async {
    final user = context.read<AuthProvider>().currentUser;
    if (!_isEditing || user == null) return;
    // What is on the screen is what gets applied, also when it was typed just
    // now.
    final sheet = reverse ? widget.sheet! : _preview;

    final symbol = Money.symbolOf(context, listen: false);
    final confirmed = await showConfirmDialog(
      context,
      title: reverse ? 'Undo these cost changes?' : 'Apply to cost prices?',
      message: reverse
          ? 'Each product goes back to the cost price it had before.'
          : '${Money.withSymbol(symbol, sheet.totalCharges)} is shared by '
                '${howMany(sheet.lines.length, 'product')}. The cost price goes '
                'up by ${sheet.upliftPercent.toStringAsFixed(1)}% on average. '
                'Every change is saved in Price changes.',
      confirmLabel: reverse ? 'Undo' : 'Apply',
      icon: reverse ? Icons.undo_rounded : Icons.calculate_rounded,
      iconColor: reverse ? AppTheme.dangerColor : AppTheme.primaryColor,
    );
    if (!confirmed || !mounted) return;

    final provider = context.read<LandedCostProvider>();
    if (!reverse && _isClosedMeanwhile(provider)) return;
    // The new costs are worked out from the saved sheet, so what is only on the
    // screen is saved first.
    String words(LandedCostModel s) => '${s.toMap()..remove('updatedAt')}';
    final saved = provider.byId(sheet.id) ?? widget.sheet!;
    final ok = reverse
        ? await provider.reverse(
            sheet: sheet,
            userId: user.uid,
            userName: user.name,
          )
        : (words(sheet) == words(saved) || await provider.update(sheet)) &&
              await provider.apply(
                sheet: sheet,
                userId: user.uid,
                userName: user.name,
              );

    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
      showSuccessSnackBar(
        context,
        reverse ? 'Costs restored.' : 'Cost prices updated.',
      );
    } else {
      showErrorSnackBar(context, provider.errorMessage ?? 'That failed.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.manageLandedCosts,
      featureName: 'Landed Costs',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final busy = context.watch<LandedCostProvider>().isBusy;
    final symbol = Money.symbolOf(context);
    final preview = _preview;
    if (_isLocked) {
      return _buildClosed(context, preview, symbol: symbol, busy: busy);
    }
    final side = Responsive.horizontalPadding(context);

    return AppScreenScaffold(
      icon: Icons.local_shipping_rounded,
      title: _isEditing ? 'Landed cost sheet' : 'New landed cost',
      body: Form(
        key: _formKey,
        child: ResponsiveBody(
          useFormWidth: true,
          child: ListView(
            padding: EdgeInsets.fromLTRB(side, 8, side, 32),
            children: [
              FormSection(
                title: 'What came',
                icon: Icons.move_to_inbox_rounded,
                index: 0,
                children: [
                  OrderPickField(
                    label: 'Purchase order (optional)',
                    icon: Icons.receipt_long_rounded,
                    name: _vendorName.isEmpty && _purchaseOrderId.isNotEmpty
                        ? 'Unknown supplier'
                        : _vendorName,
                    hint: 'Choose one to fill in its items',
                    detail: _purchaseOrderId.isEmpty
                        ? ''
                        : orderNumber('PO', _purchaseOrderId),
                    onTap: _pickPurchaseOrder,
                  ),
                  OrderDateField(
                    label: 'Came on',
                    date: _shipmentDate,
                    onTap: _pickShipmentDate,
                  ),
                  CustomTextField(
                    controller: _reference,
                    label: 'Reference',
                    hint: 'Bill of entry, AWB, invoice number',
                  ),
                ],
              ),
              FormSection(
                title: 'Charges',
                subtitle: 'Transport, duty, loading',
                icon: Icons.receipt_rounded,
                index: 1,
                children: [
                  for (var i = 0; i < _charges.length; i++) ...[
                    if (i > 0) const Divider(height: 9),
                    _ChargeEditor(
                      key: ValueKey('${_charges.length}-$i'),
                      charge: _charges[i],
                      symbol: symbol,
                      onChanged: (charge) => setState(() {
                        final next = [..._charges];
                        next[i] = charge;
                        _charges = next;
                      }),
                      onRemove: () => setState(() {
                        final next = [..._charges]..removeAt(i);
                        _charges = next;
                      }),
                    ),
                  ],
                  OutlinedButton.icon(
                    onPressed: _addCharge,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: Text(
                      _charges.isEmpty ? 'Add a charge' : 'Add another charge',
                    ),
                  ),
                ],
              ),
              FormSection(
                title: 'Items',
                subtitle: 'The new cost shows as you type',
                icon: Icons.inventory_2_rounded,
                index: 2,
                children: [
                  for (var i = 0; i < preview.lines.length; i++) ...[
                    if (i > 0) const Divider(height: 9),
                    _LineEditor(
                      // Another order, or one line less: then the fields start
                      // again from what the sheet holds.
                      key: ValueKey('$_filled-${preview.lines.length}-$i'),
                      line: preview.lines[i],
                      symbol: symbol,
                      onChanged: (line) => setState(() {
                        final next = [..._lines];
                        next[i] = next[i].copyWith(
                          quantity: line.quantity,
                          baseUnitCost: line.baseUnitCost,
                        );
                        _lines = next;
                      }),
                      onRemove: () => setState(() {
                        final next = [..._lines]..removeAt(i);
                        _lines = next;
                      }),
                    ),
                  ],
                  OutlinedButton.icon(
                    onPressed: _addLine,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: Text(
                      preview.lines.isEmpty
                          ? 'Add a product'
                          : 'Add another product',
                    ),
                  ),
                ],
              ),
              _Totals(sheet: preview, symbol: symbol),
              const SizedBox(height: 16),
              FormSection(
                title: 'Notes',
                icon: Icons.notes_rounded,
                index: 3,
                children: [
                  CustomTextField(
                    controller: _notes,
                    label: 'Notes',
                    maxLines: 2,
                  ),
                ],
              ),
              const SizedBox(height: 4),
              if (!_isEditing)
                ShimmerButton(
                  onPressed: busy ? null : _save,
                  icon: Icons.save_rounded,
                  label: busy ? 'Saving…' : 'Create sheet',
                )
              else ...[
                ShimmerButton(
                  onPressed: busy || !preview.canApply
                      ? null
                      : () => _apply(reverse: false),
                  icon: Icons.calculate_rounded,
                  label: busy ? 'Saving…' : 'Apply to cost prices',
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: busy ? null : _save,
                  icon: const Icon(Icons.save_outlined),
                  label: const Text('Save draft'),
                ),
              ],
              const SizedBox(height: 12),
              Text(
                'This saves the new cost price on each product and in Price '
                'History. Selling prices do not change.',
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.4,
                  color: AppTheme.textSec(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// A sheet that was applied, or cancelled after that. Nothing on it can be
  /// typed any more, so it is a page to read and not a form.
  Widget _buildClosed(
    BuildContext context,
    LandedCostModel sheet, {
    required String symbol,
    required bool busy,
  }) => OrderPage(
    icon: Icons.local_shipping_rounded,
    title: 'Landed cost sheet',
    number: sheet.referenceNumber,
    head: OrderHead(
      picture: LandedCostCard.pictureOf(sheet, size: 52),
      title: LandedCostCard.titleOf(sheet),
      line:
          '${howMany(sheet.lines.length, 'item')}, '
          'came ${shortDate(sheet.shipmentDate)}',
      amount: '+${Money.withSymbol(symbol, sheet.totalCharges)}',
      badges: [
        StatusBadge(
          sheet.statusLabel,
          color: LandedCostCard.statusColor(context, sheet.status),
        ),
      ],
    ),
    goods: OrderGoods(
      lines: [
        for (final line in sheet.lines)
          OrderLine(
            name: line.productName,
            words:
                '${line.quantity} at '
                '${Money.withSymbol(symbol, line.baseUnitCost)}, full cost '
                '${Money.withSymbol(symbol, line.landedUnitCost)}',
            note: line.allocatedAmount == 0
                ? null
                : '+${Money.withSymbol(symbol, line.allocatedAmount)}, '
                      '${line.upliftPercent.toStringAsFixed(1)}% more',
            amount: Money.withSymbol(symbol, line.baseValue),
          ),
      ],
      sums: [
        OrderSum('Goods', Money.withSymbol(symbol, sheet.baseValue)),
        for (final charge in sheet.charges)
          OrderSum(
            '${charge.label.isEmpty ? 'Charge' : charge.label}, shared '
            '${_shareWords(charge.basis).toLowerCase()}',
            Money.withSymbol(symbol, charge.amount),
          ),
        OrderSum(
          'Full cost',
          Money.withSymbol(symbol, sheet.landedValue),
          strong: true,
        ),
      ],
    ),
    facts: [
      if (sheet.canReverse)
        ('Cost went up by', '${sheet.upliftPercent.toStringAsFixed(1)}%'),
      if (sheet.purchaseOrderId.isNotEmpty)
        ('Purchase order', orderNumber('PO', sheet.purchaseOrderId)),
      if (sheet.appliedAt != null)
        ('Applied on', AppDates.day.format(sheet.appliedAt!)),
      ('Applied by', sheet.appliedByName),
      ('Note', sheet.notes),
    ],
    more: [
      if (sheet.canReverse) ...[
        Text(
          'The new cost prices are on the products and in Price changes. '
          'Selling prices did not change.',
          style: TextStyle(
            fontSize: 13,
            height: 1.4,
            color: AppTheme.textSec(context),
          ),
        ),
        OutlinedButton.icon(
          onPressed: busy ? null : () => _apply(reverse: true),
          icon: const Icon(Icons.undo_rounded),
          label: const Text('Undo the cost changes'),
          style: OutlinedButton.styleFrom(
            foregroundColor: AppTheme.danger(context),
          ),
        ),
      ],
    ],
  );
}

/// How a charge is shared by the goods.
String _shareWords(AllocationBasis basis) => switch (basis) {
  AllocationBasis.value => 'By price',
  AllocationBasis.quantity => 'By number',
  AllocationBasis.equal => 'Equally',
};

class _Totals extends StatelessWidget {
  const _Totals({required this.sheet, required this.symbol});

  final LandedCostModel sheet;
  final String symbol;

  @override
  Widget build(BuildContext context) => GlassPanel(
    useContentVariant: true,
    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
    child: Column(
      children: [
        OrderSum('Goods', Money.withSymbol(symbol, sheet.baseValue)),
        OrderSum('Charges', Money.withSymbol(symbol, sheet.totalCharges)),
        const Divider(height: 17),
        OrderSum(
          'Full cost',
          Money.withSymbol(symbol, sheet.landedValue),
          strong: true,
        ),
        OrderSum(
          'More than the supplier\'s price',
          '${sheet.upliftPercent.toStringAsFixed(1)}%',
          color: sheet.upliftPercent > 15 ? AppTheme.danger(context) : null,
        ),
      ],
    ),
  );
}

class _ChargeEditor extends StatefulWidget {
  const _ChargeEditor({
    super.key,
    required this.charge,
    required this.symbol,
    required this.onChanged,
    required this.onRemove,
  });

  final LandedCostCharge charge;
  final String symbol;
  final ValueChanged<LandedCostCharge> onChanged;
  final VoidCallback onRemove;

  @override
  State<_ChargeEditor> createState() => _ChargeEditorState();
}

class _ChargeEditorState extends State<_ChargeEditor> {
  late final TextEditingController _label = TextEditingController(
    text: widget.charge.label,
  );
  late final TextEditingController _amount = TextEditingController(
    text: widget.charge.amount == 0 ? '' : plainNumber(widget.charge.amount),
  );

  @override
  void dispose() {
    _label.dispose();
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    spacing: 10,
    children: [
      Row(
        children: [
          Expanded(
            child: TextField(
              controller: _label,
              decoration: const InputDecoration(
                labelText: 'What for',
                isDense: true,
              ),
              onChanged: (value) =>
                  widget.onChanged(widget.charge.copyWith(label: value)),
            ),
          ),
          IconButton(
            onPressed: widget.onRemove,
            icon: const Icon(Icons.close_rounded, size: 18),
            tooltip: 'Remove',
          ),
        ],
      ),
      OrderFieldRow(
        flex: const [4, 5],
        children: [
          TextField(
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*')),
            ],
            decoration: slimField('Amount', before: widget.symbol),
            onChanged: (value) => widget.onChanged(
              widget.charge.copyWith(amount: double.tryParse(value) ?? 0),
            ),
          ),
          DropdownButtonFormField<AllocationBasis>(
            initialValue: widget.charge.basis,
            isExpanded: true,
            decoration: slimField('Shared'),
            items: [
              for (final basis in AllocationBasis.values)
                DropdownMenuItem(value: basis, child: Text(_shareWords(basis))),
            ],
            onChanged: (basis) {
              if (basis != null) {
                widget.onChanged(widget.charge.copyWith(basis: basis));
              }
            },
          ),
        ],
      ),
    ],
  );
}

class _LineEditor extends StatefulWidget {
  const _LineEditor({
    super.key,
    required this.line,
    required this.symbol,
    required this.onChanged,
    required this.onRemove,
  });

  final LandedCostLine line;
  final String symbol;
  final ValueChanged<LandedCostLine> onChanged;
  final VoidCallback onRemove;

  @override
  State<_LineEditor> createState() => _LineEditorState();
}

class _LineEditorState extends State<_LineEditor> {
  late final TextEditingController _quantity = TextEditingController(
    text: '${widget.line.quantity}',
  );
  late final TextEditingController _cost = TextEditingController(
    text: widget.line.baseUnitCost.toStringAsFixed(2),
  );

  @override
  void dispose() {
    _quantity.dispose();
    _cost.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 10,
    children: [
      OrderLine(
        name: widget.line.productName,
        words: widget.line.allocatedAmount == 0
            ? ''
            : 'Full cost ${Money.withSymbol(widget.symbol, widget.line.landedUnitCost)} each, '
                  '${widget.line.upliftPercent.toStringAsFixed(1)}% more',
        trailing: IconButton(
          onPressed: widget.onRemove,
          icon: const Icon(Icons.close_rounded, size: 18),
          tooltip: 'Remove',
        ),
      ),
      OrderFieldRow(
        flex: const [2, 3],
        under: 340,
        children: [
          TextField(
            controller: _quantity,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: slimField('How many'),
            onChanged: (value) => widget.onChanged(
              widget.line.copyWith(quantity: int.tryParse(value) ?? 0),
            ),
          ),
          TextField(
            controller: _cost,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*')),
            ],
            decoration: slimField(
              'Supplier\'s price of one',
              before: widget.symbol,
            ),
            onChanged: (value) => widget.onChanged(
              widget.line.copyWith(baseUnitCost: double.tryParse(value) ?? 0),
            ),
          ),
        ],
      ),
    ],
  );
}
