import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../config/permissions.dart';
import '../../widgets/permission_gate.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/product_model.dart';
import '../../models/stock_hold_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/stock_provider.dart';
import '../../utils/date_formats.dart';
import '../../utils/dialogs.dart';
import '../../utils/responsive.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_bar_title_row.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/entity_picker_field.dart';
import '../../widgets/form_section.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/goods_table.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/product_picker.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/quantity_stepper.dart';
import '../../widgets/record_card.dart';
import '../../widgets/success_overlay.dart';
import 'widgets/stock_desk.dart';

/// A single editable line in the hold batch (one product + quantity).
class _HoldLine {
  final ProductModel product;
  final TextEditingController qtyController;
  final qtyFocus = FocusNode(debugLabel: 'how many to keep aside');

  _HoldLine({required this.product})
    : qtyController = TextEditingController(text: '1');

  void dispose() {
    qtyController.dispose();
    qtyFocus.dispose();
  }
}

class StockHoldScreen extends StatefulWidget {
  final ProductModel? product;
  const StockHoldScreen({super.key, this.product});

  @override
  State<StockHoldScreen> createState() => _StockHoldScreenState();
}

class _StockHoldScreenState extends State<StockHoldScreen> with StockByKeys {
  final _formKey = GlobalKey<FormState>();
  final _challanController = TextEditingController();
  final _reasonController = TextEditingController();
  final _notesController = TextEditingController();
  final List<_HoldLine> _lines = [];
  DateTime? _expiresAt;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    if (widget.product != null) {
      _lines.add(_HoldLine(product: widget.product!));
    }
  }

  @override
  void dispose() {
    _challanController.dispose();
    _reasonController.dispose();
    _notesController.dispose();
    for (final line in _lines) {
      line.dispose();
    }
    super.dispose();
  }

  int get _totalQty => _lines.fold<int>(0, (sum, line) {
    return sum + (int.tryParse(line.qtyController.text.trim()) ?? 0);
  });

  /// Latest version of a product from the provider (stock can change live).
  ProductModel _liveProduct(ProductModel product) {
    final products = context.read<ProductProvider>().analyticsProducts;
    return products.firstWhere(
      (p) => p.id == product.id,
      orElse: () => product,
    );
  }

  Future<void> _addLine(List<ProductModel> products) async {
    final alreadyAdded = _lines.map((l) => l.product.id).toSet();
    final selectable = products
        .where((p) => !alreadyAdded.contains(p.id))
        .toList();
    if (selectable.isEmpty) {
      showInfoSnackBar(context, 'All products are already in the list.');
      return;
    }
    final product = await showProductPicker(
      context: context,
      products: selectable,
      title: 'What to keep aside',
    );
    if (product == null || !mounted) return;
    setState(() => _lines.add(_HoldLine(product: product)));
  }

  /// Typed or scanned right in the page, on a computer. What is there already is
  /// not put there twice.
  void _typedProduct(ProductModel product) {
    var line = _lines.where((l) => l.product.id == product.id).firstOrNull;
    if (line == null) {
      line = _HoldLine(product: product);
      setState(() => _lines.add(line!));
    }
    cursorTo(line.qtyFocus);
  }

  void _removeLine(_HoldLine line) {
    setState(() {
      _lines.remove(line);
      line.dispose();
    });
  }

  Future<void> _submit() async {
    if (_isLoading) return;
    if (_lines.isEmpty) {
      showErrorSnackBar(context, 'Add at least one product to keep aside.');
      return;
    }
    if (!_formKey.currentState!.validate()) return;

    final user = context.read<AuthProvider>().currentUser;
    if (user == null) return;

    final items = <StockHoldBatchItem>[];
    for (final line in _lines) {
      final qty = int.tryParse(line.qtyController.text.trim()) ?? 0;
      if (qty <= 0) continue;
      items.add(
        StockHoldBatchItem(
          productId: line.product.id,
          productName: line.product.name,
          quantity: qty,
          expectedBaseUnit: line.product.baseUnit,
        ),
      );
    }
    if (items.isEmpty) {
      showErrorSnackBar(context, 'Enter a quantity for at least one product.');
      return;
    }

    setState(() => _isLoading = true);
    final ok = await context.read<StockProvider>().createStockHoldsBatch(
      items: items,
      userId: user.uid,
      userName: user.name,
      challanNumber: _challanController.text.trim(),
      reason: _reasonController.text.trim(),
      notes: _notesController.text.trim(),
      expiresAt: _expiresAt,
    );
    if (!mounted) return;
    setState(() => _isLoading = false);
    if (ok) {
      context.read<ProductProvider>().refreshProductsByIds(
        items.map((e) => e.productId),
      );
      HapticFeedback.mediumImpact();
      final done = items.length == 1
          ? 'Kept aside'
          : '${items.length} products kept aside';
      if (widget.product == null && tableFitsBeside(context)) {
        // On a computer it is ready for the next challan at once.
        showSaved(context, done);
        cursorTo(searchFocus);
      } else {
        showSuccessOverlay(context, message: done);
      }
      _challanController.clear();
      _reasonController.clear();
      _notesController.clear();
      setState(() {
        for (final line in _lines) {
          line.dispose();
        }
        _lines.clear();
        _expiresAt = null;
      });
    } else {
      showErrorSnackBar(
        context,
        context.read<StockProvider>().errorMessage ??
            'Could not keep the stock aside.',
      );
    }
  }

  bool get _hasUnsavedChanges =>
      _lines.length > (widget.product == null ? 0 : 1) ||
      _challanController.text.trim().isNotEmpty ||
      _reasonController.text.trim().isNotEmpty ||
      _notesController.text.trim().isNotEmpty ||
      _expiresAt != null;

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.holdStock,
      featureName: 'Keep stock aside',
      child: PopScope(
        canPop: false,
        // As the other stock forms do.
        onPopInvokedWithResult: (didPop, _) async {
          if (didPop) return;
          final canLeave = await confirmDiscardChanges(
            context,
            hasChanges: _hasUnsavedChanges,
          );
          if (canLeave && context.mounted) Navigator.of(context).pop();
        },
        child: Builder(builder: _buildContent),
      ),
    );
  }

  Widget _buildContent(BuildContext context) {
    final productProvider = context.watch<ProductProvider>();
    final products = productProvider.analyticsProducts;
    if (products.isEmpty && !productProvider.isLoading) {
      return PageScaffold(
        appBar: AppBar(
          title: const AppBarTitleRow(
            icon: Icons.pause_circle_rounded,
            color: AppTheme.warningColor,
            title: 'Keep stock aside',
          ),
        ),
        body: EmptyStateWidget(
          icon: Icons.inventory_2_rounded,
          title: 'No Products',
          subtitle: 'Add a product first. Then you can keep some of it aside.',
          buttonText: 'Add Product',
          onButtonPressed: () =>
              Navigator.pushNamed(context, AppRoutes.addProduct),
        ),
      );
    }

    final items = FormSection(
      title: 'What to keep aside',
      subtitle: 'You choose the place later, when you send it.',
      icon: Icons.inventory_2_rounded,
      children: [
        if (_lines.isEmpty)
          EntityPickerField(
            label: 'Product *',
            icon: Icons.inventory_2_rounded,
            placeholder: 'Tap to select a product',
            onTap: () => _addLine(products),
          )
        else ...[
          for (final line in _lines)
            KeyedSubtree(
              key: ObjectKey(line),
              child: _buildLineCard(context, line),
            ),
          if (_lines.length > 1)
            ListenableBuilder(
              listenable: Listenable.merge([
                for (final line in _lines) line.qtyController,
              ]),
              builder: (context, _) => Text(
                '${_lines.length} products, $_totalQty in all',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
          OutlinedButton.icon(
            onPressed: () => _addLine(products),
            icon: const Icon(Icons.add_rounded, size: 20),
            label: const Text('Add another product'),
          ),
        ],
      ],
    );
    final paperFields = [
      TextFormField(
        controller: _challanController,
        textCapitalization: TextCapitalization.characters,
        decoration: const InputDecoration(
          labelText: 'Challan No. *',
          hintText: 'One number for all of these products',
        ),
        validator: (value) => (value == null || value.trim().isEmpty)
            ? 'Challan number is required'
            : null,
      ),
      _buildUntilField(context),
      TextFormField(
        controller: _reasonController,
        decoration: const InputDecoration(labelText: 'Reason (optional)'),
      ),
      TextFormField(
        controller: _notesController,
        maxLines: 2,
        decoration: const InputDecoration(labelText: 'Notes (optional)'),
      ),
    ];
    final paper = FormSection(
      title: 'Challan and notes',
      icon: Icons.receipt_long_rounded,
      accent: AppTheme.warningColor,
      index: 1,
      children: [...paperFields],
    );
    final actions = [
      ShimmerButton(
        label: _isLoading
            ? 'Saving…'
            : _lines.length <= 1
            ? 'Keep aside'
            : 'Keep ${_lines.length} products aside',
        icon: Icons.check_rounded,
        onPressed: _isLoading || _lines.isEmpty ? null : _submit,
      ),
      const SizedBox(height: 8),
      TextButton(
        onPressed: () => Navigator.pushNamed(context, AppRoutes.stockRelease),
        child: const Text('Free or send what is kept aside'),
      ),
    ];
    final side = Responsive.horizontalPadding(context);
    // The page goes on behind the phone's own buttons. The last one of the form
    // must stand clear of them.
    final phoneBar = MediaQuery.paddingOf(context).bottom;

    return PageScaffold(
      maxWidth: FormSides.widest,
      appBar: AppBar(
        title: const AppBarTitleRow(
          icon: Icons.pause_circle_rounded,
          color: AppTheme.warningColor,
          title: 'Keep stock aside',
        ),
        actions: [
          if (tableFitsBeside(context))
            TextButton.icon(
              onPressed: () =>
                  Navigator.pushNamed(context, AppRoutes.stockHolds),
              icon: const Icon(Icons.lock_clock_rounded, size: 20),
              label: const Text('See what is kept aside'),
            )
          else
            IconButton(
              tooltip: 'See what is kept aside',
              onPressed: () =>
                  Navigator.pushNamed(context, AppRoutes.stockHolds),
              icon: const Icon(Icons.lock_clock_rounded),
            ),
        ],
      ),
      body: tableFitsBeside(context)
          ? _buildDesk(
              context,
              lastKnown(products),
              paperFields: paperFields,
              actions: actions,
            )
          : SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(side, 12, side, 32 + phoneBar),
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: Responsive.formMaxWidth(context),
                  ),
                  child: Form(
                    key: _formKey,
                    // Side by side the whole job is in view on a laptop.
                    child: Responsive.isDesktop(context)
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 16,
                            children: [
                              Expanded(child: items),
                              Expanded(
                                child: Column(children: [paper, ...actions]),
                              ),
                            ],
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [items, paper, ...actions],
                          ),
                  ),
                ),
              ),
            ),
    );
  }

  /// On a computer the goods are a table to type in, with the paper beside it.
  Widget _buildDesk(
    BuildContext context,
    List<ProductModel> products, {
    required List<Widget> paperFields,
    required List<Widget> actions,
  }) => Form(
    key: _formKey,
    child: FormSides(
      main: [
        DeskPanel(
          title: 'What to keep aside',
          gap: 14,
          children: [
            Text(
              'You choose the place later, when you send it.',
              style: TextStyle(
                fontSize: 13.5,
                color: AppTheme.textTer(context),
              ),
            ),
            GoodsTable(
              columns: [
                const GoodsColumn('Product'),
                const GoodsColumn('Can be kept aside', width: 130, end: true),
                GoodsColumn(
                  'How many',
                  width: LineHowMany.widthFor(_lines.map((l) => l.product)),
                  end: true,
                ),
              ],
              count: _lines.length,
              keyOf: (i) => ObjectKey(_lines[i]),
              onRemove: (i) => _removeLine(_lines[i]),
              cells: (context, i) {
                final line = _lines[i];
                final product = _liveProduct(line.product);
                final free = product.availableQuantity;
                final asked = int.tryParse(line.qtyController.text) ?? 0;
                final wrong = free <= 0
                    ? 'Nothing left to keep aside'
                    : asked > free
                    ? 'More than what you have ($free)'
                    : null;
                return [
                  GoodsName(
                    product.name,
                    line: wrong ?? product.kindLabel,
                    lineColor: wrong == null ? null : AppTheme.danger(context),
                  ),
                  Text(
                    product.formatQuantity(free),
                    textAlign: TextAlign.end,
                    style: TextStyle(
                      fontSize: 13.5,
                      color: AppTheme.textSec(context),
                    ),
                  ),
                  LineHowMany(
                    controller: line.qtyController,
                    focusNode: line.qtyFocus,
                    product: product,
                    onChanged: () => setState(() {}),
                    onDone: searchFocus.requestFocus,
                    validator: (_) => asked <= 0 || asked > free ? '' : null,
                  ),
                ];
              },
              empty: 'Nothing here yet. Type a name below.',
              foot: DeskGoodsSearch(
                products: products,
                focusNode: searchFocus,
                autofocus: _lines.isEmpty,
                onPicked: _typedProduct,
              ),
            ),
            if (_lines.length > 1)
              Text(
                '${_lines.length} products, $_totalQty in all',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
          ],
        ),
      ],
      side: [
        DeskPanel(title: 'Challan and notes', gap: 14, children: paperFields),
        const SizedBox(height: 14),
        ...actions,
      ],
    ),
  );

  Widget _buildUntilField(BuildContext context) {
    final until = _expiresAt;
    return GestureDetector(
      onTap: () async {
        final picked = await showDatePicker(
          context: context,
          firstDate: DateTime.now(),
          lastDate: DateTime.now().add(const Duration(days: 365)),
          initialDate: _expiresAt ?? DateTime.now(),
        );
        if (picked != null && mounted) {
          setState(() => _expiresAt = picked);
        }
      },
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: 'Keep until (optional)',
          prefixIcon: const Icon(Icons.event_rounded),
          suffixIcon: until == null
              ? const Icon(Icons.arrow_drop_down)
              : IconButton(
                  tooltip: 'Clear the last day',
                  icon: const Icon(Icons.close_rounded, size: 18),
                  onPressed: () => setState(() => _expiresAt = null),
                ),
        ),
        child: Text(
          until == null ? 'No last day' : AppDates.day.format(until),
          style: TextStyle(
            color: until == null
                ? AppTheme.textSec(context)
                : AppTheme.textPri(context),
          ),
        ),
      ),
    );
  }

  Widget _buildLineCard(BuildContext context, _HoldLine line) {
    final product = _liveProduct(line.product);
    final available = product.availableQuantity;
    return RecordCard(
      leading: ProductAvatar.of(product),
      title: product.name,
      subtitle: available > 0
          ? '${product.formatQuantity(available)} can be kept aside'
          : null,
      badges: [
        if (available <= 0)
          const StatusBadge(
            'Nothing left to keep aside',
            color: AppTheme.dangerColor,
          ),
      ],
      trailing: IconButton(
        tooltip: 'Remove',
        onPressed: () => _removeLine(line),
        icon: const Icon(Icons.close_rounded, size: 20),
      ),
      footer: Padding(
        padding: const EdgeInsets.only(right: 10),
        child: QuantityStepper(
          controller: line.qtyController,
          unitsPerPack: product.unitsPerPack,
          packUnit: product.packUnit,
          baseUnit: product.baseUnit,
          validator: (value) {
            if (value == null || value.isEmpty) {
              return 'Enter quantity';
            }
            final qty = int.tryParse(value);
            if (qty == null || qty <= 0) {
              return 'Enter valid quantity';
            }
            if (qty > available) {
              return 'More than what you have ($available)';
            }
            return null;
          },
        ),
      ),
    );
  }
}
