import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/motion.dart';
import '../../../config/theme.dart';
import '../../../providers/category_provider.dart';
import '../../../providers/product_provider.dart';
import '../../../providers/settings_provider.dart';
import '../../../providers/vendor_provider.dart';
import '../../../utils/category_tree.dart';
import '../../../utils/name_order.dart';
import '../../../utils/responsive.dart';
import '../../../utils/stock_places.dart';
import '../../pos/widgets/pos_ui.dart';

/// Opens the less used filters: a sheet on a phone, a window on a laptop.
Future<void> showProductFilters(BuildContext context) => showPosPanel<void>(
  context,
  maxWidth: 560,
  builder: (_) => const _FilterPanel(),
);

class _FilterPanel extends StatelessWidget {
  const _FilterPanel();

  @override
  Widget build(BuildContext context) {
    final products = context.watch<ProductProvider>();
    final count = products.products.length;
    return PosPanel(
      title: 'Show only',
      trailing: products.activeFilterCount == 0
          ? null
          : TextButton(
              onPressed: () {
                // The words in the search box are not a filter to clear here.
                final words = products.searchQuery;
                products.clearFilters();
                if (words.isNotEmpty) products.search(words);
              },
              child: const Text('Clear all'),
            ),
      footer: SizedBox(
        width: double.infinity,
        child: FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(0, 50)),
          onPressed: () => Navigator.pop(context),
          child: Text(count == 1 ? 'Show 1 product' : 'Show $count products'),
        ),
      ),
      child: const _FilterContent(),
    );
  }
}

/// The category chips on top of the list, with how many are in each.
class CategoryChips extends StatelessWidget {
  const CategoryChips({super.key});

  @override
  Widget build(BuildContext context) {
    final products = context.watch<ProductProvider>();
    final categories = context.watch<CategoryProvider>().categories;
    if (categories.isEmpty) return const SizedBox.shrink();
    final own = products.countByCategoryId;
    final chosen = products.selectedCategoryId;
    final tree = CategoryTree(categories);
    int count(String id) =>
        tree.within(id).fold(0, (sum, id) => sum + (own[id] ?? 0));
    // The small ones wait behind their big one until that is chosen.
    final open = chosen == null ? null : tree.bigIdOf(chosen);
    // Empty ones only get in the way, unless one is what is being shown.
    final shown = [
      for (final c in tree.inOrder)
        if (!tree.isSmall(c.id) || tree.bigIdOf(c.id) == open)
          if (count(c.id) case final n when n > 0 || c.id == chosen) (c, n),
    ];
    if (shown.isEmpty) return const SizedBox.shrink();
    final pad = Responsive.isMobile(context) ? 16.0 : 0.0;
    return SizedBox(
      height: MediaQuery.textScalerOf(context).scale(13) * 1.3 + 27,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.only(left: pad, right: pad - 8 < 0 ? 0 : pad - 8),
        children: [
          _FilterChipItem(
            label: 'All kinds',
            isSelected: chosen == null,
            onTap: () => products.filterByCategory(null),
          ),
          for (final (c, n) in shown)
            _FilterChipItem(
              label: '${c.name} $n',
              isSelected: chosen == c.id,
              // A second tap on a small one goes back to all of the big one.
              onTap: () => products.filterByCategory(
                chosen != c.id
                    ? c.id
                    : tree.isSmall(c.id)
                    ? tree.bigIdOf(c.id)
                    : null,
              ),
            ),
        ],
      ),
    );
  }
}

/// What is being filtered right now besides category and stock, each with a
/// cross to drop it.
class ActiveFilters extends StatelessWidget {
  const ActiveFilters({super.key});

  @override
  Widget build(BuildContext context) {
    final products = context.watch<ProductProvider>();
    final vendorId = products.selectedVendorId;
    final chips = <(String, VoidCallback)>[
      if (products.selectedCompany case final company?)
        (company, () => products.filterByCompany(null)),
      if (products.selectedSize case final size?)
        (size, () => products.filterBySize(null)),
      if (products.selectedLocation case final place?)
        (place, () => products.filterByLocation(null)),
      if (vendorId != null)
        (
          context
                  .watch<VendorProvider>()
                  .activeVendors
                  .where((v) => v.id == vendorId)
                  .firstOrNull
                  ?.name ??
              'Supplier',
          () => products.filterByVendor(null),
        ),
      if (products.filterStartDate != null)
        ('Added lately', () => products.filterByDateRange(null, null)),
    ];
    if (chips.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.fromLTRB(
        Responsive.isMobile(context) ? 16 : 0,
        8,
        Responsive.isMobile(context) ? 16 : 0,
        0,
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final (label, drop) in chips)
            InputChip(
              label: Text(label),
              onDeleted: drop,
              deleteButtonTooltipMessage: 'Stop showing only $label',
              backgroundColor: AppTheme.primaryTint(context),
              side: BorderSide(
                color: AppTheme.primary(context).withValues(alpha: 0.3),
              ),
              labelStyle: TextStyle(
                fontFamily: AppTheme.fontFamily,
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppTheme.primaryText(context),
              ),
            ),
        ],
      ),
    );
  }
}

