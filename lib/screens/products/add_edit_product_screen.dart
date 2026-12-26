import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/app_navigation.dart';
import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/category_model.dart';
import '../../models/product_model.dart';
import '../../models/unit_conversion_rule.dart';
import '../../providers/auth_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/category_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/vendor_provider.dart';
import '../../services/unit_conversion_planner.dart';
import '../../utils/category_tree.dart';
import '../../utils/desk.dart';
import '../../utils/currency.dart';
import '../../utils/default_location.dart';
import '../../utils/dialogs.dart';
import '../../utils/new_names.dart';
import '../../utils/price_change.dart';
import '../../utils/product_hints.dart';
import '../../utils/product_look.dart';
import '../../utils/shop_barcode.dart';
import '../../utils/unit_conversion.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_list_row.dart';
import '../../widgets/bottom_action_bar.dart';
import '../../widgets/burst.dart';
import '../../widgets/custom_text_field.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/product_tax_rate_field.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/searchable_picker.dart';
import '../../widgets/success_overlay.dart';
import '../pos/widgets/pos_ui.dart';
import 'widgets/price_sheet.dart';

/// Adds a product, or changes one.
///
/// Name, price, how many and what kind come first. Everything a shop may never
/// need is folded away under "More details".
class AddEditProductScreen extends StatefulWidget {
  final ProductModel? product;

  /// Prefills the barcode when a code was scanned first.
  final String? initialBarcode;

  const AddEditProductScreen({super.key, this.product, this.initialBarcode});

  @override
  State<AddEditProductScreen> createState() => _AddEditProductScreenState();
}

