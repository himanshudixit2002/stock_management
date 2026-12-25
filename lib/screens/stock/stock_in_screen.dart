// ignore_for_file: use_build_context_synchronously
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/entity_picker_field.dart';
import '../../widgets/form_section.dart';
import '../../models/product_model.dart';
import '../../providers/product_provider.dart';
import '../../providers/stock_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/vendor_provider.dart';
import '../../config/theme.dart';
import '../../utils/default_location.dart';
import '../../utils/dialogs.dart';
import '../../utils/unit_conversion.dart';
import '../../utils/responsive.dart';
import '../../widgets/app_bar_title_row.dart';
import '../../widgets/animations.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/quantity_stepper.dart';
import '../../widgets/success_overlay.dart';
import '../../widgets/searchable_picker.dart';
import '../../widgets/product_picker.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/record_card.dart';
import '../../config/routes.dart';
import '../../config/permissions.dart';
import '../../widgets/permission_gate.dart';
import '../../utils/validators.dart';
import '../bills/bill_scan_flow.dart';
import 'stock_words.dart';
import 'widgets/stock_desk.dart';

class StockInScreen extends StatefulWidget {
  final ProductModel? product;

  const StockInScreen({super.key, this.product});

  @override
  State<StockInScreen> createState() => _StockInScreenState();
}

class _StockInScreenState extends State<StockInScreen> with StockByKeys {
  var _formKey = GlobalKey<FormState>();
  bool _submitted = false;
  final _quantityController = TextEditingController();
  final _reasonController = TextEditingController();

  ProductModel? _selectedProduct;
  String? _selectedLocation;

  /// Filled in by the form because there is only one place.
  String? _givenPlace;

  /// Where the last one went, on a computer. A delivery goes to one place, and
  /// it stays chosen for the next product.
  String? _keptPlace;
  String _selectedVendorId = '';
  String _selectedVendorName = '';
  bool _isLoading = false;

  bool get _hasUnsavedChanges =>
      _quantityController.text.trim().isNotEmpty ||
      (_selectedLocation != null &&
          _selectedLocation != _givenPlace &&
          _selectedLocation != _keptPlace) ||
      _reasonController.text.trim().isNotEmpty ||
      (_selectedProduct != null && widget.product == null);

  @override
  void initState() {
    super.initState();
    _selectedProduct = widget.product;
    _autoPopulateVendor();
    if (_selectedProduct != null) {
      cursorAfterProduct(() => _selectedLocation == null);
    }
  }

  void _autoPopulateVendor() {
    if (_selectedProduct != null &&
        _selectedProduct!.preferredVendorId.isNotEmpty) {
      _selectedVendorId = _selectedProduct!.preferredVendorId;
      _selectedVendorName = _selectedProduct!.preferredVendorName;
    }
  }

  @override
  void dispose() {
    _quantityController.dispose();
    _reasonController.dispose();
    super.dispose();
  }

  Future<bool> _confirmLargeQuantity(int qty) async {
    if (qty <= 100) return true;
    return showConfirmDialog(
      context,
      title: 'Large Quantity',
      message: 'Add $qty items? Check that this is right.',
      confirmLabel: 'Confirm',
      iconColor: AppTheme.warningColor,
      confirmColor: AppTheme.primary(context),
    );
  }

