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
import '../../config/theme.dart';
import '../../utils/dialogs.dart';
import '../../utils/responsive.dart';
import '../../utils/unit_conversion.dart';
import '../../widgets/app_bar_title_row.dart';
import '../../widgets/animations.dart';
import '../../widgets/quantity_stepper.dart';
import '../../config/routes.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/success_overlay.dart';
import '../../widgets/searchable_picker.dart';
import '../../widgets/product_picker.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/record_card.dart';
import '../../config/permissions.dart';
import '../../widgets/permission_gate.dart';
import '../../utils/validators.dart';
import '../pos/widgets/pos_ui.dart';
import 'stock_words.dart';
import 'widgets/stock_desk.dart';

class StockTransferScreen extends StatefulWidget {
  final ProductModel? product;

  const StockTransferScreen({super.key, this.product});

  @override
  State<StockTransferScreen> createState() => _StockTransferScreenState();
}

class _StockTransferScreenState extends State<StockTransferScreen>
    with StockByKeys {
  var _formKey = GlobalKey<FormState>();
  bool _submitted = false;
  final _quantityController = TextEditingController();
  final _reasonController = TextEditingController();

  ProductModel? _selectedProduct;
  String _fromLocation = '';
  String? _toLocation;

  /// The way the last one went, on a computer. A load goes from one place to one
  /// other, and the next product goes the same way.
  (String from, String to)? _keptWay;
  final _toFocus = FocusNode(debugLabel: 'first place to go to');
  bool _isLoading = false;
  bool get _hasUnsavedChanges =>
      _quantityController.text.trim().isNotEmpty ||
      _toLocation != null ||
      _reasonController.text.trim().isNotEmpty ||
      (_selectedProduct != null && widget.product == null);

  /// Units at the source location that are not already reserved.
  ///
  /// Was reading `locationQuantities` directly, so it presented on-hand as
  /// "available" and its validator accepted quantities the server rejected —
  /// 100 at Main with 90 held read as 100 available.
  int get _availableAtFrom {
    if (_selectedProduct == null || _fromLocation.isEmpty) return 0;
    return _selectedProduct!.freeAt(_fromLocation);
  }

  /// The place [product] is in, when it is in one only.
  static String _onlyPlaceOf(ProductModel? product) =>
      product?.locationQuantities.entries
          .where((e) => e.value > 0)
          .singleOrNull
          ?.key ??
      '';

  @override
  void initState() {
    super.initState();
    _selectedProduct = widget.product;
    _fromLocation = _onlyPlaceOf(_selectedProduct);
    if (_selectedProduct != null) _cursorToNext();
  }

  @override
  void dispose() {
    _quantityController.dispose();
    _reasonController.dispose();
    _toFocus.dispose();
    super.dispose();
  }

  Future<bool> _confirmTransfer(int qty) async {
    final toLocation = _toLocation!;
    return showConfirmDialog(
      context,
      title: 'Confirm Transfer',
      message:
          'Transfer ${_selectedProduct?.formatQuantity(qty) ?? "$qty pcs"} of "${_selectedProduct?.name}"\n\n'
          'From: $_fromLocation\nTo: $toLocation',
      confirmLabel: 'Transfer',
      icon: Icons.swap_horiz_rounded,
      iconColor: AppTheme.primaryColor,
    );
  }

  Future<void> _transfer() async {
    if (_isLoading) return;
    setState(() => _submitted = true);
    if (!_formKey.currentState!.validate()) return;
    if (_selectedProduct == null) {
      showErrorSnackBar(context, 'Choose the product first.');
      return;
    }
    if (_fromLocation.isEmpty) {
      showErrorSnackBar(context, 'Choose the place it leaves');
      return;
    }

    if (_toLocation == null || _toLocation!.isEmpty) {
      showErrorSnackBar(context, 'Choose the place it goes to');
      return;
    }

    final toLocation = _toLocation!;
    if (toLocation == _fromLocation) {
      showErrorSnackBar(context, 'Choose two different places');
      return;
    }

    final qty = int.tryParse(_quantityController.text);
    if (qty == null || qty <= 0) return;
    if (!await yesByEnter(context, () => _confirmTransfer(qty))) return;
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

    final success = await context.read<StockProvider>().transferStock(
      expectedBaseUnit: _selectedProduct!.baseUnit,
      productId: _selectedProduct!.id,
      productName: _selectedProduct!.name,
      quantity: qty,
      fromLocation: _fromLocation,
      toLocation: toLocation,
      userId: user.uid,
      userName: user.name,
      reason: _reasonController.text.trim(),
    );

    if (!mounted) return;
    setState(() => _isLoading = false);

    if (success) {
      context.read<ProductProvider>().refreshProducts();
      HapticFeedback.mediumImpact();
      final moved =
          '${_selectedProduct!.formatQuantity(qty)} of '
          '${_selectedProduct!.name}';
      // On a computer it is ready for the next product at once.
      final next = widget.product == null && FormSides.fitsIn(context);
      _keptWay = next ? (_fromLocation, toLocation) : null;
      _quantityController.clear();
      _reasonController.clear();
      setState(() {
        if (widget.product == null) _selectedProduct = null;
        _fromLocation = '';
        _toLocation = null;
        _submitted = false;
        _formKey = GlobalKey<FormState>();
      });
      if (next) {
        showSaved(context, 'Moved $moved to $toLocation.');
        cursorTo(searchFocus);
      } else {
        showSuccessOverlay(context, message: 'Stock transferred');
      }
    } else {
      showErrorSnackBar(
        context,
        context.read<StockProvider>().errorMessage ??
            'Could not transfer stock',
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
    _fromLocation = _onlyPlaceOf(p);
    _toLocation = null;
    if (_keptWay case (final from, final to)) {
      if (_fromLocation.isEmpty && (p.locationQuantities[from] ?? 0) > 0) {
        _fromLocation = from;
      }
      if (_fromLocation == from) _toLocation = to;
    }
  });

  /// On a computer: to where it leaves, where it goes, or how many, whichever is
  /// still open.
  void _cursorToNext() => _fromLocation.isNotEmpty && _toLocation == null
      ? WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && FormSides.fitsIn(context)) cursorTo(_toFocus);
        })
      : cursorAfterProduct(() => _fromLocation.isEmpty);

  /// Typed or scanned right in the page, on a computer.
  void _typedProduct(ProductModel p) {
    _take(p);
    _cursorToNext();
  }

  void _otherProduct() {
    setState(() {
      _selectedProduct = null;
      _fromLocation = '';
      _toLocation = null;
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
      permission: AppPermissions.transfer,
      featureName: 'Transfer',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final productProvider = context.watch<ProductProvider>();
    final products = productProvider.analyticsProducts;
    final settingsLocations = context.watch<SettingsProvider>().locations;

    // The card shows how much is in each place, so it must know of every change.
    final fresh = products
        .where((p) => p.id == _selectedProduct?.id)
        .firstOrNull;
    if (fresh != null && fresh != _selectedProduct) {
      if (!sameLabel(fresh.baseUnit, _selectedProduct!.baseUnit)) {
        _unitsChanged(fresh);
      }
      _selectedProduct = fresh;
    }

    final productLocations =
        _selectedProduct?.locationQuantities.entries
            .where((e) => e.value > 0)
            .toList() ??
        [];

    // After each change they are loaded again, and for a moment there are none.
    if (products.isEmpty && !productProvider.isLoading) {
      return PageScaffold(
        appBar: AppBar(
          title: AppBarTitleRow(
            icon: Icons.swap_horiz_rounded,
            color: AppTheme.indigoColor,
            title: 'Transfer',
          ),
        ),
        body: EmptyStateWidget(
          icon: Icons.inventory_2_rounded,
          title: 'No Products Yet',
          subtitle: 'Add your first product to start transferring stock.',
          buttonText: 'Add Product',
          onButtonPressed: () {
            Navigator.pushNamed(context, AppRoutes.addProduct);
          },
        ),
      );
    }

    if (settingsLocations.length < 2) {
      return PageScaffold(
        appBar: AppBar(
          title: AppBarTitleRow(
            icon: Icons.swap_horiz_rounded,
            color: AppTheme.indigoColor,
            title: 'Transfer',
          ),
        ),
        body: EmptyStateWidget(
          icon: Icons.location_off_rounded,
          title: 'Not Enough Locations',
          subtitle:
              'You need two or more places to transfer stock. Add places in Settings.',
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

    final product = _selectedProduct;
    final what = FormSection(
      title: 'What to move',
      icon: Icons.inventory_2_rounded,
      children: [
        if (product == null)
          EntityPickerField(
            label: 'Product *',
            icon: Icons.inventory_2_rounded,
            placeholder: 'Tap to select a product',
            errorText: _submitted ? 'Choose the product to move' : null,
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
      title: 'From where to where',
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
        else ...[
          _buildFromField(context, product, productLocations),
          if (_fromLocation.isNotEmpty)
            _buildToField(context, settingsLocations),
        ],
      ],
    );
    final howMany = FormSection(
      title: 'How many',
      icon: Icons.add_box_rounded,
      accent: AppTheme.indigoColor,
      index: 2,
      children: [
        if (_fromLocation.isEmpty)
          Text(
            product == null
                ? 'Choose the product first.'
                : productLocations.isEmpty
                ? 'There is nothing to move.'
                : 'Choose the place it leaves first.',
            style: Theme.of(context).textTheme.bodyMedium,
          )
        else ...[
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
              labelText: 'Notes (optional)',
              hintText: 'e.g., moving to the shop floor',
            ),
            maxLines: 2,
          ),
        ],
      ],
    );
    final save = ValueListenableBuilder<TextEditingValue>(
      valueListenable: _quantityController,
      builder: (context, value, _) {
        final qty = int.tryParse(value.text) ?? 0;
        final exceedsStock = qty > _availableAtFrom;
        final ready = _fromLocation.isNotEmpty;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // A grey button alone does not say what is wrong.
            if (ready && exceedsStock) ...[
              PosNotice(
                product?.onlyFrom(_fromLocation) ?? 'Choose the product first.',
                tone: PosTone.warning,
              ),
              const SizedBox(height: 12),
            ],
            ShimmerButton(
              label: _isLoading ? 'Moving…' : 'Transfer Stock',
              icon: Icons.swap_horiz_rounded,
              onPressed: _isLoading || exceedsStock || !ready
                  ? null
                  : _transfer,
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
              icon: Icons.swap_horiz_rounded,
              color: AppTheme.indigoColor,
              title: 'Transfer',
            ),
          ),
          body: FormSides.fitsIn(context)
              ? _buildDesk(
                  context,
                  lastKnown(products),
                  productLocations,
                  settingsLocations,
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

  /// On a computer: type the product, how many, Enter, and the next one goes the
  /// same way.
  Widget _buildDesk(
    BuildContext context,
    List<ProductModel> products,
    List<MapEntry<String, int>> has,
    List<String> places, {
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
            title: 'What to move',
            children: [
              StockProductField(
                product: product,
                products: products,
                focusNode: searchFocus,
                onPicked: _typedProduct,
                onClear: _otherProduct,
                error: _submitted ? 'Choose the product to move' : null,
              ),
              if (product == null || has.isEmpty)
                DeskLabel(
                  'From *',
                  child: Text(
                    product?.noPlaceLine ?? 'Choose the product first.',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: product == null ? null : AppTheme.danger(context),
                    ),
                  ),
                )
              else ...[
                StockPlaces(
                  label: 'From *',
                  places: [
                    for (final MapEntry(key: place) in has) place,
                    // Just added, and nothing is there yet.
                    if (_fromLocation.isNotEmpty &&
                        !has.any((e) => e.key == _fromLocation))
                      _fromLocation,
                  ],
                  chosen: _fromLocation,
                  focusNode: placeFocus,
                  line: (place) =>
                      product.formatQuantity(product.freeAt(place)),
                  onChosen: (place) {
                    _leaves(place ?? '');
                    if (place != null) _cursorToNext();
                  },
                  onNew: () async {
                    final place = await _newPlace();
                    if (place != null && mounted) _leaves(place);
                  },
                  help: _fromLocation.isEmpty
                      ? null
                      : '${product.formatQuantity(_availableAtFrom)} '
                            'can leave here',
                  error: _submitted && _fromLocation.isEmpty
                      ? 'Choose the place it leaves'
                      : null,
                  many: _buildFromField(context, product, has),
                ),
                if (_fromLocation.isNotEmpty)
                  StockPlaces(
                    label: 'To *',
                    places: [
                      for (final place in places)
                        if (place != _fromLocation) place,
                    ],
                    chosen: _toLocation,
                    focusNode: _toFocus,
                    line: (place) =>
                        switch (product.locationQuantities[place]) {
                          final count? => product.formatQuantity(count),
                          null => null,
                        },
                    onChosen: (place) {
                      setState(() => _toLocation = place);
                      if (place != null) quantityFocus.requestFocus();
                    },
                    onNew: () async {
                      final place = await _newPlace();
                      if (place == null || !mounted) return;
                      setState(() => _toLocation = place);
                    },
                    error: _submitted && _toLocation == null
                        ? 'Choose the place it goes to'
                        : null,
                    many: _buildToField(context, places),
                  ),
              ],
              StockHowMany(
                controller: _quantityController,
                focusNode: quantityFocus,
                product: product,
                validator: _quantityError,
                onDone: _transfer,
              ),
              TextFormField(
                controller: _reasonController,
                onFieldSubmitted: (_) => _transfer(),
                decoration: const InputDecoration(
                  labelText: 'Notes (optional)',
                  hintText: 'e.g., moving to the shop floor',
                ),
              ),
            ],
          ),
        ],
        side: [
          ListenableBuilder(
            listenable: _quantityController,
            builder: (context, _) {
              final qty = int.tryParse(_quantityController.text) ?? 0;
              return StockAhead(
                product: product,
                change: {
                  if (_fromLocation.isNotEmpty) _fromLocation: -qty,
                  if (_fromLocation.isNotEmpty) ?_toLocation: qty,
                },
              );
            },
          ),
          gap,
          save,
          gap,
          StockChanges(product: product),
        ],
      ),
    );
  }

  void _leaves(String place) => setState(() {
    _fromLocation = place;
    if (_toLocation == place) _toLocation = null;
  });

  String? _quantityError(String? value) {
    if (value == null || value.isEmpty) {
      return 'Enter quantity';
    }
    final qty = int.tryParse(value);
    if (qty == null || qty <= 0) {
      return 'Enter a valid quantity';
    }
    if (_fromLocation.isEmpty) return 'Choose the place it leaves first.';
    return qty > _availableAtFrom
        ? _selectedProduct?.onlyFrom(_fromLocation)
        : null;
  }

  /// The name of a place that was just added, or null.
  Future<String?> _newPlace() {
    final settings = context.read<SettingsProvider>();
    return showAddNameDialog(
      context,
      title: 'Add new location',
      labelText: 'Location name',
      hint: 'e.g. Main Warehouse',
      validator: validateLocationName,
      onAdd: (name) => settings.addLocation(name),
    );
  }

  Widget _buildFromField(
    BuildContext context,
    ProductModel product,
    List<MapEntry<String, int>> places,
  ) {
    return GestureDetector(
      onTap: () async {
        final result = await showSearchablePicker(
          context: context,
          title: 'Leaves from',
          selectedValue: _fromLocation.isEmpty ? null : _fromLocation,
          addNewLabel: 'Add new location',
          addNewValue: '__create_new__',
          items: [
            for (final MapEntry(key: loc) in places)
              PickerItem(
                value: loc,
                label: loc,
                subtitle: product.thereNow(loc),
                leading: _placeBlock,
              ),
          ],
        );
        if (result == null || !context.mounted) return;
        if (result == '__create_new__') {
          final newName = await _newPlace();
          if (newName != null && context.mounted) {
            _leaves(newName);
          }
        } else {
          _leaves(result);
        }
      },
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: 'From *',
          prefixIcon: const Icon(Icons.location_on_rounded),
          suffixIcon: _fromLocation.isNotEmpty
              ? IconButton(
                  tooltip: 'Clear where it leaves',
                  icon: const Icon(Icons.close_rounded, size: 18),
                  onPressed: () => setState(() => _fromLocation = ''),
                )
              : const Icon(Icons.arrow_drop_down),
          helperText: _fromLocation.isEmpty
              ? null
              : '${product.formatQuantity(_availableAtFrom)} can leave here',
          errorText: _submitted && _fromLocation.isEmpty
              ? 'Choose the place it leaves'
              : null,
        ),
        child: Text(
          _fromLocation.isEmpty ? 'Choose the place it leaves' : _fromLocation,
          style: TextStyle(
            color: _fromLocation.isNotEmpty
                ? AppTheme.textPri(context)
                : AppTheme.textSec(context),
          ),
        ),
      ),
    );
  }

  Widget _buildToField(BuildContext context, List<String> places) {
    return GestureDetector(
      onTap: () async {
        final result = await showSearchablePicker(
          context: context,
          title: 'Goes to',
          selectedValue: _toLocation,
          addNewLabel: 'Add new location',
          addNewValue: '__create_new__',
          items: [
            for (final loc in places)
              if (loc != _fromLocation)
                PickerItem(value: loc, label: loc, leading: _placeBlock),
          ],
        );
        if (result == null || !context.mounted) return;
        if (result == '__create_new__') {
          final newName = await _newPlace();
          if (newName != null && context.mounted) {
            setState(() => _toLocation = newName);
          }
        } else {
          setState(() => _toLocation = result);
        }
      },
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: 'To *',
          prefixIcon: const Icon(Icons.location_on_rounded),
          suffixIcon: _toLocation != null
              ? IconButton(
                  tooltip: 'Clear where it goes',
                  icon: const Icon(Icons.close_rounded, size: 18),
                  onPressed: () => setState(() => _toLocation = null),
                )
              : const Icon(Icons.arrow_drop_down),
          errorText: _submitted && _toLocation == null
              ? 'Choose the place it goes to'
              : null,
        ),
        child: Text(
          _toLocation ?? 'Choose the place it goes to',
          style: TextStyle(
            color: _toLocation != null
                ? AppTheme.textPri(context)
                : AppTheme.textSec(context),
          ),
        ),
      ),
    );
  }

  static const _placeBlock = ToyBlock(
    icon: Icons.location_on_rounded,
    color: AppTheme.infoColor,
    size: 36,
  );
}