class _AddEditProductScreenState extends State<AddEditProductScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameFormKey = GlobalKey<FormFieldState>();
  bool _submitted = false;
  final _name = TextEditingController();
  final _nameFocus = FocusNode();
  final _barcode = TextEditingController();
  final _hsn = TextEditingController();
  final _description = TextEditingController();
  final _lowStock = TextEditingController();
  final _cost = TextEditingController();
  final _price = TextEditingController();
  final _mrp = TextEditingController();
  final _count = TextEditingController();
  final _unitsPerPack = TextEditingController(text: '1');

  /// Null follows the workspace's usual rate.
  double? _taxRate;
  String? _categoryId;
  CategoryModel? _newCategory;

  /// The person picked the category, or came with one. Until then the form
  /// fills in its best guess as the name is typed, and says that it is one.
  bool _ownCategory = false;
  String? _company;
  String? _size;
  String _baseUnit = 'pcs';
  String _packUnit = 'box';
  String? _vendorId;
  String? _vendorName;

  /// Where the opening stock is put. Null until the person picks.
  String? _place;

  /// Whether the product follows the conversion from Settings › Unit
  /// conversions that covers it. Off is a conversion set by hand, which those
  /// rules then leave alone.
  bool _useRule = true;
  bool _showMore = false;
  bool _saving = false;

  /// The id just saved, which is not a repeat of itself while the form closes.
  String _savedId = '';

  /// Added in this sitting. Somebody typing one after another has made their
  /// choice, and the video hint only pushes the form down.
  int _added = 0;

  /// Everything as it was when the form opened or was last cleared, to know
  /// whether leaving would lose something.
  late List<Object?> _start;

  bool get hasTemplate => widget.product != null;
  bool get isEditing => hasTemplate && widget.product!.id.isNotEmpty;

  List<Object?> get _now => [
    for (final c in [
      _name,
      _barcode,
      _hsn,
      _description,
      _lowStock,
      _cost,
      _price,
      _mrp,
      _count,
      _unitsPerPack,
    ])
      c.text.trim(),
    _taxRate,
    _categoryId,
    _company,
    _size,
    _baseUnit,
    _packUnit,
    _vendorId,
    _useRule,
  ];

  bool get _hasUnsavedChanges {
    final now = _now;
    for (var i = 0; i < now.length; i++) {
      if (now[i] != _start[i]) return true;
    }
    return false;
  }

  @override
  void initState() {
    super.initState();
    final p = widget.product;
    if (p != null) {
      _name.text = p.name;
      _barcode.text = p.barcode;
      _hsn.text = p.hsnCode;
      _taxRate = p.taxRate;
      _description.text = p.description;
      _lowStock.text = '${p.lowStockThreshold}';
      _categoryId = p.categoryId.isEmpty ? null : p.categoryId;
      _ownCategory = isEditing || _categoryId != null;
      _company = p.company.isEmpty ? null : p.company;
      _size = p.size.isEmpty ? null : p.size;
      _baseUnit = p.baseUnit;
      // Some imported products have no pack unit at all.
      _packUnit = p.packUnit.isEmpty ? 'box' : p.packUnit;
      _unitsPerPack.text = '${p.unitsPerPack}';
      _cost.text = _amount(p.costPrice);
      _price.text = _amount(p.sellingPrice);
      _mrp.text = _amount(p.mrp);
      _vendorId = p.preferredVendorId.isEmpty ? null : p.preferredVendorId;
      _vendorName = p.preferredVendorName.isEmpty
          ? null
          : p.preferredVendorName;
      _useRule = !p.customConversion;
      _showMore = isEditing;
    } else {
      _lowStock.text = '$_lowStockDefault';
      _barcode.text = widget.initialBarcode?.trim() ?? '';
      _showMore = _barcode.text.isNotEmpty;
    }
    _start = _now;
    if (!hasTemplate) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        // Ready to type on a laptop. On a phone the keyboard would jump up and
        // hide half the form before it was seen.
        if (mounted && MediaQuery.sizeOf(context).width >= 940) {
          _nameFocus.requestFocus();
        }
      });
    }
  }

  /// Where the shop wants a new product's low stock limit to start.
  int get _lowStockDefault => context.read<SettingsProvider>().lowStockDefault;

  /// `140`, not `140.0`, which is what the box used to show.
  static String _amount(double value) => value > 0 ? plainNumber(value) : '';

  static double _read(TextEditingController c) => double.tryParse(c.text) ?? 0;

  @override
  void dispose() {
    for (final c in [
      _name,
      _barcode,
      _hsn,
      _description,
      _lowStock,
      _cost,
      _price,
      _mrp,
      _count,
      _unitsPerPack,
    ]) {
      c.dispose();
    }
    _nameFocus.dispose();
    super.dispose();
  }

  // -- Units ----------------------------------------------------------------

  /// The conversion from Settings covering the product as the form has it now.
  UnitConversionRule? _ruleFor(SettingsProvider settings) =>
      resolveUnitConversion(
        settings.unitConversions,
        categoryId: _categoryId ?? '',
        company: _company ?? '',
        size: _size ?? '',
      );

  /// How [rule] fits this product. A new one has no stock yet, so it simply
  /// takes the rule's units. An existing one keeps the unit its stock is
  /// counted in; only a conversion in Settings re-counts it.
  UnitChangeKind _fitOf(UnitConversionRule rule) {
    if (!isEditing) return UnitChangeKind.repack;
    final countedIn = widget.product!.baseUnit;
    if (sameLabel(countedIn, rule.baseUnit)) return UnitChangeKind.repack;
    if (sameLabel(countedIn, rule.packUnit)) return UnitChangeKind.convertStock;
    return UnitChangeKind.unitMismatch;
  }

  /// Stock already counted in the base unit would be re-labelled, not
  /// re-counted, by changing it here — "50 box" silently becoming "50 pcs".
  /// Renaming a unit and converting stock both live in Settings instead.
  bool get _baseUnitLocked =>
      isEditing &&
      (widget.product!.quantity > 0 || widget.product!.heldQuantity > 0);

  bool _showsRuleUnits(UnitConversionRule rule) =>
      (isEditing || sameLabel(_baseUnit, rule.baseUnit)) &&
      sameLabel(_packUnit, rule.packUnit) &&
      _unitsPerPack.text.trim() == '${rule.unitsPerPack}';

  void _takeRuleUnits(UnitConversionRule rule) {
    if (!isEditing) _baseUnit = rule.baseUnit;
    _packUnit = rule.packUnit;
    _unitsPerPack.text = '${rule.unitsPerPack}';
  }

  // -- Picking and making lists ---------------------------------------------

  Future<void> _scanBarcode() async {
    final code = await context.pushAppRoute<String?>(
      AppRoutes.barcodeScanner,
      extra: const BarcodeScannerArgs(captureOnly: true),
    );
    if (!mounted || code == null || code.isEmpty) return;
    setState(() => _barcode.text = code);
  }

  static const _addNew = '__create_new__';

  Future<void> _pickCategory() async {
    final categories = context.read<CategoryProvider>();
    final tree = CategoryTree(_categories(categories));
    final canMake =
        context.read<AuthProvider>().currentUser?.hasPermission(
          AppPermissions.manageCategories,
        ) ??
        false;
    final result = await showSearchablePicker(
      context: context,
      title: 'Category',
      selectedValue: _categoryId,
      addNewLabel: canMake ? 'Make a new category' : null,
      addNewValue: canMake ? _addNew : null,
      items: [
        for (final c in tree.inOrder)
          PickerItem(
            value: c.id,
            label: c.name,
            subtitle: switch (tree.parentOf(c.id)) {
              final big? => 'On ${big.name}',
              null => null,
            },
            icon: Icons.category_rounded,
          ),
      ],
    );
    if (result == null || !mounted) return;
    if (result != _addNew) {
      setState(() {
        _categoryId = result;
        _ownCategory = true;
      });
      return;
    }
    final made = await askNewCategory(context);
    if (made == null || !mounted) return;
    setState(() {
      _newCategory = made;
      _categoryId = made.id;
      _ownCategory = true;
    });
  }

  /// The categories, with one just made that has not come back yet.
  List<CategoryModel> _categories(CategoryProvider provider) => [
    ...provider.categories,
    if (_newCategory case final made?)
      if (!provider.categories.any((c) => c.id == made.id)) made,
  ];

  String? _categoryName(CategoryProvider provider) => _category(provider)?.name;

  /// The one that is chosen. None when somebody deleted it in the meantime.
  CategoryModel? _category(CategoryProvider provider) =>
      _categories(provider).where((c) => c.id == _categoryId).firstOrNull;

  Future<void> _pickFrom({
    required String title,
    required String addLabel,
    required List<String> options,
    required String? selected,
    required IconData icon,
    required Future<String?> Function(BuildContext context) ask,
    required ValueChanged<String> onPicked,
  }) async {
    // Offered to somebody who may not, it always ended with "Already exists".
    final may = mayAddMakerOrSize(context);
    var result = await showSearchablePicker(
      context: context,
      title: title,
      selectedValue: selected,
      addNewLabel: may ? addLabel : null,
      addNewValue: may ? _addNew : null,
      items: [
        for (final o in options) PickerItem(value: o, label: o, icon: icon),
      ],
    );
    if (result == _addNew && mounted) result = await ask(context);
    if (result == null || !mounted) return;
    setState(() => onPicked(result!));
  }

  // -- Saving ---------------------------------------------------------------

  bool get _canAddStock =>
      !isEditing &&
      (context.read<AuthProvider>().currentUser?.hasPermission(
            AppPermissions.stockIn,
          ) ??
          false);

  Future<bool> _agreesToRepeats(ProductModel product) async {
    final others = [
      for (final p in context.read<ProductProvider>().analyticsProducts)
        if (p.id != product.id) p,
    ];
    final sameCode = product.barcode.isEmpty
        ? null
        : others.where((p) => p.barcode == product.barcode).firstOrNull;
    if (sameCode != null) {
      final go = await showConfirmDialog(
        context,
        title: 'Barcode already used',
        message:
            '${sameCode.name} has the same barcode. When you scan it, the app '
            'cannot tell which one it is.',
        confirmLabel: 'Save anyway',
        iconColor: AppTheme.warningColor,
      );
      if (!go || !mounted) return false;
    }
    final name = product.name.toLowerCase();
    if (others.any((p) => p.name.trim().toLowerCase() == name)) {
      final go = await showConfirmDialog(
        context,
        title: 'Name already used',
        message: 'You already have a product called "${product.name}".',
        confirmLabel: isEditing ? 'Save anyway' : 'Add anyway',
        iconColor: AppTheme.warningColor,
      );
      if (!go) return false;
    }
    return true;
  }

  ProductModel _build(String userId, String userName) {
    final settings = context.read<SettingsProvider>();
    final old = isEditing ? widget.product : null;
    final rule = _ruleFor(settings);
    final ruleFits =
        rule != null && _fitOf(rule) != UnitChangeKind.unitMismatch;
    final now = DateTime.now();
    final count = _canAddStock ? int.tryParse(_count.text) ?? 0 : 0;
    final place = _place ?? defaultStockLocation(settings);
    final categories = context.read<CategoryProvider>();
    // While they are not here, what the product has is all there is to know.
    final category =
        _category(categories) ??
        (categories.idsIfLoaded == null && old != null && _categoryId != null
            ? CategoryModel(
                id: old.categoryId,
                name: old.categoryName,
                createdAt: now,
              )
            : null);
    return ProductModel(
      id: old?.id ?? '',
      name: _name.text.trim(),
      categoryId: category?.id ?? '',
      categoryName: category?.name ?? '',
      company: _company ?? '',
      size: _size ?? '',
      quantity: old?.quantity ?? count,
      unit: _baseUnit,
      baseUnit: _baseUnit,
      packUnit: _packUnit,
      unitsPerPack: int.tryParse(_unitsPerPack.text) ?? 1,
      locationQuantities:
          old?.locationQuantities ?? (count > 0 ? {place: count} : const {}),
      // Carried through even though updateProduct no longer writes them: the
      // model is used for the success message and any local echo, and leaving
      // them at the constructor defaults is what made this screen read as
      // "0 reserved" for a product with live holds.
      heldQuantity: old?.heldQuantity ?? 0,
      heldLocationQuantities: old?.heldLocationQuantities ?? const {},
      description: _description.text.trim(),
      lowStockThreshold: int.tryParse(_lowStock.text) ?? _lowStockDefault,
      costPrice: typedPrice(_cost, old?.costPrice ?? 0),
      sellingPrice: typedPrice(_price, old?.sellingPrice ?? 0),
      mrp: typedPrice(_mrp, old?.mrp ?? 0),
      createdAt: old?.createdAt ?? now,
      updatedAt: now,
      createdBy: old?.createdBy ?? userId,
      createdByName: old?.createdByName ?? userName,
      updatedBy: userId,
      updatedByName: userName,
      preferredVendorId: _vendorId ?? '',
      preferredVendorName: _vendorName ?? '',
      lastVendorId: old?.lastVendorId ?? '',
      lastVendorName: old?.lastVendorName ?? '',
      vendorPrices: old?.vendorPrices ?? const {},
      barcode: _barcode.text.trim(),
      hsnCode: _hsn.text.trim(),
      taxRate: _taxRate,
      itemGroupId: old?.itemGroupId ?? '',
      variantAttributes: old?.variantAttributes ?? const {},
      customConversion: ruleFits
          ? !_useRule
          : widget.product?.customConversion ?? false,
      unitsConvertedAt: old?.unitsConvertedAt,
      racks: old?.racks ?? const {},
    );
  }

  /// [another] keeps the form open, ready for the next product.
  Future<void> _save({bool another = false}) async {
    if (_saving) return;
    setState(() => _submitted = true);
    if (!checkForm(_formKey)) {
      HapticFeedback.heavyImpact();
      final field = _nameFormKey.currentState;
      if (field != null && field.hasError) {
        _nameFocus.requestFocus();
        Scrollable.ensureVisible(
          field.context,
          duration: const Duration(milliseconds: 280),
          alignment: 0.12,
        );
      } else {
        setState(() => _showMore = true);
        showErrorSnackBar(context, 'Something in More details is not right');
      }
      return;
    }
    final user = context.read<AuthProvider>().currentUser;
    if (user == null) {
      showErrorSnackBar(context, 'You are signed out. Sign in again.');
      return;
    }
    final product = _build(user.uid, user.name);
    if (!await _agreesToRepeats(product) || !mounted) return;
    setState(() => _saving = true);
    final products = context.read<ProductProvider>();
    final String? savedId;
    if (isEditing) {
      final ok = await products.updateProduct(
        product,
        original: widget.product,
      );
      savedId = ok ? product.id : null;
    } else {
      savedId = await products.createProduct(
        product,
        recordOpeningStock: product.quantity > 0,
      );
    }
    final saved = savedId != null;
    // Leaving while the save was on its way is allowed.
    if (!mounted) return;
    setState(() {
      _saving = false;
      _savedId = savedId ?? '';
      if (saved) _added++;
    });
    if (!saved) {
      showErrorSnackBar(
        context,
        products.errorMessage ?? 'Could not save. Try again.',
      );
      return;
    }
    HapticFeedback.lightImpact();
    final total = products.totalProducts;
    final milestone = !isEditing && isProductMilestone(total);
    if (milestone) showBurst(context);
    // Someone quick is two products on before the last message has gone. Without
    // this they line up, and Home still says "Now the next one".
    ScaffoldMessenger.of(context).clearSnackBars();
    if (another) {
      _clearForNext();
      showSuccessSnackBar(
        context,
        milestone
            ? '${product.name} added. ${milestoneWords(total)}'
            : '${product.name} added. Now the next one',
      );
      return;
    }
    _start = _now;
    showSuccessOverlay(
      context,
      message: isEditing
          ? 'Saved'
          : milestone
          ? milestoneWords(total)
          : 'Product added',
    );
  }

  void _guessCategory() {
    if (_ownCategory) return;
    _categoryId = likelyCategories(
      _name.text,
      context.read<ProductProvider>().analyticsProducts,
      _categories(context.read<CategoryProvider>()),
      limit: 1,
    ).firstOrNull?.id;
  }

  /// Ready for the next one. The brand, supplier and unit stay only while they
  /// can be seen: carried over in the folded part, they would be saved on the
  /// wrong product without anybody noticing. The category is guessed again.
  void _clearForNext() {
    setState(() {
      for (final c in [_name, _barcode, _description, _cost, _price, _mrp]) {
        c.clear();
      }
      _count.clear();
      _categoryId = null;
      _ownCategory = false;
      if (!_showMore) {
        _hsn.clear();
        _taxRate = null;
        _company = null;
        _size = null;
        _vendorId = null;
        _vendorName = null;
        _baseUnit = 'pcs';
        _packUnit = 'box';
        _unitsPerPack.text = '1';
        _lowStock.text = '$_lowStockDefault';
        _useRule = true;
      }
      _submitted = false;
      _start = _now;
    });
    _nameFocus.requestFocus();
  }

  // -- Build ----------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final rule = _ruleFor(settings);
    if (rule != null &&
        _useRule &&
        _fitOf(rule) == UnitChangeKind.repack &&
        !_showsRuleUnits(rule)) {
      // After the category, brand or sub-category changed. A frame late so the
      // controller is never written mid-build.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final untouched = !_hasUnsavedChanges;
        setState(() => _takeRuleUnits(rule));
        if (untouched) _start = _now;
      });
    }
    return PermissionGate(
      permission: isEditing
          ? AppPermissions.editProducts
          : AppPermissions.addProducts,
      featureName: isEditing ? 'Edit product' : 'Add product',
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) async {
          if (didPop) return;
          final leave = await confirmDiscardChanges(
            context,
            hasChanges: _hasUnsavedChanges,
          );
          if (leave && context.mounted) Navigator.of(context).pop();
        },
        child: CallbackShortcuts(
          // Beside the menu of a computer these keys press the marigold button
          // of any page, this one too.
          bindings: {
            if (!Desk.hasMenu(context)) ...{
              const SingleActivator(LogicalKeyboardKey.enter, control: true):
                  _save,
              const SingleActivator(LogicalKeyboardKey.enter, meta: true):
                  _save,
            },
          },
          child: PageScaffold(
            maxWidth: FormSides.widest,
            appBar: AppBar(
              title: Text(isEditing ? 'Edit product' : 'Add product'),
            ),
            bottomNavigationBar: FormSides.fitsIn(context)
                ? null
                : _bottomBar(context),
            body: DecoratedBox(
              decoration: BoxDecoration(
                gradient: AppTheme.scaffoldGrad(context),
              ),
              child: Form(
                key: _formKey,
                autovalidateMode: _submitted
                    ? AutovalidateMode.onUserInteraction
                    : AutovalidateMode.disabled,
                child: SizedBox.expand(child: LayoutBuilder(builder: _body)),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _body(BuildContext context, BoxConstraints box) {
    final wide = box.maxWidth >= 940;
    final pad = box.maxWidth >= 600 ? 24.0 : 16.0;
    final basics = [
      if (!isEditing &&
          !hasTemplate &&
          _added == 0 &&
          FeatureVisibility.watch(context).allowsId('shopScan'))
        AppListRow(
          icon: Icons.videocam_rounded,
          title: 'Many products?',
          subtitle: 'Add them by video. It is faster',
          highlighted: true,
          onTap: () => Navigator.pushNamed(context, AppRoutes.shopScan),
        ),
      _basics(context),
    ];
    final more = [_more(context), _units(context), ?_supplier(context)];
    if (FormSides.fitsIn(context)) {
      // What every product needs is on the left with the button right under it.
      // The rest is beside it, and scrolls by itself.
      const gap = SizedBox(height: 12);
      return FormSides(
        sideWidth: math.min(520, box.maxWidth * .45),
        main: [
          for (final card in basics) ...[card, gap],
          const SizedBox(height: 4),
          _buttons(),
        ],
        side: [
          for (final (i, card) in more.indexed) ...[if (i > 0) gap, card],
        ],
      );
    }
    return SingleChildScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.fromLTRB(pad, 12, pad, 24),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: wide ? 1120 : 640),
          child: wide
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: _stack(basics)),
                    const SizedBox(width: 16),
                    Expanded(child: _stack(more)),
                  ],
                )
              : _stack([
                  ...basics,
                  _MoreSwitch(
                    open: _showMore,
                    onTap: () => setState(() => _showMore = !_showMore),
                  ),
                  if (_showMore) ...more,
                ]),
        ),
      ),
    );
  }

  Widget _stack(List<Widget> cards) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 12,
    children: cards,
  );

  Widget _basics(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final categories = context.watch<CategoryProvider>();
    final products = context.watch<ProductProvider>();
    final categoryName = _categoryName(categories);
    final like = isEditing
        ? const <ProductModel>[]
        : productsLike(
            _name.text,
            products.analyticsProducts,
            excludeId: _savedId,
          );
    final guessed = _categoryId != null && !_ownCategory;
    return GlassSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Changes as the name is typed: a small thing to smile at, and it
              // shows what the list will look like.
              Padding(
                padding: const EdgeInsets.only(top: 2, right: 12),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  child: Builder(
                    key: ValueKey(_lookOf(categoryName).icon),
                    builder: (_) =>
                        ProductAvatar(look: _lookOf(categoryName), size: 56),
                  ),
                ),
              ),
              Expanded(
                child: CustomTextField(
                  controller: _name,
                  formFieldKey: _nameFormKey,
                  focusNode: _nameFocus,
                  label: 'Product name',
                  hint: 'Tata Salt 1kg',
                  textInputAction: TextInputAction.next,
                  onChanged: (_) => setState(_guessCategory),
                  validator: (value) {
                    final name = value?.trim() ?? '';
                    if (name.isEmpty) return 'Write the name of the product';
                    if (name.length < 2) return 'That name is too short';
                    if (name.length > 100) return 'That name is too long';
                    return null;
                  },
                ),
              ),
            ],
          ),
          if (like.isNotEmpty) ...[
            _AlreadyThere(products: like),
            const SizedBox(height: 16),
          ],
          if (settings.pricingEnabled) ...[
            _prices(context),
            const SizedBox(height: 18),
          ],
          if (_canAddStock) ...[
            _openingStock(context, settings),
            const SizedBox(height: 18),
          ],
          _PickField(
            key: const Key('form-category'),
            label: 'Category',
            value: categoryName,
            hint: 'What kind of product is it?',
            icon: Icons.category_rounded,
            helper: guessed ? 'My guess. Tap to change it' : null,
            onTap: _pickCategory,
            onClear: () => setState(() {
              _categoryId = null;
              _ownCategory = true;
            }),
          ),
          if (isEditing) ...[
            const SizedBox(height: 14),
            Text(
              'You have ${widget.product!.formatQuantity(widget.product!.quantity)}. '
              'To change that, use the stock buttons on the product.',
              style: TextStyle(
                fontSize: 13,
                height: 1.4,
                color: AppTheme.textTer(context),
              ),
            ),
          ],
        ],
      ),
    );
  }

  ProductLook _lookOf(String? categoryName) => ProductLook.named(
    _name.text,
    category: categoryName ?? '',
    group: _categoryId ?? '',
  );

  Widget _prices(BuildContext context) {
    final symbol = Money.symbolOf(context);
    final price = _read(_price);
    final costs = context.watch<AuthProvider>().currentUser?.seesCosts ?? false;
    final cost = costs ? _read(_cost) : 0.0;
    final ideas = price > 0
        ? const <double>[]
        : priceIdeas(cost, mrp: _read(_mrp));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: MoneyField(
                fieldKey: const Key('form-price'),
                controller: _price,
                label: 'You sell at',
                symbol: symbol,
                textInputAction: TextInputAction.next,
                onChanged: () => setState(() {}),
              ),
            ),
            if (costs) ...[
              const SizedBox(width: 12),
              Expanded(
                child: MoneyField(
                  fieldKey: const Key('form-cost'),
                  controller: _cost,
                  label: 'You buy at',
                  symbol: symbol,
                  textInputAction: TextInputAction.next,
                  onChanged: () => setState(() {}),
                ),
              ),
            ],
          ],
        ),
        ComingAndGoing(
          children: [
            if (ideas.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Sell at',
                    style: TextStyle(
                      fontSize: 13,
                      color: AppTheme.textTer(context),
                    ),
                  ),
                  for (final idea in ideas)
                    PosChoice(
                      label: Money.short(symbol, idea),
                      selected: false,
                      onTap: () =>
                          setState(() => _price.text = plainNumber(idea)),
                    ),
                ],
              ),
            ],
            if (price > 0 && (cost > 0 || _read(_mrp) > 0)) ...[
              const SizedBox(height: 10),
              EarningsLine(
                price: price,
                cost: cost,
                mrp: _read(_mrp),
                unit: _baseUnit,
              ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _openingStock(BuildContext context, SettingsProvider settings) {
    final places = settings.locations;
    final chosen = _place ?? defaultStockLocation(settings);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const Key('form-count'),
          controller: _count,
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.done,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(7),
          ],
          onChanged: (_) => setState(() {}),
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            fontFeatures: AppTheme.tabular,
            color: AppTheme.textPri(context),
          ),
          decoration: InputDecoration(
            labelText: 'How many do you have now?',
            floatingLabelBehavior: FloatingLabelBehavior.always,
            hintText: '0',
            hintStyle: TextStyle(
              fontWeight: FontWeight.w400,
              color: AppTheme.textTer(context).withValues(alpha: 0.75),
            ),
            prefixIcon: const Icon(Icons.inventory_2_rounded),
            suffixText: _baseUnit,
          ),
        ),
        if (places.length > 1 && (int.tryParse(_count.text) ?? 0) > 0) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final place in places)
                PosChoice(
                  label: place,
                  icon: Icons.location_on_rounded,
                  selected: place == chosen,
                  onTap: () => setState(() => _place = place),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _more(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final billing = context.watch<BillingSettingsProvider>().settings;
    return GlassSectionCard(
      title: 'Details',
      icon: Icons.list_alt_rounded,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 14,
        children: [
          if (settings.barcodeEnabled) _barcodeField(context),
          if (settings.pricingEnabled)
            MoneyField(
              fieldKey: const Key('form-mrp'),
              controller: _mrp,
              label: 'MRP on the pack',
              symbol: Money.symbolOf(context),
              textInputAction: TextInputAction.next,
              onChanged: () => setState(() {}),
            ),
          _PickField(
            label: 'Company',
            value: _company,
            hint: 'Who makes it: Tata, Parle',
            icon: Icons.business_rounded,
            onTap: () => _pickFrom(
              title: 'Company',
              addLabel: 'Add a new company',
              options: settings.companies,
              selected: _company,
              icon: Icons.business_rounded,
              ask: askNewCompany,
              onPicked: (v) => _company = v,
            ),
            onClear: () => setState(() => _company = null),
          ),
          _PickField(
            label: 'Size or type',
            value: _size,
            hint: 'XL, 500 g, red',
            icon: Icons.label_rounded,
            onTap: () => _pickFrom(
              title: 'Size or type',
              addLabel: 'Add a new size or type',
              options: settings.sizes,
              selected: _size,
              icon: Icons.label_rounded,
              ask: askNewSize,
              onPicked: (v) => _size = v,
            ),
            onClear: () => setState(() => _size = null),
          ),
          if (billing.enableTax)
            ProductTaxRateField(
              // Read once by the dropdown, so a cleared form needs a new one.
              key: ValueKey('tax-$_taxRate'),
              label: '${billing.taxLabel} rate',
              rate: _taxRate,
              defaultRate: billing.defaultTaxRate,
              onChanged: (rate) => setState(() => _taxRate = rate),
            ),
          TextFormField(
            controller: _hsn,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: 'HSN code (optional)',
              hintText: 'The number for tax bills, like 0902',
              prefixIcon: Icon(Icons.receipt_long_rounded),
            ),
          ),
          TextFormField(
            controller: _description,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Notes (optional)',
              hintText: 'Anything you want to remember',
              prefixIcon: Icon(Icons.notes_rounded),
            ),
          ),
        ],
      ),
    );
  }

  Widget _barcodeField(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      TextFormField(
        key: const Key('form-barcode'),
        controller: _barcode,
        textInputAction: TextInputAction.next,
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z0-9\-\._ ]')),
          LengthLimitingTextInputFormatter(64),
        ],
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          labelText: 'Barcode (optional)',
          hintText: kIsWeb
              ? 'Scan or type the code on the pack'
              : 'The code on the pack',
          prefixIcon: const Icon(Icons.qr_code_rounded),
          suffixIcon: kIsWeb
              ? null
              : IconButton(
                  tooltip: 'Scan the pack',
                  onPressed: _scanBarcode,
                  icon: const Icon(Icons.qr_code_scanner_rounded),
                ),
        ),
      ),
      if (_barcode.text.isEmpty)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const Key('form-make-barcode'),
            style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
            onPressed: () {
              HapticFeedback.selectionClick();
              setState(() => _barcode.text = newShopBarcode());
            },
            icon: const Icon(Icons.qr_code_2_rounded, size: 20),
            label: const Text('No code on it? Make one'),
          ),
        ),
    ],
  );

  Widget _units(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final rule = _ruleFor(settings);
    final fit = rule == null ? null : _fitOf(rule);
    final locked = rule != null && _useRule && fit == UnitChangeKind.repack;
    // Exact matches only: a dropdown asserts when its value is not one of its
    // items, and a product imported as "Box" would otherwise crash the form.
    final units = <String>{...settings.units, _baseUnit, _packUnit}.toList();
    DropdownButtonFormField<String> unit({
      required String name,
      required String value,
      required String label,
      String? helper,
      required ValueChanged<String>? onChanged,
    }) => DropdownButtonFormField<String>(
      icon: const Icon(Icons.expand_more_rounded),
      // Keyed on the value: initialValue is read once, and a conversion from
      // Settings changes it from outside.
      key: ValueKey('$name-$value'),
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: label,
        helperText: helper,
        helperMaxLines: 2,
      ),
      items: [
        for (final u in units) DropdownMenuItem(value: u, child: Text(u)),
      ],
      onChanged: onChanged == null ? null : (v) => onChanged(v ?? value),
    );
    return GlassSectionCard(
      title: 'Counting',
      icon: Icons.straighten_rounded,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (rule != null && fit != null)
            _ConversionRuleTile(
              rule: rule,
              fit: fit,
              useRule: _useRule,
              countedIn: isEditing ? widget.product!.baseUnit : _baseUnit,
              onChanged: (value) => setState(() => _useRule = value),
              onOpenSettings: () =>
                  Navigator.pushNamed(context, AppRoutes.unitConversions),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: unit(
                  name: 'baseUnit',
                  value: _baseUnit,
                  label: 'Counted in',
                  onChanged: _baseUnitLocked || locked
                      ? null
                      : (v) => setState(() => _baseUnit = v),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextFormField(
                  key: const Key('form-low'),
                  controller: _lowStock,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(7),
                  ],
                  decoration: InputDecoration(
                    labelText: 'Low stock limit',
                    helperText: 'Tell me when this few are left',
                    helperMaxLines: 2,
                    suffixText: _baseUnit,
                  ),
                ),
              ),
            ],
          ),
          if (_baseUnitLocked)
            _UnitIsLocked(
              onChange:
                  context.watch<AuthProvider>().currentUser?.hasPermission(
                        AppPermissions.manageCompanySettings,
                      ) ??
                      false
                  ? () =>
                        Navigator.pushNamed(context, AppRoutes.unitConversions)
                  : null,
            ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: unit(
                  name: 'packUnit',
                  value: _packUnit,
                  label: 'Bought in',
                  onChanged: locked
                      ? null
                      : (v) => setState(() => _packUnit = v),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextFormField(
                  key: const Key('form-per-pack'),
                  controller: _unitsPerPack,
                  enabled: !locked,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(6),
                  ],
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: '$_baseUnit in one $_packUnit',
                    helperText: 'Leave 1 if you do not use packs',
                    helperMaxLines: 2,
                  ),
                  validator: (value) => (int.tryParse(value ?? '') ?? 0) <= 0
                      ? 'Write 1 or more'
                      : null,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget? _supplier(BuildContext context) {
    if (!context.watch<SettingsProvider>().vendorsEnabled) return null;
    final vendors = context.watch<VendorProvider>();
    if (vendors.activeVendors.isEmpty && _vendorName == null) return null;
    return GlassSectionCard(
      child: _PickField(
        label: 'Supplier',
        value: _vendorName,
        hint: 'Who do you buy it from?',
        icon: Icons.local_shipping_rounded,
        onTap: () async {
          final result = await showSearchablePicker(
            context: context,
            title: 'Supplier',
            selectedValue: _vendorId,
            items: [
              for (final v in vendors.activeVendors)
                PickerItem(
                  value: v.id,
                  label: v.name,
                  subtitle: v.phone.isNotEmpty ? v.phone : null,
                  icon: Icons.local_shipping_rounded,
                ),
            ],
          );
          if (result == null || !mounted) return;
          setState(() {
            _vendorId = result;
            _vendorName = vendors.getVendorById(result)?.name;
          });
        },
        onClear: () => setState(() {
          _vendorId = null;
          _vendorName = null;
        }),
      ),
    );
  }

  /// Save, and when adding, save and stay for the next one.
  Widget _buttons() {
    final save = ShimmerButton(
      key: const Key('form-save'),
      label: _saving
          ? 'Saving…'
          : isEditing
          ? 'Save'
          : 'Add product',
      onPressed: _saving ? null : _save,
    );
    return isEditing
        ? SizedBox(width: double.infinity, child: save)
        : Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  key: const Key('form-save-next'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 50),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  onPressed: _saving ? null : () => _save(another: true),
                  child: const Text('Add, then next'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(child: save),
            ],
          );
  }

  Widget _bottomBar(BuildContext context) => Padding(
    // Up with the keyboard, so saving is never behind it.
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: BottomActionBar(child: _buttons()),
  );
}

