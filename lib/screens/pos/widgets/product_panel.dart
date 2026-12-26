import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../models/product_model.dart';
import '../../../utils/product_look.dart';
import '../../../widgets/animations.dart';
import '../../../widgets/brand/toys.dart';
import '../../../widgets/empty_state_widget.dart';
import '../../../widgets/product_visuals.dart';
import '../../../widgets/shimmer_loading.dart';
import '../../day/widgets/asked_for.dart';
import '../pos_catalog.dart';
import '../pos_controller.dart';
import 'pos_ui.dart';
import 'shelf_view.dart';
import 'toy_flight.dart';

/// Search, categories and the products themselves.
class PosProductPanel extends StatelessWidget {
  const PosProductPanel({
    super.key,
    required this.pos,
    required this.catalog,
    required this.symbol,
    required this.search,
    required this.searchFocus,
    required this.section,
    required this.loading,
    required this.compact,
    required this.showRail,
    required this.onSection,
    required this.onSubmitSearch,
    required this.onAdd,
    required this.onCustomItem,
    required this.onReload,
    this.onScan,
    this.onLocation,
    this.onNewProduct,
    this.insteadOf,
    this.keyHint = false,
  });

  final PosController pos;
  final PosCatalog catalog;
  final String symbol;
  final TextEditingController search;
  final FocusNode searchFocus;
  final String section;
  final bool loading;

  /// Rows that suit a thumb instead of a grid of tiles.
  final bool compact;
  final bool showRail;
  final ValueChanged<String> onSection;
  final ValueChanged<String> onSubmitSearch;
  final PosAddFrom onAdd;
  final VoidCallback onCustomItem;
  final VoidCallback onReload;
  final VoidCallback? onScan;

  /// Null when the workspace has only one place to sell from.
  final VoidCallback? onLocation;

  /// Null for someone who may not add products.
  final ValueChanged<String>? onNewProduct;