  Future<void> _addStock() async {
    if (_isLoading) return;
    setState(() => _submitted = true);
    if (!_formKey.currentState!.validate()) return;
    if (_selectedProduct == null) {
      showErrorSnackBar(context, 'Choose the product first.');
      return;
    }

    if (_selectedLocation == null || _selectedLocation!.isEmpty) {
      showErrorSnackBar(context, 'Choose the place first.');
      return;
    }

    final location = _selectedLocation!;

    final qty = int.tryParse(_quantityController.text);
    if (qty == null || qty <= 0) return;
    if (!await yesByEnter(context, () => _confirmLargeQuantity(qty))) return;
    if (!mounted) return;

    setState(() => _isLoading = true);

    final user = context.read<AuthProvider>().currentUser;
    if (user == null) {
      setState(() => _isLoading = false);
      if (mounted) {
        showErrorSnackBar(context, 'You are signed out. Sign in again.');
      }
      return;
    }
    final success = await context.read<StockProvider>().addStock(
      expectedBaseUnit: _selectedProduct!.baseUnit,
      productId: _selectedProduct!.id,
      productName: _selectedProduct!.name,
      quantity: qty,
      location: location,
      userId: user.uid,
      userName: user.name,
      reason: _reasonController.text.trim(),
      vendorId: _selectedVendorId,
      vendorName: _selectedVendorName,
    );

    if (!mounted) return;
    setState(() => _isLoading = false);

    if (success) {
      final productId = _selectedProduct!.id;
      final productName = _selectedProduct!.name;
      final added = _selectedProduct!.formatQuantity(qty);
      final quantity = qty;
      final undoLocation = location;
      final vendorId = _selectedVendorId;
      final vendorName = _selectedVendorName;
      final stockProvider = context.read<StockProvider>();
      final productProvider = context.read<ProductProvider>();
      final messenger = ScaffoldMessenger.of(context);
      final uid = user.uid;
      final userName = user.name;

      // This page closes itself after saving. "Undo" stays for longer, so it and
      // what came of it are told by the app and not by the page.
      final app = Navigator.of(context).context;
      // On a computer it is ready for the next product at once.
      final next = widget.product == null && FormSides.fitsIn(context);
      productProvider.refreshProducts();
      HapticFeedback.mediumImpact();
      _quantityController.clear();
      _reasonController.clear();
      setState(() {
        if (widget.product == null) _selectedProduct = null;
        _keptPlace = next ? location : null;
        _selectedLocation = _keptPlace;
        _selectedVendorId = '';
        _selectedVendorName = '';
        _submitted = false;
        _formKey = GlobalKey<FormState>();
      });
      messenger.hideCurrentSnackBar();
      if (next) {
        cursorTo(searchFocus);
      } else {
        showSuccessOverlay(context, message: 'Stock added');
      }
      Future.delayed(Duration(milliseconds: next ? 0 : 1300), () {
        if (!app.mounted) return;
        showUndoSnackBar(app, 'Added $added to $productName. Undo?', () async {
          final undone = await stockProvider.removeStock(
            productId: productId,
            productName: productName,
            quantity: quantity,
            location: undoLocation,
            userId: uid,
            userName: userName,
            reason: 'Undo stock-in',
            vendorId: vendorId,
            vendorName: vendorName,
          );
          messenger.hideCurrentSnackBar();
          if (undone) {
            productProvider.refreshProducts();
            if (app.mounted) {
              showSuccessSnackBar(app, 'Stock-in undone');
            }
          } else if (app.mounted) {
            // There was no else branch, so a failed undo just closed the
            // snackbar and looked like it had worked. It fails for a real
            // reason — most often the units were reserved by an order in the
            // meantime — and the user needs to know the stock is still there.
            showErrorSnackBar(
              app,
              stockProvider.errorMessage ?? 'Could not undo the stock-in.',
            );
          }
        });
      });
    } else {
      showErrorSnackBar(
        context,
        context.read<StockProvider>().errorMessage ?? 'Could not add stock',
      );
    }
  }

  Future<void> _pickProduct(List<ProductModel> products) async {
    final p = await showProductPicker(
      context: context,
      products: products,
      selectedProductId: _selectedProduct?.id,
    );
    if (p == null || !mounted) return;
    _take(p);
  }

  void _take(ProductModel p) => setState(() {
    _selectedProduct = p;
    if (p.preferredVendorId.isNotEmpty) {
      _selectedVendorId = p.preferredVendorId;
      _selectedVendorName = p.preferredVendorName;
    } else {
      _selectedVendorId = '';
      _selectedVendorName = '';
    }
  });

  /// Typed or scanned right in the page, on a computer.
  void _typedProduct(ProductModel p) {
    _take(p);
    cursorAfterProduct(() => _selectedLocation == null);
  }

