import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../models/product_model.dart';
import '../../providers/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/label_pdf_service.dart';
import '../../utils/currency.dart';
import '../../utils/dialogs.dart';
import '../../utils/responsive.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/form_section.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/goods_table.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/product_picker.dart';
import '../../widgets/product_visuals.dart';
import '../stock/widgets/stock_desk.dart'
    show DeskGoodsSearch, DeskLabel, DeskPanel, tableFitsBeside;
import 'label_picture.dart';

/// Composes a printable sheet of barcode / shelf labels.
class LabelPrintScreen extends StatefulWidget {
  const LabelPrintScreen({super.key, this.initialProducts = const []});

  /// Pre-seeds the sheet, so "Print label" from a product, or from 32 new
  /// prices, opens here ready to go rather than on an empty basket.
  final List<ProductModel> initialProducts;

  @override
  State<LabelPrintScreen> createState() => _LabelPrintScreenState();
}

class _LabelPrintScreenState extends State<LabelPrintScreen> {
  final List<LabelRequest> _requests = [];
  LabelOptions _options = const LabelOptions();
  bool _busy = false;

  // On a computer the numbers are typed in a table.
  final _searchFocus = FocusNode(debugLabel: 'product for a label');
  final _counts = <String, ({TextEditingController text, FocusNode focus})>{};

  /// The field of a product, made when it is first needed.
  ({TextEditingController text, FocusNode focus}) _countOf(LabelRequest r) =>
      _counts.putIfAbsent(
        r.product.id,
        () => (
          text: TextEditingController(text: '${r.copies}'),
          focus: FocusNode(debugLabel: 'how many labels'),
        ),
      );

  @override
  void dispose() {
    _searchFocus.dispose();
    for (final field in _counts.values) {
      field.text.dispose();
      field.focus.dispose();
    }
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _requests.addAll([
      for (final product in widget.initialProducts)
        LabelRequest(product: product),
    ]);
  }

  Future<void> _addProduct() async {
    final products = context.read<ProductProvider>().analyticsProducts;
    final picked = await showProductPicker(
      context: context,
      products: products,
      title: 'Labels for which product?',
    );
    if (picked == null || !mounted) return;
    _add(picked);
  }

  void _add(ProductModel picked) {
    setState(() {
      final idx = _requests.indexWhere((r) => r.product.id == picked.id);
      if (idx == -1) {
        _requests.add(LabelRequest(product: picked));
      } else {
        // Already on the sheet: a second pick means "one more of these",
        // which is what a person reaching for the same product twice means.
        _requests[idx] = _requests[idx].copyWith(
          copies: _requests[idx].copies + 1,
        );
      }
    });
  }

  /// Seeds the sheet with everything currently low on stock — the labels most
  /// likely to be needed after a restock.
  void _addLowStock() {
    final low = context.read<ProductProvider>().lowStockProducts;
    if (low.isEmpty) {
      showInfoSnackBar(context, 'Nothing is low on stock.');
      return;
    }
    setState(() {
      for (final product in low) {
        if (_requests.any((r) => r.product.id == product.id)) continue;
        _requests.add(LabelRequest(product: product));
      }
    });
  }

  void _setCopies(int index, int copies) {
    setState(() {
      if (copies <= 0) {
        _requests.removeAt(index);
      } else {
        _requests[index] = _requests[index].copyWith(copies: copies);
      }
    });
  }

  /// Typed in the table. An empty field is none for the moment, and the product
  /// stays; the cross takes it away.
  void _typedCopies(int index, int copies) => setState(
    () => _requests[index] = _requests[index].copyWith(copies: copies),
  );

