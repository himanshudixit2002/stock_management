import 'package:flutter/material.dart';
import '../../utils/default_location.dart';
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
import '../../providers/return_provider.dart';
import '../../providers/vendor_provider.dart';
import '../../models/vendor_model.dart';
import '../../services/buy_lists.dart';
import '../../services/give_back_service.dart';
import '../../config/theme.dart';
import '../../guide/guide_parts.dart';
import '../../utils/dialogs.dart';
import '../../utils/give_back.dart';
import '../../utils/give_back_ui.dart';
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
import '../../widgets/success_overlay.dart';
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

class DamageReportScreen extends StatefulWidget {
  final ProductModel? product;

  const DamageReportScreen({super.key, this.product});

  @override
  State<DamageReportScreen> createState() => _DamageReportScreenState();
}

class _DamageReportScreenState extends State<DamageReportScreen>
    with StockByKeys {
  var _formKey = GlobalKey<FormState>();
  bool _submitted = false;
  final _quantityController = TextEditingController();
  final _reasonController = TextEditingController();
  final _locationController = TextEditingController();
  final _reasonFocusNode = FocusNode();
  String? _selectedReason;

  static const _damageReasons = [
    'Water damage',
    'Broken in transit',
    'Expired',
    'Manufacturing defect',
    'Pest damage',
    'Fire/Heat damage',
    'Stolen/Missing',
    'Other',
  ];

  ProductModel? _selectedProduct;
  String _selectedLocation = '';

  /// Where the last one was, on a computer. It is chosen again when the next
  /// product is there too.
  String? _keptPlace;

  /// Its supplier takes it back. Then it is no loss: it waits for their next van.
  bool _goesBack = false;
  bool _isLoading = false;

  /// Who brings the chosen product, or null.
  VendorModel? get _supplier {
    final product = _selectedProduct;
    if (product == null || !context.read<SettingsProvider>().vendorsEnabled) {
      return null;
    }
    final suppliers = context.read<VendorProvider>().getVendorIdMap();
    return suppliers[BuyLists.supplierOf(product, suppliers)];
  }

  bool get _hasUnsavedChanges =>
      _quantityController.text.trim().isNotEmpty ||
      _locationController.text.trim().isNotEmpty ||
      _reasonController.text.trim().isNotEmpty ||
      (_selectedProduct != null && widget.product == null);

  /// Units at the selected location that are not already reserved.
  ///
  /// Was reading `locationQuantities` directly, so it showed on-hand under an
  /// "available" label and let the inline validator accept a quantity the
  /// server then refused: 100 at Main with 90 held displayed "Available: 100"
  /// and happily took 50.
  int get _availableAtLocation {
    if (_selectedProduct == null || _selectedLocation.isEmpty) return 0;
    return _selectedProduct!.freeAt(_selectedLocation);
  }

  /// The place of [product], when there is no choice to make, or when this phone
  /// was said to stand in one of them.
  String _onlyPlaceOf(ProductModel? product) {
    final places = product?.shelves.keys ?? const <String>[];
    final here = defaultStockLocation(context.read<SettingsProvider>());
    return places.singleOrNull ?? (places.contains(here) ? here : '');
  }

  @override
  void initState() {
    super.initState();
    _selectedProduct = widget.product;
    _selectedLocation = _onlyPlaceOf(_selectedProduct);
    if (_selectedProduct != null) {
      cursorAfterProduct(() => _selectedLocation.isEmpty);
    }
  }

  @override
  void dispose() {
    _quantityController.dispose();
    _reasonController.dispose();
    _locationController.dispose();
    _reasonFocusNode.dispose();
    super.dispose();
  }

  Future<bool> _confirmDamage(int qty) async {
    return showConfirmDialog(
      context,
      title: 'Confirm Damage Report',
      message:
          'Mark ${_selectedProduct?.formatQuantity(qty) ?? "$qty pcs"} of "${_selectedProduct?.name}" at $_selectedLocation as damaged?\n\nThis takes them out of '
          'stock. You cannot undo it.',
      confirmLabel: 'Report Damage',
      icon: Icons.report_problem_rounded,
    );
  }

  Future<bool> _confirmLargeQuantity(int qty) async {
    if (qty <= 100) return true;
    return showConfirmDialog(
      context,
      title: 'Large Quantity',
      message: 'Mark $qty items as damaged? Check that this is right.',
      confirmLabel: 'Confirm',
    );
  }

  Future<void> _reportDamage() async {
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
    if (_supplier case final supplier? when _goesBack) {
      await _layAside(supplier, qty);
      return;
    }
    if (!await yesByEnter(context, () => _confirmDamage(qty)) || !mounted) {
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
    final success = await context.read<StockProvider>().recordDamage(
      expectedBaseUnit: _selectedProduct!.baseUnit,
      productId: _selectedProduct!.id,
      productName: _selectedProduct!.name,
      quantity: qty,
      location: _selectedLocation,
      userId: user.uid,
      userName: user.name,
      reason: _reasonController.text.trim(),
    );

    if (!mounted) return;
    setState(() => _isLoading = false);

    if (success) {
      context.read<ProductProvider>().refreshProducts();
      HapticFeedback.mediumImpact();
      final product = _selectedProduct!;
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
        // The words it stood for are cleared above.
        _selectedReason = null;
        _submitted = false;
        _formKey = GlobalKey<FormState>();
      });
      if (next) {
        showSaved(
          context,
          'Damaged: ${product.formatQuantity(qty)} of ${product.name}.',
        );
        // The note about the last one is about the last one.
        ScaffoldMessenger.of(context).clearMaterialBanners();
        cursorTo(searchFocus);
      } else {
        showSuccessOverlay(context, message: 'Damage reported');
      }
      if (left <= product.lowStockThreshold) {
        _showLowStockBanner(context, product, left);
      }
    } else {
      showErrorSnackBar(
        context,
        context.read<StockProvider>().errorMessage ?? 'Could not report damage',
      );
    }
  }

  /// Nothing is lost while they take it back, so nothing is asked: Undo is there.
  String _lineId = '';
  String _lineIsFor = '';

  Future<void> _layAside(VendorModel supplier, int qty) async {
    final user = context.read<AuthProvider>().currentUser;
    final product = _selectedProduct!;
    if (user == null || isWithoutInternet(context)) return;
    setState(() => _isLoading = true);
    final returns = context.read<ReturnProvider>();
    // The same for the same thing, so that a second press after a lost answer lays
    // it down once.
    final what = '${product.id} $qty $_selectedLocation ${supplier.id}';
    if (what != _lineIsFor) _lineId = returns.newLineId();
    _lineIsFor = what;
    final lineId = _lineId;
    final reason = _reasonController.text.trim();
    final laid = await returns.layDown(
      supplierId: supplier.id,
      supplierName: supplier.name,
      things: [
        ToGiveBack(
          id: lineId,
          productId: product.id,
          name: product.name,
          quantity: qty,
          why: reason == 'Expired' ? BackWhy.old : BackWhy.broken,
          note: reason == 'Expired' ? '' : reason,
          place: _selectedLocation,
          unit: product.baseUnit,
        ),
      ],
      startPlace: _selectedLocation,
      userId: user.uid,
      userName: user.name,
    );
    if (!mounted) return;
    setState(() => _isLoading = false);
    if (!laid) {
      showErrorSnackBar(
        context,
        returns.errorMessage ?? 'Could not write this down.',
      );
      return;
    }
    // Two more of the same are another line.
    _lineIsFor = '';
    HapticFeedback.mediumImpact();
    showStockAfter(context);
    final next = widget.product == null && FormSides.fitsIn(context);
    final navigator = Navigator.of(context);
    offerBackOnShelf(
      navigator.context,
      words: '${product.formatQuantity(qty)} of ${product.name}',
      supplierId: supplier.id,
      supplierName: supplier.name,
      lineId: lineId,
      pieces: qty,
    );
    _quantityController.clear();
    _reasonController.clear();
    setState(() {
      if (widget.product == null) _selectedProduct = null;
      _selectedLocation = '';
      _selectedReason = null;
      _goesBack = false;
      _submitted = false;
      _formKey = GlobalKey<FormState>();
    });
    next ? cursorTo(searchFocus) : navigator.pop();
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
    // The place of the one chosen before may not even have this one.
    _selectedLocation = _onlyPlaceOf(p);
    if (_keptPlace case final kept?
        when _selectedLocation.isEmpty &&
            (p.locationQuantities[kept] ?? 0) > 0) {
      _selectedLocation = kept;
    }
  });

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
        'Enter the quantity again.',
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.damage,
      featureName: 'Damage',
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
        if (p.quantity > 0 && p.shelves.isNotEmpty) p,
    ];

    final productLocations = _selectedProduct?.shelves.keys.toList() ?? [];

    // After each change they are loaded again, and for a moment there are none.
    final loading = allProducts.isEmpty && productProvider.isLoading;

    if (allProducts.isEmpty && !loading) {
      return PageScaffold(
        appBar: AppBar(
          title: AppBarTitleRow(
            icon: Icons.broken_image_rounded,
            color: AppTheme.dangerColor,
            title: 'Damage',
          ),
        ),
        body: EmptyStateWidget(
          icon: Icons.inventory_2_rounded,
          title: 'No Products Yet',
          subtitle: 'Add your first product to start reporting damages.',
          buttonText: 'Add Product',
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
            icon: Icons.broken_image_rounded,
            color: AppTheme.dangerColor,
            title: 'Damage',
          ),
        ),
        body: EmptyStateWidget(
          icon: Icons.inventory_2_outlined,
          title: 'No Stock Available',
          subtitle:
              'You have no stock, so there is nothing to mark as damaged.',
          buttonText: 'Goods came in',
          onButtonPressed: () =>
              Navigator.pushReplacementNamed(context, AppRoutes.goodsIn),
        ),
      );
    }

    final product = _selectedProduct;
    final what = FormSection(
      title: 'What is damaged',
      icon: Icons.inventory_2_rounded,
      children: [
        if (product == null)
          EntityPickerField(
            label: 'Product *',
            icon: Icons.inventory_2_rounded,
            placeholder: 'Tap to select a product',
            errorText: _submitted ? 'Choose the product that is damaged' : null,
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
    final where = FormSection(
      title: 'Where it is',
      icon: Icons.location_on_rounded,
      accent: AppTheme.infoColor,
      index: 1,
      children: [
        if (product == null)
          Text(
            'Choose the product first.',
            style: Theme.of(context).textTheme.bodyMedium,
          )
        else if (productLocations.isEmpty)
          Text(
            product.noPlaceLine,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: AppTheme.danger(context)),
          )
        else
          _buildLocationField(context, product, productLocations),
      ],
    );
    final howMany = FormSection(
      title: 'How many',
      icon: Icons.indeterminate_check_box_rounded,
      accent: AppTheme.dangerColor,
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
      ],
    );
    final reasons = [
      GuideMark(
        part: GuidePart.reasons,
        when: _reasonController.text.trim().isEmpty,
        child: Wrap(
          spacing: 8,
          children: _damageReasons.map((r) {
            final selected = _selectedReason == r;
            return ChoiceChip(
              label: Text(r),
              selected: selected,
              onSelected: (_) {
                setState(() {
                  _selectedReason = selected ? null : r;
                  if (r == 'Other') {
                    _reasonController.clear();
                    _reasonFocusNode.requestFocus();
                  } else if (!selected) {
                    _reasonController.text = r;
                  } else {
                    _reasonController.clear();
                  }
                });
              },
            );
          }).toList(),
        ),
      ),
      TextFormField(
        controller: _reasonController,
        focusNode: _reasonFocusNode,
        decoration: const InputDecoration(
          hintText: 'Tap one above, or write it here',
        ),
        maxLines: 2,
        textCapitalization: TextCapitalization.sentences,
        validator: (value) {
          if (value == null || value.trim().isEmpty) {
            return 'Write what happened';
          }
          return null;
        },
      ),
      if (_supplier case final supplier?)
        SwitchListTile(
          key: const Key('damage-goes-back'),
          contentPadding: EdgeInsets.zero,
          title: Text('${supplier.name} takes it back'),
          subtitle: const Text(
            'Then it waits for their next van, and is no loss',
          ),
          value: _goesBack,
          onChanged: (on) => setState(() => _goesBack = on),
        ),
    ];
    final why = FormSection(
      title: 'What happened',
      icon: Icons.broken_image_rounded,
      accent: AppTheme.warningColor,
      index: 3,
      children: [...reasons],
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
                  : _goesBack && _supplier != null
                  ? 'Keep it for their van'
                  : 'Report Damage',
              icon: Icons.report_rounded,
              onPressed: _isLoading || exceedsStock ? null : _reportDamage,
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
              icon: Icons.broken_image_rounded,
              color: AppTheme.dangerColor,
              title: 'Damage',
            ),
          ),
          body: FormSides.fitsIn(context)
              ? _buildDesk(
                  context,
                  lastKnown(products),
                  productLocations,
                  reasons: reasons,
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
                                    child: Column(
                                      children: [what, where, howMany],
                                    ),
                                  ),
                                  Expanded(
                                    child: Column(children: [why, save]),
                                  ),
                                ],
                              )
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [what, where, howMany, why, save],
                              ),
                      ),
                    ),
                  ),
                ),
        ),
      ),
    );
  }

  /// On a computer: type the product, how many, what happened, and the next one.
  Widget _buildDesk(
    BuildContext context,
    List<ProductModel> products,
    List<String> places, {
    required List<Widget> reasons,
    required Widget save,
  }) {
    const gap = SizedBox(height: 14);
    final product = _selectedProduct;
    return Form(
      key: _formKey,
      autovalidateMode: _submitted
          ? AutovalidateMode.onUserInteraction
          : AutovalidateMode.disabled,
      child: FormSides(
        main: [
          DeskPanel(
            title: 'What is damaged',
            children: [
              StockProductField(
                product: product,
                products: products,
                focusNode: searchFocus,
                onPicked: _typedProduct,
                onClear: _otherProduct,
                error: _submitted ? 'Choose the product that is damaged' : null,
              ),
              if (product == null || places.isEmpty)
                DeskLabel(
                  'Where it is *',
                  child: Text(
                    product?.noPlaceLine ?? 'Choose the product first.',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: product == null ? null : AppTheme.danger(context),
                    ),
                  ),
                )
              else
                StockPlaces(
                  label: 'Where it is *',
                  places: places,
                  chosen: _selectedLocation,
                  focusNode: placeFocus,
                  line: (place) =>
                      product.formatQuantity(product.freeAt(place)),
                  onChosen: (place) {
                    setState(() => _selectedLocation = place ?? '');
                    if (place != null) quantityFocus.requestFocus();
                  },
                  onNew: !mayAddPlace(context)
                      ? null
                      : () async {
                          final place = await askNewPlace(context);
                          if (place == null || !mounted) return;
                          setState(() => _selectedLocation = place);
                        },
                  help: _selectedLocation.isEmpty
                      ? null
                      : '${product.formatQuantity(_availableAtLocation)} '
                            'can leave here',
                  error: _submitted && _selectedLocation.isEmpty
                      ? 'Choose the place'
                      : null,
                  many: _buildLocationField(context, product, places),
                ),
              StockHowMany(
                key: GuidePart.howMany,
                controller: _quantityController,
                focusNode: quantityFocus,
                product: product,
                validator: _quantityError,
                onDone: () => _reasonController.text.trim().isEmpty
                    ? _reasonFocusNode.requestFocus()
                    : _reportDamage(),
              ),
            ],
          ),
          gap,
          DeskPanel(title: 'What happened', gap: 14, children: reasons),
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
    return qty > _availableAtLocation ? _tooMany(_selectedProduct) : null;
  }

  /// What is wrong when more is asked for than there is.
  String _tooMany(ProductModel? product) => product == null
      ? 'Choose the product first.'
      : _selectedLocation.isNotEmpty
      ? product.onlyFrom(_selectedLocation)
      : product.quantity > 0
      ? 'Choose the place first.'
      : product.noPlaceLine;

  Widget _buildLocationField(
    BuildContext context,
    ProductModel product,
    List<String> places,
  ) {
    return GestureDetector(
      onTap: () async {
        final result = await showSearchablePicker(
          context: context,
          title: 'Place',
          selectedValue: _selectedLocation.isEmpty ? null : _selectedLocation,
          addNewLabel: mayAddPlace(context) ? 'A new place' : null,
          addNewValue: mayAddPlace(context) ? '__create_new__' : null,
          items: places.map((loc) {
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
          final newName = await askNewPlace(context);
          if (newName != null && mounted) {
            setState(() => _selectedLocation = newName);
          }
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
          _selectedLocation.isEmpty ? 'Choose the place' : _selectedLocation,
          style: TextStyle(
            color: _selectedLocation.isNotEmpty
                ? AppTheme.textPri(context)
                : AppTheme.textSec(context),
          ),
        ),
      ),
    );
  }
}
