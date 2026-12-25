import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../config/permissions.dart';
import '../../widgets/permission_gate.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../utils/dialogs.dart';
import '../../utils/error_helpers.dart';
import '../../models/product_model.dart';
import '../../providers/product_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/category_provider.dart';
import '../../utils/product_look.dart';
import '../../utils/responsive.dart';
import '../../widgets/app_list_row.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/form_section.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/records.dart';
import '../../widgets/searchable_picker.dart';
import '../../widgets/success_overlay.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/bottom_action_bar.dart';
import '../../widgets/animated_list_item.dart';
import '../../widgets/animations.dart';
import '../../config/app_navigation.dart';
import '../../services/unit_conversion_planner.dart';
import '../stock/widgets/stock_desk.dart';
import 'bulk_edit_validation.dart';

class BulkEditScreen extends StatefulWidget {
  const BulkEditScreen({super.key, this.initialIds = const {}});

  /// Already picked in the product list, so the picking step is skipped.
  final Set<String> initialIds;

  @override
  State<BulkEditScreen> createState() => _BulkEditScreenState();
}

class _BulkEditScreenState extends State<BulkEditScreen> {
  int _currentStep = 0;
  final _searchController = TextEditingController();

  static const _steps = [
    'Choose products',
    'What to change',
    'New values',
    'Check and save',
  ];

  /// Across a whole laptop a name and its box stand too far apart.
  static const double _maxWidth = 760;

  final Set<String> _selectedProductIds = {};
  final Set<String> _selectedFields = {};

  String? _newCategory;
  String? _newCompany;
  String? _newSize;
  final _thresholdController = TextEditingController();

  bool _isApplying = false;

  /// On a computer: the table shows the chosen ones and no others.
  late bool _onlyChosen = widget.initialIds.isNotEmpty;

  @override
  void initState() {
    super.initState();
    if (widget.initialIds.isNotEmpty) {
      _selectedProductIds.addAll(widget.initialIds);
      _currentStep = 1;
    }
    // Without this the selection list is one 200-item page, so products past
    // that could not be picked for a bulk edit at all.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<ProductProvider>().loadAnalytics();
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    _thresholdController.dispose();
    super.dispose();
  }

  /// Every product, so a selection is not silently limited to page one.
  List<ProductModel> get _allProducts =>
      context.read<ProductProvider>().analyticsProducts;

  List<ProductModel> get _selectedProducts =>
      _allProducts.where((p) => _selectedProductIds.contains(p.id)).toList();

  /// Labels of fields chosen but never given a usable value.
  List<String> _fieldsMissingValues() => bulkEditMissingValues(
    selectedFields: _selectedFields,
    category: _newCategory,
    company: _newCompany,
    size: _newSize,
    thresholdText: _thresholdController.text,
  );

  void _nextStep() {
    if (_currentStep == 0 && _selectedProductIds.isEmpty) {
      showErrorSnackBar(context, 'Choose at least one product');
      return;
    }
    if (_currentStep == 1 && _selectedFields.isEmpty) {
      showErrorSnackBar(context, 'Choose at least one thing to change');
      return;
    }
    if (_currentStep == 2) {
      final missing = _fieldsMissingValues();
      if (missing.isNotEmpty) {
        showErrorSnackBar(context, bulkEditMissingValuesMessage(missing));
        return;
      }
    }
    setState(() => _currentStep++);
  }

  void _prevStep() {
    if (_currentStep > 0) setState(() => _currentStep--);
  }

