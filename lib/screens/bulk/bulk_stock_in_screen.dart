import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../config/permissions.dart';
import '../../widgets/permission_gate.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../utils/default_location.dart';
import '../../utils/dialogs.dart';
import '../../models/product_model.dart';
import '../../providers/product_provider.dart';
import '../../providers/stock_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/settings_provider.dart';
import '../../utils/responsive.dart';
import '../../widgets/animations.dart';
import '../../widgets/entity_picker_field.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/goods_table.dart';
import '../../widgets/pack_quantity_field.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/success_overlay.dart';
import '../../widgets/product_picker.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/bottom_action_bar.dart';
import '../../widgets/animated_list_item.dart';
import '../../config/app_navigation.dart';
import '../stock/widgets/stock_desk.dart';
import 'bulk_stock_in_gate.dart';

class _BulkRow {
  ProductModel? product;
  final TextEditingController qtyController;
  final qtyFocus = FocusNode(debugLabel: 'how many came in');
  String? location;

  _BulkRow() : qtyController = TextEditingController();

  void dispose() {
    qtyController.dispose();
    qtyFocus.dispose();
  }
}

class BulkStockInScreen extends StatefulWidget {
  const BulkStockInScreen({super.key});

  @override
  State<BulkStockInScreen> createState() => _BulkStockInScreenState();
}

