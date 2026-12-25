import 'package:flutter/material.dart';
import '../../utils/default_location.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/entity_picker_field.dart';
import '../../widgets/form_section.dart';
import '../../config/routes.dart';
import '../../models/product_model.dart';
import '../../models/stock_transaction_model.dart';
import '../../providers/product_provider.dart';
import '../../providers/return_provider.dart';
import '../../providers/stock_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/vendor_provider.dart';
import '../../services/buy_lists.dart';
import '../../services/give_back_service.dart';
import '../../config/theme.dart';
import '../../guide/guide_parts.dart';
import '../../utils/dialogs.dart';
import '../../utils/give_back.dart';
import '../../utils/gone_without_bill.dart';
import '../../utils/needs_internet.dart';
import '../../utils/new_names.dart';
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
import '../../config/permissions.dart';
import '../../widgets/permission_gate.dart';
import '../pos/widgets/pos_ui.dart';
import '../returns/widgets/back_on_shelf.dart';
import 'stock_words.dart';
import 'widgets/stock_desk.dart';
import '../buying/put_on_list.dart';

class StockOutScreen extends StatefulWidget {
  final ProductModel? product;

  const StockOutScreen({super.key, this.product});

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

  /// What is wrong with goods that go back to their supplier.
  BackWhy? _backWhy;
  bool _isLoading = false;

  /// They go back to the one they came from: then they wait for that van in one
  /// pile, until it takes them and something is given for them.
  bool get _goesBack =>
      _reasonController.text.trim().toLowerCase().startsWith(
        goneReasons.last.toLowerCase(),
      ) &&
      context.read<SettingsProvider>().vendorsEnabled &&
      context.read<VendorProvider>().activeVendors.isNotEmpty;

  /// Where the last one left from, on a computer. It is chosen again when the
  /// next product is there too.
  String? _keptPlace;

  bool get _hasUnsavedChanges =>
      _quantityController.text.trim().isNotEmpty ||
      _locationController.text.trim().isNotEmpty ||
      _reasonController.text.trim().isNotEmpty ||
      (_selectedProduct != null && widget.product == null);

  int get _availableAtLocation {
    if (_selectedProduct == null || _selectedLocation.isEmpty) return 0;
    return _selectedProduct!.freeAt(_selectedLocation);
  }

  /// Where stock can go out of. What is kept aside there for somebody stays.
  List<String> get _placeOptions => [
    for (final place in _selectedProduct?.shelves.keys ?? const <String>[])
      if (_selectedProduct!.freeAt(place) > 0) place,
  ];

  /// The place, when there is no choice to make, or the one every page starts with:
  /// where this phone stands, else the shop's main place.
  String get _onlyPlace {
    final places = _placeOptions;
    final here = defaultStockLocation(context.read<SettingsProvider>());
    return places.singleOrNull ??
        (places.contains(_keptPlace)
            ? _keptPlace!
            : places.contains(here)
            ? here
            : '');
  }

