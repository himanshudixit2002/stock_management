import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/entity_picker_field.dart';
import '../../widgets/form_section.dart';
import '../../config/routes.dart';
import '../../models/product_model.dart';
import '../../providers/product_provider.dart';
import '../../providers/stock_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/vendor_provider.dart';
import '../../config/theme.dart';
import '../../utils/dialogs.dart';
import '../../utils/unit_conversion.dart';
import '../../utils/responsive.dart';
import '../../widgets/app_bar_title_row.dart';
import '../../widgets/animations.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/quantity_stepper.dart';
import '../../widgets/searchable_picker.dart';
import '../../widgets/product_picker.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/record_card.dart';
import '../../widgets/success_overlay.dart';
import '../../config/permissions.dart';
import '../../widgets/permission_gate.dart';
import '../../models/stock_hold_model.dart';
import '../../utils/validators.dart';
import '../pos/widgets/pos_ui.dart';
import 'stock_words.dart';
import 'widgets/stock_desk.dart';

class StockOutScreen extends StatefulWidget {
  final ProductModel? product;
  final HoldActionArgs? holdAction;

  const StockOutScreen({super.key, this.product, this.holdAction});

  @override
  State<StockOutScreen> createState() => _StockOutScreenState();
}

class _StockOutScreenState extends State<StockOutScreen> with StockByKeys {
  var _formKey = GlobalKey<FormState>();
  bool _submitted = false;
  final _quantityController = TextEditingController();
  final _reasonController = TextEditingController();
  final _locationController = TextEditingController();

  ProductModel? _selectedProduct;
  String _selectedLocation = '';
  String _selectedVendorId = '';
  String _selectedVendorName = '';
  bool _isLoading = false;

  /// Where the last one left from, on a computer. It is chosen again when the
  /// next product is there too.
  String? _keptPlace;

  /// When set, the screen is despatching units directly from this hold
  /// (reduces both held reservation and on-hand stock).
  StockHoldModel? _fromHold;

  /// Max quantity allowed for the current operation. When despatching from a
  /// hold this is the hold's remaining qty capped by what can leave the chosen
  /// despatch location; otherwise it is the unheld available stock.
  int get _maxQty {
    final hold = _fromHold;
    if (hold == null) return _availableAtLocation;
    if (_selectedLocation.isEmpty) return hold.remainingQuantity;
    return math.min(
      hold.remainingQuantity,
      _selectedProduct?.freeAt(_selectedLocation, hold) ?? 0,
    );
  }

  bool get _hasUnsavedChanges =>
      _quantityController.text.trim().isNotEmpty ||
      _locationController.text.trim().isNotEmpty ||
      _reasonController.text.trim().isNotEmpty ||
      (_selectedProduct != null && widget.product == null);

  int get _availableAtLocation {
    if (_selectedProduct == null || _selectedLocation.isEmpty) return 0;
    return _selectedProduct!.freeAt(_selectedLocation);
  }

  /// Where stock can go out of. What is kept aside in one place leaves from
  /// there, whatever is chosen here. What is kept aside without a place may
  /// leave from any that has the goods.
  List<String> get _placeOptions {
    final hold = _fromHold;
    if (hold != null && hold.hasLocation) return [hold.location];
    final product = _selectedProduct;
    if (product == null) return const [];
    return [
      for (final MapEntry(key: place, value: count)
          in product.locationQuantities.entries)
        if (hold == null ? product.freeAt(place) > 0 : count > 0) place,
    ];
  }

  /// The place, when there is no choice to make.
  String get _onlyPlace {
    final places = _placeOptions;
    return places.singleOrNull ??
        (places.contains(_keptPlace) ? _keptPlace! : '');
  }

  @override
  void initState() {
    super.initState();
    _selectedProduct = widget.product;
    _fromHold = widget.holdAction?.hold;
    _selectedLocation = _onlyPlace;
    if (_fromHold case final hold?) {
      _quantityController.text = '${hold.remainingQuantity}';
    }
    if (_selectedProduct != null || _fromHold != null) {
      cursorAfterProduct(() => _selectedLocation.isEmpty);
    }
  }

  @override
  void dispose() {
    _quantityController.dispose();
    _reasonController.dispose();
    _locationController.dispose();
    super.dispose();
  }

