import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/permissions.dart';
import '../../widgets/permission_gate.dart';
import '../../config/theme.dart';
import '../../models/batch_model.dart';
import '../../models/product_model.dart';
import '../../providers/batch_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/app_bar_title_row.dart';
import '../../widgets/animations.dart';
import '../../widgets/form_section.dart';
import '../../widgets/goods_table.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/success_overlay.dart';
import '../../utils/desk.dart';
import '../../utils/dialogs.dart';
import '../../utils/responsive.dart';
import '../../utils/date_formats.dart';

class AddBatchScreen extends StatefulWidget {
  const AddBatchScreen({super.key});

  @override
  State<AddBatchScreen> createState() => _AddBatchScreenState();
}

class _AddBatchScreenState extends State<AddBatchScreen> {
  /// Seven short fields: wider than this they are only longer, not better.
  static const double _deskWidth = 784;

  final _formKey = GlobalKey<FormState>();
  final _batchNumberController = TextEditingController();
  final _quantityController = TextEditingController();
  final _locationController = TextEditingController();
  final _notesController = TextEditingController();
  final _batchNumberFocus = FocusNode();

  ProductModel? _selectedProduct;
  DateTime? _expiryDate;
  DateTime? _manufacturingDate;
  bool _isSaving = false;
  String _productSearch = '';

  @override
  void dispose() {
    _batchNumberController.dispose();
    _quantityController.dispose();
    _locationController.dispose();
    _notesController.dispose();
    _batchNumberFocus.dispose();
    super.dispose();
  }

