import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../utils/default_location.dart';
import '../../utils/stock_places.dart';
import '../../utils/dialogs.dart';
import '../../models/product_model.dart';
import '../../providers/product_provider.dart';
import '../../providers/stock_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/settings_provider.dart';
import '../../utils/responsive.dart';
import '../../utils/unit_conversion.dart';
import '../../widgets/app_bar_title_row.dart';
import '../../widgets/animations.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/entity_picker_field.dart';
import '../../widgets/form_section.dart';
import '../../widgets/success_overlay.dart';
import '../../widgets/product_picker.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/record_card.dart';
import '../../widgets/searchable_picker.dart';
import '../../config/permissions.dart';
import 'stock_words.dart';
import 'widgets/kept_short_notice.dart';
import 'widgets/stock_desk.dart';

class StockAdjustmentScreen extends StatefulWidget {
  final ProductModel? product;
  const StockAdjustmentScreen({super.key, this.product});

  @override
  State<StockAdjustmentScreen> createState() => _StockAdjustmentScreenState();
}

class _StockAdjustmentScreenState extends State<StockAdjustmentScreen>
    with StockByKeys {
  final _formKey = GlobalKey<FormState>();
  final _actualPackCtrl = TextEditingController();
  final _actualCountCtrl = TextEditingController();
  final _reasonCtrl = TextEditingController();

  ProductModel? _selectedProduct;
  String? _selectedLocation;

  /// Filled in by the form because there is only one place.
  String? _givenPlace;

  /// Where the last one was counted, on a computer. One counts a whole shelf, so
  /// it stays chosen for the next product.
  String? _keptPlace;
  final _piecesFocus = FocusNode(debugLabel: 'loose pieces');
  bool _saving = false;

  bool get _hasUnsavedChanges =>
      _actualPackCtrl.text.trim().isNotEmpty ||
      _actualCountCtrl.text.trim().isNotEmpty ||
      _reasonCtrl.text.trim().isNotEmpty ||
      (_selectedProduct != null && widget.product == null) ||
      (_selectedLocation != null &&
          _selectedLocation != _givenPlace &&
          _selectedLocation != _keptPlace);

  int get _currentStock {
    if (_selectedProduct == null || _selectedLocation == null) return 0;
    return _selectedProduct!.locationQuantities[_selectedLocation] ?? 0;
  }

  /// The physical count the user entered, in base units.
  ///
  /// This — not [_difference] — is what gets sent. A count is an absolute
  /// statement, and [_currentStock] comes from a ProductProvider model cached
  /// for up to two minutes, so a delta computed here could be measured against
  /// a figure that was already out of date.
  int get _actualQuantity => toBaseQuantity(
    packs: int.tryParse(_actualPackCtrl.text) ?? 0,
    pieces: int.tryParse(_actualCountCtrl.text) ?? 0,
    unitsPerPack: _selectedProduct?.unitsPerPack ?? 1,
  );

  /// The change this screen *expects*, for display and to disable the button
  /// when there is nothing to do. The figure actually applied is derived
  /// server-side and may differ if stock moved while the form was open.
  int get _difference => _actualQuantity - _currentStock;

  /// Three boxes and nothing loose is a count too. It used to ask for a 0 in the
  /// second field, and said nothing about the difference until it had one.
  bool get _hasCount =>
      _actualCountCtrl.text.isNotEmpty ||
      ((_selectedProduct?.hasPackUnit ?? false) &&
          _actualPackCtrl.text.isNotEmpty);

  @override
  void initState() {
    super.initState();
    if (widget.product != null) {
      _selectedProduct = widget.product;
      cursorAfterProduct(() => _selectedLocation == null);
    }
    _actualPackCtrl.addListener(_onChanged);
    _actualCountCtrl.addListener(_onChanged);
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _actualPackCtrl.removeListener(_onChanged);
    _actualCountCtrl.removeListener(_onChanged);
    _actualPackCtrl.dispose();
    _actualCountCtrl.dispose();
    _reasonCtrl.dispose();
    _piecesFocus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving) return;
    if (!_formKey.currentState!.validate()) return;
    if (_selectedProduct == null || _selectedLocation == null) return;
    if (_difference == 0) {
      showInfoSnackBar(
        context,
        'Your count matches the stock. Nothing to correct.',
      );
      return;
    }

    setState(() => _saving = true);

    final auth = context.read<AuthProvider>();
    final stockProvider = context.read<StockProvider>();
    final reason = _reasonCtrl.text.trim().isEmpty
        ? 'Stock correction'
        : _reasonCtrl.text.trim();

    final success = await stockProvider.recordAdjustment(
      expectedBaseUnit: _selectedProduct!.baseUnit,
      productId: _selectedProduct!.id,
      productName: _selectedProduct!.name,
      // The counted figure, not the delta this screen computed from a cached
      // product. The delta is derived inside the write transaction, so the
      // product lands on the number that was physically counted even if stock
      // moved while this form was open.
      countedQuantity: _actualQuantity,
      location: _selectedLocation!,
      userId: auth.currentUser!.uid,
      userName: auth.currentUser!.name,
      reason: 'Correction: $reason',
    );

    if (!mounted) return;
    setState(() => _saving = false);

    if (success) {
      context.read<ProductProvider>().refreshProducts();
      final counted =
          'Counted ${_selectedProduct?.formatQuantity(_actualQuantity) ?? '$_actualQuantity units'} '
          'at $_selectedLocation';
      if (widget.product == null && FormSides.fitsIn(context)) {
        // On a computer it is ready for the next product at once.
        showSaved(context, counted);
        _keptPlace = _selectedLocation;
        _otherProduct();
        _reasonCtrl.clear();
      } else {
        showSuccessOverlay(context, message: counted);
      }
    } else {
      showErrorSnackBar(
        context,
        stockProvider.errorMessage ?? 'Could not save the correction',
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

  void _take(ProductModel? p) => setState(() {
    _selectedProduct = p;
    _selectedLocation = _keptPlace;
    // Both boxes: a packs figure left from the last product still counted
    // (hidden, ×1) when the new one has no pack.
    _actualPackCtrl.clear();
    _actualCountCtrl.clear();
  });

  /// Typed or scanned right in the page, on a computer.
  void _typedProduct(ProductModel p) {
    _take(p);
    cursorAfterProduct(() => _selectedLocation == null);
  }

  void _otherProduct() {
    _take(null);
    cursorTo(searchFocus);
  }

  /// The product was converted to count in another unit while this form was
  /// open, so a count typed against the old unit no longer means what it did.
  /// Clear it rather than save it in the new one.
  void _unitsChanged(ProductModel fresh) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _actualPackCtrl.clear();
      _actualCountCtrl.clear();
      showInfoSnackBar(
        context,
        '${fresh.name} is now counted in ${fresh.baseUnit}. '
        'Enter the count again.',
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final canAdjust =
        auth.currentUser?.hasPermission(AppPermissions.adjustStock) ?? false;

    if (!canAdjust) {
      return PageScaffold(
        appBar: AppBar(
          title: const AppBarTitleRow(
            icon: Icons.tune_rounded,
            color: AppTheme.warningColor,
            title: 'Correct stock',
          ),
        ),
        body: EmptyStateWidget(
          icon: Icons.lock_outline_rounded,
          title: 'You may not correct stock',
          subtitle: '${auth.askOwner} if a number is wrong.',
        ),
      );
    }

    final productProvider = context.watch<ProductProvider>();
    final settings = context.watch<SettingsProvider>();
    final products = productProvider.analyticsProducts;
    final locations = settings.locations;
    _givenPlace = onlyPlace(settings, _selectedProduct);
    _selectedLocation ??= _givenPlace;

    if (_selectedProduct != null) {
      final fresh = products
          .where((p) => p.id == _selectedProduct!.id)
          .firstOrNull;
      if (fresh != null) {
        if (!sameLabel(fresh.baseUnit, _selectedProduct!.baseUnit)) {
          _unitsChanged(fresh);
        }
        _selectedProduct = fresh;
      } else if (!productProvider.isLoading) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) setState(() => _selectedProduct = null);
        });
      }
    }

    if (locations.isEmpty) {
      return PageScaffold(
        appBar: AppBar(
          title: const AppBarTitleRow(
            icon: Icons.tune_rounded,
            color: AppTheme.warningColor,
            title: 'Correct stock',
          ),
        ),
        body: EmptyStateWidget(
          icon: Icons.location_off_rounded,
          title: 'No places added yet',
          subtitle:
              'Say in Settings where your goods lie, then you can correct stock.',
          buttonText: 'Add a place',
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

    final locQty = _selectedProduct?.locationQuantities ?? {};
    final seen = <String>{};
    final allLocations = <String>[];
    // Nobody can count what is on the way.
    for (final loc in locQty.keys.where(isShelf)) {
      if (seen.add(loc.toLowerCase())) allLocations.add(loc);
    }
    for (final loc in locations) {
      if (seen.add(loc.toLowerCase())) allLocations.add(loc);
    }

    final product = _selectedProduct;
    final what = FormSection(
      title: 'What you counted',
      icon: Icons.inventory_2_rounded,
      children: [
        if (product == null)
          EntityPickerField(
            label: 'Product *',
            icon: Icons.inventory_2_rounded,
            placeholder: 'Tap to select a product',
            onTap: () => _pickProduct(products),
          )
        else
          RecordCard(
            leading: ProductAvatar.of(product),
            title: product.name,
            subtitle: product.placesLine,
            trailing: widget.product == null
                ? Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: Icon(
                      Icons.unfold_more_rounded,
                      size: 18,
                      color: AppTheme.iconMute(context),
                    ),
                  )
                : null,
            footer: Padding(
              padding: EdgeInsets.only(right: widget.product == null ? 10 : 0),
              child: StockMeter.of(product),
            ),
            onTap: widget.product == null ? () => _pickProduct(products) : null,
          ),
      ],
    );
    final where = FormSection(
      title: 'Where you counted',
      icon: Icons.location_on_rounded,
      accent: AppTheme.infoColor,
      index: 1,
      children: [
        if (product == null)
          Text(
            'Choose the product first.',
            style: Theme.of(context).textTheme.bodyMedium,
          )
        else
          _buildLocationField(context, product, allLocations),
      ],
    );
    final count = FormSection(
      title: 'Your count',
      icon: Icons.fact_check_rounded,
      accent: AppTheme.warningColor,
      index: 2,
      children: [
        if (product == null || _selectedLocation == null)
          Text(
            product == null
                ? 'Choose the product and the place first.'
                : 'Choose the place first.',
            style: Theme.of(context).textTheme.bodyMedium,
          )
        else ...[
          _buildCount(context, product),
          TextFormField(
            controller: _reasonCtrl,
            decoration: const InputDecoration(
              labelText: 'Reason (optional)',
              hintText: 'e.g. counted by hand',
            ),
            maxLines: 1,
            textCapitalization: TextCapitalization.sentences,
          ),
        ],
      ],
    );
    final save = ShimmerButton(
      label: _saving
          ? 'Saving…'
          : _difference == 0 && _hasCount
          ? 'Nothing to change'
          : 'Save correction',
      icon: Icons.check_rounded,
      onPressed: _saving || _difference == 0 ? null : _submit,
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
      child: PageScaffold(
        maxWidth: FormSides.widest,
        appBar: AppBar(
          title: const AppBarTitleRow(
            icon: Icons.tune_rounded,
            color: AppTheme.warningColor,
            title: 'Correct stock',
          ),
        ),
        // After each change they are loaded again, and for a moment there are
        // none.
        body: products.isEmpty && !productProvider.isLoading
            ? EmptyStateWidget(
                icon: Icons.inventory_2_outlined,
                title: 'No Products Yet',
                subtitle:
                    'Add a product first. Then you can correct its stock.',
                buttonText: 'Add Product',
                onButtonPressed: () =>
                    Navigator.pushNamed(context, AppRoutes.addProduct),
              )
            : FormSides.fitsIn(context)
            ? _buildDesk(context, lastKnown(products), allLocations, save: save)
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
                                  child: Column(children: [count, save]),
                                ),
                              ],
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [what, where, count, save],
                            ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  /// On a computer: type the product, the count, Enter, and the next one on the
  /// shelf.
  Widget _buildDesk(
    BuildContext context,
    List<ProductModel> products,
    List<String> places, {
    required Widget save,
  }) {
    const gap = SizedBox(height: 14);
    final product = _selectedProduct;
    return Form(
      key: _formKey,
      child: FormSides(
        main: [
          DeskPanel(
            title: 'What you counted',
            children: [
              StockProductField(
                product: product,
                products: products,
                focusNode: searchFocus,
                onPicked: _typedProduct,
                onClear: widget.product == null ? _otherProduct : null,
              ),
              StockPlaces(
                label: 'Where you counted *',
                places: places,
                chosen: _selectedLocation,
                focusNode: placeFocus,
                line: (place) => switch (product?.locationQuantities[place]) {
                  final count? => product!.formatQuantity(count),
                  null => null,
                },
                onChosen: (place) {
                  setState(() {
                    // Kept when the product is chosen after the place.
                    _selectedLocation = _keptPlace = place;
                    _actualPackCtrl.clear();
                    _actualCountCtrl.clear();
                  });
                  if (place != null) cursorTo(quantityFocus);
                },
                many: product == null
                    ? const DeskLabel(
                        'Where you counted *',
                        child: Text('Choose the product first.'),
                      )
                    : _buildLocationField(context, product, places),
              ),
            ],
          ),
          gap,
          DeskPanel(
            title: 'Your count',
            children: [
              if (product == null || _selectedLocation == null)
                Text(
                  product == null
                      ? 'Choose the product and the place first.'
                      : 'Choose the place first.',
                  style: Theme.of(context).textTheme.bodyMedium,
                )
              else ...[
                _buildCount(context, product),
                TextFormField(
                  controller: _reasonCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Reason (optional)',
                    hintText: 'e.g. counted by hand',
                  ),
                  textCapitalization: TextCapitalization.sentences,
                  onFieldSubmitted: (_) => _submit(),
                ),
              ],
            ],
          ),
        ],
        side: [
          StockAhead(
            product: product,
            change: {if (_hasCount) ?_selectedLocation: _difference},
          ),
          gap,
          save,
          gap,
          StockChanges(product: product),
        ],
      ),
    );
  }

  Widget _buildLocationField(
    BuildContext context,
    ProductModel product,
    List<String> places,
  ) {
    return FormField<String>(
      validator: (_) => _selectedLocation == null ? 'Choose the place.' : null,
      builder: (field) => GestureDetector(
        onTap: () async {
          final result = await showSearchablePicker(
            context: context,
            title: 'Place',
            selectedValue: _selectedLocation,
            items: places.map((l) {
              final qty = product.locationQuantities[l];
              return PickerItem(
                value: l,
                label: l,
                subtitle: qty != null
                    ? '${product.formatQuantity(qty)} there now'
                    : null,
                leading: const ToyBlock(
                  icon: Icons.location_on_rounded,
                  color: AppTheme.infoColor,
                  size: 36,
                ),
              );
            }).toList(),
          );
          if (result != null) {
            setState(() {
              _selectedLocation = result;
              _actualPackCtrl.clear();
              _actualCountCtrl.clear();
            });
            field.didChange(result);
          }
        },
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: 'Place *',
            prefixIcon: const Icon(Icons.location_on_rounded),
            suffixIcon: const Icon(Icons.arrow_drop_down),
            errorText: field.errorText,
          ),
          child: Text(
            _selectedLocation ?? 'Choose the place',
            style: TextStyle(
              color: _selectedLocation != null
                  ? AppTheme.textPri(context)
                  : AppTheme.textSec(context),
            ),
          ),
        ),
      ),
    );
  }

  /// What the app says, what was counted, and in words what is between them.
  Widget _buildCount(BuildContext context, ProductModel product) {
    final gap = _difference;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'The app says',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: Text(
                product.formatQuantity(_currentStock),
                textAlign: TextAlign.end,
                style: AppTheme.display(
                  20,
                  weight: FontWeight.w700,
                  color: AppTheme.textPri(context),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (product.hasPackUnit) ...[
              Expanded(
                child: _countField(
                  _actualPackCtrl,
                  label: 'You counted',
                  unit: product.packUnit,
                  focus: quantityFocus,
                  onDone: _piecesFocus.requestFocus,
                ),
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: _countField(
                _actualCountCtrl,
                label: product.hasPackUnit ? '+ loose' : 'You counted',
                unit: product.baseUnit,
                validator: (_) => _hasCount ? null : 'Enter your count',
                focus: product.hasPackUnit ? _piecesFocus : quantityFocus,
                onDone: _submit,
              ),
            ),
          ],
        ),
        if (_hasCount) ...[
          const SizedBox(height: 12),
          Text(
            gap == 0
                ? 'The same. Nothing to correct.'
                : '${product.formatQuantity(gap.abs())} '
                      '${gap > 0 ? 'more' : 'less'} than the app says',
            style: AppTheme.display(
              16,
              weight: FontWeight.w700,
              height: 1.25,
              color: gap == 0
                  ? AppTheme.textSec(context)
                  : gap > 0
                  ? AppTheme.success(context)
                  : AppTheme.danger(context),
            ),
          ),
          if (_selectedLocation case final place?)
            KeptShortNotice(
              product,
              place: place,
              counted: _actualQuantity,
              padding: const EdgeInsets.only(top: 12),
            ),
        ],
      ],
    );
  }

  Widget _countField(
    TextEditingController controller, {
    required String label,
    required String unit,
    required FocusNode focus,
    required VoidCallback onDone,
    FormFieldValidator<String>? validator,
  }) => TextFormField(
    controller: controller,
    focusNode: focus,
    // On a computer Enter goes on. On a phone it puts the keyboard away.
    onEditingComplete: FormSides.fitsIn(context) ? () {} : null,
    onFieldSubmitted: FormSides.fitsIn(context) ? (_) => onDone() : null,
    keyboardType: TextInputType.number,
    style: AppTheme.display(
      24,
      weight: FontWeight.w700,
      color: AppTheme.textPri(context),
    ),
    decoration: InputDecoration(
      labelText: label,
      floatingLabelBehavior: FloatingLabelBehavior.always,
      hintText: '0',
      hintStyle: AppTheme.display(
        24,
        weight: FontWeight.w700,
        color: AppTheme.textMute(context).withValues(alpha: 0.5),
      ),
      suffixText: unit,
      suffixStyle: TextStyle(fontSize: 14, color: AppTheme.textSec(context)),
    ),
    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
    validator: validator,
  );
}