  Future<bool> _confirmStockOut(int qty) async {
    return showConfirmDialog(
      context,
      title: 'Confirm Stock Out',
      message:
          'Remove ${_selectedProduct?.formatQuantity(qty) ?? "$qty pcs"} of "${_selectedProduct?.name}" from $_selectedLocation?\n\n'
          'You cannot undo this.',
      confirmLabel: 'Confirm',
      icon: Icons.outbox_rounded,
      iconColor: AppTheme.primaryColor,
    );
  }

  Future<bool> _confirmLargeQuantity(int qty) async {
    if (qty <= 100) return true;
    return showConfirmDialog(
      context,
      title: 'Large Quantity',
      message: 'Remove $qty items? Check that this is right.',
      confirmLabel: 'Confirm',
      iconColor: AppTheme.warningColor,
      confirmColor: AppTheme.primary(context),
    );
  }

  Future<void> _removeStock() async {
    if (_isLoading) return;
    setState(() => _submitted = true);
    if (!_formKey.currentState!.validate()) return;
    if (_selectedProduct == null) {
      showErrorSnackBar(context, 'Choose the product first.');
      return;
    }
    if (_selectedLocation.isEmpty) {
      showErrorSnackBar(context, 'Choose the place first.');
      return;
    }

    final qty = int.tryParse(_quantityController.text);
    if (qty == null || qty <= 0) return;
    if (!await yesByEnter(context, () => _confirmStockOut(qty)) || !mounted) {
      return;
    }
    if (!await yesByEnter(context, () => _confirmLargeQuantity(qty)) ||
        !mounted) {
      return;
    }

    setState(() => _isLoading = true);

    final user = context.read<AuthProvider>().currentUser;
    if (user == null) {
      setState(() => _isLoading = false);
      if (mounted) {
        showErrorSnackBar(context, 'You are signed out. Sign in again.');
      }
      return;
    }
    final stockProvider = context.read<StockProvider>();
    final bool success;
    if (_fromHold != null) {
      success = await stockProvider.dispatchHoldQuantity(
        holdId: _fromHold!.id,
        quantity: qty,
        userId: user.uid,
        userName: user.name,
        location: _selectedLocation,
        reason: _reasonController.text.trim().isNotEmpty
            ? _reasonController.text.trim()
            : 'Sent from kept-aside stock${_fromHold!.challanNumber.isNotEmpty ? ' (Challan ${_fromHold!.challanNumber})' : ''}',
      );
    } else {
      success = await stockProvider.removeStock(
        expectedBaseUnit: _selectedProduct!.baseUnit,
        productId: _selectedProduct!.id,
        productName: _selectedProduct!.name,
        quantity: qty,
        location: _selectedLocation,
        userId: user.uid,
        userName: user.name,
        reason: _reasonController.text.trim(),
        vendorId: _selectedVendorId,
        vendorName: _selectedVendorName,
      );
    }

    if (!mounted) return;
    setState(() => _isLoading = false);

    if (success) {
      context.read<ProductProvider>().refreshProducts();
      HapticFeedback.mediumImpact();
      final product = _selectedProduct!;
      // Left to sell, which is what "low" means in the lists too. What was kept
      // aside was not for sale before either.
      final left = product.availableQuantity - (_fromHold == null ? qty : 0);
      // On a computer it is ready for the next product at once.
      final next =
          widget.product == null &&
          widget.holdAction == null &&
          FormSides.fitsIn(context);
      _keptPlace = next ? _selectedLocation : null;
      _quantityController.clear();
      _reasonController.clear();
      _locationController.clear();
      setState(() {
        if (next || (widget.product == null && _fromHold == null)) {
          _selectedProduct = null;
        }
        _selectedLocation = '';
        _selectedVendorId = '';
        _selectedVendorName = '';
        _submitted = false;
        _fromHold = null;
        _formKey = GlobalKey<FormState>();
      });
      if (next) {
        showSaved(
          context,
          'Removed ${product.formatQuantity(qty)} of ${product.name}.',
        );
        // The note about the last one is about the last one.
        ScaffoldMessenger.of(context).clearMaterialBanners();
        cursorTo(searchFocus);
      } else {
        showSuccessOverlay(context, message: 'Stock removed');
      }
      if (left <= product.lowStockThreshold) {
        _showLowStockBanner(context, product, left);
      }
    } else {
      showErrorSnackBar(
        context,
        context.read<StockProvider>().errorMessage ?? 'Could not remove stock',
      );
    }
  }

