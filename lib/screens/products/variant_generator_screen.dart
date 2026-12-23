import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../models/product_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/category_provider.dart';
import '../../providers/product_provider.dart';
import '../../utils/dialogs.dart';
import '../../utils/responsive.dart';
import '../../utils/variant_helpers.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/success_overlay.dart';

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
  final _lowStockCtrl = TextEditingController(text: '10');
  final _attr1KeyCtrl = TextEditingController(text: 'Size');
  final _attr1ValsCtrl = TextEditingController();
  final _attr2KeyCtrl = TextEditingController(text: 'Color');
  final _attr2ValsCtrl = TextEditingController();
  String? _selectedCategoryId;
  bool _saving = false;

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

  Future<void> _generate() async {
    if (!_formKey.currentState!.validate()) return;
    if (_selectedCategoryId == null) {
      showErrorSnackBar(context, 'Select a category first');
      return;
    }
    final combos = _previewCombos;
    if (combos.isEmpty) {
      showErrorSnackBar(
        context,
        'Write a type, like Size, and its values with commas between them',
      );
      return;
    }
    if (combos.length > 50) {
      showErrorSnackBar(context, 'You can make up to 50 at one time');
      return;
    }

    final user = context.read<AuthProvider>().currentUser;
    if (user == null) {
      showErrorSnackBar(context, 'Please sign in again to continue.');
      return;
    }

    final category = context.read<CategoryProvider>().getCategoryById(
      _selectedCategoryId!,
    );
    final productProvider = context.read<ProductProvider>();
    final groupId = 'grp_${DateTime.now().microsecondsSinceEpoch}';
    final baseName = _baseNameCtrl.text.trim();
    final hsn = _hsnCtrl.text.trim();
    final cost = double.tryParse(_costCtrl.text.trim()) ?? 0;
    final price = double.tryParse(_priceCtrl.text.trim()) ?? 0;
    final lowStock = int.tryParse(_lowStockCtrl.text.trim()) ?? 10;
    final now = DateTime.now();

    setState(() => _saving = true);
    var created = 0;
    for (final attrs in combos) {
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
      final ok = await productProvider.addProduct(sku);
      if (ok) created++;
    }

    if (!mounted) return;
    setState(() => _saving = false);
    if (created == combos.length) {
      await showSuccessOverlay(context, message: '$created products added');
    } else if (created > 0) {
      showInfoSnackBar(
        context,
        '$created of ${combos.length} products added. Check the errors and try the rest again.',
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

    return AppScreenScaffold(
      icon: Icons.grid_view_rounded,
      title: 'Product sizes and colours',
      subtitle: 'Add many sizes and colours at once',
      iconColor: AppTheme.successColor,
      body: Form(
        key: _formKey,
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            Responsive.horizontalPadding(context),
            12,
            Responsive.horizontalPadding(context),
            32,
          ),
          children: [
            GlassPanel(
              borderRadius: 16,
              useContentVariant: true,
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextFormField(
                    controller: _baseNameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Base Item Name *',
                      hintText: 'e.g. Cotton T-Shirt',
                    ),
                    onChanged: (_) => setState(() {}),
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? 'Enter a base item name'
                        : null,
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue:
                        categories.any((c) => c.id == _selectedCategoryId)
                        ? _selectedCategoryId
                        : null,
                    decoration: const InputDecoration(labelText: 'Category *'),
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
                      TextFormField(
                        controller: _costCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Cost Price',
                        ),
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                      ),
                      TextFormField(
                        controller: _priceCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Selling Price',
                        ),
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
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
                          labelText: 'HSN / SAC (optional)',
                        ),
                      ),
                      TextFormField(
                        controller: _lowStockCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Low stock limit',
                        ),
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            GlassPanel(
              borderRadius: 16,
              useContentVariant: true,
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Sizes and colours',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textTer(context),
                    ),
                  ),
                  const SizedBox(height: 10),
                  ResponsiveFormRow(
                    stackedSpacing: 12,
                    children: [
                      TextFormField(
                        controller: _attr1KeyCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Type 1 (like Size)',
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                      TextFormField(
                        controller: _attr1ValsCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Values (comma-separated)',
                          hintText: 'S, M, L',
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
                          labelText: 'Type 2 (if you want)',
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                      TextFormField(
                        controller: _attr2ValsCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Values (comma-separated)',
                          hintText: 'Red, Blue',
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ],
                  ),
                ],
              ),
            ),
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
                      'Preview (${combos.length} products)',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.textTer(context),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final c in combos)
                          Chip(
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
            FilledButton.icon(
              onPressed: _saving ? null : _generate,
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.auto_awesome_rounded),
              label: Text(
                combos.isEmpty
                    ? 'Add sizes and colours'
                    : 'Add ${combos.length} products',
              ),
              style: FilledButton.styleFrom(
                minimumSize: const Size(double.infinity, 50),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
