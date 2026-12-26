import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/app_navigation.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/bom_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/bom_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../utils/desk.dart';
import '../../utils/dialogs.dart';
import '../../utils/product_look.dart';
import '../../utils/responsive.dart';
import '../../widgets/animated_list_item.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/provider_error_banner.dart';
import '../../widgets/record_card.dart';
import '../../widgets/records.dart';
import 'build_assembly_sheet.dart';

/// Assembly recipes, and the entry point to building from them.
class BomListScreen extends StatefulWidget {
  const BomListScreen({super.key});

  @override
  State<BomListScreen> createState() => _BomListScreenState();
}

class _BomListScreenState extends State<BomListScreen> {
  BomStatus? _filter;

  @override
  void initState() {
    super.initState();
    // This provider is not started with the rest at sign-in — only this screen
    // and the build sheet read it, so opening its listener for every session
    // would buy nothing.
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  void _load() {
    if (!mounted) return;
    final companyId = context.read<SettingsProvider>().companyId;
    if (companyId.isEmpty) return;
    context.read<BomProvider>()
      ..clearError()
      ..initialize(companyId: companyId);
  }

  Future<void> _delete(BomModel bom) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Delete "${bom.name}"?',
      message: 'The recipe is deleted. The stock changes it already made stay.',
    );
    if (!confirmed || !mounted) return;
    final ok = await context.read<BomProvider>().deleteBom(bom.id);
    if (!mounted) return;
    if (ok) {
      showSuccessSnackBar(context, 'Deleted "${bom.name}".');
    } else {
      showErrorSnackBar(
        context,
        context.read<BomProvider>().errorMessage ?? 'Delete failed.',
      );
    }
  }

  Future<void> _build(BomModel bom, {bool reverse = false}) async {
    final auth = context.read<AuthProvider>();
    final user = auth.currentUser;
    if (user == null) return;
    await showResponsiveBottomSheet<void>(
      context: context,
      builder: (_) => BuildAssemblySheet(
        bom: bom,
        reverse: reverse,
        userId: user.uid,
        userName: user.name,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.viewBoms,
      featureName: 'Recipes',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final provider = context.watch<BomProvider>();
    final canManage = context.select<AuthProvider, bool>(
      (a) => a.currentUser?.hasPermission(AppPermissions.manageBoms) ?? false,
    );
    final canBuild = context.select<AuthProvider, bool>(
      (a) =>
          a.currentUser?.hasPermission(AppPermissions.buildAssemblies) ?? false,
    );

    final boms = _filter == null
        ? provider.boms
        : provider.boms.where((b) => b.status == _filter).toList();
    final count = provider.boms.length;
    final error = provider.errorMessage;

    return AppScreenScaffold(
      icon: Icons.account_tree_rounded,
      title: 'Recipes',
      subtitle: count == 1 ? '1 recipe' : '$count recipes',
      iconColor: AppTheme.violetColor,
      isLoading: provider.isLoading && provider.boms.isEmpty,
      floatingActionButton: canManage && provider.boms.isNotEmpty
          ? FloatingActionButton.extended(
              onPressed: () => context.pushAppRoute(AppRoutes.bomEditor),
              icon: const Icon(Icons.add_rounded),
              label: const Text('New recipe'),
            )
          : null,
      isEmpty: provider.boms.isEmpty && !provider.isLoading,
      // A list that did not load is not an empty one.
      emptyState: error != null
          ? EmptyStateWidget(
              icon: Icons.cloud_off_rounded,
              title: 'Something went wrong',
              subtitle: error,
              buttonText: 'Try again',
              onButtonPressed: _load,
            )
          : EmptyStateWidget(
              icon: Icons.account_tree_rounded,
              title: 'No recipes yet',
              subtitle:
                  'Write what a product is made of. Then make it in one step.',
              buttonText: canManage ? 'Add a recipe' : null,
              onButtonPressed: canManage
                  ? () => context.pushAppRoute(AppRoutes.bomEditor)
                  : null,
            ),
      body: Desk.of(context)
          ? _desk(provider, boms, canManage: canManage, canBuild: canBuild)
          : Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: Responsive.formMaxWidth(context),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (error != null)
                      ProviderErrorBanner(
                        message: error,
                        onDismiss: provider.clearError,
                      ),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: EdgeInsets.symmetric(
                        horizontal: Responsive.horizontalPadding(context),
                        vertical: 8,
                      ),
                      child: Row(spacing: 8, children: _chips()),
                    ),
                    Expanded(
                      child: boms.isEmpty
                          ? _noneHere
                          : ListView.builder(
                              padding: EdgeInsets.fromLTRB(
                                Responsive.horizontalPadding(context),
                                4,
                                Responsive.horizontalPadding(context),
                                96,
                              ),
                              itemCount: boms.length,
                              itemBuilder: (context, i) => Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: _card(
                                  boms[i],
                                  i,
                                  canManage: canManage,
                                  canBuild: canBuild,
                                ),
                              ),
                            ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  static const _noneHere = EmptyStateWidget(
    icon: Icons.account_tree_rounded,
    title: 'No recipe here',
    subtitle: 'Tap "All" to see every recipe.',
  );

  List<Widget> _chips() => [
    FilterChip(
      label: const Text('All'),
      selected: _filter == null,
      onSelected: (_) => setState(() => _filter = null),
    ),
    for (final status in BomStatus.values)
      FilterChip(
        label: Text(switch (status) {
          BomStatus.draft => 'Draft',
          BomStatus.active => 'Active',
          BomStatus.archived => 'Archived',
        }),
        selected: _filter == status,
        onSelected: (_) =>
            setState(() => _filter = _filter == status ? null : status),
      ),
  ];

  // It has lines of goods to type, so it opens on the whole page.
  void _edit(BomModel bom) =>
      context.pushAppRoute(AppRoutes.bomEditor, extra: bom);

  Widget _card(
    BomModel bom,
    int index, {
    required bool canManage,
    required bool canBuild,
  }) => _BomCard(
    bom: bom,
    index: index,
    canManage: canManage,
    canBuild: canBuild,
    onEdit: () => _edit(bom),
    onDelete: () => _delete(bom),
    onBuild: () => _build(bom),
    onUnbuild: () => _build(bom, reverse: true),
  );

  Widget _desk(
    BomProvider provider,
    List<BomModel> boms, {
    required bool canManage,
    required bool canBuild,
  }) {
    final products = context.watch<ProductProvider>().analyticsProducts;
    final stock = {for (final p in products) p.id: p.quantity};
    // How many of each the shop has the parts for. An old recipe is only kept.
    final canMakeNow = {
      for (final bom in boms)
        if (bom.status != BomStatus.archived)
          bom.id: bom.outputFor(runsFrom(bom, stock)),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (provider.errorMessage case final error?)
          ProviderErrorBanner(message: error, onDismiss: provider.clearError),
        ListTools(chips: _chips()),
        Expanded(
          child: boms.isEmpty
              ? _noneHere
              : Records<BomModel>(
                  records: boms,
                  idOf: (bom) => bom.id,
                  onOpen: canManage ? _edit : null,
                  top: 4,
                  card: (context, bom) =>
                      _card(bom, 0, canManage: canManage, canBuild: canBuild),
                  columns: [
                    RecordColumn(
                      'Recipe',
                      flex: 3,
                      by: (bom) => bom.name.toLowerCase(),
                      cell: (context, bom) {
                        final output = products
                            .where((p) => p.id == bom.outputProductId)
                            .firstOrNull;
                        return NameCell(
                          bom.name,
                          picture: output == null
                              ? ProductAvatar(
                                  look: ProductLook.named(
                                    bom.outputProductName.isEmpty
                                        ? bom.name
                                        : bom.outputProductName,
                                  ),
                                  size: 40,
                                )
                              : ProductAvatar.of(output, size: 40),
                          line: Records.roomFor(context, 1000)
                              ? 'Makes ${bom.outputQuantity} '
                                        '${bom.outputProductName}'
                                    .trim()
                              : _BomCard.factsOf(bom),
                        );
                      },
                    ),
                    RecordColumn(
                      'Parts',
                      flex: 4,
                      from: 1000,
                      by: (bom) => bom.components.length,
                      cell: (_, bom) => TextCell(
                        [
                          for (final part in bom.components)
                            '${part.quantity} ${part.productName}',
                        ].join(', '),
                      ),
                    ),
                    RecordColumn(
                      'Made so far',
                      width: 88,
                      end: true,
                      from: 1000,
                      by: (bom) => bom.totalBuilt,
                      cell: (_, bom) => FigureCell(
                        bom.totalBuilt > 0 ? '${bom.totalBuilt}' : null,
                        strong: false,
                      ),
                    ),
                    RecordColumn(
                      'Enough parts for',
                      width: 116,
                      end: true,
                      by: (bom) => canMakeNow[bom.id],
                      cell: (context, bom) {
                        final many = canMakeNow[bom.id];
                        return FigureCell(
                          many == null ? null : '$many',
                          color: many == 0
                              ? AppTheme.danger(context)
                              : AppTheme.success(context),
                        );
                      },
                    ),
                    RecordColumn(
                      'State',
                      width: 84,
                      by: (bom) => bom.status.index,
                      cell: (context, bom) => _BomCard.badge(context, bom),
                    ),
                    if (canManage || canBuild)
                      RecordColumn(
                        '',
                        width: 126,
                        end: true,
                        cell: (context, bom) => Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            if (canBuild && bom.isBuildable)
                              OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(72, 44),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                  ),
                                ),
                                onPressed: (canMakeNow[bom.id] ?? 0) > 0
                                    ? () => _build(bom)
                                    : null,
                                child: const Text('Make'),
                              ),
                            SizedBox(
                              width: 40,
                              child: _BomCard.menu(
                                context,
                                canManage: canManage,
                                canTakeApart:
                                    canBuild &&
                                    bom.isBuildable &&
                                    bom.totalBuilt > 0,
                                onEdit: () => _edit(bom),
                                onUnbuild: () => _build(bom, reverse: true),
                                onDelete: () => _delete(bom),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

class _BomCard extends StatelessWidget {
  const _BomCard({
    required this.bom,
    required this.index,
    required this.canManage,
    required this.canBuild,
    required this.onEdit,
    required this.onDelete,
    required this.onBuild,
    required this.onUnbuild,
  });

  final BomModel bom;
  final int index;
  final bool canManage;
  final bool canBuild;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onBuild;
  final VoidCallback onUnbuild;

  /// "Makes 5 Masala Peanuts 200g from 3 parts, 200 made so far". The product
  /// is left out when the recipe has the same name.
  static String factsOf(BomModel bom) {
    final product = bom.outputProductName.trim();
    final sameName =
        product.isEmpty ||
        product.toLowerCase() == bom.name.trim().toLowerCase();
    final parts = bom.components.length;
    return [
      'Makes ${bom.outputQuantity}${sameName ? '' : ' $product'} '
          'from $parts ${parts == 1 ? 'part' : 'parts'}',
      if (bom.totalBuilt > 0) '${bom.totalBuilt} made so far',
    ].join(', ');
  }

  static Widget badge(BuildContext context, BomModel bom) => StatusBadge(
    bom.statusLabel,
    color: bom.status == BomStatus.active
        ? AppTheme.success(context)
        : AppTheme.textSec(context),
  );

  /// Null when there is nothing in it for this person.
  static Widget? menu(
    BuildContext context, {
    required bool canManage,
    required bool canTakeApart,
    required VoidCallback onEdit,
    required VoidCallback onUnbuild,
    required VoidCallback onDelete,
  }) => !canManage && !canTakeApart
      ? null
      : PopupMenuButton<VoidCallback>(
          tooltip: 'More',
          icon: Icon(
            Icons.more_vert_rounded,
            color: AppTheme.iconMute(context),
          ),
          onSelected: (action) => action(),
          itemBuilder: (context) => [
            if (canManage)
              PopupMenuItem(value: onEdit, child: const Text('Edit')),
            if (canTakeApart)
              PopupMenuItem(value: onUnbuild, child: const Text('Take apart')),
            if (canManage)
              PopupMenuItem(
                value: onDelete,
                child: Text(
                  'Delete',
                  style: TextStyle(color: AppTheme.danger(context)),
                ),
              ),
          ],
        );

  @override
  Widget build(BuildContext context) {
    // How much the shop's stock is enough for, so the card says "you can make
    // 12" and nobody opens the sheet to find out it is zero. Watched, not read:
    // making some changes the stock of the parts, and a card still advertising
    // the old figure is worse than none.
    final products = context.watch<ProductProvider>().analyticsProducts;
    final maxRuns = runsFrom(bom, {
      for (final product in products) product.id: product.quantity,
    });
    final output = products
        .where((p) => p.id == bom.outputProductId)
        .firstOrNull;

    final canMake = canBuild && bom.isBuildable;
    final canTakeApart = canMake && bom.totalBuilt > 0;
    final hasMenu = canManage || canTakeApart;

    return AnimatedListItem(
      index: index,
      child: RecordCard(
        leading: output == null
            ? ProductAvatar(
                look: ProductLook.named(
                  bom.outputProductName.isEmpty
                      ? bom.name
                      : bom.outputProductName,
                ),
              )
            : ProductAvatar.of(output),
        title: bom.name,
        subtitle: factsOf(bom),
        badges: [badge(context, bom)],
        onTap: canManage ? onEdit : null,
        trailing: !hasMenu
            ? null
            : menu(
                context,
                canManage: canManage,
                canTakeApart: canTakeApart,
                onEdit: onEdit,
                onUnbuild: onUnbuild,
                onDelete: onDelete,
              ),
        footer: bom.status == BomStatus.archived
            ? null
            : Padding(
                // The card leaves less room on the right when it has a menu.
                padding: EdgeInsets.only(right: hasMenu ? 10 : 0),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        maxRuns == 0
                            ? 'Not enough parts to make it'
                            : canMake
                            ? 'You can make ${bom.outputFor(maxRuns)} now'
                            // A draft, or somebody else makes it.
                            : 'Enough parts for ${bom.outputFor(maxRuns)}',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: maxRuns > 0
                              ? AppTheme.success(context)
                              : AppTheme.danger(context),
                        ),
                      ),
                    ),
                    if (canMake) ...[
                      const SizedBox(width: 10),
                      ShimmerButton(
                        label: 'Make',
                        fullWidth: false,
                        onPressed: maxRuns > 0 ? onBuild : null,
                      ),
                    ],
                  ],
                ),
              ),
      ),
    );
  }
}