  void _showLowStockBanner(
    BuildContext context,
    ProductModel product,
    int left,
  ) {
    // It can outlive this page, so it must not go through its context.
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    messenger.showMaterialBanner(
      MaterialBanner(
        backgroundColor: AppTheme.card(context),
        leading: ProductAvatar.of(product, size: 40),
        content: Text(
          '${product.name} is ${left <= 0 ? 'finished' : 'running low'}. '
          'Order more?',
        ),
        actions: [
          TextButton(
            onPressed: messenger.hideCurrentMaterialBanner,
            child: const Text('Not now'),
          ),
          TextButton(
            onPressed: () {
              messenger.hideCurrentMaterialBanner();
              navigator.pushNamed(AppRoutes.createPurchaseOrder);
            },
            child: const Text('Order more'),
          ),
        ],
      ),
    );
  }

  Future<void> _pickProduct(List<ProductModel> products) async {
    final p = await showProductPicker(
      context: context,
      products: products,
      selectedProductId: _selectedProduct?.id,
    );
    if (p == null || !mounted) return;
    await _take(p);
  }

  Future<void> _take(ProductModel p) async {
    setState(() {
      _selectedProduct = p;
      _fromHold = null;
      _selectedLocation = _onlyPlace;
      _locationController.clear();
    });
    await _maybePromptDespatchFromHeld(p);
  }

  /// Typed or scanned right in the page, on a computer.
  Future<void> _typedProduct(ProductModel p) async {
    await _take(p);
    cursorAfterProduct(() => _selectedLocation.isEmpty);
  }

  void _otherProduct() {
    setState(() {
      _selectedProduct = null;
      _fromHold = null;
      _selectedLocation = '';
    });
    cursorTo(searchFocus);
  }

  /// Only manual holds can be despatched directly here. Sales-order holds must
  /// be dispatched from the order so its status/dispatched qty stays in sync.
  List<StockHoldModel> _manualHolds(StockProvider stock, String productId) => [
    for (final hold in stock.activeHoldsForProduct(productId))
      if (hold.isManual) hold,
  ];

  /// If the picked product has held stock, offer to despatch directly from a
  /// hold (by challan) instead of a normal stock out.
  Future<void> _maybePromptDespatchFromHeld(ProductModel product) async {
    final manualHolds = _manualHolds(context.read<StockProvider>(), product.id);
    if (manualHolds.isEmpty || !mounted) return;
    final totalHeld = manualHolds.fold<int>(
      0,
      (s, h) => s + h.remainingQuantity,
    );
    final yes = await showConfirmDialog(
      context,
      title: 'Send from kept-aside stock?',
      message:
          '${product.formatQuantity(totalHeld)} of ${product.name} are kept '
          'aside${manualHolds.length == 1 ? '' : ' on ${manualHolds.length} challans'}. '
          'Send from those?',
      confirmLabel: 'Yes, from those',
      cancelLabel: 'No, other stock',
      icon: Icons.lock_clock_rounded,
      iconColor: AppTheme.warningColor,
      confirmColor: AppTheme.primary(context),
    );
    if (!yes || !mounted) return;
    await _chooseHoldToDespatch(manualHolds);
  }

  Future<void> _chooseHoldToDespatch(List<StockHoldModel> holds) async {
    StockHoldModel? picked;
    if (holds.length == 1) {
      picked = holds.first;
    } else {
      final pickedId = await showSearchablePicker(
        context: context,
        title: 'Select Challan',
        items: holds
            .map(
              (h) => PickerItem(
                value: h.id,
                label: h.challanNumber.isEmpty
                    ? 'No challan'
                    : 'Challan ${h.challanNumber}',
                subtitle: [
                  if (h.hasLocation) h.location,
                  '${h.remainingQuantity} kept aside',
                ].join(', '),
                leading: const ToyBlock(
                  icon: Icons.receipt_long_rounded,
                  color: AppTheme.warningColor,
                  size: 36,
                ),
              ),
            )
            .toList(),
      );
      if (pickedId == null || !mounted) return;
      picked = holds.firstWhere((h) => h.id == pickedId);
    }
    setState(() {
      _fromHold = picked;
      _selectedLocation = _onlyPlace;
      _quantityController.text = '${picked!.remainingQuantity}';
    });
  }

  void _exitHoldMode() {
    setState(() {
      _fromHold = null;
      _quantityController.clear();
      _selectedLocation = _onlyPlace;
    });
  }