bool _isLastNDays(ProductProvider provider, int days) {
  if (provider.filterStartDate == null) return false;
  final end = DateTime.now();
  final start = end.subtract(Duration(days: days));
  return provider.filterStartDate!.difference(start).inDays.abs() < 2;
}

// ---------------------------------------------------------------------------
// Shared filter content (used by both inline and bottom sheet)
// ---------------------------------------------------------------------------
class _FilterContent extends StatelessWidget {
  const _FilterContent();

  @override
  Widget build(BuildContext context) {
    final productProvider = context.watch<ProductProvider>();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // More filters: Date, Company, Size, Location, Vendor (Category + Stock in primary chips)
        const _FilterLabel(label: 'Added'),
        const SizedBox(height: 6),
        _FilterChipGroup(
          children: [
            _FilterChipItem(
              label: 'All',
              isSelected: productProvider.filterStartDate == null,
              onTap: () => productProvider.filterByDateRange(null, null),
            ),
            _FilterChipItem(
              label: 'Last 7 days',
              isSelected:
                  productProvider.filterStartDate != null &&
                  _isLastNDays(productProvider, 7),
              onTap: () {
                final end = DateTime.now();
                productProvider.filterByDateRange(
                  end.subtract(const Duration(days: 7)),
                  end,
                );
              },
            ),
            _FilterChipItem(
              label: 'Last 30 days',
              isSelected:
                  productProvider.filterStartDate != null &&
                  _isLastNDays(productProvider, 30),
              onTap: () {
                final end = DateTime.now();
                productProvider.filterByDateRange(
                  end.subtract(const Duration(days: 30)),
                  end,
                );
              },
            ),
          ],
        ),

        const SizedBox(height: 12),

        // Company filter
        Consumer<SettingsProvider>(
          builder: (context, settings, _) {
            final companies = _listed(
              settings.companies,
              productProvider.availableCompaniesFromProducts,
            );
            if (companies.isEmpty) return const SizedBox.shrink();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 12),
                const _FilterLabel(label: 'Company'),
                const SizedBox(height: 6),
                _FilterChipGroup(
                  children: [
                    _FilterChipItem(
                      label: 'All',
                      isSelected: productProvider.selectedCompany == null,
                      onTap: () => productProvider.filterByCompany(null),
                    ),
                    ...companies.map(
                      (c) => _FilterChipItem(
                        label: c,
                        isSelected: productProvider.selectedCompany == c,
                        onTap: () => productProvider.filterByCompany(
                          productProvider.selectedCompany == c ? null : c,
                        ),
                        icon: Icons.business_rounded,
                      ),
                    ),
                  ],
                ),
              ],
            );
          },
        ),

        // Size filter
        Consumer<SettingsProvider>(
          builder: (context, settings, _) {
            final sizes = _listed(
              settings.sizes,
              productProvider.availableSizesFromProducts,
            );
            if (sizes.isEmpty) return const SizedBox.shrink();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 12),
                const _FilterLabel(label: 'Size or type'),
                const SizedBox(height: 6),
                _FilterChipGroup(
                  children: [
                    _FilterChipItem(
                      label: 'All',
                      isSelected: productProvider.selectedSize == null,
                      onTap: () => productProvider.filterBySize(null),
                    ),
                    ...sizes.map(
                      (s) => _FilterChipItem(
                        label: s,
                        isSelected: productProvider.selectedSize == s,
                        onTap: () => productProvider.filterBySize(
                          productProvider.selectedSize == s ? null : s,
                        ),
                        icon: Icons.straighten_rounded,
                      ),
                    ),
                  ],
                ),
              ],
            );
          },
        ),

        const SizedBox(height: 12),

        // Location filter
        Consumer<SettingsProvider>(
          builder: (context, settings, _) {
            // The shop's own order: the main place first.
            final locations = {
              ...settings.locations,
              ...productProvider.availableLocationsFromProducts.where(isShelf),
            }.toList();
            if (locations.isEmpty) return const SizedBox.shrink();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _FilterLabel(label: 'Place'),
                const SizedBox(height: 6),
                _FilterChipGroup(
                  children: [
                    _FilterChipItem(
                      label: 'All',
                      isSelected: productProvider.selectedLocation == null,
                      onTap: () => productProvider.filterByLocation(null),
                    ),
                    ...locations.map((loc) {
                      return _FilterChipItem(
                        label: loc,
                        isSelected: productProvider.selectedLocation == loc,
                        onTap: () => productProvider.filterByLocation(
                          productProvider.selectedLocation == loc ? null : loc,
                        ),
                        icon: Icons.location_on_outlined,
                      );
                    }),
                  ],
                ),
                const SizedBox(height: 12),
              ],
            );
          },
        ),

        Consumer<SettingsProvider>(
          builder: (context, settings, _) {
            if (!settings.vendorsEnabled) return const SizedBox.shrink();
            final vendorProvider = context.watch<VendorProvider>();
            final activeVendors = vendorProvider.activeVendors;
            if (activeVendors.isEmpty) return const SizedBox.shrink();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 14),
                const _FilterLabel(label: 'Supplier'),
                const SizedBox(height: 6),
                _FilterChipGroup(
                  children: [
                    _FilterChipItem(
                      label: 'All',
                      isSelected: productProvider.selectedVendorId == null,
                      onTap: () => productProvider.filterByVendor(null),
                    ),
                    ...activeVendors.map(
                      (v) => _FilterChipItem(
                        label: v.name,
                        isSelected: productProvider.selectedVendorId == v.id,
                        onTap: () => productProvider.filterByVendor(
                          productProvider.selectedVendorId == v.id
                              ? null
                              : v.id,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Filter chip group
// ---------------------------------------------------------------------------
class _FilterChipGroup extends StatelessWidget {
  final List<Widget> children;
  const _FilterChipGroup({required this.children});

  @override
  Widget build(BuildContext context) => Wrap(runSpacing: 8, children: children);
}

// ---------------------------------------------------------------------------
// Filter label
// ---------------------------------------------------------------------------
class _FilterLabel extends StatelessWidget {
  final String label;
  const _FilterLabel({required this.label});

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: AppTheme.textSec(context),
        letterSpacing: 0.5,
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Filter chip item with scale animation
// ---------------------------------------------------------------------------
/// The names of a list and those that only stand on products, in one order. A
/// name from a file, brought in by somebody who may not change the lists, could
/// not be filtered by.
List<String> _listed(List<String> list, List<String> onProducts) =>
    {...list, ...onProducts}.toList()..sort(compareNames);

class _FilterChipItem extends StatefulWidget {
  final String label;
  final bool isSelected;
  final VoidCallback onTap;
  final IconData? icon;

  const _FilterChipItem({
    required this.label,
    required this.isSelected,
    required this.onTap,
    this.icon,
  });

  @override
  State<_FilterChipItem> createState() => _FilterChipItemState();
}

class _FilterChipItemState extends State<_FilterChipItem> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final selectedFg = isDark ? AppTheme.bg(context) : Colors.white;
    final primary = AppTheme.primary(context);
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Semantics(
        button: true,
        selected: widget.isSelected,
        label: widget.label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          onTap: widget.onTap,
          child: AnimatedScale(
            scale: _pressed && !reduceMotion(context) ? 0.93 : 1.0,
            duration: reduceMotion(context)
                ? Duration.zero
                : const Duration(milliseconds: 120),
            curve: Curves.easeOutCubic,
            child: AnimatedContainer(
              duration: reduceMotion(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 150),
              curve: Curves.easeOutCubic,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
              decoration: ShapeDecoration(
                color: widget.isSelected ? primary : AppTheme.card(context),
                shape: StadiumBorder(
                  side: BorderSide(
                    color: widget.isSelected
                        ? primary
                        : AppTheme.dividerC(context),
                  ),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.icon != null && !widget.isSelected) ...[
                    Icon(
                      widget.icon,
                      size: 14,
                      color: AppTheme.textSec(context),
                    ),
                    const SizedBox(width: 4),
                  ],
                  // A long name of a place or a company ran out of its chip.
                  Flexible(
                    child: Text(
                      widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: widget.isSelected
                            ? selectedFg
                            : AppTheme.textPri(context),
                        fontWeight: FontWeight.w600,
                        fontSize: 13.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