  void _takeOut(int index) {
    final field = _counts.remove(_requests[index].product.id);
    _setCopies(index, 0);
    // When its line is gone from the page.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      field?.text.dispose();
      field?.focus.dispose();
    });
  }

  /// Found by typing: the cursor goes to how many.
  void _typedProduct(ProductModel product) {
    _add(product);
    final request = _requests.firstWhere((r) => r.product.id == product.id);
    final field = _countOf(request);
    field.text.text = '${request.copies}';
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) field.focus.requestFocus();
    });
  }

  Future<void> _run(
    Future<void> Function() action,
    String failureMessage,
  ) async {
    if (_busy || _requests.isEmpty) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (_) {
      if (mounted) showErrorSnackBar(context, failureMessage);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.printLabels,
      featureName: 'Print labels',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final options = _options.copyWith(
      currencySymbol: Money.symbolOf(context),
      companyName: settings.company?.displayName ?? '',
    );
    final labels = LabelPdfService.labelCount(_requests);
    final pages = LabelPdfService.pageCount(_requests, options.layout);
    final width = MediaQuery.sizeOf(context).width;
    final desk = tableFitsBeside(context);
    // With room enough the choices stand beside the products.
    final wide = width >= 1000;
    final column = wide ? 1100.0 : 860.0;
    final side = Responsive.sideInPage(context, column);
    final choices = [_paper(options), _whatToPrint(options)];

    return AppScreenScaffold(
      icon: Icons.local_offer_rounded,
      title: 'Print labels',
      subtitle: labels == 0
          ? 'Barcode and shelf labels'
          : '${labels == 1 ? '1 label' : '$labels labels'} on '
                '${pages == 1 ? '1 page' : '$pages pages'}',
      iconColor: AppTheme.violetColor,
      // Before there is a product, the page itself says to add one.
      actions: [
        if (_requests.isNotEmpty && !desk)
          IconButton(
            onPressed: _addProduct,
            icon: const Icon(Icons.add_rounded),
            tooltip: 'Add product',
          ),
      ],
      maxWidth: FormSides.widest,
      bottomNavigationBar: _requests.isEmpty || desk
          ? null
          // The bar goes across the whole window, the page does not.
          : _printBar(
              options,
              labels,
              math.max(
                Responsive.horizontalPadding(context),
                (width - column) / 2,
              ),
            ),
      body: desk
          ? _buildDesk(options, labels)
          : ListView(
              padding: EdgeInsets.fromLTRB(side, 8, side, 24),
              children: wide
                  ? [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 16,
                        children: [
                          Expanded(flex: 3, child: _products(options)),
                          Expanded(flex: 2, child: Column(children: choices)),
                        ],
                      ),
                    ]
                  : [_products(options), ...choices],
            ),
    );
  }

  Widget _products(LabelOptions options) => FormSection(
    title: 'Products',
    subtitle: _requests.isEmpty ? null : 'How many labels of each?',
    icon: Icons.inventory_2_rounded,
    children: [
      if (_requests.isEmpty) ...[
        const Center(
          child: EmptyStateWidget(
            icon: Icons.local_offer_rounded,
            title: 'What needs a label?',
            subtitle: 'Add a product, or everything that is low on stock.',
          ),
        ),
        // Not the button of the empty state: inside this panel it was so narrow
        // that big letters made it "Add pro...".
        Center(
          child: ShimmerButton(
            label: 'Add product',
            icon: Icons.add_rounded,
            fullWidth: false,
            onPressed: _addProduct,
          ),
        ),
        Center(
          child: TextButton(
            onPressed: _addLowStock,
            child: const Text('Add low stock'),
          ),
        ),
      ] else ...[
        Column(
          children: [
            for (var i = 0; i < _requests.length; i++) ...[
              if (i > 0) Divider(height: 1, color: AppTheme.dividerC(context)),
              _LabelRow(
                request: _requests[i],
                symbology: options.symbology,
                onCopies: (copies) => _setCopies(i, copies),
              ),
            ],
          ],
        ),
        Row(
          spacing: 10,
          children: [
            Expanded(
              child: OutlinedButton(
                style: _small,
                onPressed: _addProduct,
                child: const FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text('Add product'),
                ),
              ),
            ),
            Expanded(
              child: OutlinedButton(
                style: _small,
                onPressed: _addLowStock,
                child: const FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text('Add low stock'),
                ),
              ),
            ),
          ],
        ),
      ],
    ],
  );

  static final ButtonStyle _small = OutlinedButton.styleFrom(
    minimumSize: const Size(0, 46),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
  );

  Widget _paper(LabelOptions options) => FormSection(
    title: 'Paper',
    icon: Icons.grid_view_rounded,
    index: 1,
    children: [
      DropdownButtonFormField<String>(
        initialValue: options.layout.id,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Labels on a page'),
        items: [
          for (final preset in LabelLayout.presets)
            DropdownMenuItem(
              value: preset.id,
              child: Text(
                preset.columns == 1
                    ? '${preset.perPage} shelf strips on A4'
                    : '${preset.perPage} labels on A4, ${preset.columns} across',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        onChanged: (id) {
          if (id == null) return;
          setState(
            () => _options = _options.copyWith(layout: LabelLayout.byId(id)),
          );
        },
      ),
      DropdownButtonFormField<LabelSymbology>(
        initialValue: options.symbology,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Barcode'),
        items: const [
          DropdownMenuItem(
            value: LabelSymbology.code128,
            child: Text('Bars, for any code'),
          ),
          DropdownMenuItem(
            value: LabelSymbology.ean13,
            child: Text('Bars, 13 digits (EAN)'),
          ),
          DropdownMenuItem(value: LabelSymbology.qr, child: Text('QR code')),
          DropdownMenuItem(
            value: LabelSymbology.none,
            child: Text('No barcode'),
          ),
        ],
        onChanged: (value) {
          if (value == null) return;
          setState(() => _options = _options.copyWith(symbology: value));
        },
      ),
    ],
  );

  Widget _whatToPrint(LabelOptions options) => FormSection(
    title: 'What to print on it',
    icon: Icons.tune_rounded,
    index: 2,
    gap: 2,
    children: [
      _Toggle(
        label: 'Price',
        value: options.showPrice,
        onChanged: (v) =>
            setState(() => _options = _options.copyWith(showPrice: v)),
      ),
      _Toggle(
        label: 'Code under the barcode',
        value: options.showSku,
        onChanged: (v) =>
            setState(() => _options = _options.copyWith(showSku: v)),
      ),
      _Toggle(
        label: 'Size or colour',
        value: options.showSize,
        onChanged: (v) =>
            setState(() => _options = _options.copyWith(showSize: v)),
      ),
      _Toggle(
        label: 'Company name',
        value: options.showCompanyName,
        onChanged: (v) =>
            setState(() => _options = _options.copyWith(showCompanyName: v)),
      ),
    ],
  );

  bool get _noLabels => LabelPdfService.labelCount(_requests) == 0;

  Widget _saveButton(LabelOptions options) => OutlinedButton(
    style: OutlinedButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 13),
    ),
    onPressed: _busy || _noLabels
        ? null
        : () => _run(
            () => LabelPdfService.shareSheet(
              requests: _requests,
              options: options,
            ),
            'Could not make the PDF. Try again.',
          ),
    child: const FittedBox(fit: BoxFit.scaleDown, child: Text('Save PDF')),
  );

  Widget _printButton(LabelOptions options, int labels) => ShimmerButton.child(
    onPressed: _busy || _noLabels
        ? null
        : () => _run(
            () => LabelPdfService.printSheet(
              requests: _requests,
              options: options,
            ),
            'Could not open the printer. Try again.',
          ),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        _busy
            ? 'One moment...'
            : labels == 1
            ? 'Print 1 label'
            : 'Print $labels labels',
      ),
    ),
  );

  /// On a computer: type a product, how many labels, Enter, the next. Beside it
  /// the button, and a label as it will come out.
  Widget _buildDesk(LabelOptions options, int labels) {
    const gap = SizedBox(height: 14);
    final low = TextButton(
      onPressed: _addLowStock,
      child: const Text('Add low stock'),
    );
    return FormSides(
      main: [
        DeskPanel(
          title: 'Products',
          trailing: low,
          children: [
            GoodsTable(
              columns: const [
                GoodsColumn('Product'),
                GoodsColumn('Price', width: 100, end: true),
                GoodsColumn('How many labels', width: 176, end: true),
              ],
              count: _requests.length,
              keyOf: (i) => ValueKey(_requests[i].product.id),
              onRemove: _takeOut,
              cells: (context, i) => _deskCells(context, i, options),
              empty:
                  'What needs a label? Add a product, or everything that is '
                  'low on stock.',
              foot: DeskLabel(
                'Add product',
                child: DeskGoodsSearch(
                  products: context.watch<ProductProvider>().analyticsProducts,
                  focusNode: _searchFocus,
                  autofocus: _requests.isEmpty,
                  showPrice: true,
                  hint: 'Type its name, or scan it',
                  onPicked: _typedProduct,
                ),
              ),
            ),
          ],
        ),
      ],
      side: [
        if (_requests.isNotEmpty) ...[
          LabelPicture(product: _requests.last.product, options: options),
          gap,
          _printButton(options, labels),
          const SizedBox(height: 10),
          _saveButton(options),
          gap,
        ],
        _paper(options),
        _whatToPrint(options),
      ],
    );
  }

  List<Widget> _deskCells(BuildContext context, int i, LabelOptions options) {
    final request = _requests[i];
    final field = _countOf(request);
    void step(int by) {
      final copies = request.copies + by;
      if (copies < 1) return;
      field.text.text = '$copies';
      _typedCopies(i, copies);
    }

    return [
      GoodsName(
        request.product.name,
        line: _codeWords(request.product, options.symbology),
      ),
      Text(
        LabelPdfService.priceFor(request.product, options),
        style: TextStyle(
          fontSize: 14,
          fontFeatures: AppTheme.tabular,
          color: AppTheme.textSec(context),
        ),
      ),
      Row(
        children: [
          ExcludeFocus(
            child: IconButton(
              onPressed: request.copies > 1 ? () => step(-1) : null,
              icon: const Icon(Icons.remove_circle_outline_rounded),
              tooltip: 'One fewer',
            ),
          ),
          Expanded(
            child: GoodsField(
              controller: field.text,
              focusNode: field.focus,
              label: 'How many labels',
              onChanged: (text) => _typedCopies(i, int.tryParse(text) ?? 0),
              onDone: _searchFocus.requestFocus,
            ),
          ),
          ExcludeFocus(
            child: IconButton(
              onPressed: () => step(1),
              icon: const Icon(Icons.add_circle_outline_rounded),
              tooltip: 'One more',
            ),
          ),
        ],
      ),
    ];
  }

  static String _codeWords(ProductModel product, LabelSymbology symbology) {
    final code = LabelPdfService.codeFor(product, symbology);
    return code == null
        ? 'Without a barcode'
        : product.barcode.trim().isEmpty
        ? 'No barcode yet, we print our own'
        : code;
  }

  Widget _printBar(LabelOptions options, int labels, double side) => SafeArea(
    child: Padding(
      padding: EdgeInsets.fromLTRB(side, 10, side, 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 10,
        children: [
          Expanded(flex: 2, child: _saveButton(options)),
          Expanded(flex: 3, child: _printButton(options, labels)),
        ],
      ),
    ),
  );
}

