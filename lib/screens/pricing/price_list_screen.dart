import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/app_navigation.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/price_list_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/customer_provider.dart';
import '../../providers/price_list_provider.dart';
import '../../providers/settings_provider.dart';
import '../../utils/date_formats.dart';
import '../../utils/desk.dart';
import '../../utils/responsive.dart';
import '../../widgets/animated_list_item.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/provider_error_banner.dart';
import '../../widgets/record_card.dart';
import '../../widgets/records.dart';

/// Customer price lists — what a given customer actually pays.
class PriceListScreen extends StatefulWidget {
  const PriceListScreen({super.key});

  @override
  State<PriceListScreen> createState() => _PriceListScreenState();
}

class _PriceListScreenState extends State<PriceListScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final companyId = context.read<SettingsProvider>().companyId;
      if (companyId.isNotEmpty) {
        context.read<PriceListProvider>().initialize(companyId: companyId);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.viewPriceLists,
      featureName: 'Price lists',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final provider = context.watch<PriceListProvider>();
    final canManage = context.select<AuthProvider, bool>(
      (a) =>
          a.currentUser?.hasPermission(AppPermissions.managePriceLists) ??
          false,
    );

    return AppScreenScaffold(
      icon: Icons.sell_rounded,
      title: 'Price lists',
      subtitle: '${provider.active.length} active',
      isLoading: provider.isLoading && provider.lists.isEmpty,
      floatingActionButton: canManage && provider.lists.isNotEmpty
          ? FloatingActionButton.extended(
              onPressed: () => context.pushAppRoute(AppRoutes.priceListEditor),
              icon: const Icon(Icons.add_rounded),
              label: const Text('New list'),
            )
          : null,
      isEmpty: provider.lists.isEmpty && !provider.isLoading,
      emptyState: EmptyStateWidget(
        icon: Icons.sell_rounded,
        title: 'No price lists yet',
        subtitle:
            'Now everyone pays the same price. A price list gives some '
            'customers their own prices.',
        buttonText: canManage ? 'New price list' : null,
        onButtonPressed: canManage
            ? () => context.pushAppRoute(AppRoutes.priceListEditor)
            : null,
      ),
      body: Desk.of(context)
          ? _table(provider, canManage)
          : ResponsiveCenter(
              maxWidth: Responsive.formMaxWidth(context),
              child: Column(
                children: [
                  if (provider.errorMessage != null)
                    ProviderErrorBanner(
                      message: provider.errorMessage!,
                      onDismiss: provider.clearError,
                    ),
                  Expanded(
                    child: ListView.builder(
                      padding: EdgeInsets.fromLTRB(
                        Responsive.horizontalPadding(context),
                        8,
                        Responsive.horizontalPadding(context),
                        96,
                      ),
                      itemCount: provider.lists.length,
                      itemBuilder: (context, i) {
                        final list = provider.lists[i];
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: AnimatedListItem(
                            index: i,
                            child: _PriceListCard(
                              list: list,
                              onTap: canManage
                                  ? () => context.pushAppRoute(
                                      AppRoutes.priceListEditor,
                                      extra: list,
                                    )
                                  : null,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _table(PriceListProvider provider, bool canManage) {
    // It has lines of goods to type, so it opens on the whole page.
    void open(PriceListModel list) =>
        context.pushAppRoute(AppRoutes.priceListEditor, extra: list);
    final names = {
      for (final c in context.watch<CustomerProvider>().customers) c.id: c.name,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (provider.errorMessage case final error?)
          ProviderErrorBanner(message: error, onDismiss: provider.clearError),
        Expanded(
          child: Records<PriceListModel>(
            records: provider.lists,
            idOf: (list) => list.id,
            onOpen: canManage ? open : null,
            card: (context, list) => _PriceListCard(
              list: list,
              onTap: canManage ? () => open(list) : null,
            ),
            columns: [
              RecordColumn(
                'List',
                flex: 4,
                by: (list) => list.name.toLowerCase(),
                cell: (context, list) => NameCell(
                  list.name,
                  picture: ToyBlock(
                    icon: Icons.sell_rounded,
                    color: _PriceListCard.colorOf(context, list),
                    size: 40,
                  ),
                  line: list.description.replaceAll('\n', ' '),
                ),
              ),
              RecordColumn(
                'Who is on it',
                flex: 4,
                from: 1040,
                cell: (_, list) => TextCell(
                  [for (final id in list.customerIds) ?names[id]].join(', '),
                ),
              ),
              RecordColumn(
                'Customers',
                width: 80,
                end: true,
                by: (list) => list.customerIds.length,
                cell: (_, list) =>
                    FigureCell('${list.customerIds.length}', strong: false),
              ),
              RecordColumn(
                'Own prices',
                width: 80,
                end: true,
                from: 720,
                by: (list) => list.entries.length,
                cell: (_, list) => FigureCell(
                  list.entries.isEmpty ? null : '${list.entries.length}',
                  strong: false,
                ),
              ),
              RecordColumn(
                'All others',
                width: 88,
                end: true,
                by: (list) => list.defaultDiscountPercent,
                cell: (_, list) => FigureCell(_PriceListCard.offOf(list)),
              ),
              RecordColumn(
                'Valid until',
                width: 104,
                from: 860,
                by: (list) => list.validUntil,
                cell: (_, list) => TextCell(
                  list.validUntil == null
                      ? 'No end'
                      : AppDates.day.format(list.validUntil!),
                ),
              ),
              RecordColumn(
                'State',
                width: 84,
                by: (list) => list.isApplicable ? 0 : 1,
                cell: (context, list) => _PriceListCard.badge(context, list),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PriceListCard extends StatelessWidget {
  const _PriceListCard({required this.list, this.onTap});

  final PriceListModel list;
  final VoidCallback? onTap;

  static String _count(int count, String one, String many) =>
      '$count ${count == 1 ? one : many}';

  static Color colorOf(BuildContext context, PriceListModel list) =>
      list.isApplicable
      ? AppTheme.success(context)
      : AppTheme.textMute(context);

  static Widget badge(BuildContext context, PriceListModel list) => StatusBadge(
    list.isExpired ? 'Expired' : (list.isActive ? 'Active' : 'Off'),
    color: colorOf(context, list),
  );

  /// "5% off" on everything without a price of its own.
  static String? offOf(PriceListModel list) {
    final off = list.defaultDiscountPercent;
    return off > 0
        ? '${off == off.roundToDouble() ? off.round() : off}% off'
        : null;
  }

  @override
  Widget build(BuildContext context) {
    final color = colorOf(context, list);
    final off = list.defaultDiscountPercent;

    return RecordCard(
      onTap: onTap,
      leading: ToyBlock(icon: Icons.sell_rounded, color: color, size: 40),
      title: list.name,
      subtitle: list.description,
      amount: off > 0
          ? '${off == off.roundToDouble() ? off.round() : off}%'
          : null,
      note: off > 0 ? 'off' : null,
      badges: [
        badge(context, list),
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text(
            [
              _count(list.customerIds.length, 'customer', 'customers'),
              if (list.entries.isNotEmpty)
                _count(list.entries.length, 'own price', 'own prices'),
            ].join(', '),
            style: TextStyle(fontSize: 13, color: AppTheme.textSec(context)),
          ),
        ),
      ],
    );
  }
}
