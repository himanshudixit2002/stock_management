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
import '../../utils/dialogs.dart';
import '../../utils/product_look.dart';
import '../../utils/responsive.dart';
import '../../widgets/animated_list_item.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/provider_error_banner.dart';
import '../../widgets/record_card.dart';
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
      body: Align(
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
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: Row(
                  spacing: 8,
                  children: [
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
                        onSelected: (_) => setState(
                          () => _filter = _filter == status ? null : status,
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: boms.isEmpty
                    ? const EmptyStateWidget(
                        icon: Icons.account_tree_rounded,
                        title: 'No recipe here',
                        subtitle: 'Tap "All" to see every recipe.',
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                        itemCount: boms.length,
                        itemBuilder: (context, i) => Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: _BomCard(
                            bom: boms[i],
                            index: i,
                            canManage: canManage,
                            canBuild: canBuild,
                            onEdit: () => context.pushAppRoute(
                              AppRoutes.bomEditor,
                              extra: boms[i],
                            ),
                            onDelete: () => _delete(boms[i]),
                            onBuild: () => _build(boms[i]),
                            onUnbuild: () => _build(boms[i], reverse: true),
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
  String get _facts {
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
        subtitle: _facts,
        badges: [
          StatusBadge(
            bom.statusLabel,
            color: bom.status == BomStatus.active
                ? AppTheme.success(context)
                : AppTheme.textSec(context),
          ),
        ],
        onTap: canManage ? onEdit : null,
        trailing: !hasMenu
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
                    PopupMenuItem(
                      value: onUnbuild,
                      child: const Text('Take apart'),
                    ),
                  if (canManage)
                    PopupMenuItem(
                      value: onDelete,
                      child: Text(
                        'Delete',
                        style: TextStyle(color: AppTheme.danger(context)),
                      ),
                    ),
                ],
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
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: maxRuns > 0
                              ? AppTheme.success(context)
                              : AppTheme.danger(context),
                        ),
                      ),
                    ),
                    if (canMake) ...[
                      const SizedBox(width: 10),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          minimumSize: const Size(96, 44),
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                        ),
                        onPressed: maxRuns > 0 ? onBuild : null,
                        child: const Text('Make'),
                      ),
                    ],
                  ],
                ),
              ),
      ),
    );
  }
}