  @override
  void initState() {
    super.initState();
    _selectedProduct = widget.product;
    _selectedLocation = _onlyPlace;
    if (_selectedProduct != null) {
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

  /// The id of what is laid on a pile. The same for the same thing, so that a
  /// second press after a lost answer lays it down once.
  String _lineFor(ReturnProvider returns, String what) {
    if (what != _lineIsFor) _lineId = returns.newLineId();
    _lineIsFor = what;
    return _lineId;
  }

  String _lineId = '';
  String _lineIsFor = '';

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

    final goesBack = _goesBack;
    if (goesBack && _selectedVendorId.isEmpty) {
      showErrorSnackBar(context, 'Choose the supplier it goes back to.');
      return;
    }
    if (goesBack && _backWhy == null) {
      showErrorSnackBar(context, 'Say what is wrong with it.');
      return;
    }
    if (goesBack && isWithoutInternet(context)) return;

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
    final returns = context.read<ReturnProvider>();
    // Goods that go back lie on the pile of that supplier from now on, and this is
    // their line there.
    final lineId = goesBack
        ? _lineFor(
            returns,
            '${_selectedProduct!.id} $qty $_selectedLocation $_backWhy '
            '$_selectedVendorId',
          )
        : '';
    final success = goesBack
        ? await returns.layDown(
            supplierId: _selectedVendorId,
            supplierName: _selectedVendorName,
            things: [
              ToGiveBack(
                id: lineId,
                productId: _selectedProduct!.id,
                name: _selectedProduct!.name,
                quantity: qty,
                why: _backWhy!,
                note: _reasonController.text.trim().substring(
                  goneReasons.last.length,
                ),
                place: _selectedLocation,
                unit: _selectedProduct!.baseUnit,
              ),
            ],
            startPlace: _selectedLocation,
            userId: user.uid,
            userName: user.name,
          )
        : await stockProvider.removeStock(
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

    if (!mounted) return;
    setState(() => _isLoading = false);

    if (success) {
      // Two more of the same are another line.
      _lineIsFor = '';
      context.read<ProductProvider>().refreshProducts();
      HapticFeedback.mediumImpact();
      final product = _selectedProduct!;
      final place = _selectedLocation;
      final supplier = (_selectedVendorId, _selectedVendorName);
      // Left to sell, which is what "low" means in the lists too.
      final left = product.availableQuantity - qty;
      // On a computer it is ready for the next product at once.
      final next = widget.product == null && FormSides.fitsIn(context);
      _keptPlace = next ? _selectedLocation : null;
      _quantityController.clear();
      _reasonController.clear();
      _locationController.clear();
      setState(() {
        if (widget.product == null) _selectedProduct = null;
        _selectedLocation = '';
        _selectedVendorId = '';
        _selectedVendorName = '';
        _backWhy = null;
        _submitted = false;
        _formKey = GlobalKey<FormState>();
      });
      final navigator = Navigator.of(context);
      if (goesBack) {
        offerBackOnShelf(
          navigator.context,
          words: '${product.formatQuantity(qty)} of ${product.name}',
          supplierId: supplier.$1,
          supplierName: supplier.$2,
          lineId: lineId,
          pieces: qty,
        );
      } else {
        _offerUndo(navigator.context, stockProvider, product, qty, place);
      }
      if (next) {
        // The note about the last one is about the last one.
        ScaffoldMessenger.of(context).clearMaterialBanners();
        cursorTo(searchFocus);
      } else {
        navigator.pop();
      }
      if (left <= product.lowStockThreshold) {
        _showLowStockBanner(context, product, left);
      }
    } else {
      showErrorSnackBar(
        context,
        (goesBack ? returns.errorMessage : stockProvider.errorMessage) ??
            'Could not take it out',
      );
    }
  }

  /// No question before, but a way back after. The page may be closed by then, so
  /// [app] is the context of what stays.
  void _offerUndo(
    BuildContext app,
    StockProvider stock,
    ProductModel product,
    int qty,
    String place,
  ) {
    final products = context.read<ProductProvider>();
    final user = context.read<AuthProvider>().currentUser;
    final count = product.formatQuantity(qty);
    showUndoSnackBar(context, '$count of ${product.name} went out', () async {
      final undone = await stock.addStock(
        productId: product.id,
        productName: product.name,
        quantity: qty,
        location: place,
        userId: user?.uid ?? '',
        userName: user?.name ?? '',
        reason: StockTransactionModel.undoReason,
        expectedBaseUnit: product.baseUnit,
      );
      if (undone) await products.refreshProductsByIds([product.id]);
      if (!app.mounted) return;
      if (undone) {
        showInfoSnackBar(app, 'Put back as it was');
      } else {
        showErrorSnackBar(
          app,
          stock.errorMessage ?? 'Could not put it back. Look at the stock.',
        );
      }
    });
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
              putOnList(navigator.context, [product]);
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
    _take(p);
  }

  void _take(ProductModel p) => setState(() {
    _selectedProduct = p;
    _selectedLocation = _onlyPlace;
    _locationController.clear();
    if (_goesBack) {
      _selectedVendorId = '';
      _guessSupplier();
    }
  });

  /// Whoever brings a thing takes it back.
  void _guessSupplier() {
    final product = _selectedProduct;
    if (product == null || _selectedVendorId.isNotEmpty) return;
    final suppliers = context.read<VendorProvider>().getVendorIdMap();
    _selectedVendorId = BuyLists.supplierOf(product, suppliers);
    _selectedVendorName = suppliers[_selectedVendorId]?.name ?? '';
  }

  /// Typed or scanned right in the page, on a computer.
  void _typedProduct(ProductModel p) {
    _take(p);
    cursorAfterProduct(() => _selectedLocation.isEmpty);
  }

  void _otherProduct() {
    setState(() {
      _selectedProduct = null;
      _selectedLocation = '';
    });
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
        'Write how many again.',
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.stockOut,
      featureName: 'Goods went out',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final productProvider = context.watch<ProductProvider>();
    final allProducts = productProvider.analyticsProducts;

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
        if (p.shelves.isNotEmpty &&
            // One that is all kept aside is found too, to say for whom.
            (p.sellableQuantity > 0 || p.heldQuantity > 0))
          p,
    ];

    final mayLook = context.select<AuthProvider, bool>(
      (a) =>
          a.currentUser?.hasPermission(AppPermissions.viewStockHolds) ?? false,
    );
    final locationOptions = _placeOptions;
    // After each change they are loaded again, and for a moment there are none.
    final loading = allProducts.isEmpty && productProvider.isLoading;

    if (allProducts.isEmpty && !loading) {
      return PageScaffold(
        appBar: AppBar(
          title: AppBarTitleRow(
            icon: Icons.remove_circle_rounded,
            color: AppTheme.primaryColor,
            title: 'Goods went out',
          ),
        ),
        body: EmptyStateWidget(
          icon: Icons.inventory_2_rounded,
          title: 'No products yet',
          subtitle:
              'Add your first product, then you can write down what goes.',
          buttonText: 'Add product',
          onButtonPressed: () {
            Navigator.pushNamed(context, AppRoutes.addProduct);
          },
        ),
      );
    }

    if (products.isEmpty && !loading) {
      return PageScaffold(
        appBar: AppBar(
          title: AppBarTitleRow(
            icon: Icons.remove_circle_rounded,
            color: AppTheme.primaryColor,
            title: 'Goods went out',
          ),
        ),
        body: EmptyStateWidget(
          icon: Icons.inventory_2_outlined,
          title: 'Nothing is on the shelves',
          subtitle: 'Write down what came in first.',
          buttonText: 'Goods came in',
          onButtonPressed: () =>
              Navigator.pushReplacementNamed(context, AppRoutes.goodsIn),
        ),
      );
    }

    final product = _selectedProduct;
    final what = FormSection(
      title: 'What goes out',
      icon: Icons.inventory_2_rounded,
      children: [
        if (product == null)
          EntityPickerField(
            label: 'Product *',
            icon: Icons.inventory_2_rounded,
            placeholder: 'Tap to choose a product',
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
        if (product.heldQuantity > 0 && mayLook)
          OutlinedButton(
            onPressed: () => Navigator.pushNamed(
              context,
              AppRoutes.stockHolds,
              arguments: product,
            ),
            child: const Text('See for whom'),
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
          key: GuidePart.howMany,
          controller: _quantityController,
          unitsPerPack: _selectedProduct?.unitsPerPack ?? 1,
          packUnit: _selectedProduct?.packUnit ?? 'box',
          baseUnit: _selectedProduct?.baseUnit ?? 'pcs',
          validator: _quantityError,
        ),
        _why(context),
        TextFormField(
          controller: _reasonController,
          textInputAction: TextInputAction.done,
          decoration: const InputDecoration(
            labelText: 'Why, in your words (optional)',
            hintText: 'Sold to Sharma ji',
          ),
          maxLines: 2,
        ),
        if (context.watch<SettingsProvider>().vendorsEnabled) _whichSupplier(),
      ],
    );
    final save = ValueListenableBuilder<TextEditingValue>(
      valueListenable: _quantityController,
      builder: (context, value, _) {
        final qty = int.tryParse(value.text) ?? 0;
        final exceedsStock = qty > _availableAtLocation;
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
                  : qty > 0 && product != null
                  ? 'Take out ${product.formatQuantity(qty)}'
                  : 'Take it out',
              icon: Icons.check_rounded,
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
              title: 'Goods went out',
            ),
          ),
          body: FormSides.fitsIn(context)
              ? _buildDesk(
                  context,
                  lastKnown(products),
                  locationOptions,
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
    required List<Widget> noPlace,
    required Widget save,
  }) {
    const gap = SizedBox(height: 14);
    final product = _selectedProduct;
    const label = 'Where from *';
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
                      product.formatQuantity(product.freeAt(place)),
                  onChosen: (place) {
                    setState(() => _selectedLocation = place ?? '');
                    if (place != null) quantityFocus.requestFocus();
                  },
                  onNew: mayAddPlace(context) ? _newPlace : null,
                  help: _selectedLocation.isEmpty
                      ? null
                      : '${product!.formatQuantity(_availableAtLocation)} can leave here',
                  error: _submitted && _selectedLocation.isEmpty
                      ? 'Choose the place'
                      : null,
                  many: _buildLocationField(context, product!, places),
                ),
              StockHowMany(
                key: GuidePart.howMany,
                controller: _quantityController,
                focusNode: quantityFocus,
                product: product,
                validator: _quantityError,
                onDone: _removeStock,
              ),
              _why(context),
              TextFormField(
                controller: _reasonController,
                onFieldSubmitted: (_) => _removeStock(),
                decoration: const InputDecoration(
                  labelText: 'Why, in your words (optional)',
                  hintText: 'Sold to Sharma ji',
                ),
              ),
              if (context.watch<SettingsProvider>().vendorsEnabled)
                _whichSupplier(),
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
      return 'Write how many';
    }
    final qty = int.tryParse(value);
    if (qty == null || qty <= 0) {
      return 'Write a number above 0';
    }
    return qty > _availableAtLocation ? _tooMany(_selectedProduct) : null;
  }