  Future<void> _apply() async {
    if (_isApplying) return;
    setState(() => _isApplying = true);

    final user = context.read<AuthProvider>().currentUser;
    if (user == null) {
      setState(() => _isApplying = false);
      return;
    }

    final missing = _fieldsMissingValues();
    if (missing.isNotEmpty) {
      setState(() => _isApplying = false);
      showErrorSnackBar(context, bulkEditMissingValuesMessage(missing));
      return;
    }

    final categories = context.read<CategoryProvider>().categories;
    final rules = context.read<SettingsProvider>().unitConversions;

    // Only the fields being edited are written. The models here come from a
    // cache that can be minutes old, and writing them whole put back every
    // other field as the cache had it — after a unit conversion, the old unit
    // and per-pack prices over stock now counted in pieces.
    final fields = <String, Object?>{};
    if (_selectedFields.contains('category') && _newCategory != null) {
      final cat = categories.where((c) => c.name == _newCategory).firstOrNull;
      if (cat != null) {
        fields['categoryId'] = cat.id;
        fields['categoryName'] = cat.name;
      }
    }
    if (_selectedFields.contains('company') && _newCompany != null) {
      fields['company'] = _newCompany;
    }
    if (_selectedFields.contains('size') && _newSize != null) {
      fields['size'] = _newSize;
    }
    if (_selectedFields.contains('threshold')) {
      final threshold = int.tryParse(_thresholdController.text);
      if (threshold != null && threshold >= 0) {
        fields['lowStockThreshold'] = threshold;
      }
    }
    final regrouped =
        fields.containsKey('categoryId') ||
        fields.containsKey('company') ||
        fields.containsKey('size');

    // A product moved into another group follows that group's conversion.
    // Where that would mean re-counting its stock, it is left for the review in
    // Settings › Unit conversions, which checks open documents first.
    var awaitingConversion = 0;
    final patches = <String, Map<String, Object?>>{};
    for (final p in _selectedProducts) {
      final patch = {...fields};
      if (regrouped) {
        final moved = p.copyWith(
          categoryId: fields['categoryId'] as String?,
          company: fields['company'] as String?,
          size: fields['size'] as String?,
        );
        final change = planUnitChange(
          moved,
          resolveUnitConversionFor(rules, moved),
        );
        if (change.kind == UnitChangeKind.repack) {
          patch.addAll(repackFields(change.rule!));
        } else if (change.kind == UnitChangeKind.convertStock) {
          awaitingConversion++;
        }
      }
      patches[p.id] = patch;
    }

    // Every field above is conditional, so a run where the category lookup
    // missed or the threshold would not parse used to write nothing but
    // updatedAt — and still report "N products updated". Say so instead.
    if (fields.isEmpty) {
      setState(() => _isApplying = false);
      showErrorSnackBar(
        context,
        'Nothing to change. Check what you filled in.',
      );
      return;
    }

    try {
      final productProvider = context.read<ProductProvider>();
      // The committed count, not the requested one: patchProducts skips any
      // product without an id, so the two can differ.
      final written = await productProvider.patchProducts(
        patches,
        userId: user.uid,
        userName: user.name,
      );
      if (!mounted) return;
      final updated = written == 1
          ? '1 product updated'
          : '$written products updated';
      final done = awaitingConversion == 0
          ? updated
          : '$updated · $awaitingConversion to convert in Settings › '
                'Unit conversions';
      if (widget.initialIds.isEmpty && tableFitsBeside(context)) {
        // On a computer it is ready for the next ones at once.
        showSaved(context, done);
        setState(() {
          _selectedProductIds.clear();
          _selectedFields.clear();
          _newCategory = _newCompany = _newSize = null;
          _thresholdController.clear();
          _onlyChosen = false;
        });
      } else {
        showSuccessOverlay(context, message: done);
      }
    } catch (e) {
      if (!mounted) return;
      showErrorSnackBar(
        context,
        friendlyError(e, fallback: 'Could not save the changes.'),
      );
    } finally {
      if (mounted) setState(() => _isApplying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.bulkEdit,
      featureName: 'Bulk Edit',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final productProvider = context.watch<ProductProvider>();
    final products = productProvider.analyticsProducts;

    // Opening this screen before the catalog arrives used to render "No
    // Products — add products first", which is a different and alarming claim
    // from "still loading".
    final bool loading =
        !productProvider.isFullCatalogLoaded &&
        products.isEmpty &&
        (productProvider.isLoadingAnalytics || productProvider.isLoading);
    final bool isEmpty = !loading && products.isEmpty;

    return AppScreenScaffold(
      icon: Icons.edit_note_rounded,
      title: 'Bulk Edit',
      iconColor: AppTheme.indigoColor,
      isLoading: loading,
      isEmpty: isEmpty,
      emptyState: EmptyStateWidget(
        icon: Icons.edit_note_rounded,
        title: 'No Products',
        subtitle: 'Add your products first. Then you can change many at once.',
        buttonText: 'Add Product',
        onButtonPressed: () => context.pushAppRoute(AppRoutes.addProduct),
      ),
      // Nothing to act on until the catalog is here.
      bottomNavigationBar: isEmpty || loading || tableFitsBeside(context)
          ? null
          : _buildBottomBar(),
      body: tableFitsBeside(context)
          ? _buildDesk(context, products)
          : LayoutBuilder(
              builder: (context, box) {
                final side = math.max(
                  Responsive.horizontalPadding(context),
                  (box.maxWidth - _maxWidth) / 2,
                );
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(side, 8, side, 12),
                      child: _buildStepIndicator(),
                    ),
                    Expanded(child: _buildStepContent(products, side)),
                  ],
                );
              },
            ),
    );
  }

  /// On a computer nothing needs steps: the products are a table, what changes
  /// stands beside them, and the new value is seen in the rows before saving.
  Widget _buildDesk(BuildContext context, List<ProductModel> products) {
    final found = [
      for (final p in _found(products))
        if (!_onlyChosen || _selectedProductIds.contains(p.id)) p,
    ];
    final count = _selectedProducts.length;
    final ready = count > 0 && _fieldsMissingValues().isEmpty;
    final room = Responsive.horizontalPadding(context);
    final quiet = TextStyle(
      fontSize: 13.5,
      height: 1.4,
      color: AppTheme.textTer(context),
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Column(
            children: [
              ListTools(
                search: _searchField(),
                searchWidth: 280,
                chips: [
                  FilterChip(
                    label: const Text('Only chosen'),
                    selected: _onlyChosen,
                    onSelected: (on) => setState(() => _onlyChosen = on),
                  ),
                ],
                end: Row(
                  spacing: 4,
                  children: [
                    _chosenCount(context),
                    _allButton({for (final p in found) p.id}),
                  ],
                ),
              ),
              Expanded(
                child: found.isEmpty
                    ? Center(
                        child: Text(
                          _onlyChosen && _selectedProductIds.isEmpty
                              ? 'None chosen yet'
                              : 'No product has this name.',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      )
                    : Records<ProductModel>(
                        records: found,
                        idOf: (p) => p.id,
                        top: 0,
                        columns: _columns,
                        onOpen: (p) => _choose(p.id),
                        // Two halves are wide enough for the table.
                        card: (context, p) => ListTile(title: _productName(p)),
                      ),
              ),
            ],
          ),
        ),
        SizedBox(
          width: 340 + room,
          child: ListView(
            primary: false,
            padding: EdgeInsets.fromLTRB(0, 4, room, 32),
            children: [
              DeskPanel(
                title: 'What to change',
                gap: 16,
                children: [
                  Text(
                    'Only what you fill in changes. The rest stays as it is.',
                    style: quiet,
                  ),
                  ..._valueFields(context, all: true),
                ],
              ),
              const SizedBox(height: 14),
              ShimmerButton(
                label: _isApplying ? 'Saving…' : _applyLabel(),
                icon: Icons.check_rounded,
                onPressed: _isApplying || !ready || _selectedFields.isEmpty
                    ? null
                    : _askAndApply,
              ),
              if (count == 0 || _selectedFields.isEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  count == 0
                      ? 'Choose at least one product'
                      : 'Choose at least one thing to change',
                  textAlign: TextAlign.center,
                  style: quiet,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  void _choose(String id) => setState(() {
    if (!_selectedProductIds.remove(id)) _selectedProductIds.add(id);
  });

  /// What the last step of the phone shows: what is written, and to how many.
  Future<void> _askAndApply() async {
    final n = _selectedProducts.length;
    final sure = await showConfirmDialog(
      context,
      title: n == 1 ? 'Change 1 product?' : 'Change $n products?',
      message: [
        for (final (label, value) in _changes) '$label: $value',
      ].join('\n'),
      confirmLabel: 'Change',
      icon: Icons.edit_note_rounded,
      iconColor: AppTheme.indigoColor,
    );
    if (sure && mounted) await _apply();
  }

  List<RecordColumn<ProductModel>> get _columns {
    // In a chosen row the new value stands where the old one was.
    Widget cell(ProductModel p, String field, String now, String? then) {
      final changes =
          then != null &&
          then.isNotEmpty &&
          _selectedFields.contains(field) &&
          _selectedProductIds.contains(p.id) &&
          then != now;
      return Builder(
        builder: (context) => TextCell(
          changes ? then : now,
          strong: changes,
          color: changes ? AppTheme.primaryText(context) : null,
        ),
      );
    }

    return [
      RecordColumn(
        'Product',
        flex: 4,
        by: (p) => p.name.toLowerCase(),
        cell: (context, p) => Row(
          children: [
            Checkbox(
              value: _selectedProductIds.contains(p.id),
              onChanged: (_) => _choose(p.id),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: NameCell(
                p.name,
                picture: ProductAvatar.of(p, size: 36),
                line: Records.roomFor(context, 860)
                    ? null
                    : p.formatQuantity(p.quantity),
              ),
            ),
          ],
        ),
      ),
      RecordColumn(
        'Category',
        by: (p) => p.categoryName.isEmpty ? null : p.categoryName.toLowerCase(),
        cell: (_, p) => cell(p, 'category', p.categoryName, _newCategory),
      ),
      RecordColumn(
        'Company / Brand',
        from: 700,
        by: (p) => p.company.isEmpty ? null : p.company.toLowerCase(),
        cell: (_, p) => cell(p, 'company', p.company, _newCompany),
      ),
      RecordColumn(
        'Sub-Category',
        from: 800,
        by: (p) => p.size.isEmpty ? null : p.size.toLowerCase(),
        cell: (_, p) => cell(p, 'size', p.size, _newSize),
      ),
      RecordColumn(
        'In stock',
        width: 100,
        end: true,
        from: 860,
        by: (p) => p.quantity,
        cell: (_, p) => FigureCell(p.formatQuantity(p.quantity), strong: false),
      ),
      RecordColumn(
        'Low stock limit',
        width: 104,
        end: true,
        by: (p) => p.lowStockThreshold,
        cell: (_, p) => cell(
          p,
          'threshold',
          '${p.lowStockThreshold}',
          _thresholdController.text,
        ),
      ),
    ];
  }

  Widget _buildStepIndicator() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                _steps[_currentStep],
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            const SizedBox(width: 12),
            Text(
              'Step ${_currentStep + 1} of ${_steps.length}',
              style: TextStyle(fontSize: 13, color: AppTheme.textSec(context)),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          spacing: 6,
          children: [
            for (var i = 0; i < _steps.length; i++)
              Expanded(
                child: Container(
                  height: 6,
                  decoration: BoxDecoration(
                    color: i <= _currentStep
                        ? AppTheme.primary(context)
                        : AppTheme.dividerStrongC(context),
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildStepContent(List<ProductModel> products, double side) {
    switch (_currentStep) {
      case 0:
        return _buildStep1(products, side);
      case 1:
        return _buildStep2(side);
      case 2:
        return _buildStep3(side);
      case 3:
        return _buildStep4(side);
      default:
        return const SizedBox.shrink();
    }
  }

  /// Rows on one panel with thin lines, built only as they come into view: a
  /// shop can have thousands of products.
  Widget _productPanel(
    List<ProductModel> products,
    Widget Function(ProductModel product) row, {
    bool Function(ProductModel product)? picked,
  }) => DecoratedSliver(
    decoration: AppTheme.glassContentDeco(context),
    sliver: SliverList.separated(
      itemCount: products.length,
      separatorBuilder: (context, _) =>
          Divider(indent: 70, color: AppTheme.dividerC(context)),
      itemBuilder: (context, index) {
        final product = products[index];
        const corner = Radius.circular(AppTheme.radiusLG);
        final tile = Material(
          color: picked?.call(product) ?? false
              ? AppTheme.primaryTint(context)
              : Colors.transparent,
          borderRadius: BorderRadius.vertical(
            top: index == 0 ? corner : Radius.zero,
            bottom: index == products.length - 1 ? corner : Radius.zero,
          ),
          clipBehavior: Clip.antiAlias,
          child: row(product),
        );
        // Cap entrance animations for large product lists.
        return index < 15 ? AnimatedListItem(index: index, child: tile) : tile;
      },
    ),
  );

  Widget _productName(ProductModel product) => Text(
    product.name,
    maxLines: 2,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(
      fontSize: 15,
      height: 1.25,
      fontWeight: FontWeight.w600,
      color: AppTheme.textPri(context),
    ),
  );

  Widget _productFacts(ProductModel product) => Text(
    '${product.kindLabel}, ${product.formatQuantity(product.quantity)}',
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(fontSize: 12.5, color: AppTheme.textSec(context)),
  );

  List<ProductModel> _found(List<ProductModel> products) {
    final lower = _searchController.text.trim().toLowerCase();
    if (lower.isEmpty) return products;
    return [
      for (final p in products)
        if (p.name.toLowerCase().contains(lower) ||
            p.categoryName.toLowerCase().contains(lower))
          p,
    ];
  }

  Widget _searchField() => TextField(
    // Kept for the way back to this step: the list stayed narrowed by a word
    // that was no longer in the field.
    controller: _searchController,
    decoration: InputDecoration(
      hintText: 'Search products...',
      prefixIcon: const Icon(Icons.search_rounded),
      suffixIcon: _searchController.text.trim().isEmpty
          ? null
          : IconButton(
              tooltip: 'Clear search',
              icon: const Icon(Icons.close_rounded, size: 18),
              onPressed: () => setState(_searchController.clear),
            ),
      isDense: true,
    ),
    onChanged: (_) => setState(() {}),
  );

  /// "All" is all that is in view: after a search for soap it means the soaps,
  /// and not the whole shop.
  Widget _allButton(Set<String> shown) {
    final all = shown.isNotEmpty && _selectedProductIds.containsAll(shown);
    return TextButton(
      onPressed: shown.isEmpty
          ? null
          : () => setState(() {
              if (all) {
                _selectedProductIds.removeAll(shown);
              } else {
                _selectedProductIds.addAll(shown);
              }
            }),
      child: Text(all ? 'Choose none' : 'Choose all'),
    );
  }

  Widget _chosenCount(BuildContext context) {
    final chosen = _selectedProductIds.length;
    return Text(
      chosen == 0 ? 'None chosen yet' : '$chosen chosen',
      style: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: chosen == 0
            ? AppTheme.textSec(context)
            : AppTheme.primary(context),
      ),
    );
  }

  Widget _buildStep1(List<ProductModel> products, double side) {
    final filtered = _found(products);
    final shown = {for (final p in filtered) p.id};

    return Column(
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: side),
          child: _searchField(),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(side + 2, 2, side, 2),
          child: Row(
            children: [
              Expanded(child: _chosenCount(context)),
              _allButton(shown),
            ],
          ),
        ),
        Expanded(
          child: CustomScrollView(
            slivers: [
              if (filtered.isEmpty)
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(side + 2, 8, side, 0),
                  sliver: SliverToBoxAdapter(
                    child: Text(
                      'No product has this name.',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(side, 0, side, 16),
                sliver: _productPanel(
                  filtered,
                  picked: (p) => _selectedProductIds.contains(p.id),
                  (p) => CheckboxListTile(
                    value: _selectedProductIds.contains(p.id),
                    onChanged: (v) {
                      setState(() {
                        if (v == true) {
                          _selectedProductIds.add(p.id);
                        } else {
                          _selectedProductIds.remove(p.id);
                        }
                      });
                    },
                    dense: true,
                    contentPadding: const EdgeInsets.fromLTRB(14, 2, 8, 2),
                    secondary: ProductAvatar.of(p, size: 40),
                    title: _productName(p),
                    subtitle: _productFacts(p),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildStep2(double side) {
    const fields = [
      ('category', 'Category', Icons.category_rounded, AppTheme.primaryColor),
      (
        'company',
        'Company / Brand',
        Icons.business_rounded,
        AppTheme.indigoColor,
      ),
      ('size', 'Sub-Category', Icons.label_rounded, AppTheme.infoColor),
      (
        'threshold',
        'Low stock limit',
        Icons.warning_amber_rounded,
        AppTheme.warningColor,
      ),
    ];

    return ListView(
      padding: EdgeInsets.fromLTRB(side, 4, side, 16),
      children: [
        RowPanel(
          children: [
            for (final (i, (key, label, icon, color)) in fields.indexed)
              // Read out as one thing: the name, and whether it is ticked.
              MergeSemantics(
                child: AppListRow(
                  index: i,
                  title: label,
                  icon: icon,
                  accent: color,
                  onTap: () => _toggleField(key),
                  trailing: Checkbox(
                    value: _selectedFields.contains(key),
                    onChanged: (_) => _toggleField(key),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  void _toggleField(String key) => setState(() {
    if (!_selectedFields.remove(key)) _selectedFields.add(key);
  });

  /// A field for the new value of each of [_selectedFields]. On a computer all
  /// four stand there ([all]), and what has a value is what changes.
  List<Widget> _valueFields(BuildContext context, {bool all = false}) {
    bool shows(String key) => all || _selectedFields.contains(key);
    final settings = context.watch<SettingsProvider>();
    final categories = context.watch<CategoryProvider>().categories;

    /// One value field — or, when nothing is configured to pick from, a row
    /// that says so and opens the editor that fixes it.
    ///
    /// Category, company and sub-category are all fed from workspace settings,
    /// and those lists start empty. Previously the picker simply opened with
    /// no items: the field could never be given a value, so this step blocked
    /// on "missing values" forever with no indication of where to go. That is
    /// a dead end on every fresh workspace.
    Widget valueField({
      required String key,
      required String label,
      required String pickerTitle,
      required IconData icon,
      required Widget Function(String option) picture,
      required List<String> options,
      required String? current,
      required ValueChanged<String?> onPicked,
      required String emptyMessage,
      required VoidCallback onConfigure,
    }) {
      if (options.isEmpty) {
        return InkWell(
          onTap: onConfigure,
          borderRadius: BorderRadius.circular(12),
          child: InputDecorator(
            decoration: InputDecoration(
              labelText: label,
              prefixIcon: Icon(icon),
              suffixIcon: const Icon(Icons.arrow_forward_rounded, size: 18),
            ),
            child: Text(
              emptyMessage,
              style: TextStyle(color: AppTheme.danger(context)),
            ),
          ),
        );
      }
      return GestureDetector(
        onTap: () async {
          final result = await showSearchablePicker(
            context: context,
            title: pickerTitle,
            selectedValue: current,
            items: options
                .map((o) => PickerItem(value: o, label: o, leading: picture(o)))
                .toList(),
          );
          if (result == null || !mounted) return;
          setState(() {
            onPicked(result);
            _selectedFields.add(key);
          });
        },
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: label,
            prefixIcon: Icon(icon),
            suffixIcon: all && current != null
                ? IconButton(
                    tooltip: 'Leave it as it is',
                    icon: const Icon(Icons.close_rounded, size: 18),
                    onPressed: () => setState(() {
                      onPicked(null);
                      _selectedFields.remove(key);
                    }),
                  )
                : const Icon(Icons.arrow_drop_down),
          ),
          child: Text(
            current ?? (all ? 'Stays as it is' : 'Tap to select'),
            style: TextStyle(
              color: current != null
                  ? AppTheme.textPri(context)
                  : AppTheme.textSec(context),
            ),
          ),
        ),
      );
    }

    return [
      if (shows('category'))
        valueField(
          key: 'category',
          label: 'New Category',
          pickerTitle: 'Category',
          icon: Icons.category_rounded,
          picture: (o) => ProductAvatar(look: ProductLook.named(o), size: 36),
          options: categories.map((c) => c.name).toList(),
          current: _newCategory,
          onPicked: (v) => _newCategory = v,
          emptyMessage: 'No categories yet. Tap to add one.',
          onConfigure: () => context.pushAppRoute(AppRoutes.categories),
        ),
      if (shows('company'))
        valueField(
          key: 'company',
          label: 'New Company / Brand',
          pickerTitle: 'Company / Brand',
          icon: Icons.business_rounded,
          picture: (o) => LetterBlock(o, size: 36),
          options: settings.companies,
          current: _newCompany,
          onPicked: (v) => _newCompany = v,
          emptyMessage: 'No companies yet. Tap to add one.',
          // The literal rather than ManageListAction.companies: that
          // constant lives in a settings screen the router loads
          // deferred, and importing it here would pull it into this
          // screen's bundle.
          onConfigure: () => context.pushAppRoute(
            AppRoutes.settingsCatalog,
            extra: 'companies',
          ),
        ),
      if (shows('size'))
        valueField(
          key: 'size',
          label: 'New Sub-Category',
          pickerTitle: 'Sub-Category',
          icon: Icons.label_rounded,
          picture: (o) => LetterBlock(o, size: 36),
          options: settings.sizes,
          current: _newSize,
          onPicked: (v) => _newSize = v,
          emptyMessage: 'No sub-categories yet. Tap to add one.',
          onConfigure: () =>
              context.pushAppRoute(AppRoutes.settingsCatalog, extra: 'sizes'),
        ),
      if (shows('threshold'))
        TextFormField(
          controller: _thresholdController,
          decoration: const InputDecoration(
            labelText: 'New low stock limit',
            helperText: 'We tell you when only this many are left.',
            prefixIcon: Icon(Icons.warning_amber_rounded),
          ),
          keyboardType: TextInputType.number,
          // A number keyboard is a hint, not a constraint: on web and
          // with a hardware keyboard anything could be typed, and
          // int.tryParse then dropped the field without a word.
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          onChanged: (text) => setState(() {
            if (!all) return;
            text.isEmpty
                ? _selectedFields.remove('threshold')
                : _selectedFields.add('threshold');
          }),
        ),
    ];
  }

  Widget _buildStep3(double side) {
    return ListView(
      padding: EdgeInsets.fromLTRB(side, 4, side, 16),
      children: [
        FormSection(
          title: _selectedProductIds.length == 1
              ? 'For 1 product'
              : 'For ${_selectedProductIds.length} products',
          gap: 16,
          children: _valueFields(context),
        ),
      ],
    );
  }

  /// What will be written, in words.
  List<(String, String)> get _changes => [
    if (_selectedFields.contains('category') && _newCategory != null)
      ('Category', _newCategory!),
    if (_selectedFields.contains('company') && _newCompany != null)
      ('Company / Brand', _newCompany!),
    if (_selectedFields.contains('size') && _newSize != null)
      ('Sub-Category', _newSize!),
    if (_selectedFields.contains('threshold') &&
        _thresholdController.text.isNotEmpty)
      ('Low stock limit', _thresholdController.text),
  ];

  Widget _buildStep4(double side) {
    final selected = _selectedProducts;
    final changes = _changes;
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(side, 4, side, 0),
          sliver: SliverToBoxAdapter(
            child: GlassSectionCard(
              title: 'What will change',
              child: Column(
                children: [
                  for (final (i, (label, value)) in changes.indexed) ...[
                    if (i > 0)
                      Divider(height: 17, color: AppTheme.dividerC(context)),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            label,
                            style: TextStyle(
                              fontSize: 14,
                              color: AppTheme.textSec(context),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            value,
                            textAlign: TextAlign.end,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.textPri(context),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(side + 2, 18, side, 8),
          sliver: SliverToBoxAdapter(
            child: Text(
              selected.length == 1
                  ? 'In 1 product'
                  : 'In ${selected.length} products',
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(side, 0, side, 16),
          sliver: _productPanel(
            selected,
            (p) => ListTile(
              dense: true,
              contentPadding: const EdgeInsets.fromLTRB(14, 2, 14, 2),
              leading: ProductAvatar.of(p, size: 40),
              title: _productName(p),
              subtitle: _productFacts(p),
            ),
          ),
        ),
      ],
    );
  }

  /// The products actually resolvable from the catalog, which is what will be
  /// written: an id whose product is gone counts for neither.
  String _applyLabel() {
    final n = _selectedProducts.length;
    return n == 0
        ? 'Change products'
        : n == 1
        ? 'Change 1 product'
        : 'Change $n products';
  }

  Widget _buildBottomBar() {
    final side = Responsive.horizontalPadding(context);
    final last = _currentStep == _steps.length - 1;
    return BottomActionBar(
      maxWidth: _maxWidth + side * 2,
      child: Padding(
        padding: EdgeInsets.fromLTRB(side, 10, side, 16),
        child: Row(
          spacing: 12,
          children: [
            if (_currentStep > 0)
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  onPressed: _prevStep,
                  child: const Text('Back', maxLines: 1),
                ),
              ),
            Expanded(
              flex: 2,
              child: last
                  ? ShimmerButton(
                      label: _isApplying ? 'Saving…' : _applyLabel(),
                      icon: Icons.check_rounded,
                      onPressed: _isApplying ? null : _apply,
                    )
                  : ShimmerButton(
                      label: 'Next',
                      icon: Icons.arrow_forward_rounded,
                      trailingIcon: true,
                      onPressed: _nextStep,
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
