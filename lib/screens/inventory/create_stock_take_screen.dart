import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/permissions.dart';
import '../../widgets/permission_gate.dart';
import '../../config/theme.dart';
import '../../models/category_model.dart';
import '../../models/product_model.dart';
import '../../models/stock_take_model.dart';
import '../../providers/stock_take_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/category_provider.dart';
import '../../widgets/app_bar_title_row.dart';
import '../../widgets/form_section.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/animations.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/success_overlay.dart';
import '../../utils/date_formats.dart';
import '../../utils/desk.dart';
import '../../utils/dialogs.dart';
import '../../utils/product_look.dart';
import '../../utils/responsive.dart';
import '../../widgets/searchable_picker.dart';

class CreateStockTakeScreen extends StatefulWidget {
  const CreateStockTakeScreen({super.key});

  @override
  State<CreateStockTakeScreen> createState() => _CreateStockTakeScreenState();
}

class _CreateStockTakeScreenState extends State<CreateStockTakeScreen> {
  /// Three fields and a button: wider than this they are only longer.
  static const double _deskWidth = 784;

  final _formKey = GlobalKey<FormState>();
  // A count needs a name, and the day is the one everybody would give it.
  final _nameController = TextEditingController(
    text: 'Count on ${AppDates.of('d MMM').format(DateTime.now())}',
  );
  String? _selectedLocation;
  String? _selectedCategory;
  bool _isSaving = false;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  /// What the count will hold: everything, or only one place or one category.
  List<ProductModel> _toCount(List<ProductModel> all) {
    var chosen = all.toList();
    if (_selectedLocation != null && _selectedLocation!.isNotEmpty) {
      chosen = chosen
          .where((p) => p.locationQuantities.containsKey(_selectedLocation))
          .toList();
    }
    if (_selectedCategory != null && _selectedCategory!.isNotEmpty) {
      chosen = chosen
          .where((p) => p.categoryName == _selectedCategory)
          .toList();
    }
    return chosen;
  }

  Future<void> _pickLocation(List<String> locations) async {
    final result = await showSearchablePicker(
      context: context,
      title: 'Location',
      selectedValue: _selectedLocation,
      items: [
        const PickerItem(
          value: '__all__',
          label: 'All locations',
          icon: Icons.public_rounded,
        ),
        for (final loc in locations)
          PickerItem(
            value: loc,
            label: loc,
            icon: Icons.location_on_outlined,
            iconColor: AppTheme.primary(context),
          ),
      ],
    );
    if (result == null || !mounted) return;
    setState(() => _selectedLocation = result == '__all__' ? null : result);
  }

  Future<void> _pickCategory(List<CategoryModel> categories) async {
    final result = await showSearchablePicker(
      context: context,
      title: 'Category',
      selectedValue: _selectedCategory,
      items: [
        const PickerItem(
          value: '__all__',
          label: 'All categories',
          icon: Icons.public_rounded,
        ),
        for (final cat in categories)
          PickerItem(
            value: cat.name,
            label: cat.name,
            leading: ProductAvatar(
              look: ProductLook.named(cat.name, category: cat.name),
              size: 36,
            ),
          ),
      ],
    );
    if (result == null || !mounted) return;
    setState(() => _selectedCategory = result == '__all__' ? null : result);
  }