  Future<void> _newPlace() async {
    final newName = await askNewPlace(context);
    if (newName != null && mounted) {
      setState(() => _selectedLocation = newName);
    }
  }

  /// What is wrong when more is asked for than [_availableAtLocation].
  String _tooMany(ProductModel? product) {
    if (product == null) return 'Choose the product first.';
    if (_placeOptions.isEmpty) return product.noPlaceLine;
    return _selectedLocation.isEmpty
        ? 'Choose the place first.'
        : product.onlyFrom(_selectedLocation);
  }

  /// Where it goes out of.
  Widget _buildLocationField(
    BuildContext context,
    ProductModel product,
    List<String> options,
  ) {
    final mayAdd = mayAddPlace(context);
    return GestureDetector(
      onTap: () async {
        final result = await showSearchablePicker(
          context: context,
          title: 'Place',
          selectedValue: _selectedLocation.isEmpty ? null : _selectedLocation,
          addNewLabel: mayAdd ? 'A new place' : null,
          addNewValue: mayAdd ? '__create_new__' : null,
          items: options.map((loc) {
            return PickerItem(
              value: loc,
              label: loc,
              subtitle: product.thereNow(loc),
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
          await _newPlace();
        } else {
          setState(() => _selectedLocation = result);
        }
      },
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: 'Place *',
          prefixIcon: const Icon(Icons.location_on_rounded),
          suffixIcon: _selectedLocation.isNotEmpty
              ? IconButton(
                  tooltip: 'Clear the place',
                  icon: const Icon(Icons.close_rounded, size: 18),
                  onPressed: () => setState(() => _selectedLocation = ''),
                )
              : const Icon(Icons.arrow_drop_down),
          helperText: _selectedLocation.isEmpty
              ? null
              : '${product.formatQuantity(_availableAtLocation)} can leave here',
          errorText: _submitted && _selectedLocation.isEmpty
              ? 'Choose the place'
              : null,
        ),
        child: Text(
          _selectedLocation.isNotEmpty ? _selectedLocation : 'Choose the place',
          style: TextStyle(
            color: _selectedLocation.isNotEmpty
                ? AppTheme.textPri(context)
                : AppTheme.textSec(context),
          ),
        ),
      ),
    );
  }

  /// Without a bill the app cannot know whether somebody bought the goods, and
  /// the reports counted a cup used in the shop as sold.
  Widget _why(BuildContext context) => ValueListenableBuilder<TextEditingValue>(
    valueListenable: _reasonController,
    builder: (context, value, _) {
      final said = value.text.trim();
      String? chosen;
      for (final reason in goneReasons) {
        if (said.toLowerCase().startsWith(reason.toLowerCase())) {
          chosen = reason;
        }
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Why do they go?',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 8),
          GuideMark(
            part: GuidePart.reasons,
            when: said.isEmpty,
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final reason in goneReasons)
                  ChoiceChip(
                    label: Text(reason),
                    selected: chosen == reason,
                    onSelected: (on) => setState(() {
                      _reasonController.text = on ? reason : '';
                      if (_goesBack) {
                        _guessSupplier();
                      } else {
                        _selectedVendorId = '';
                        _selectedVendorName = '';
                      }
                    }),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text(
            chosen == null || chosen == goneReasons.first
                ? 'Counts as sold in the reports.'
                : chosen == goneReasons.last
                ? 'Does not count as sold. It waits for their next van.'
                : 'Does not count as sold.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          if (_goesBack) ...[
            const SizedBox(height: 12),
            Text(
              'What is wrong with it?',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final why in BackWhy.onTheShelf)
                  ChoiceChip(
                    label: Text(why.label),
                    selected: _backWhy == why,
                    onSelected: (_) => setState(() => _backWhy = why),
                  ),
              ],
            ),
          ],
        ],
      );
    },
  );

  /// Asked only when goods go back to one.
  Widget _whichSupplier() => ValueListenableBuilder<TextEditingValue>(
    valueListenable: _reasonController,
    builder: (context, value, _) =>
        _selectedVendorId.isNotEmpty ||
            value.text.trim().toLowerCase().startsWith(
              goneReasons.last.toLowerCase(),
            )
        ? _buildVendorField(context)
        : const SizedBox.shrink(),
  );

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
          labelText: _goesBack
              ? 'Which supplier? *'
              : 'Which supplier? (optional)',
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
          chosen ? _selectedVendorName : 'Choose the supplier',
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
