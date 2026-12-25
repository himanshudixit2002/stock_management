import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../utils/category_tree.dart';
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
import '../../services/stock_count_service.dart';
import '../../widgets/app_bar_title_row.dart';
import '../../widgets/form_section.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/animations.dart';
import '../../widgets/product_visuals.dart';
import '../../utils/date_formats.dart';
import '../../utils/desk.dart';
import '../../utils/default_location.dart';
import '../../utils/dialogs.dart';
import '../../utils/name_order.dart';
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

  // A corrected number is written to one place, so the first one is chosen
  // already. Goods that lie in two could not be counted together.
  late String _place = _usualPlace();
  String? _selectedCategory;
  bool _isSaving = false;

  // A count needs a name, and place and day are the ones everybody would give
  // it.
  late final _nameController = TextEditingController(text: _usualName);

  String _usualPlace() {
    final settings = context.read<SettingsProvider>();
    final stocked = context.read<ProductProvider>().availableLocations;
    final usual = defaultStockLocation(settings);
    // Where nothing stands there is nothing to count.
    return stocked.isEmpty || stocked.contains(usual) ? usual : stocked.first;
  }

  String get _usualName => [
    _place,
    ?_selectedCategory,
    AppDates.of('d MMM').format(DateTime.now()),
  ].join(', ');

  /// The name goes along with the choice, until somebody writes one.
  void _choose(VoidCallback choice) => setState(() {
    final wasUsual = _nameController.text.trim() == _usualName;
    choice();
    if (wasUsual) _nameController.text = _usualName;
  });

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  /// In a new shop nothing has a number yet, and the first count gives it one:
  /// then every product is on it.
  late final bool _nothingYet = context
      .read<ProductProvider>()
      .analyticsProducts
      .every((p) => p.quantity <= 0);

  bool _standsIn(ProductModel p, String place) =>
      _nothingYet ||
      p.locationQuantities.containsKey(place) ||
      // From a list, and nobody has said where they are.
      StockCountService.stockIn(p, place) > 0;

  /// What the count will hold: everything, or only one place or one category.
  List<ProductModel> _toCount(List<ProductModel> all) => [
    for (final p in all)
      if (_standsIn(p, _place) &&
          (_selectedCategory == null || p.isInCategory(_selectedCategory!)))
        p,
  ];

  Future<void> _pickPlace(List<String> places) async {
    final result = await showSearchablePicker(
      context: context,
      title: 'Where?',
      selectedValue: _place,
      items: [
        for (final place in places)
          PickerItem(
            value: place,
            label: place,
            icon: Icons.location_on_outlined,
            iconColor: AppTheme.primary(context),
          ),
      ],
    );
    if (result == null || !mounted) return;
    _choose(() => _place = result);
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
        for (final cat in CategoryTree(categories).inOrder)
          PickerItem(
            value: cat.name,
            label: cat.name,
            subtitle: switch (CategoryTree(categories).parentOf(cat.id)) {
              final big? => 'On ${big.name}',
              null => null,
            },
            leading: ProductAvatar(
              look: ProductLook.named(cat.name, category: cat.name),
              size: 36,
            ),
          ),
      ],
    );
    if (result == null || !mounted) return;
    _choose(() => _selectedCategory = result == '__all__' ? null : result);
  }

  Future<void> _create() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isSaving = true);

    final auth = context.read<AuthProvider>();
    final user = auth.currentUser;

    final items = _toCount(context.read<ProductProvider>().analyticsProducts)
      // As they stand on the shelf: snacks beside snacks.
      ..sort((a, b) {
        final kind = compareNames(a.categoryName, b.categoryName);
        return kind != 0 ? kind : compareNames(a.name, b.name);
      });

    final count = await context.read<StockTakeProvider>().start(
      StockTakeModel(
        id: '',
        name: _nameController.text.trim(),
        status: StockTakeStatus.inProgress,
        locationFilter: _place,
        categoryFilter: _selectedCategory ?? '',
        createdBy: user?.uid ?? '',
        createdByName: user?.name ?? '',
        startedAt: DateTime.now(),
        items: [
          for (final p in items)
            StockTakeItem(
              productId: p.id,
              productName: p.name,
              // What is in that place. With all of it there, ten on the shelf
              // and forty in the warehouse read "40 missing", although the
              // shelf was right.
              expectedQty: StockCountService.stockIn(p, _place),
            ),
        ],
      ),
    );

    if (!mounted) return;
    if (count == null) {
      setState(() => _isSaving = false);
      showErrorSnackBar(
        context,
        context.read<StockTakeProvider>().errorMessage ??
            'Could not start the count.',
      );
      return;
    }
    // Straight to the shelf.
    unawaited(
      Navigator.of(
        context,
      ).pushReplacementNamed(AppRoutes.stockTakeCount, arguments: count),
    );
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
    // Also a place that has goods and is not in the settings any more.
    final places = {
      ...settings.locations,
      ...products.availableLocations,
    }.toList();
    final all = products.analyticsProducts;
    final toCount = _toCount(all);
    // Only kinds that stand in this place.
    final counts = <String, int>{};
    for (final p in all) {
      if (p.categoryName.isEmpty || !_standsIn(p, _place)) continue;
      counts[p.categoryName] = (counts[p.categoryName] ?? 0) + 1;
    }
    final kinds = [
      for (final MapEntry(:key, :value) in counts.entries) (key, value),
    ]..sort((a, b) => compareNames(a.$1, b.$1));
    final loading =
        products.analyticsProducts.isEmpty &&
        (products.isLoading || products.isLoadingAnalytics);

    final desk = Desk.of(context);
    final button = _isSaving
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
        : ShimmerButton(
            label: 'Start the count',
            // A count of nothing cannot be filled later.
            onPressed: toCount.isEmpty ? null : _create,
          );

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
        // Everything is chosen already, so the way on is in view.
        bottomNavigationBar: desk
            ? null
            : SafeArea(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    Responsive.horizontalPadding(context),
                    10,
                    Responsive.horizontalPadding(context),
                    14,
                  ),
                  child: Center(
                    heightFactor: 1,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: Responsive.formMaxWidth(context),
                      ),
                      child: button,
                    ),
                  ),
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
                    gap: 16,
                    children: [
                      if (places.length > 1)
                        _Choices(
                          title: 'Where?',
                          options: [
                            for (final place in places)
                              (
                                place,
                                all.where((p) => _standsIn(p, place)).length,
                              ),
                          ],
                          selected: _place,
                          onSelected: (place) =>
                              _choose(() => _place = place ?? _place),
                          onMore: () => _pickPlace(places),
                        ),
                      if (kinds.length > 1)
                        _Choices(
                          title: 'What?',
                          all: 'Everything',
                          options: kinds,
                          selected: _selectedCategory,
                          onSelected: (kind) =>
                              _choose(() => _selectedCategory = kind),
                          onMore: () => _pickCategory(categories),
                        ),
                      TextFormField(
                        controller: _nameController,
                        decoration: const InputDecoration(
                          labelText: 'Name of this count',
                          hintText: 'Like: Front shelf, March',
                          prefixIcon: Icon(Icons.edit_outlined),
                        ),
                        validator: (v) => (v == null || v.trim().isEmpty)
                            ? 'Write a name'
                            : null,
                      ),
                    ],
                  ),
                  _ToCount(products: toCount, loading: loading),
                  if (desk) ...[const SizedBox(height: 20), button],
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