/// Counts worth a small cheer.
bool isProductMilestone(int count) =>
    const {1, 10, 25, 50, 100, 250, 500}.contains(count) ||
    (count > 0 && count % 1000 == 0);

String milestoneWords(int count) =>
    count == 1 ? 'Your first product!' : 'You have $count products now!';

/// A box that opens a list to pick from.
class _PickField extends StatelessWidget {
  const _PickField({
    super.key,
    required this.label,
    required this.value,
    required this.hint,
    required this.icon,
    required this.onTap,
    required this.onClear,
    this.helper,
  });

  final String label;
  final String? helper;
  final String? value;
  final String hint;
  final IconData icon;
  final VoidCallback onTap;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final value = this.value;
    return Semantics(
      button: true,
      label: value == null ? '$label. $hint' : '$label: $value',
      excludeSemantics: value == null,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: label,
            floatingLabelBehavior: FloatingLabelBehavior.always,
            helperText: helper,
            prefixIcon: Icon(helper == null ? icon : Icons.lightbulb_rounded),
            suffixIcon: value == null
                ? const Icon(Icons.expand_more_rounded)
                : IconButton(
                    tooltip: 'Clear ${label.toLowerCase()}',
                    onPressed: onClear,
                    icon: const Icon(Icons.close_rounded, size: 18),
                  ),
          ),
          child: Text(
            value ?? hint,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 15,
              fontWeight: value == null ? FontWeight.w400 : FontWeight.w600,
              color: value == null
                  ? AppTheme.textTer(context)
                  : AppTheme.textPri(context),
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens and closes the part of the form most products do not need.
class _MoreSwitch extends StatelessWidget {
  const _MoreSwitch({required this.open, required this.onTap});

  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    expanded: open,
    child: InkWell(
      key: const Key('form-more'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTheme.radiusMD),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    open ? 'Fewer details' : 'More details',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.primaryText(context),
                    ),
                  ),
                  if (!open)
                    Text(
                      'Barcode, MRP, company, tax, packs, low stock limit',
                      style: TextStyle(
                        fontSize: 13,
                        color: AppTheme.textTer(context),
                      ),
                    ),
                ],
              ),
            ),
            Icon(
              open ? Icons.expand_less_rounded : Icons.expand_more_rounded,
              color: AppTheme.primaryText(context),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Products that look like the one being typed, before it is added twice.
class _AlreadyThere extends StatelessWidget {
  const _AlreadyThere({required this.products});

  final List<ProductModel> products;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(12, 10, 4, 4),
    decoration: BoxDecoration(
      color: AppTheme.tint(context, AppTheme.info(context)),
      borderRadius: BorderRadius.circular(AppTheme.radiusMD),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Already in your list?',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: AppTheme.textSec(context),
          ),
        ),
        for (final p in products)
          InkWell(
            onTap: () =>
                context.pushAppRoute(AppRoutes.productDetail, extra: p),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Row(
                children: [
                  ProductAvatar.of(p, size: 32),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      p.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textPri(context),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    p.formatQuantity(p.quantity),
                    style: TextStyle(
                      fontSize: 13,
                      color: AppTheme.textSec(context),
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded, size: 20),
                ],
              ),
            ),
          ),
      ],
    ),
  );
}

