import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/app_navigation.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/landed_cost_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/landed_cost_provider.dart';
import '../../providers/settings_provider.dart';
import '../../utils/currency.dart';
import '../../utils/responsive.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/metric_card.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/provider_error_banner.dart';
import '../../widgets/record_card.dart';
import '../../widgets/record_list.dart';
import '../orders/widgets/order_kit.dart';

/// Freight, duty and handling sheets, and the cost prices they set.
class LandedCostListScreen extends StatefulWidget {
  const LandedCostListScreen({super.key});

  @override
  State<LandedCostListScreen> createState() => _LandedCostListScreenState();
}

class _LandedCostListScreenState extends State<LandedCostListScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final companyId = context.read<SettingsProvider>().companyId;
      if (companyId.isNotEmpty) {
        context.read<LandedCostProvider>().initialize(companyId: companyId);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.viewLandedCosts,
      featureName: 'Landed Costs',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final provider = context.watch<LandedCostProvider>();
    final canManage = context.select<AuthProvider, bool>(
      (a) =>
          a.currentUser?.hasPermission(AppPermissions.manageLandedCosts) ??
          false,
    );
    final symbol = Money.symbolOf(context);
    final side = Responsive.horizontalPadding(context);

    return AppScreenScaffold(
      icon: Icons.local_shipping_rounded,
      title: 'Landed Costs',
      subtitle: 'Transport and duty on your goods',
      isLoading: provider.isLoading && provider.sheets.isEmpty,
      floatingActionButton: canManage && provider.sheets.isNotEmpty
          ? FloatingActionButton.extended(
              onPressed: () => context.pushAppRoute(AppRoutes.landedCostEditor),
              icon: const Icon(Icons.add_rounded),
              label: const Text('New sheet'),
            )
          : null,
      isEmpty: provider.sheets.isEmpty && !provider.isLoading,
      emptyState: EmptyStateWidget(
        icon: Icons.local_shipping_rounded,
        title: 'No landed cost sheets yet',
        subtitle:
            'Your cost price has only the supplier price now. Here you can add '
            'transport and duty, so your profit is right.',
        buttonText: canManage ? 'Create a sheet' : null,
        onButtonPressed: canManage
            ? () => context.pushAppRoute(AppRoutes.landedCostEditor)
            : null,
      ),
      body: Column(
        children: [
          if (provider.errorMessage != null)
            ProviderErrorBanner(
              message: provider.errorMessage!,
              onDismiss: provider.clearError,
            ),
          Padding(
            padding: EdgeInsets.fromLTRB(side, 8, side, 8),
            child: Row(
              children: [
                Expanded(
                  child: MetricCard(
                    label: 'Charges added',
                    value: Money.short(symbol, provider.appliedCharges),
                    icon: Icons.calculate_rounded,
                    color: AppTheme.warningColor,
                    dense: true,
                    index: 0,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: MetricCard(
                    label: 'Still a draft',
                    value: '${provider.drafts.length}',
                    icon: Icons.edit_note_rounded,
                    dense: true,
                    index: 1,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: RecordList(
              count: provider.sheets.length,
              top: 4,
              card: (_, i) => LandedCostCard(
                sheet: provider.sheets[i],
                symbol: symbol,
                onTap: () => context.pushAppRoute(
                  AppRoutes.landedCostEditor,
                  extra: provider.sheets[i],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One landed cost sheet, summarised.
class LandedCostCard extends StatelessWidget {
  const LandedCostCard({
    super.key,
    required this.sheet,
    required this.symbol,
    this.onTap,
  });

  final LandedCostModel sheet;
  final String symbol;
  final VoidCallback? onTap;

  static Color statusColor(BuildContext context, LandedCostStatus status) =>
      switch (status) {
        LandedCostStatus.draft => AppTheme.textTer(context),
        LandedCostStatus.applied => AppTheme.success(context),
        LandedCostStatus.reversed => AppTheme.danger(context),
      };

  static String titleOf(LandedCostModel sheet) => sheet.vendorName.isNotEmpty
      ? sheet.vendorName
      : 'Goods of ${shortDate(sheet.shipmentDate)}';

  static Widget pictureOf(LandedCostModel sheet, {double size = 44}) =>
      sheet.vendorName.isEmpty
      ? ToyBlock(
          icon: Icons.local_shipping_rounded,
          color: AppTheme.warningColor,
          size: size,
        )
      : LetterBlock(sheet.vendorName, size: size);

  @override
  Widget build(BuildContext context) => RecordCard(
    leading: pictureOf(sheet),
    title: titleOf(sheet),
    subtitle: [
      if (sheet.referenceNumber.isNotEmpty)
        sheet.referenceNumber
      else if (sheet.purchaseOrderId.isNotEmpty)
        orderNumber('PO', sheet.purchaseOrderId),
      shortDate(sheet.shipmentDate),
      '${howMany(sheet.lines.length, 'item')} for '
          '${Money.short(symbol, sheet.baseValue)}',
    ].join(', '),
    badges: [
      StatusBadge(sheet.statusLabel, color: statusColor(context, sheet.status)),
    ],
    amount: '+${Money.short(symbol, sheet.totalCharges)}',
    note: '${sheet.upliftPercent.toStringAsFixed(1)}% more',
    noteColor: sheet.upliftPercent > 15 ? AppTheme.danger(context) : null,
    onTap: onTap,
  );
}