/// One of a few, each with how much there is of it. More than fit on two lines
/// open as a list.
class _Choices extends StatelessWidget {
  const _Choices({
    required this.title,
    required this.options,
    required this.selected,
    required this.onSelected,
    required this.onMore,
    this.all,
  });

  final String title;

  /// The word for all of them, where that is a choice.
  final String? all;
  final List<(String name, int count)> options;
  final String? selected;
  final ValueChanged<String?> onSelected;
  final VoidCallback onMore;

  static const int _most = 7;

  @override
  Widget build(BuildContext context) {
    final fits = options.length <= _most;
    final shown = [
      ...options.take(fits ? _most : _most - 1),
      // The one from the list stays in view.
      if (!fits)
        for (final option in options.skip(_most - 1))
          if (option.$1 == selected) option,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (all case final all?)
              ChoiceChip(
                label: Text(all),
                selected: selected == null,
                onSelected: (_) => onSelected(null),
              ),
            for (final (name, count) in shown)
              ChoiceChip(
                label: Text('$name $count'),
                selected: selected == name,
                onSelected: (_) => onSelected(name),
              ),
            if (!fits) ActionChip(label: const Text('More'), onPressed: onMore),
          ],
        ),
      ],
    );
  }
}

/// How much there is to count with what was chosen, and the first of it.
class _ToCount extends StatelessWidget {
  const _ToCount({required this.products, required this.loading});

  final List<ProductModel> products;

  /// The products are still on their way, so "nothing" would be wrong.
  final bool loading;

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
              ? 'Choose another place, or add your products first.'
              : 'Count as many as you like. What you leave out stays as it is, '
                    'and the shop can stay open.',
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