  /// The product was converted to count in another unit while this form was
  /// open, so a quantity typed against the old unit no longer means what it
  /// did. Clear it rather than save it in the new one.
  void _unitsChanged(ProductModel fresh) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _quantityController.clear();
      showInfoSnackBar(
        context,
        '${fresh.name} is now counted in ${fresh.baseUnit}. '
        'Enter the quantity again.',
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.stockOut,
      featureName: 'Stock Out',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final productProvider = context.watch<ProductProvider>();
    final allProducts = productProvider.analyticsProducts;
    final stockProvider = context.watch<StockProvider>();

    // Resolve the product for a hold deep-link (Despatch from dashboard).
    if (_fromHold != null && _selectedProduct == null) {
      _selectedProduct = allProducts.cast<ProductModel?>().firstWhere(
        (p) => p!.id == _fromHold!.productId,
        orElse: () => null,
      );
      if (_selectedProduct != null) _selectedLocation = _onlyPlace;
    }

    // Keep _selectedProduct in sync with provider data
    if (_selectedProduct != null) {
      final fresh = allProducts.cast<ProductModel?>().firstWhere(
        (p) => p!.id == _selectedProduct!.id,
        orElse: () => null,
      );
      if (fresh != null && fresh != _selectedProduct) {
        if (!sameLabel(fresh.baseUnit, _selectedProduct!.baseUnit)) {
          _unitsChanged(fresh);
        }
        _selectedProduct = fresh;
      }
    }

    final products = [
      for (final p in allProducts)
        if (p.locationQuantities.keys.any((place) => p.freeAt(place) > 0) ||
            // All of it is kept aside. It can be sent from there, so it must be
            // found here too.
            (p.quantity > 0 && _manualHolds(stockProvider, p.id).isNotEmpty))
          p,
    ];

    final locationOptions = _placeOptions;
    // After each change they are loaded again, and for a moment there are none.
    final loading = allProducts.isEmpty && productProvider.isLoading;

    if (allProducts.isEmpty && !loading) {
      return PageScaffold(
        appBar: AppBar(
          title: AppBarTitleRow(
            icon: Icons.remove_circle_rounded,
            color: AppTheme.primaryColor,
            title: 'Stock Out',
          ),
        ),
        body: EmptyStateWidget(
          icon: Icons.inventory_2_rounded,
          title: 'No Products Yet',
          subtitle: 'Add your first product to start sending stock.',
          buttonText: 'Add Product',
          onButtonPressed: () {
            Navigator.pushNamed(context, AppRoutes.addProduct);
          },
        ),
      );
    }

    if (products.isEmpty && _fromHold == null && !loading) {
      return PageScaffold(
        appBar: AppBar(
          title: AppBarTitleRow(
            icon: Icons.remove_circle_rounded,
            color: AppTheme.primaryColor,
            title: 'Stock Out',
          ),
        ),
        body: EmptyStateWidget(
          icon: Icons.inventory_2_outlined,
          title: 'No Stock Available',
          subtitle: 'You have no stock. Add stock first.',
          buttonText: 'Go to Stock In',
          onButtonPressed: () =>
              Navigator.pushReplacementNamed(context, AppRoutes.stockIn),
        ),
      );
    }

    final product = _selectedProduct;
    final holdCard = switch (_fromHold) {
      final hold? => RecordCard(
        leading: const ToyBlock(
          icon: Icons.lock_clock_rounded,
          color: AppTheme.warningColor,
          size: 44,
        ),
        title: 'Kept-aside stock',
        subtitle: [
          hold.challanNumber.isEmpty
              ? 'No challan'
              : 'Challan ${hold.challanNumber}',
          product?.formatQuantity(hold.remainingQuantity) ??
              '${hold.remainingQuantity}',
          if (hold.hasLocation) hold.location,
        ].join(', '),
        trailing: TextButton(
          onPressed: _exitHoldMode,
          child: const Text('Cancel'),
        ),
      ),
      null => null,
    };
    final what = FormSection(
      title: 'What goes out',
      icon: Icons.inventory_2_rounded,
      children: [
        if (product == null)
          EntityPickerField(
            label: 'Product *',
            icon: Icons.inventory_2_rounded,
            placeholder: 'Tap to select a product',
            errorText: _submitted ? 'Choose the product that goes out' : null,
            onTap: () => _pickProduct(products),
          )
        else
          RecordCard(
            leading: ProductAvatar.of(product),
            title: product.name,
            subtitle: product.placesLine,
            trailing: Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Icon(
                Icons.unfold_more_rounded,
                size: 18,
                color: AppTheme.iconMute(context),
              ),
            ),
            footer: Padding(
              padding: const EdgeInsets.only(right: 10),
              child: StockMeter.of(product),
            ),
            onTap: () => _pickProduct(products),
          ),
        ?holdCard,
      ],
    );

