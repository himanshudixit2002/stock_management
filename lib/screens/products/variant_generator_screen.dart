import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../models/product_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/category_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../utils/currency.dart';
import '../../utils/dialogs.dart';
import '../../utils/product_look.dart';
import '../../utils/responsive.dart';
import '../../utils/variant_helpers.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/success_overlay.dart';
import 'widgets/price_sheet.dart' show priceInput;

/// Bulk-creates product SKUs for every combination of attribute axes
/// (for example Size: S, M, L × Color: Red, Blue) sharing one `itemGroupId`.
class VariantGeneratorScreen extends StatefulWidget {
  const VariantGeneratorScreen({super.key});

  @override
  State<VariantGeneratorScreen> createState() => _VariantGeneratorScreenState();
}

class _VariantGeneratorScreenState extends State<VariantGeneratorScreen> {
  final _formKey = GlobalKey<FormState>();
  final _baseNameCtrl = TextEditingController();
  final _hsnCtrl = TextEditingController();
  final _costCtrl = TextEditingController();
  final _priceCtrl = TextEditingController();
  final _lowStockCtrl = TextEditingController();

  /// Where the shop wants a new product's low stock limit to start.
  int get _lowStockDefault => context.read<SettingsProvider>().lowStockDefault;
  final _attr1KeyCtrl = TextEditingController(text: 'Size');
  final _attr1ValsCtrl = TextEditingController();
  final _attr2KeyCtrl = TextEditingController(text: 'Color');
  final _attr2ValsCtrl = TextEditingController();
  String? _selectedCategoryId;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    // Not when the box is first drawn: somebody who may not add products never
    // sees it, and then leaving the page looked for the shop's settings too late.
    _lowStockCtrl.text = '$_lowStockDefault';
  }

  @override
  void dispose() {
    _baseNameCtrl.dispose();
    _hsnCtrl.dispose();
    _costCtrl.dispose();
    _priceCtrl.dispose();
    _lowStockCtrl.dispose();
    _attr1KeyCtrl.dispose();
    _attr1ValsCtrl.dispose();
    _attr2KeyCtrl.dispose();
    _attr2ValsCtrl.dispose();
    super.dispose();
  }

  List<String> _splitValues(String raw) =>
      raw.split(',').map((v) => v.trim()).where((v) => v.isNotEmpty).toList();

  List<Map<String, String>> get _previewCombos {
    final axes = <String, List<String>>{};
    final k1 = _attr1KeyCtrl.text.trim();
    final v1 = _splitValues(_attr1ValsCtrl.text);
    if (k1.isNotEmpty && v1.isNotEmpty) axes[k1] = v1;

    final k2 = _attr2KeyCtrl.text.trim();
    final v2 = _splitValues(_attr2ValsCtrl.text);
    if (k2.isNotEmpty && v2.isNotEmpty) axes[k2] = v2;

    return VariantHelpers.generateCombinations(axes);
  }

  /// Names that are in the products. Trying again after "8 of 12 added" used to
  /// add all twelve once more.
  Set<String> get _taken => {
    for (final p in context.read<ProductProvider>().analyticsProducts)
      p.name.trim().toLowerCase(),
    ..._added,
  };
  final _added = <String>{};

  /// The same for a second try, so that they stay one family.
  String? _groupId;
  int _done = 0;

  bool _isNew(Set<String> taken, Map<String, String> combo) => !taken.contains(
    VariantHelpers.variantSkuName(
      _baseNameCtrl.text.trim(),
      combo,
    ).toLowerCase(),
  );

  Future<void> _generate() async {
    if (!_formKey.currentState!.validate()) return;
    if (_selectedCategoryId == null) {
      showErrorSnackBar(context, 'Choose what kind of product it is');
      return;
    }
    final combos = _previewCombos;
    if (combos.isEmpty) {
      showErrorSnackBar(
        context,
        'Write the sizes with commas between them: S, M, L',
      );
      return;
    }
    if (combos.length > 50) {
      showErrorSnackBar(context, 'You can make up to 50 at one time');
      return;
    }
    final taken = _taken;
    final todo = [
      for (final combo in combos)
        if (_isNew(taken, combo)) combo,
    ];
    if (todo.isEmpty) {
      showInfoSnackBar(context, 'All of these are in your products already.');
      return;
    }

    final user = context.read<AuthProvider>().currentUser;
    if (user == null) {
      showErrorSnackBar(context, 'Sign in again to go on.');
      return;
    }

    final category = context.read<CategoryProvider>().getCategoryById(
      _selectedCategoryId!,
    );
    final productProvider = context.read<ProductProvider>();
    final groupId = _groupId ??= 'grp_${DateTime.now().microsecondsSinceEpoch}';
    final baseName = _baseNameCtrl.text.trim();
    final hsn = _hsnCtrl.text.trim();
    final cost = double.tryParse(_costCtrl.text.trim()) ?? 0;
    final price = double.tryParse(_priceCtrl.text.trim()) ?? 0;
    final lowStock =
        int.tryParse(_lowStockCtrl.text.trim()) ?? _lowStockDefault;
    final now = DateTime.now();

    setState(() {
      _saving = true;
      _done = 0;
    });
    for (final attrs in todo) {
      final sku = ProductModel(
        id: '',
        name: VariantHelpers.variantSkuName(baseName, attrs),
        categoryId: _selectedCategoryId!,
        categoryName: category?.name ?? '',
        quantity: 0,
        hsnCode: hsn,
        itemGroupId: groupId,
        variantAttributes: attrs,
        costPrice: cost,
        sellingPrice: price,
        lowStockThreshold: lowStock,
        createdAt: now,
        updatedAt: now,
        createdBy: user.uid,
        createdByName: user.name,
        updatedBy: user.uid,
        updatedByName: user.name,
      );
      // What stops one stops the others too.
      if (!await productProvider.addProduct(sku)) break;
      _added.add(sku.name.toLowerCase());
      if (!mounted) return;
      setState(() => _done++);
    }

    if (!mounted) return;
    final created = _done;
    setState(() => _saving = false);
    if (created == todo.length) {
      // The next ones are another family.
      _groupId = null;
      await showSuccessOverlay(
        context,
        message: created == 1 ? '1 product added' : '$created products added',
      );
    } else if (created > 0) {
      showInfoSnackBar(
        context,
        '$created of ${todo.length} are added. '
        '${productProvider.errorMessage ?? 'The others could not be saved.'} '
        'Press once more for the other ${todo.length - created}.',
      );
    } else {
      showErrorSnackBar(
        context,
        productProvider.errorMessage ?? 'Could not add the sizes and colours',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.addProducts,
      featureName: 'Product sizes and colours',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final categories = context.watch<CategoryProvider>().categories;
    final combos = _previewCombos;
    final baseName = _baseNameCtrl.text.trim().isEmpty
        ? 'Item'
        : _baseNameCtrl.text.trim();

    final about = GlassPanel(
      borderRadius: 16,
      useContentVariant: true,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ProductAvatar(
                look: ProductLook.named(_baseNameCtrl.text),
                size: 52,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextFormField(
                  controller: _baseNameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Product name',
                    hintText: 'Cotton T-shirt',
                  ),
                  onChanged: (_) => setState(() {}),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'Write the name of the product'
                      : null,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: categories.any((c) => c.id == _selectedCategoryId)
                ? _selectedCategoryId
                : null,
            decoration: const InputDecoration(
              labelText: 'What kind of product is it?',
            ),
            items: [
              for (final c in categories)
                DropdownMenuItem(value: c.id, child: Text(c.name)),
            ],
            onChanged: (v) => setState(() => _selectedCategoryId = v),
          ),
          const SizedBox(height: 12),
          ResponsiveFormRow(
            stackedSpacing: 12,
            children: [
              if (context.watch<AuthProvider>().currentUser?.seesCosts ?? false)
                TextFormField(
                  controller: _costCtrl,
                  decoration: InputDecoration(
                    labelText: 'You buy at',
                    prefixText: '${Money.symbolOf(context)} ',
                  ),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  // "1,200" was saved as 0.
                  inputFormatters: [priceInput],
                ),
              TextFormField(
                controller: _priceCtrl,
                decoration: InputDecoration(
                  labelText: 'You sell at',
                  prefixText: '${Money.symbolOf(context)} ',
                ),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [priceInput],
              ),
            ],
          ),
          const SizedBox(height: 12),
          ResponsiveFormRow(
            stackedSpacing: 12,
            children: [
              TextFormField(
                controller: _hsnCtrl,
                decoration: const InputDecoration(
                  labelText: 'HSN / SAC (if you know it)',
                ),
              ),
              TextFormField(
                controller: _lowStockCtrl,
                decoration: const InputDecoration(labelText: 'Low stock limit'),
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              ),
            ],
          ),
        ],
      ),
    );
    final kinds = GlassPanel(
      borderRadius: 16,
      useContentVariant: true,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Sizes and colours',
            style: AppTheme.display(17, color: AppTheme.textPri(context)),
          ),
          const SizedBox(height: 10),
          ResponsiveFormRow(
            stackedSpacing: 12,
            children: [
              TextFormField(
                controller: _attr1KeyCtrl,
                decoration: const InputDecoration(
                  labelText: 'What is different?',
                ),
                onChanged: (_) => setState(() {}),
              ),
              TextFormField(
                controller: _attr1ValsCtrl,
                decoration: const InputDecoration(
                  labelText: 'Write them with commas: S, M, L',
                ),
                onChanged: (_) => setState(() {}),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ResponsiveFormRow(
            stackedSpacing: 12,
            children: [
              TextFormField(
                controller: _attr2KeyCtrl,
                decoration: const InputDecoration(
                  labelText: 'And what else? (if you want)',
                ),
                onChanged: (_) => setState(() {}),
              ),
              TextFormField(
                controller: _attr2ValsCtrl,
                decoration: const InputDecoration(
                  labelText: 'Write them with commas: Red, Blue',
                ),
                onChanged: (_) => setState(() {}),
              ),
            ],
          ),
        ],
      ),
    );
    context.watch<ProductProvider>();
    final taken = _taken;
    final todo = combos.where((c) => _isNew(taken, c)).length;
    final button = ShimmerButton(
      label: _saving
          ? '$_done of ${_done + todo}'
          : combos.isEmpty
          ? 'Add sizes and colours'
          : todo == 0
          ? 'They are all in your products'
          : todo == 1
          ? 'Add 1 product'
          : 'Add $todo products',
      icon: Icons.add_rounded,
      onPressed: _saving ? null : _generate,
    );

    return AppScreenScaffold(
      icon: Icons.grid_view_rounded,
      title: 'Product sizes and colours',
      subtitle: 'Add many sizes and colours at once',
      iconColor: AppTheme.successColor,
      maxWidth: FormSides.widest,
      body: Form(
        key: _formKey,
        child: FormSides.fitsIn(context)
            // What comes of it is seen while it is typed.
            ? FormSides(
                main: [about, const SizedBox(height: 14), kinds],
                side: [
                  _namesPanel(context, baseName, combos, taken),
                  const SizedBox(height: 14),
                  button,
                ],
              )
            : ListView(
                padding: EdgeInsets.fromLTRB(
                  Responsive.horizontalPadding(context),
                  12,
                  Responsive.horizontalPadding(context),
                  32,
                ),
                children: [
                  about,
                  const SizedBox(height: 14),
                  kinds,
                  if (combos.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    GlassPanel(
                      borderRadius: 16,
                      useContentVariant: true,
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'You will get ${combos.length} products',
                            style: AppTheme.display(
                              17,
                              color: AppTheme.textPri(context),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final c in combos)
                                Chip(
                                  avatar: _isNew(taken, c)
                                      ? null
                                      : Icon(
                                          Icons.check_rounded,
                                          size: 16,
                                          color: AppTheme.success(context),
                                        ),
                                  label: Text(
                                    VariantHelpers.variantSkuName(baseName, c),
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                  visualDensity: VisualDensity.compact,
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  button,
                ],
              ),
      ),
    );
  }

  /// On a computer: the names one below the other, as they come into the list.
  Widget _namesPanel(
    BuildContext context,
    String baseName,
    List<Map<String, String>> combos,
    Set<String> taken,
  ) {
    const most = 10;
    final quiet = TextStyle(fontSize: 13.5, color: AppTheme.textTer(context));
    return GlassPanel(
      useContentVariant: true,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            combos.isEmpty
                ? 'What you will get'
                : 'You will get ${combos.length} products',
            style: AppTheme.display(17, color: AppTheme.textPri(context)),
          ),
          const SizedBox(height: 8),
          if (combos.isEmpty)
            Text(
              'Write what is different, and here stand all the products.',
              style: quiet,
            ),
          for (final c in combos.take(most))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      VariantHelpers.variantSkuName(baseName, c),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        color: AppTheme.textPri(context),
                      ),
                    ),
                  ),
                  if (!_isNew(taken, c)) Text('is there', style: quiet),
                ],
              ),
            ),
          if (combos.length > most)
            Text('and ${combos.length - most} more', style: quiet),
        ],
      ),
    );
  }
}