  Future<void> _pickDate({required bool isExpiry}) async {
    final initial = isExpiry
        ? (_expiryDate ?? DateTime.now().add(const Duration(days: 90)))
        : (_manufacturingDate ?? DateTime.now());
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (picked != null && mounted) {
      setState(() {
        if (isExpiry) {
          _expiryDate = picked;
        } else {
          _manufacturingDate = picked;
        }
      });
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (_selectedProduct == null) {
      showInfoSnackBar(context, 'Choose the product first.');
      return;
    }
    if (_expiryDate == null) {
      showInfoSnackBar(context, 'Choose the expiry date first.');
      return;
    }

    setState(() => _isSaving = true);

    final auth = context.read<AuthProvider>();
    final user = auth.currentUser;
    final now = DateTime.now();

    final batch = BatchModel(
      id: '',
      productId: _selectedProduct!.id,
      productName: _selectedProduct!.name,
      batchNumber: _batchNumberController.text.trim(),
      expiryDate: _expiryDate!,
      manufacturingDate: _manufacturingDate,
      quantity: int.tryParse(_quantityController.text.trim()) ?? 0,
      location: _locationController.text.trim(),
      notes: _notesController.text.trim(),
      createdBy: user?.uid ?? '',
      createdByName: user?.name ?? '',
      createdAt: now,
      updatedAt: now,
    );

    final provider = context.read<BatchProvider>();
    final success = await provider.addBatch(batch);

    if (mounted) {
      setState(() => _isSaving = false);
      if (success) {
        showSuccessOverlay(context, message: 'Batch added');
      } else {
        showErrorSnackBar(
          context,
          provider.errorMessage ?? 'Could not add the batch.',
        );
        // Told here. The list would take it for its own, and say that it did
        // not load.
        provider.clearError();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.manageBatches,
      featureName: 'Add Batch',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final desk = Desk.of(context);
    final products = context.watch<ProductProvider>().analyticsProducts;
    final filtered = _productSearch.isEmpty
        ? products
        : products
              .where(
                (p) =>
                    p.name.toLowerCase().contains(_productSearch.toLowerCase()),
              )
              .toList();

    return Container(
      decoration: BoxDecoration(gradient: AppTheme.scaffoldGrad(context)),
      child: PageScaffold(
        maxWidth: _deskWidth,
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const AppBarTitleRow(
            icon: Icons.add_rounded,
            color: AppTheme.primaryColor,
            title: 'Add batch',
          ),
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: desk ? _deskWidth : Responsive.formMaxWidth(context),
            ),
            child: Form(
              key: _formKey,
              child: ListView(
                padding: EdgeInsets.symmetric(
                  horizontal: Responsive.horizontalPadding(context),
                  vertical: desk ? 4 : 16,
                ),
                children: [
                  FormSection(
                    title: 'Which product?',
                    icon: Icons.inventory_2_rounded,
                    children: [
                      if (_selectedProduct case final product?)
                        _ChosenProduct(
                          product: product,
                          onChange: () => setState(() {
                            _selectedProduct = null;
                            _productSearch = '';
                          }),
                        )
                      else if (desk)
                        // A name or a code, Enter, and on to what the pack says.
                        GoodsSearch(
                          products: products,
                          hint: 'Type its name, or scan it',
                          showPrice: false,
                          autofocus: true,
                          onPicked: (p) {
                            setState(() => _selectedProduct = p);
                            _batchNumberFocus.requestFocus();
                          },
                        )
                      else
                        TextField(
                          decoration: const InputDecoration(
                            hintText: 'Search product...',
                            prefixIcon: Icon(Icons.search_rounded),
                          ),
                          onChanged: (v) => setState(() => _productSearch = v),
                        ),
                      if (_selectedProduct == null && _productSearch.isNotEmpty)
                        _FoundProducts(
                          products: filtered,
                          onPick: (p) => setState(() {
                            _selectedProduct = p;
                            _productSearch = '';
                          }),
                        ),
                    ],
                  ),
                  FormSection(
                    title: 'What the pack says',
                    icon: Icons.sell_rounded,
                    index: 1,
                    children: [
                      TextFormField(
                        controller: _batchNumberController,
                        focusNode: _batchNumberFocus,
                        decoration: const InputDecoration(
                          labelText: 'Batch number *',
                          prefixIcon: Icon(Icons.tag_rounded),
                        ),
                        validator: (v) =>
                            (v == null || v.trim().isEmpty) ? 'Required' : null,
                      ),
                      ResponsiveFormRow(
                        stackedSpacing: 12,
                        children: [
                          _DateField(
                            label: 'Expiry date *',
                            icon: Icons.event_rounded,
                            date: _expiryDate,
                            onTap: () => _pickDate(isExpiry: true),
                          ),
                          _DateField(
                            label: 'Made on',
                            icon: Icons.factory_outlined,
                            date: _manufacturingDate,
                            onTap: () => _pickDate(isExpiry: false),
                          ),
                        ],
                      ),
                    ],
                  ),
                  FormSection(
                    title: 'How many, and where',
                    icon: Icons.pin_drop_rounded,
                    index: 2,
                    children: [
                      ResponsiveFormRow(
                        stackedSpacing: 12,
                        children: [
                          TextFormField(
                            controller: _quantityController,
                            decoration: InputDecoration(
                              labelText: 'Quantity *',
                              prefixIcon: const Icon(Icons.numbers_rounded),
                              suffixText: _selectedProduct?.baseUnit,
                            ),
                            keyboardType: TextInputType.number,
                            validator: (v) {
                              if (v == null || v.trim().isEmpty) {
                                return 'Required';
                              }
                              final n = int.tryParse(v.trim());
                              if (n == null || n <= 0) {
                                return 'Enter a valid quantity';
                              }
                              return null;
                            },
                          ),
                          TextFormField(
                            controller: _locationController,
                            decoration: const InputDecoration(
                              labelText: 'Location',
                              prefixIcon: Icon(Icons.location_on_outlined),
                            ),
                          ),
                        ],
                      ),
                      TextFormField(
                        controller: _notesController,
                        decoration: const InputDecoration(
                          labelText: 'Notes',
                          alignLabelWithHint: true,
                        ),
                        maxLines: 3,
                      ),
                    ],
                  ),
                  _isSaving
                      ? SizedBox(
                          height: 54,
                          child: Center(
                            child: SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AppTheme.primary(context),
                              ),
                            ),
                          ),
                        )
                      : ShimmerButton(label: 'Save batch', onPressed: _save),
                  const SizedBox(height: 24),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The product the batch is of, with a way back to the search.
class _ChosenProduct extends StatelessWidget {
  const _ChosenProduct({required this.product, required this.onChange});

  final ProductModel product;
  final VoidCallback onChange;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      ProductAvatar.of(product, size: 48),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              product.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 2),
            Text(
              '${product.formatQuantity(product.quantity)} in stock',
              style: TextStyle(
                fontSize: 12.5,
                color: AppTheme.textSec(context),
              ),
            ),
          ],
        ),
      ),
      TextButton(onPressed: onChange, child: const Text('Change')),
    ],
  );
}

class _FoundProducts extends StatelessWidget {
  const _FoundProducts({required this.products, required this.onPick});

  final List<ProductModel> products;
  final ValueChanged<ProductModel> onPick;

  @override
  Widget build(BuildContext context) {
    if (products.isEmpty) {
      return Text(
        'No product with that name.',
        style: TextStyle(fontSize: 13.5, color: AppTheme.textSec(context)),
      );
    }
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 280),
      child: ListView.builder(
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        itemCount: products.length,
        itemBuilder: (_, i) {
          final p = products[i];
          return ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 4),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTheme.radiusMD),
            ),
            leading: ProductAvatar.of(p, size: 40),
            title: Text(p.name, maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle: Text(
              '${p.kindLabel}, ${p.formatQuantity(p.quantity)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            onTap: () => onPick(p),
          );
        },
      ),
    );
  }
}

/// A date that is picked, drawn like the fields that are typed in: its name
/// stays above it when it is filled.
class _DateField extends StatelessWidget {
  const _DateField({
    required this.label,
    required this.icon,
    required this.date,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final DateTime? date;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(AppTheme.radiusMD),
    child: InputDecorator(
      isEmpty: date == null,
      decoration: InputDecoration(labelText: label, prefixIcon: Icon(icon)),
      // Also without a date there is a line of text, so that the field is as
      // high as the ones beside it.
      child: Text(
        date == null ? '' : AppDates.day.format(date!),
        style: Theme.of(context).textTheme.bodyLarge,
      ),
    ),
  );
}