  Future<void> _create() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isSaving = true);

    final auth = context.read<AuthProvider>();
    final user = auth.currentUser;

    final items = _toCount(context.read<ProductProvider>().analyticsProducts)
        .map(
          (p) => StockTakeItem(
            productId: p.id,
            productName: p.name,
            // What is in that place, when only one place is counted. With all
            // of it there, ten on the shelf and forty in the warehouse read
            // "40 missing", although the shelf was right.
            expectedQty: _selectedLocation == null
                ? p.quantity
                : p.locationQuantities[_selectedLocation] ?? 0,
            countedQty: 0,
            variance: 0,
          ),
        )
        .toList();

    final stockTake = StockTakeModel(
      id: '',
      name: _nameController.text.trim(),
      status: StockTakeStatus.inProgress,
      locationFilter: _selectedLocation ?? '',
      categoryFilter: _selectedCategory ?? '',
      createdBy: user?.uid ?? '',
      createdByName: user?.name ?? '',
      startedAt: DateTime.now(),
      items: items,
    );

    final success = await context.read<StockTakeProvider>().addStockTake(
      stockTake,
    );

    if (mounted) {
      setState(() => _isSaving = false);
      if (success) {
        showSuccessOverlay(
          context,
          message:
              'Count started with ${items.length == 1 ? '1 item' : '${items.length} items'}',
        );
      } else {
        showErrorSnackBar(
          context,
          context.read<StockTakeProvider>().errorMessage ??
              'Could not start the count',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.manageStockTakes,
      featureName: 'New count',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final categories = context.watch<CategoryProvider>().categories;
    final products = context.watch<ProductProvider>();
    final locations = settings.locations.isNotEmpty
        ? settings.locations
        : products.availableLocations;
    final toCount = _toCount(products.analyticsProducts);
    // A corrected number is written to one place. For goods that lie in two,
    // nobody could say which, and the finished count was refused.
    final spread = _selectedLocation != null
        ? 0
        : toCount
              .where(
                (p) =>
                    p.locationQuantities.values.where((q) => q > 0).length > 1,
              )
              .length;
    final loading =
        products.analyticsProducts.isEmpty &&
        (products.isLoading || products.isLoadingAnalytics);

    final desk = Desk.of(context);

    return Container(
      decoration: BoxDecoration(gradient: AppTheme.scaffoldGrad(context)),
      child: PageScaffold(
        maxWidth: _deskWidth,
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const AppBarTitleRow(
            icon: Icons.add_task_rounded,
            color: AppTheme.indigoColor,
            title: 'New count',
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
                    title: 'What to count',
                    icon: Icons.fact_check_rounded,
                    children: [
                      ResponsiveFormRow(
                        stackedSpacing: 12,
                        children: [
                          _PickField(
                            label: 'Location',
                            icon: Icons.location_on_outlined,
                            value: _selectedLocation ?? 'All locations',
                            onTap: () => _pickLocation(locations),
                          ),
                          _PickField(
                            label: 'Category',
                            icon: Icons.category_outlined,
                            value: _selectedCategory ?? 'All categories',
                            onTap: () => _pickCategory(categories),
                          ),
                        ],
                      ),
                      TextFormField(
                        controller: _nameController,
                        decoration: const InputDecoration(
                          labelText: 'Name of this count *',
                          hintText: 'Like: Front shelf, March',
                          prefixIcon: Icon(Icons.edit_outlined),
                        ),
                        validator: (v) =>
                            (v == null || v.trim().isEmpty) ? 'Required' : null,
                      ),
                    ],
                  ),
                  _ToCount(
                    products: toCount,
                    loading: loading,
                    all: _selectedLocation == null && _selectedCategory == null,
                    spread: spread,
                  ),
                  const SizedBox(height: 20),
                  _isSaving
                      ? SizedBox(
                          height: 52,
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
                      : spread > 0
                      ? ShimmerButton(
                          label: 'Choose a place',
                          icon: Icons.location_on_rounded,
                          onPressed: () => _pickLocation(locations),
                        )
                      : ShimmerButton(
                          label: 'Start the count',
                          // A count of nothing cannot be filled later.
                          onPressed: toCount.isEmpty ? null : _create,
                        ),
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

/// A choice from a list, drawn like the field that is typed in.
class _PickField extends StatelessWidget {
  const _PickField({
    required this.label,
    required this.icon,
    required this.value,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(AppTheme.radiusMD),
    child: InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon),
        suffixIcon: const Icon(Icons.expand_more_rounded),
      ),
      child: Text(
        value,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.bodyLarge,
      ),
    ),
  );
}

/// How much there is to count with what was chosen, and the first of it.
class _ToCount extends StatelessWidget {
  const _ToCount({
    required this.products,
    required this.loading,
    required this.all,
    required this.spread,
  });

  final List<ProductModel> products;

  /// The products are still on their way, so "nothing" would be wrong.
  final bool loading;

  /// Everything was chosen, not one place or one category.
  final bool all;

  /// How many of them lie in more than one place.
  final int spread;

  static const double _toy = 42;
  static const double _gap = 8;

  @override
  Widget build(BuildContext context) => GlassPanel(
    useContentVariant: true,
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(switch (products.length) {
          0 when loading => 'One moment...',
          0 => 'Nothing to count here',
          1 => '1 item to count',
          final n => '$n items to count',
        }, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 4),
        Text(
          loading
              ? 'Your products are loading.'
              : products.isEmpty
              ? all
                    ? 'Add your products first.'
                    : 'Choose another location or category.'
              : spread > 0
              ? '${spread == 1 ? 'One of them is' : '$spread of them are'} in '
                    'more than one place. Count one place at a time.'
              : 'You see the number that should be there, and write the number '
                    'you find.',
          style: TextStyle(
            fontSize: 13,
            height: 1.4,
            color: AppTheme.textSec(context),
          ),
        ),
        if (products.isNotEmpty) ...[
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, box) {
              final fit = ((box.maxWidth + _gap) / (_toy + _gap)).floor();
              final shown = products.length <= fit ? products.length : fit - 1;
              return Row(
                spacing: _gap,
                children: [
                  for (final p in products.take(shown))
                    ProductAvatar.of(p, size: _toy),
                  if (shown < products.length)
                    SizedBox(
                      width: _toy,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '+${products.length - shown}',
                          style: AppTheme.display(
                            15,
                            weight: FontWeight.w700,
                            color: AppTheme.textSec(context),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ],
    ),
  );
}