  /// What is shown when no product has these words, or null for "nothing found".
  final Widget? Function(String words)? insteadOf;
  final bool keyHint;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([pos, search]),
      builder: (context, _) {
        final query = PosQuery.parse(search.text);
        final searching = query.text.isNotEmpty;
        final shown = searching
            ? catalog.search(query.text)
            : catalog.inSection(section);
        final list = _products(context, shown, query, searching);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _searchRow(context),
            if (!showRail && !searching && catalog.sections.length > 1)
              _chips(context),
            if (!showRail || searching) const SizedBox(height: 4),
            Expanded(
              child: showRail && !searching && catalog.sections.length > 1
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          width: PosLayout.isBig(context) ? 210 : 168,
                          child: PosLayout.readable(context, _rail(context)),
                        ),
                        const SizedBox(width: 12),
                        Expanded(child: list),
                      ],
                    )
                  : list,
            ),
          ],
        );
      },
    );
  }

  Widget _searchRow(BuildContext context) {
    final field = TextField(
      key: const Key('pos-search'),
      controller: search,
      focusNode: searchFocus,
      textInputAction: TextInputAction.done,
      // Keeps the keyboard and the cursor for the next item.
      onEditingComplete: () {},
      onSubmitted: onSubmitSearch,
      decoration: InputDecoration(
        hintText: compact ? 'Search products' : 'Search by name or barcode',
        prefixIcon: const Icon(Icons.search_rounded),
        suffixIcon: search.text.isEmpty
            ? (keyHint ? const _KeyHint('F2') : null)
            : IconButton(
                tooltip: 'Clear search',
                onPressed: search.clear,
                icon: const Icon(Icons.close_rounded),
              ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(child: field),
          if (onLocation != null) ...[
            const SizedBox(width: 8),
            if (compact)
              IconButton.outlined(
                tooltip: 'Selling from ${pos.location}. Change',
                style: _squareButton(context),
                onPressed: onLocation,
                icon: const Icon(Icons.storefront_rounded),
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 220),
                child: OutlinedButton.icon(
                  key: const Key('pos-location'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 50),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                  ),
                  onPressed: onLocation,
                  icon: const Icon(Icons.storefront_rounded, size: 18),
                  label: Text(
                    pos.location,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
          ],
          if (onScan != null && !compact) ...[
            const SizedBox(width: 8),
            IconButton.outlined(
              tooltip: 'Scan with the camera',
              style: _squareButton(context),
              onPressed: onScan,
              icon: const Icon(Icons.qr_code_scanner_rounded),
            ),
          ],
        ],
      ),
    );
  }

  ButtonStyle _squareButton(BuildContext context) => IconButton.styleFrom(
    minimumSize: const Size(50, 50),
    side: BorderSide(color: AppTheme.dividerStrongC(context)),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppTheme.radiusMD),
    ),
  );

  Widget _chips(BuildContext context) => SizedBox(
    height: MediaQuery.textScalerOf(context).scale(14) * 1.4 + 30,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(vertical: 2),
      itemCount: catalog.sections.length,
      separatorBuilder: (_, _) => const SizedBox(width: 8),
      itemBuilder: (context, index) {
        final item = catalog.sections[index];
        return PosChoice(
          label: item.label,
          selected: item.id == _activeSection,
          onTap: () => onSection(item.id),
        );
      },
    ),
  );

  /// The section really on show: a remembered one may have emptied since.
  String get _activeSection =>
      catalog.sections.any((s) => s.id == section) ? section : PosSection.all;

  Widget _rail(BuildContext context) => ListView.builder(
    itemCount: catalog.sections.length,
    itemBuilder: (context, index) {
      final item = catalog.sections[index];
      final selected = item.id == _activeSection;
      return Semantics(
        button: true,
        selected: selected,
        child: Material(
          color: selected ? AppTheme.primaryTint(context) : Colors.transparent,
          borderRadius: BorderRadius.circular(AppTheme.radiusSM),
          child: InkWell(
            borderRadius: BorderRadius.circular(AppTheme.radiusSM),
            onTap: () => onSection(item.id),
            child: Container(
              constraints: const BoxConstraints(minHeight: 44),
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.fromLTRB(8, 7, 8, 7),
              child: Row(
                children: [
                  SizedBox(width: 30, child: Center(child: _SectionToy(item))),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      item.label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.2,
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.w400,
                        color: selected
                            ? AppTheme.primaryText(context)
                            : AppTheme.textSec(context),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );

  Widget _products(
    BuildContext context,
    List<ProductModel> shown,
    PosQuery query,
    bool searching,
  ) {
    if (loading && catalog.products.isEmpty) {
      return const ShimmerLoading(itemCount: 8, layout: ShimmerLayout.card);
    }
    if (catalog.products.isEmpty) {
      return _Blank(
        icon: Icons.inventory_2_outlined,
        title: 'No products to sell yet',
        body:
            'Add products first, or sell something with only its name and price.',
        actions: [
          if (onNewProduct != null)
            ShimmerButton(
              label: 'Add a product',
              icon: Icons.add_rounded,
              fullWidth: false,
              onPressed: () => onNewProduct!(''),
            ),
          OutlinedButton(
            onPressed: onCustomItem,
            child: const Text('Sell an item by price'),
          ),
          TextButton(onPressed: onReload, child: const Text('Try again')),
        ],
      );
    }
    if (shown.isEmpty) {
      if (insteadOf?.call(query.text) case final other?) return other;
      return _Blank(
        icon: Icons.search_off_rounded,
        title: query.looksLikeCode
            ? 'No product has the code ${query.text}'
            : 'Nothing matches "${query.text}"',
        body: 'Check the spelling, or sell it by name and price.',
        actions: [
          FilledButton(
            onPressed: onCustomItem,
            child: const Text('Sell an item by price'),
          ),
          if (onNewProduct != null)
            OutlinedButton(
              onPressed: () => onNewProduct!(query.text),
              child: const Text('Add as a new product'),
            ),
          if (!query.looksLikeCode) AskedForButton(query.text),
        ],
      );
    }

    // One extra slot at the end for something not in the list.
    final count = shown.length + 1;
    if (compact) {
      return ListView.builder(
        padding: const EdgeInsets.only(bottom: 16),
        itemCount: count,
        itemBuilder: (context, index) => index == shown.length
            ? _OtherItemRow(onTap: onCustomItem)
            : _ProductRow(
                product: shown[index],
                pos: pos,
                symbol: symbol,
                onAdd: (from) => onAdd(shown[index], from),
              ),
      );
    }
    return PosShelf(
      products: shown,
      pos: pos,
      symbol: symbol,
      // Enter adds this one, so it is marked while searching.
      marksFirst: searching,
      onAdd: onAdd,
      onCustomItem: onCustomItem,
    );
  }
}

class _ProductRow extends StatelessWidget {
  const _ProductRow({
    required this.product,
    required this.pos,
    required this.symbol,
    required this.onAdd,
  });

  final ProductModel product;
  final PosController pos;
  final String symbol;
  final ValueChanged<Rect?> onAdd;

  /// Tells where its picture stands, for the toy to start from.
  void _add(BuildContext context) {
    final row = context.findRenderObject() as RenderBox?;
    onAdd(
      row == null ? null : row.localToGlobal(const Offset(4, 10)) & _picture,
    );
  }

  static const _picture = Size(44, 44);

  @override
  Widget build(BuildContext context) {
    final standing = PosStanding(pos, product);
    final onBill = standing.onBill > 0;
    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: AppTheme.dividerC(context))),
      ),
      child: InkWell(
        onTap: () => _add(context),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 10, 0, 10),
          child: Row(
            children: [
              ProductAvatar.of(product, size: _picture.width),
              const SizedBox(width: 12),
              Expanded(
                child: Semantics(
                  label: standing.describe(product, symbol),
                  excludeSemantics: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        product.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          height: 1.25,
                          fontWeight: FontWeight.w600,
                          color: standing.canSell
                              ? AppTheme.textPri(context)
                              : AppTheme.textTer(context),
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: standing.priceLabel(symbol),
                              style: posFigures.copyWith(
                                color: AppTheme.textPri(context),
                              ),
                            ),
                            TextSpan(
                              text: '   ${standing.stock}',
                              style: TextStyle(color: standing.color(context)),
                            ),
                          ],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              if (onBill)
                PosStepper(
                  label: '${standing.onBill}',
                  itemName: product.name,
                  quantity: standing.onBill,
                  onChange: (by) => by > 0 ? _add(context) : _takeOne(),
                )
              else
                IconButton.filledTonal(
                  tooltip: 'Add ${product.name}',
                  style: IconButton.styleFrom(minimumSize: const Size(48, 44)),
                  onPressed: () => _add(context),
                  icon: const Icon(Icons.add_rounded),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Takes one off the line added last, when it is on the bill from more than
  /// one place.
  void _takeOne() {
    final line = pos.cart.lines.lastWhere((l) => l.productId == product.id);
    pos.changeQuantity(line.id, -1);
  }
}

/// A toy for a kind of product, in front of its name.
class _SectionToy extends StatelessWidget {
  const _SectionToy(this.section);

  final PosSection section;

  @override
  Widget build(BuildContext context) {
    final id = switch (section.id) {
      PosSection.best => 'bag',
      PosSection.favourites => 'gift',
      PosSection.all => 'racks',
      _ => ProductLook.named(section.label).toy ?? 'box',
    };
    final toy = toys[id]!;
    return ToyView(id, height: math.min(26, 28 * toy.height / toy.width));
  }
}

class _OtherItemRow extends StatelessWidget {
  const _OtherItemRow({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: TextButton.icon(
      key: const Key('pos-other-item'),
      style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
      onPressed: onTap,
      icon: const Icon(Icons.add_rounded),
      label: const Text('Other item, by name and price'),
    ),
  );
}

class _KeyHint extends StatelessWidget {
  const _KeyHint(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Center(
      widthFactor: 1,
      child: Padding(
        padding: const EdgeInsets.only(right: 12),
        child: PosKeyCap(label),
      ),
    ),
  );
}

/// A keyboard key, drawn small.
class PosKeyCap extends StatelessWidget {
  const PosKeyCap(this.label, {super.key, this.color});

  final String label;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final ink = color ?? AppTheme.textTer(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        border: Border.all(color: ink.withValues(alpha: 0.5)),
        borderRadius: BorderRadius.circular(AppTheme.radiusXS),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: ink),
      ),
    );
  }
}

class _Blank extends StatelessWidget {
  const _Blank({
    required this.icon,
    required this.title,
    required this.body,
    required this.actions,
  });

  final IconData icon;
  final String title;
  final String body;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          EmptyElephant(icon: icon, width: 128),
          const SizedBox(height: 14),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: AppTheme.textPri(context),
            ),
          ),
          const SizedBox(height: 6),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 340),
            child: Text(
              body,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                height: 1.45,
                color: AppTheme.textSec(context),
              ),
            ),
          ),
          const SizedBox(height: 18),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 10,
            runSpacing: 10,
            children: actions,
          ),
        ],
      ),
    ),
  );
}