  void _otherProduct() {
    setState(() => _selectedProduct = null);
    cursorTo(searchFocus);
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
      permission: AppPermissions.stockIn,
      featureName: 'Stock In',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final productProvider = context.watch<ProductProvider>();
    final products = productProvider.analyticsProducts;
    final settings = context.watch<SettingsProvider>();
    final settingsLocations = settings.locations;
    _givenPlace = onlyPlace(settings, _selectedProduct);
    _selectedLocation ??= _givenPlace;

    // Keep _selectedProduct in sync with provider data
    if (_selectedProduct != null) {
      final fresh = products.cast<ProductModel?>().firstWhere(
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

    // After each change they are loaded again, and for a moment there are none.
    if (products.isEmpty && !productProvider.isLoading) {
      return PageScaffold(
        appBar: AppBar(
          title: AppBarTitleRow(
            icon: Icons.add_circle_rounded,
            color: AppTheme.successColor,
            title: 'Stock In',
          ),
        ),
        body: EmptyStateWidget(
          icon: Icons.inventory_2_rounded,
          title: 'No Products Yet',
          subtitle: 'Add your first product to start receiving stock.',
          buttonText: 'Add Product',
          onButtonPressed: () {
            Navigator.pushNamed(context, AppRoutes.addProduct);
          },
        ),
      );
    }

    if (settingsLocations.isEmpty) {
      return PageScaffold(
        appBar: AppBar(
          title: AppBarTitleRow(
            icon: Icons.add_circle_rounded,
            color: AppTheme.successColor,
            title: 'Stock In',
          ),
        ),
        body: EmptyStateWidget(
          icon: Icons.location_off_rounded,
          title: 'No places added yet',
          subtitle: 'Add locations in Settings before receiving stock.',
          buttonText: 'Add locations',
          onButtonPressed: () {
            Navigator.pushNamed(
              context,
              AppRoutes.settingsCatalog,
              arguments: 'locations',
            );
          },
        ),
      );
    }

    final what = FormSection(
      title: 'What came in',
      icon: Icons.inventory_2_rounded,
      children: [
        _buildProductField(context, products),
        if (settings.vendorsEnabled) _buildVendorField(context),
      ],
    );
    final where = FormSection(
      title: 'Where it goes',
      icon: Icons.location_on_rounded,
      accent: AppTheme.infoColor,
      index: 1,
      children: [_buildLocationField(context, settingsLocations)],
    );
    final howMany = FormSection(
      title: 'How many',
      icon: Icons.add_box_rounded,
      accent: AppTheme.successColor,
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
          onFieldSubmitted: (_) => _isLoading ? null : _addStock(),
          decoration: const InputDecoration(
            labelText: 'Notes (optional)',
            hintText: 'e.g., New shipment received',
          ),
          maxLines: 2,
        ),
      ],
    );
    final save = ShimmerButton(
      label: _isLoading ? 'Adding…' : 'Add Stock',
      icon: Icons.check_rounded,
      onPressed: _isLoading ? null : _addStock,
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
              icon: Icons.add_circle_rounded,
              color: AppTheme.successColor,
              title: 'Stock In',
            ),
            actions: [
              if (FormSides.fitsIn(context))
                const ScanSupplierBillButton(inHead: true),
            ],
          ),
          body: FormSides.fitsIn(context)
              ? _buildDesk(context, settings, products, save)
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
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const ScanSupplierBillButton(),
                            const SizedBox(height: 16),
                            // Side by side the whole job is in view on a laptop.
                            if (Responsive.isDesktop(context))
                              Row(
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
                            else ...[
                              what,
                              where,
                              howMany,
                              save,
                            ],
                          ],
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
    SettingsProvider settings,
    List<ProductModel> products,
    Widget save,
  ) {
    const gap = SizedBox(height: 14);
    final product = _selectedProduct;
    final places = settings.locations;
    return Form(
      key: _formKey,
      autovalidateMode: _submitted
          ? AutovalidateMode.onUserInteraction
          : AutovalidateMode.disabled,
      child: FormSides(
        main: [
          DeskPanel(
            title: 'What came in',
            children: [
              StockProductField(
                product: product,
                products: lastKnown(products),
                focusNode: searchFocus,
                onPicked: _typedProduct,
                onClear: _otherProduct,
                error: _submitted ? 'Choose the product that came in' : null,
              ),
              StockPlaces(
                label: 'Where it goes *',
                places: places,
                chosen: _selectedLocation,
                focusNode: placeFocus,
                line: (place) => switch (product?.locationQuantities[place]) {
                  final count? => product!.formatQuantity(count),
                  null => null,
                },
                onChosen: (place) {
                  setState(() => _selectedLocation = place);
                  if (place != null) quantityFocus.requestFocus();
                },
                onNew: () => _newPlace(settings),
                error: _submitted && _selectedLocation == null
                    ? 'Choose the place'
                    : null,
                many: _buildLocationField(context, places),
              ),
              StockHowMany(
                controller: _quantityController,
                focusNode: quantityFocus,
                product: product,
                validator: _quantityError,
                onDone: _addStock,
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 14,
                children: [
                  if (settings.vendorsEnabled)
                    Expanded(child: _buildVendorField(context)),
                  Expanded(
                    child: TextFormField(
                      controller: _reasonController,
                      onFieldSubmitted: (_) => _addStock(),
                      decoration: const InputDecoration(
                        labelText: 'Notes (optional)',
                        hintText: 'e.g., New shipment received',
                      ),
                    ),
                  ),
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
                ?_selectedLocation: int.tryParse(_quantityController.text) ?? 0,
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

  static String? _quantityError(String? value) {
    if (value == null || value.isEmpty) {
      return 'Enter quantity';
    }
    final qty = int.tryParse(value);
    if (qty == null || qty <= 0) {
      return 'Enter a valid quantity';
    }
    return null;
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

  Widget _buildProductField(BuildContext context, List<ProductModel> products) {
    final product = _selectedProduct;
    if (product == null) {
      return EntityPickerField(
        label: 'Product *',
        icon: Icons.inventory_2_rounded,
        placeholder: 'Tap to select a product',
        errorText: _submitted ? 'Choose the product that came in' : null,
        onTap: () => _pickProduct(products),
      );
    }
    return RecordCard(
      leading: ProductAvatar.of(product),
      title: product.name,
      subtitle: product.placesLine,
      trailing: IconButton(
        tooltip: 'Clear selection',
        icon: const Icon(Icons.close_rounded, size: 18),
        onPressed: () => setState(() => _selectedProduct = null),
      ),
      footer: Padding(
        padding: const EdgeInsets.only(right: 10),
        child: StockMeter.of(product),
      ),
      onTap: () => _pickProduct(products),
    );
  }

  Widget _buildLocationField(BuildContext context, List<String> locations) {
    return GestureDetector(
      onTap: () async {
        final settingsProvider = context.read<SettingsProvider>();
        final result = await showSearchablePicker(
          context: context,
          title: 'Location',
          selectedValue: _selectedLocation,
          addNewLabel: 'Add new location',
          addNewValue: '__create_new__',
          items: locations.map((loc) {
            final qty = _selectedProduct?.locationQuantities[loc];
            return PickerItem(
              value: loc,
              label: loc,
              subtitle: qty != null
                  ? '${_selectedProduct!.formatQuantity(qty)} there now'
                  : null,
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
          labelText: 'Location *',
          prefixIcon: const Icon(Icons.location_on_rounded),
          suffixIcon: _selectedLocation != null
              ? IconButton(
                  tooltip: 'Clear location',
                  icon: const Icon(Icons.close_rounded, size: 18),
                  onPressed: () => setState(() => _selectedLocation = null),
                )
              : const Icon(Icons.arrow_drop_down),
          errorText: _submitted && _selectedLocation == null
              ? 'Choose the place'
              : null,
        ),
        child: Text(
          _selectedLocation ?? 'Select location',
          style: TextStyle(
            color: _selectedLocation != null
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