class _BulkStockInScreenState extends State<BulkStockInScreen>
    with StockByKeys {
  final _formKey = GlobalKey<FormState>();
  final List<_BulkRow> _rows = [];
  bool _isSubmitting = false;

  /// Where all of it goes, chosen once on a computer. A line can say otherwise.
  String? _place;

  @override
  void initState() {
    super.initState();
    _addRow();
    // The product picker below has to be able to reach every product, and
    // allProducts is one 200-item page until this completes.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<ProductProvider>().loadAnalytics();
    });
  }

  @override
  void dispose() {
    for (final row in _rows) {
      row.dispose();
    }
    super.dispose();
  }

  /// With one place there is nothing to choose, as in the other stock forms.
  _BulkRow _newRow() =>
      _BulkRow()
        ..location = _place ?? onlyPlace(context.read<SettingsProvider>());

  void _addRow() {
    setState(() => _rows.add(_newRow()));
  }

  void _removeRow(int index) {
    if (_rows.length <= 1) return;
    setState(() {
      _rows[index].dispose();
      _rows.removeAt(index);
    });
  }

  /// The form knows only the rows that are on the screen. A row further down
  /// without a number used to be left out of the save without a word.
  bool _validate() {
    final formOk = _formKey.currentState?.validate() ?? false;
    for (final (i, row) in _rows.indexed) {
      final product = row.product;
      final missing = product == null
          ? 'Choose the product for item ${i + 1}.'
          : (int.tryParse(row.qtyController.text) ?? 0) <= 0
          ? 'Write how many for ${product.name}.'
          : (row.location ?? '').isEmpty
          ? 'Choose the place for ${product.name}.'
          : null;
      if (missing == null) continue;
      showErrorSnackBar(context, missing);
      return false;
    }
    return formOk;
  }

  Future<void> _submitAll() async {
    if (_isSubmitting || !_validate()) return;
    setState(() => _isSubmitting = true);

    final user = context.read<AuthProvider>().currentUser;
    if (user == null) {
      setState(() => _isSubmitting = false);
      return;
    }

    final stockProvider = context.read<StockProvider>();
    final asked = _rows.length;
    final saved = <_BulkRow>[];
    String? lastError;

    for (final row in [..._rows]) {
      final qty = int.tryParse(row.qtyController.text) ?? 0;
      if (qty <= 0 || row.product == null || row.location == null) continue;

      final success = await stockProvider.addStock(
        expectedBaseUnit: row.product!.baseUnit,
        productId: row.product!.id,
        productName: row.product!.name,
        quantity: qty,
        location: row.location!,
        userId: user.uid,
        userName: user.name,
        reason: 'Bulk stock in',
      );

      if (success) {
        saved.add(row);
      } else {
        lastError = stockProvider.errorMessage;
      }
    }

    if (!mounted) return;
    final successCount = saved.length;
    setState(() {
      _isSubmitting = false;
      // Only what is still to be saved stays. With the saved rows left here,
      // "Save" pressed again added them a second time.
      for (final row in saved) {
        _rows.remove(row);
        row.dispose();
      }
      if (_rows.isEmpty) _rows.add(_newRow());
    });

    if (successCount == asked) {
      context.read<ProductProvider>().refreshProducts();
      HapticFeedback.mediumImpact();
      final done = successCount == 1
          ? '1 item added'
          : '$successCount items added';
      if (tableFitsBeside(context)) {
        // On a computer it is ready for the next delivery at once.
        showSaved(context, done);
        cursorTo(searchFocus);
      } else {
        showSuccessOverlay(context, message: done);
      }
    } else if (successCount > 0) {
      context.read<ProductProvider>().refreshProducts();
      showInfoSnackBar(
        context,
        '$successCount of $asked done. ${lastError ?? ""}',
      );
    } else {
      showErrorSnackBar(context, lastError ?? 'Could not add stock');
    }
  }

  void _showProductPicker(_BulkRow row) async {
    final products = await context.read<ProductProvider>().fullCatalog();
    if (!mounted) return;
    final p = await showProductPicker(
      context: context,
      products: products,
      selectedProductId: row.product?.id,
    );
    if (p == null || !mounted) return;
    setState(() => row.product = p);
  }

  /// The most typing of all the stock forms, and the only one that let go of it
  /// at a slip of the thumb.
  bool get _hasUnsavedChanges => _rows.any(
    (row) => row.product != null || row.qtyController.text.isNotEmpty,
  );

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.bulkStockIn,
      featureName: 'Bulk Stock In',
      child: PopScope(
        canPop: false,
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
    final locations = context.watch<SettingsProvider>().locations;

    final gate = bulkStockInGate(
      isFullCatalogLoaded: productProvider.isFullCatalogLoaded,
      isLoadingAnalytics: productProvider.isLoadingAnalytics,
      isLoadingProducts: productProvider.isLoading,
      productCount: products.length,
      locationCount: locations.length,
    );
    final bool loading = gate == BulkStockInGate.loading;
    final bool noLocations = gate == BulkStockInGate.noLocations;
    final bool isEmpty = gate == BulkStockInGate.noProducts || noLocations;

    return AppScreenScaffold(
      icon: Icons.playlist_add_rounded,
      title: 'Bulk Stock In',
      iconColor: AppTheme.successColor,
      isLoading: loading,
      isEmpty: isEmpty,
      emptyState: noLocations
          ? EmptyStateWidget(
              icon: Icons.location_off_rounded,
              title: 'No places added yet',
              subtitle: 'Add locations in Settings before receiving stock.',
              buttonText: 'Add locations',
              // The literal rather than ManageListAction.locations: that
              // constant lives in a settings screen the router loads
              // deferred, and importing it here would pull it into this
              // screen's bundle. Stock In deep-links the same way.
              onButtonPressed: () => context.pushAppRoute(
                AppRoutes.settingsCatalog,
                extra: 'locations',
              ),
            )
          : EmptyStateWidget(
              icon: Icons.inventory_2_rounded,
              title: 'No Products Yet',
              subtitle: 'Add your products first, then bring in many at once.',
              buttonText: 'Add Product',
              onButtonPressed: () => context.pushAppRoute(AppRoutes.addProduct),
            ),
      maxWidth: FormSides.widest,
      bottomNavigationBar: isEmpty || loading || tableFitsBeside(context)
          ? null
          : _buildActionBar(),
      body: Form(
        key: _formKey,
        child: tableFitsBeside(context)
            ? _buildDesk(context, lastKnown(products), locations)
            : LayoutBuilder(
                builder: (context, box) {
                  final side = math.max(
                    Responsive.horizontalPadding(context),
                    (box.maxWidth - _maxWidth) / 2,
                  );
                  final oneLine = box.maxWidth - side * 2 >= 760;
                  // On a small phone, or with large letters, "Location" beside "How
                  // many" was cut to "Loc…".
                  final stacked =
                      box.maxWidth <
                      MediaQuery.textScalerOf(context).scale(340);
                  return ListView.builder(
                    padding: EdgeInsets.fromLTRB(side, 8, side, 24),
                    itemCount: _rows.length + 1,
                    itemBuilder: (context, index) => index == _rows.length
                        ? Align(
                            alignment: Alignment.centerLeft,
                            child: OutlinedButton.icon(
                              style: oneLine
                                  ? OutlinedButton.styleFrom(
                                      minimumSize: const Size(0, 48),
                                    )
                                  : null,
                              onPressed: _isSubmitting ? null : _addRow,
                              icon: const Icon(Icons.add_rounded, size: 20),
                              label: const Text('Add Another Item'),
                            ),
                          )
                        : AnimatedListItem(
                            // What was typed and what is wrong with it go with the
                            // row, also when one above it is taken out.
                            key: ObjectKey(_rows[index]),
                            index: index,
                            child: Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: _buildRow(
                                context,
                                index,
                                locations,
                                oneLine: oneLine,
                                stacked: stacked,
                              ),
                            ),
                          ),
                  );
                },
              ),
      ),
    );
  }

  /// On a computer the delivery is a table: a name, how many, Enter, the next.
  Widget _buildDesk(
    BuildContext context,
    List<ProductModel> products,
    List<String> places,
  ) {
    const gap = SizedBox(height: 14);
    final rows = [
      for (final row in _rows)
        if (row.product != null) row,
    ];
    return FormSides(
      main: [
        DeskPanel(
          title: 'What came in',
          children: [
            GoodsTable(
              columns: [
                const GoodsColumn('Product'),
                GoodsColumn(
                  'How many',
                  width: LineHowMany.widthFor(rows.map((r) => r.product)),
                  end: true,
                ),
                const GoodsColumn('Location', width: 168),
              ],
              count: rows.length,
              keyOf: (i) => ObjectKey(rows[i]),
              onRemove: (i) => _isSubmitting ? null : _takeOut(rows[i]),
              cells: (context, i) => _deskCells(context, rows[i], places),
              empty: 'Nothing here yet. Type a name below.',
              foot: DeskGoodsSearch(
                products: products,
                focusNode: searchFocus,
                autofocus: true,
                onPicked: _typedProduct,
              ),
            ),
          ],
        ),
      ],
      side: [
        if (places.length > 1) ...[
          DeskPanel(
            children: [
              StockPlaces(
                label: 'Where all of it goes',
                places: places,
                chosen: _place,
                onChosen: _allGoTo,
                help: 'You can change it in a line.',
                many: DropdownButtonFormField<String>(
                  initialValue: _place,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Where all of it goes',
                  ),
                  items: _placeItems(places),
                  onChanged: _allGoTo,
                ),
              ),
            ],
          ),
          gap,
        ],
        ShimmerButton(
          label: _isSubmitting
              ? 'Saving…'
              : rows.isEmpty
              ? 'Save'
              : rows.length == 1
              ? 'Save 1 item'
              : 'Save all ${rows.length} items',
          icon: Icons.check_rounded,
          onPressed: _isSubmitting || rows.isEmpty ? null : _submitAll,
        ),
        gap,
        const StockChanges(),
      ],
    );
  }

  List<Widget> _deskCells(
    BuildContext context,
    _BulkRow row,
    List<String> places,
  ) {
    final product = row.product!;
    final came = int.tryParse(row.qtyController.text) ?? 0;
    final now = product.formatQuantity(product.quantity);
    return [
      GoodsName(
        product.name,
        line: came > 0
            ? '$now now, ${product.formatQuantity(product.quantity + came)} '
                  'after'
            : '$now now',
      ),
      LineHowMany(
        controller: row.qtyController,
        focusNode: row.qtyFocus,
        product: product,
        onChanged: () => setState(() {}),
        onDone: searchFocus.requestFocus,
        validator: (v) => (int.tryParse(v ?? '') ?? 0) <= 0 ? '' : null,
      ),
      DropdownButtonFormField<String>(
        initialValue: row.location,
        isExpanded: true,
        decoration: const InputDecoration(
          isDense: true,
          hintText: 'Choose a place',
          contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          errorStyle: TextStyle(fontSize: 0, height: .01),
        ),
        items: _placeItems(places),
        onChanged: (v) => setState(() => row.location = v),
        validator: (v) => v == null || v.isEmpty ? '' : null,
      ),
    ];
  }

  static List<DropdownMenuItem<String>> _placeItems(List<String> places) => [
    for (final place in places)
      DropdownMenuItem(
        value: place,
        child: Text(place, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
  ];

  void _allGoTo(String? place) => setState(() {
    _place = place;
    if (place == null) return;
    for (final row in _rows) {
      row.location = place;
    }
  });

  /// What is there already for the same place is not put there twice: the cursor
  /// goes to its number.
  void _typedProduct(ProductModel product) {
    final fresh = _newRow();
    var row = _rows
        .where(
          (r) => r.product?.id == product.id && r.location == fresh.location,
        )
        .firstOrNull;
    if (row != null) {
      fresh.dispose();
    } else {
      row = fresh..product = product;
      setState(() {
        // The form of a phone starts with an empty line.
        final empty = _rows.where((r) => r.product == null).toList();
        for (final r in empty) {
          _rows.remove(r);
          r.dispose();
        }
        _rows.add(fresh);
      });
    }
    cursorTo(row.qtyFocus);
  }

  void _takeOut(_BulkRow row) {
    if (_rows.length > 1) return _removeRow(_rows.indexOf(row));
    setState(() {
      _rows
        ..remove(row)
        ..add(_newRow());
      row.dispose();
    });
  }

  /// Wide enough for one item on one line, and not wider.
  static const double _maxWidth = 960;

  Widget _buildRow(
    BuildContext context,
    int index,
    List<String> locations, {
    required bool oneLine,
    required bool stacked,
  }) {
    final row = _rows[index];
    final product = row.product;
    final remove = _rows.length > 1
        ? IconButton(
            icon: const Icon(Icons.close_rounded, size: 20),
            onPressed: _isSubmitting ? null : () => _removeRow(index),
            tooltip: 'Remove row',
          )
        : null;
    final what = product == null
        ? EntityPickerField(
            label: 'Item ${index + 1}',
            icon: Icons.inventory_2_rounded,
            placeholder: 'Tap to select a product',
            onTap: () => _showProductPicker(row),
          )
        : InkWell(
            onTap: () => _showProductPicker(row),
            borderRadius: BorderRadius.circular(AppTheme.radiusMD),
            child: Row(
              children: [
                ProductAvatar.of(product),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        product.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          height: 1.25,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.textPri(context),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${product.formatQuantity(product.quantity)} now',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: AppTheme.textSec(context),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  Icons.unfold_more_rounded,
                  size: 18,
                  color: AppTheme.iconMute(context),
                ),
              ],
            ),
          );
    final howMany = product != null && product.hasPackUnit
        ? PackQuantityField(
            controller: row.qtyController,
            unitsPerPack: product.unitsPerPack,
            packUnit: product.packUnit,
            baseUnit: product.baseUnit,
            label: 'How many *',
            dense: true,
            validator: (v) =>
                (int.tryParse(v ?? '') ?? 0) <= 0 ? 'Enter how many' : null,
          )
        : TextFormField(
            controller: row.qtyController,
            decoration: InputDecoration(
              labelText: 'How many *',
              suffixText: product?.baseUnit,
              isDense: true,
            ),
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            validator: (v) {
              if (v == null || v.isEmpty) {
                return 'Enter how many';
              }
              final qty = int.tryParse(v);
              if (qty == null || qty <= 0) {
                return 'Enter 1 or more';
              }
              return null;
            },
          );
    final where = DropdownButtonFormField<String>(
      initialValue: row.location,
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'Location *', isDense: true),
      items: _placeItems(locations),
      onChanged: (v) => setState(() => row.location = v),
      validator: (v) {
        if (v == null || v.isEmpty) {
          return 'Choose a place';
        }
        return null;
      },
    );

    return GlassPanel(
      useContentVariant: true,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      child: oneLine
          ? Row(
              // The picker has its name on top; the fields stand beside its box.
              crossAxisAlignment: product == null
                  ? CrossAxisAlignment.end
                  : CrossAxisAlignment.center,
              children: [
                Expanded(flex: 5, child: what),
                const SizedBox(width: 14),
                Expanded(flex: 4, child: howMany),
                const SizedBox(width: 12),
                Expanded(flex: 3, child: where),
                ?remove,
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: what),
                    ?remove,
                  ],
                ),
                const SizedBox(height: 14),
                if (stacked || (product?.hasPackUnit ?? false)) ...[
                  howMany,
                  const SizedBox(height: 12),
                  where,
                ] else
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 12,
                    children: [
                      Expanded(child: howMany),
                      Expanded(child: where),
                    ],
                  ),
              ],
            ),
    );
  }

  Widget _buildActionBar() {
    final side = Responsive.horizontalPadding(context);
    return BottomActionBar(
      maxWidth: _maxWidth + side * 2,
      child: Padding(
        padding: EdgeInsets.fromLTRB(side, 10, side, 16),
        child: ShimmerButton(
          label: _isSubmitting
              ? 'Saving…'
              : _rows.length == 1
              ? 'Save 1 item'
              : 'Save all ${_rows.length} items',
          icon: Icons.check_rounded,
          onPressed: _isSubmitting ? null : _submitAll,
        ),
      ),
    );
  }
}