/// Why the unit cannot be changed here, and the way to where it can. It stood
/// under half a row and ended in "change this in Se…".
class _UnitIsLocked extends StatelessWidget {
  const _UnitIsLocked({required this.onChange});

  /// Null for who may not change it.
  final VoidCallback? onChange;

  @override
  Widget build(BuildContext context) => InkWell(
    key: const Key('unit-is-locked'),
    onTap: onChange,
    borderRadius: BorderRadius.circular(AppTheme.radiusSM),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Row(
        children: [
          Icon(
            Icons.lock_outline_rounded,
            size: 18,
            color: AppTheme.iconMute(context),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              onChange == null
                  ? 'You have stock of this, so only the owner can change how it is counted.'
                  : 'You have stock of this. Change how it is counted in Settings.',
              style: TextStyle(
                fontSize: 13,
                height: 1.35,
                color: onChange == null
                    ? AppTheme.textSec(context)
                    : AppTheme.primaryText(context),
              ),
            ),
          ),
          if (onChange != null)
            Icon(
              Icons.chevron_right_rounded,
              size: 20,
              color: AppTheme.iconMute(context),
            ),
        ],
      ),
    ),
  );
}

/// The conversion from Settings › Unit conversions covering this product, and
/// whether the product follows it.
class _ConversionRuleTile extends StatelessWidget {
  const _ConversionRuleTile({
    required this.rule,
    required this.fit,
    required this.useRule,
    required this.countedIn,
    required this.onChanged,
    required this.onOpenSettings,
  });

