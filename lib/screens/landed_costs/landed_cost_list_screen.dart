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
import '../../utils/date_formats.dart';
import '../../utils/desk.dart';
import '../../utils/goods_count.dart';
import '../../utils/responsive.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/desk/record_pane.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/metric_card.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/provider_error_banner.dart';
import '../../widgets/record_card.dart';
import '../../widgets/records.dart';
import '../orders/widgets/order_kit.dart';

/// Freight, duty and handling sheets, and the cost prices they set.
class LandedCostListScreen extends StatefulWidget {
  const LandedCostListScreen({super.key});

  @override
  State<LandedCostListScreen> createState() => _LandedCostListScreenState();
}

class _LandedCostListScreenState extends State<LandedCostListScreen> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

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
      featureName: 'Freight and duty',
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
    final desk = Desk.of(context);
    // Only a computer has the search, so only there it may leave something out.
    final typed = desk ? _search.text : '';
    final sheets = [
      for (final s in provider.sheets)
        if (orderFound(typed, [
          LandedCostCard.titleOf(s),
          s.referenceNumber,
          LandedCostCard.numberOf(s),
          for (final line in s.lines) line.productName,
        ]))
          s,
    ];

    return AppScreenScaffold(
      icon: Icons.local_shipping_rounded,
      title: 'Freight and duty',
      subtitle: 'Transport and duty on your goods',
      isLoading: provider.isLoading && provider.sheets.isEmpty,
      floatingActionButton: canManage && provider.sheets.isNotEmpty
          ? FloatingActionButton.extended(
              onPressed: () => context.pushAppRoute(AppRoutes.landedCostEditor),
              icon: const Icon(Icons.add_rounded),
              label: const Text('New freight bill'),
            )
          : null,
      isEmpty: provider.sheets.isEmpty && !provider.isLoading,
      emptyState: EmptyStateWidget(
        icon: Icons.local_shipping_rounded,
        title: 'No freight bills yet',
        subtitle:
            'Your cost price has only the supplier price now. Here you can add '
            'transport and duty, so your profit is right.',
        buttonText: canManage ? 'New freight bill' : null,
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
          if (desk)
            OrderListTools(
              search: OrderSearch(
                controller: _search,
                hint: 'Search supplier, number or product',
                onChanged: (_) => setState(() {}),
              ),
            )
          else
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
            child: OrderRecords<LandedCostModel>(
              opensFirst: false,
              records: sheets,
              columns: _columns(symbol),
              idOf: (s) => s.id,
              onOpen: _open,
              card: (_, s) => LandedCostCard(
                sheet: s,
                symbol: symbol,
                onTap: () => _open(s),
              ),
              figures: OrderFigures([
                (
                  'Charges added',
                  Money.withSymbol(symbol, provider.appliedCharges),
                  null,
                ),
                ('Still a draft', '${provider.drafts.length}', null),
              ]),
              nothing: const EmptyStateWidget(
                icon: Icons.search_off_rounded,
                title: 'Nothing found',
                subtitle: 'Try other words.',
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// A draft is a form with goods to type, and gets the whole page. One that was
  /// applied is only read.
  void _open(LandedCostModel sheet) => sheet.canEdit
      ? context.pushAppRoute(AppRoutes.landedCostEditor, extra: sheet)
      : openRecord(
          context,
          AppRoutes.landedCostEditor,
          arguments: sheet,
          id: sheet.id,
        );

  List<RecordColumn<LandedCostModel>> _columns(String symbol) => [
    RecordColumn(
      'Supplier',
      flex: 3,
      by: (s) => LandedCostCard.titleOf(s).toLowerCase(),
      cell: (context, s) => NameCell(
        LandedCostCard.titleOf(s),
        picture: LandedCostCard.pictureOf(s, size: 36),
        line: Records.roomFor(context, 740) ? null : LandedCostCard.numberOf(s),
      ),
    ),
    RecordColumn(
      'Number',
      width: 116,
      from: 740,
      by: (s) => LandedCostCard.numberOf(s),
      cell: (_, s) => TextCell(LandedCostCard.numberOf(s)),
    ),
    RecordColumn(
      'Came on',
      width: 100,
      from: 600,
      by: (s) => s.shipmentDate,
      cell: (_, s) => TextCell(AppDates.day.format(s.shipmentDate)),
    ),
    RecordColumn(
      'Applied by',
      width: 130,
      from: 1400,
      by: (s) => s.appliedByName.isEmpty ? null : s.appliedByName.toLowerCase(),
      cell: (_, s) => TextCell(s.appliedByName),
    ),
    RecordColumn(
      'State',
      width: 100,
      by: (s) => s.status.index,
      cell: (context, s) => StatusBadge(
        s.statusLabel,
        color: LandedCostCard.statusColor(context, s.status),
      ),
    ),
    RecordColumn(
      'Items',
      width: 56,
      end: true,
      from: 1040,
      by: (s) => s.lines.length,
      cell: (_, s) => FigureCell('${s.lines.length}', strong: false),
    ),
    RecordColumn(
      'Goods',
      width: 112,
      end: true,
      from: 860,
      by: (s) => s.baseValue,
      cell: (_, s) =>
          FigureCell(Money.withSymbol(symbol, s.baseValue), strong: false),
    ),
    RecordColumn(
      'Charges',
      width: 104,
      end: true,
      by: (s) => s.totalCharges,
      cell: (_, s) =>
          FigureCell('+${Money.withSymbol(symbol, s.totalCharges)}'),
    ),
    RecordColumn(
      'More',
      width: 64,
      end: true,
      from: 620,
      by: (s) => s.upliftPercent,
      cell: (context, s) => FigureCell(
        '${s.upliftPercent.toStringAsFixed(1)}%',
        strong: false,
        color: s.upliftPercent > 15 ? AppTheme.danger(context) : null,
      ),
    ),
  ];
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

  /// Its own number, or that of the order the goods came with.
  static String numberOf(LandedCostModel sheet) =>
      sheet.referenceNumber.isNotEmpty
      ? sheet.referenceNumber
      : sheet.purchaseOrderId.isNotEmpty
      ? orderNumber('PO', sheet.purchaseOrderId)
      : '';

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
      if (numberOf(sheet).isNotEmpty) numberOf(sheet),
      shortDate(sheet.shipmentDate),
      '${thingsOf(sheet.lines.length)} for '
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