    /// Said in place of the places, when there is none to choose.
    final noPlace = [
      if (product == null)
        Text(
          'Choose the product first.',
          style: Theme.of(context).textTheme.bodyMedium,
        )
      else if (locationOptions.isEmpty) ...[
        Text(
          product.noPlaceLine,
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: AppTheme.danger(context)),
        ),
        if (_manualHolds(stockProvider, product.id) case final holds
            when holds.isNotEmpty)
          OutlinedButton(
            onPressed: () => _chooseHoldToDespatch(holds),
            child: const Text('Send what is kept aside'),
          ),
      ],
    ];
    final where = FormSection(
      title: 'Where from',
      icon: Icons.location_on_rounded,
      accent: AppTheme.infoColor,
      index: 1,
      children: [
        ...noPlace,
        if (noPlace.isEmpty)
          _buildLocationField(context, product!, locationOptions),
      ],
    );
    final howMany = FormSection(
      title: 'How many',
      icon: Icons.indeterminate_check_box_rounded,
      index: 2,
      children: [
        QuantityStepper(
          controller: _quantityController,
          unitsPerPack: _selectedProduct?.unitsPerPack ?? 1,
          packUnit: _selectedProduct?.packUnit ?? 'box',
          baseUnit: _selectedProduct?.baseUnit ?? 'pcs',
          validator: _quantityError,
        ),
        TextFormField(
          controller: _reasonController,
          textInputAction: TextInputAction.done,
          decoration: const InputDecoration(
            labelText: 'Reason (optional)',
            hintText: 'e.g., Sold to customer, Returned',
          ),
          maxLines: 2,
        ),
        // What is sent from kept-aside stock is saved without a supplier.
        if (_fromHold == null &&
            context.watch<SettingsProvider>().vendorsEnabled)
          _buildVendorField(context),
      ],
    );
    final save = ValueListenableBuilder<TextEditingValue>(
      valueListenable: _quantityController,
      builder: (context, value, _) {
        final qty = int.tryParse(value.text) ?? 0;
        final exceedsStock = qty > _maxQty;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // A grey button alone does not say what is wrong.
            if (exceedsStock) ...[
              PosNotice(_tooMany(product), tone: PosTone.warning),
              const SizedBox(height: 12),
            ],
            ShimmerButton(
              label: _isLoading
                  ? 'Saving…'
                  : _fromHold != null
                  ? 'Send stock'
                  : 'Remove Stock',
              icon: _fromHold != null
                  ? Icons.local_shipping_rounded
                  : Icons.check_rounded,
              onPressed:
                  _isLoading ||
                      exceedsStock ||
                      (product != null && locationOptions.isEmpty)
                  ? null
                  : _removeStock,
            ),
          ],
        );
      },
    );
    final side = Responsive.horizontalPadding(context);
    // The page goes on behind the phone's own buttons. The last one of the form
    // must stand clear of them.
    final phoneBar = MediaQuery.paddingOf(context).bottom;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final canLeave = await confirmDiscardChanges(
          context,
          hasChanges: _hasUnsavedChanges,
        );
        if (canLeave && context.mounted) {
          Navigator.of(context).pop();
        }
      },
      child: GestureDetector(
        onTap: () {
          FocusScope.of(context).unfocus();
          if (_submitted) {
            _formKey.currentState?.clearError();
            setState(() => _submitted = false);
          }
        },
        child: PageScaffold(
          maxWidth: FormSides.widest,
          appBar: AppBar(
            title: AppBarTitleRow(
              icon: Icons.remove_circle_rounded,
              color: AppTheme.primaryColor,
              title: 'Stock Out',
            ),
          ),
          body: FormSides.fitsIn(context)
              ? _buildDesk(
                  context,
                  lastKnown(products),
                  locationOptions,
                  holdCard: holdCard,
                  noPlace: noPlace,
                  save: save,
                )
              : SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.fromLTRB(side, 12, side, 32 + phoneBar),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: Responsive.formMaxWidth(context),
                      ),
                      child: Form(
                        key: _formKey,
                        autovalidateMode: _submitted
                            ? AutovalidateMode.onUserInteraction
                            : AutovalidateMode.disabled,
                        // Side by side the whole job is in view on a laptop.
                        child: Responsive.isDesktop(context)
                            ? Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                spacing: 16,
                                children: [
                                  Expanded(
                                    child: Column(children: [what, where]),
                                  ),
                                  Expanded(
                                    child: Column(children: [howMany, save]),
                                  ),
                                ],
                              )
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [what, where, howMany, save],
                              ),
                      ),
                    ),
                  ),
                ),
        ),
      ),
    );
  }

  /// On a computer: type the product, how many, Enter, and the next one.
  Widget _buildDesk(
    BuildContext context,
    List<ProductModel> products,
    List<String> places, {
    required Widget? holdCard,
    required List<Widget> noPlace,
    required Widget save,
  }) {
    const gap = SizedBox(height: 14);
    final product = _selectedProduct;
    final label = _fromHold == null ? 'Where from *' : 'Send from *';
    return Form(
      key: _formKey,
      autovalidateMode: _submitted
          ? AutovalidateMode.onUserInteraction
          : AutovalidateMode.disabled,
      child: FormSides(
        main: [
          DeskPanel(
            title: 'What goes out',
            children: [
              StockProductField(
                product: product,
                products: products,
                focusNode: searchFocus,
                onPicked: _typedProduct,
                onClear: _otherProduct,
                error: _submitted ? 'Choose the product that goes out' : null,
              ),
              ?holdCard,
              if (noPlace.isNotEmpty)
                DeskLabel(
                  label,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 10,
                    children: noPlace,
                  ),
                )
              else
                StockPlaces(
                  label: label,
                  places: places,
                  chosen: _selectedLocation,
                  focusNode: placeFocus,
                  line: (place) =>
                      product.formatQuantity(product.freeAt(place, _fromHold)),
                  onChosen: (place) {
                    setState(() => _selectedLocation = place ?? '');
                    if (place != null) quantityFocus.requestFocus();
                  },
                  onNew: _fromHold == null
                      ? () => _newPlace(context.read<SettingsProvider>())
                      : null,
                  help: _selectedLocation.isEmpty
                      ? null
                      : '${product!.formatQuantity(_maxQty)} can leave here',
                  error: _submitted && _selectedLocation.isEmpty
                      ? 'Choose the place'
                      : null,
                  many: _buildLocationField(context, product!, places),
                ),
              StockHowMany(
                controller: _quantityController,
                focusNode: quantityFocus,
                product: product,
                validator: _quantityError,
                onDone: _removeStock,
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 14,
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _reasonController,
                      onFieldSubmitted: (_) => _removeStock(),
                      decoration: const InputDecoration(
                        labelText: 'Reason (optional)',
                        hintText: 'e.g., Sold to customer, Returned',
                      ),
                    ),
                  ),
                  if (_fromHold == null &&
                      context.watch<SettingsProvider>().vendorsEnabled)
                    Expanded(child: _buildVendorField(context)),
                ],
              ),
            ],
          ),
        ],
        side: [
          ListenableBuilder(
            listenable: _quantityController,
            builder: (context, _) => StockAhead(
              product: product,
              change: {
                if (_selectedLocation.isNotEmpty)
                  _selectedLocation:
                      -(int.tryParse(_quantityController.text) ?? 0),
              },
            ),
          ),
          gap,
          save,
          gap,
          StockChanges(product: product),
        ],
      ),
    );
  }

  String? _quantityError(String? value) {
    if (value == null || value.isEmpty) {
      return 'Enter quantity';
    }
    final qty = int.tryParse(value);
    if (qty == null || qty <= 0) {
      return 'Enter a valid quantity';
    }
    return qty > _maxQty ? _tooMany(_selectedProduct) : null;
  }

  Future<void> _newPlace(SettingsProvider settingsProvider) async {
    final newName = await showAddNameDialog(
      context,
      title: 'Add new location',
      labelText: 'Location name',
      hint: 'e.g. Main Warehouse',
      validator: validateLocationName,
      onAdd: (name) => settingsProvider.addLocation(name),
    );
    if (newName != null && mounted) {
      setState(() => _selectedLocation = newName);
    }
  }

  /// What is wrong when more is asked for than [_maxQty].
  String _tooMany(ProductModel? product) {
    if (product == null) return 'Choose the product first.';
    if (_fromHold case final hold?) {
      return _maxQty < hold.remainingQuantity
          ? product.onlyFrom(_selectedLocation, hold)
          : 'Only ${product.formatQuantity(_maxQty)} kept aside.';
    }
    if (_placeOptions.isEmpty) return product.noPlaceLine;
    return _selectedLocation.isEmpty
        ? 'Choose the place first.'
        : product.onlyFrom(_selectedLocation);
  }

  /// Where it goes out of. A hold may go out of any place that has the stock.
  Widget _buildLocationField(
    BuildContext context,
    ProductModel product,
    List<String> options,
  ) {
    final holdMode = _fromHold != null;
    return GestureDetector(
      onTap: () async {
        final settingsProvider = context.read<SettingsProvider>();
        final result = await showSearchablePicker(
          context: context,
          title: holdMode ? 'Send from' : 'Location',
          selectedValue: _selectedLocation.isEmpty ? null : _selectedLocation,
          addNewLabel: holdMode ? null : 'Add new location',
          addNewValue: holdMode ? null : '__create_new__',
          items: options.map((loc) {
            return PickerItem(
              value: loc,
              label: loc,
              subtitle: product.thereNow(loc, _fromHold),
              leading: const ToyBlock(
                icon: Icons.location_on_rounded,
                color: AppTheme.infoColor,
                size: 36,
              ),
            );
          }).toList(),
        );
        if (result == null || !context.mounted) return;
        if (result == '__create_new__') {
          await _newPlace(settingsProvider);
        } else {
          setState(() => _selectedLocation = result);
        }
      },
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: holdMode ? 'Send from *' : 'Location *',
          prefixIcon: const Icon(Icons.location_on_rounded),
          suffixIcon: _selectedLocation.isNotEmpty
              ? IconButton(
                  tooltip: 'Clear location',
                  icon: const Icon(Icons.close_rounded, size: 18),
                  onPressed: () => setState(() => _selectedLocation = ''),
                )
              : const Icon(Icons.arrow_drop_down),
          helperText: _selectedLocation.isEmpty
              ? null
              : '${product.formatQuantity(_maxQty)} can leave here',
          errorText: _submitted && _selectedLocation.isEmpty
              ? 'Choose the place'
              : null,
        ),
        child: Text(
          _selectedLocation.isNotEmpty
              ? _selectedLocation
              : holdMode
              ? 'Choose the place to send from'
              : 'Select location',
          style: TextStyle(
            color: _selectedLocation.isNotEmpty
                ? AppTheme.textPri(context)
                : AppTheme.textSec(context),
          ),
        ),
      ),
    );
  }

  Widget _buildVendorField(BuildContext context) {
    final vendorProvider = context.watch<VendorProvider>();
    final activeVendors = vendorProvider.activeVendors;
    final chosen = _selectedVendorName.isNotEmpty;
    return GestureDetector(
      onTap: () async {
        final result = await showSearchablePicker(
          context: context,
          title: 'Supplier',
          selectedValue: _selectedVendorId.isEmpty ? null : _selectedVendorId,
          items: activeVendors
              .map(
                (v) => PickerItem(
                  value: v.id,
                  label: v.name,
                  leading: LetterBlock(v.name, size: 36),
                ),
              )
              .toList(),
        );
        if (result != null && mounted) {
          final v = vendorProvider.getVendorById(result);
          setState(() {
            _selectedVendorId = result;
            _selectedVendorName = v?.name ?? '';
          });
        }
      },
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: 'Supplier (optional)',
          prefixIcon: chosen
              ? Padding(
                  padding: const EdgeInsets.all(8),
                  child: LetterBlock(_selectedVendorName, size: 32),
                )
              : const Icon(Icons.local_shipping_rounded),
          suffixIcon: _selectedVendorId.isNotEmpty
              ? IconButton(
                  tooltip: 'Clear supplier',
                  icon: const Icon(Icons.close_rounded, size: 18),
                  onPressed: () => setState(() {
                    _selectedVendorId = '';
                    _selectedVendorName = '';
                  }),
                )
              : const Icon(Icons.arrow_drop_down),
        ),
        child: Text(
          chosen ? _selectedVendorName : 'Select supplier',
          style: TextStyle(
            color: chosen
                ? AppTheme.textPri(context)
                : AppTheme.textSec(context),
          ),
        ),
      ),
    );
  }
}
