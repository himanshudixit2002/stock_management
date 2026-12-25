import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/routes.dart';
import '../../../config/theme.dart';
import '../../../models/product_model.dart';
import '../../../providers/product_provider.dart';
import '../../../providers/settings_provider.dart';
import '../../../utils/name_order.dart';
import '../../../utils/responsive.dart';
import '../../../widgets/app_list_row.dart';
import '../../../widgets/empty_state_widget.dart';
import '../../../widgets/glass_panel.dart';
import '../../../widgets/searchable_picker.dart';
import '../../../widgets/shimmer_loading.dart';

/// Which products, when a page for many was opened without any: all of one
/// company, of one kind, of one supplier, or all there are.
///
/// Mostly it is a company that raises its prices. Ticking its forty products one
/// after the other would be the long way.
class WhichProducts extends StatefulWidget {
  const WhichProducts({super.key, required this.title, required this.onChosen});

  final String title;
  final ValueChanged<Set<String>> onChosen;

  /// The list of products opens with boxes to tick when it is handed this.
  static const pickSome = 'pick';

  @override
  State<WhichProducts> createState() => _WhichProductsState();
}

class _WhichProductsState extends State<WhichProducts> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final products = context.read<ProductProvider>();
      if (!products.isFullCatalogLoaded) unawaited(products.loadAnalytics());
    });
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ProductProvider>();
    final settings = context.watch<SettingsProvider>();
    // With a part of them "all of Parle" would be some of Parle.
    if (provider.isOnlyPart) {
      return EmptyStateWidget(
        icon: Icons.cloud_off_rounded,
        title: 'Not all of your products are here yet',
        subtitle: 'The internet was slow.',
        buttonText: provider.isLoadingAnalytics ? null : 'Load the rest',
        onButtonPressed: () => provider.loadAnalytics(force: true),
      );
    }
    if (!provider.isFullCatalogLoaded) {
      return const ShimmerLoading(itemCount: 5);
    }
    final all = provider.analyticsProducts;
    if (all.isEmpty) {
      return const EmptyStateWidget(
        icon: Icons.inventory_2_outlined,
        title: 'No products yet',
        subtitle: 'Add your products first.',
      );
    }
    final side = Responsive.horizontalPadding(context);
    return Align(
      alignment: Alignment.topCenter,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(side, 12, side, 32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.title,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 14),
              RowPanel(
                children: [
                  AppListRow(
                    title: all.length == 1
                        ? 'The only product'
                        : 'All ${all.length} products',
                    subtitle: 'You see each one before anything changes',
                    icon: Icons.select_all_rounded,
                    accent: AppTheme.primaryColor,
                    onTap: () => widget.onChosen({for (final p in all) p.id}),
                  ),
                  AppListRow(
                    title: 'Pick them one by one',
                    subtitle: 'In the list of your products',
                    icon: Icons.check_box_rounded,
                    accent: AppTheme.warningColor,
                    onTap: () => Navigator.of(context).pushReplacementNamed(
                      AppRoutes.productList,
                      arguments: WhichProducts.pickSome,
                    ),
                  ),
                ],
              ),
              _group(context, 'One company', all, (p) => p.company),
              _group(context, 'One kind', all, (p) => p.categoryName),
              if (settings.vendorsEnabled)
                _group(
                  context,
                  'From one supplier',
                  all,
                  (p) => p.preferredVendorName,
                ),
            ],
          ),
        ),
      ),
    );
  }

  static const int _most = 11;

  Widget _group(
    BuildContext context,
    String title,
    List<ProductModel> all,
    String Function(ProductModel p) of,
  ) {
    final groups = <String, Set<String>>{};
    for (final p in all) {
      final name = of(p).trim();
      if (name.isNotEmpty) (groups[name] ??= {}).add(p.id);
    }
    if (groups.isEmpty) return const SizedBox.shrink();
    // The big ones first, as those are the ones that change together.
    final names = groups.keys.toList()
      ..sort((a, b) {
        final more = groups[b]!.length - groups[a]!.length;
        return more != 0 ? more : compareNames(a, b);
      });
    final fits = names.length <= _most + 1;
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: GlassPanel(
        useContentVariant: true,
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final name in fits ? names : names.take(_most))
                  ActionChip(
                    label: Text('$name ${groups[name]!.length}'),
                    onPressed: () => widget.onChosen(groups[name]!),
                  ),
                if (!fits)
                  ActionChip(
                    label: Text('${names.length - _most} more'),
                    onPressed: () async {
                      final name = await showSearchablePicker(
                        context: context,
                        title: title,
                        items: [
                          for (final name in names.toList()..sort(compareNames))
                            PickerItem(
                              value: name,
                              label: name,
                              subtitle: switch (groups[name]!.length) {
                                1 => '1 product',
                                final n => '$n products',
                              },
                            ),
                        ],
                      );
                      if (name != null && mounted)
                        widget.onChosen(groups[name]!);
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