class _Toggle extends StatelessWidget {
  const _Toggle({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return SwitchListTile.adaptive(
      contentPadding: EdgeInsets.zero,
      dense: true,
      title: Text(label, style: const TextStyle(fontSize: 14.5)),
      value: value,
      onChanged: onChanged,
    );
  }
}

/// One product on the sheet, and how many labels of it.
class _LabelRow extends StatelessWidget {
  const _LabelRow({
    required this.request,
    required this.symbology,
    required this.onCopies,
  });

  final LabelRequest request;
  final LabelSymbology symbology;
  final ValueChanged<int> onCopies;

  @override
  Widget build(BuildContext context) {
    final product = request.product;
    final words = Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            product.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14.5,
              height: 1.25,
              fontWeight: FontWeight.w600,
              color: AppTheme.textPri(context),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            _LabelPrintScreenState._codeWords(product, symbology),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.3,
              color: AppTheme.textSec(context),
            ),
          ),
        ],
      ),
    );
    final copies = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          onPressed: () => onCopies(request.copies - 1),
          icon: const Icon(Icons.remove_circle_outline_rounded),
          tooltip: 'One fewer',
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 26),
          child: Text(
            '${request.copies}',
            textAlign: TextAlign.center,
            style: AppTheme.display(
              18,
              weight: FontWeight.w700,
              color: AppTheme.textPri(context),
            ),
          ),
        ),
        IconButton(
          onPressed: () => onCopies(request.copies + 1),
          icon: const Icon(Icons.add_circle_outline_rounded),
          tooltip: 'One more',
        ),
      ],
    );
    // On a small phone, or with big letters, the name needs the whole line.
    final under =
        MediaQuery.sizeOf(context).width /
            MediaQuery.textScalerOf(context).scale(1) <
        330;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Row(
            children: [
              ProductAvatar.of(product, size: 42),
              const SizedBox(width: 12),
              words,
              if (!under) ...[const SizedBox(width: 4), copies],
            ],
          ),
          if (under) copies,
        ],
      ),
    );
  }
}