  final UnitConversionRule rule;
  final UnitChangeKind fit;
  final bool useRule;
  final String countedIn;
  final ValueChanged<bool> onChanged;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final applies = fit != UnitChangeKind.unitMismatch;
    final String detail;
    if (!applies) {
      detail =
          'Doesn\'t apply: this product is counted in $countedIn, not '
          '${rule.baseUnit} or ${rule.packUnit}.';
    } else if (!useRule) {
      detail =
          'You set this by hand for this product. Settings will not change it.';
    } else if (fit == UnitChangeKind.convertStock) {
      detail =
          'Counted in ${rule.packUnit} now. It will change to ${rule.baseUnit} in Settings › Unit '
          'conversions.';
    } else {
      detail = 'Changing this conversion in Settings updates this product.';
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      decoration: BoxDecoration(
        color: AppTheme.violet(context).withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
        border: Border.all(
          color: AppTheme.violet(context).withValues(alpha: 0.25),
        ),
      ),
      child: Row(
        children: [
          Icon(Icons.autorenew_rounded, color: AppTheme.violet(context)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'From Settings: ${rule.label}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  detail,
                  style: TextStyle(
                    fontSize: 12,
                    color: AppTheme.textSec(context),
                  ),
                ),
                if (applies && useRule && fit == UnitChangeKind.convertStock)
                  TextButton(
                    style: TextButton.styleFrom(padding: EdgeInsets.zero),
                    onPressed: onOpenSettings,
                    child: const Text('Open Unit conversions'),
                  ),
              ],
            ),
          ),
          if (applies) Switch(value: useRule, onChanged: onChanged),
        ],
      ),
    );
  }
}
