import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/app_navigation.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/quotation_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/quotation_provider.dart';
import '../../providers/settings_provider.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/desk.dart';
import '../../utils/responsive.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/desk/record_pane.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/metric_card.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/provider_error_banner.dart';
import '../../widgets/record_card.dart';
import '../../widgets/records.dart';
import '../orders/widgets/order_kit.dart';

/// The sales pipeline: everything offered, and what came of it.
class QuotationListScreen extends StatefulWidget {
  const QuotationListScreen({super.key});

  @override
  State<QuotationListScreen> createState() => _QuotationListScreenState();
}

class _QuotationListScreenState extends State<QuotationListScreen> {
  QuotationStatus? _filter;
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
        context.read<QuotationProvider>().initialize(companyId: companyId);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.viewQuotations,
      featureName: 'Quotations',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final provider = context.watch<QuotationProvider>();
    final symbol = Money.symbolOf(context);
    final canManage = context.select<AuthProvider, bool>(
      (a) =>
          a.currentUser?.hasPermission(AppPermissions.manageQuotations) ??
          false,
    );

    final desk = Desk.of(context);
    // Only a computer has the search, so only there it may leave something out.
    final typed = desk ? _search.text : '';
    final quotations = [
      for (final q in provider.quotations)
        if (_filter == null || q.effectiveStatus == _filter)
          if (orderFound(typed, [
            QuotationCard.nameOf(q),
            q.quoteNumber,
            q.customerPhone,
            for (final line in q.lines) line.productName,
          ]))
            q,
    ];
    final side = Responsive.horizontalPadding(context);
    final soon = provider.expiringSoon.length;
    final late = provider.lapsed.length;
    final ending = [
      if (soon > 0)
        '${howMany(soon, 'quote')} '
            '${soon == 1 ? 'ends' : 'end'} within a week.',
      if (late > 0) '${howMany(late, 'quote')} ended without an answer.',
    ].join(' ');

    return AppScreenScaffold(
      icon: Icons.request_quote_rounded,
      title: 'Quotations',
      subtitle: '${provider.open.length} waiting for an answer',
      isLoading: provider.isLoading && provider.quotations.isEmpty,
      floatingActionButton: canManage && provider.quotations.isNotEmpty
          ? FloatingActionButton.extended(
              onPressed: () => context.pushAppRoute(AppRoutes.quotationEditor),
              icon: const Icon(Icons.add_rounded),
              label: const Text('New quote'),
            )
          : null,
      isEmpty: provider.quotations.isEmpty && !provider.isLoading,
      emptyState: EmptyStateWidget(
        icon: Icons.request_quote_rounded,
        title: 'No quotations yet',
        subtitle:
            'A quotation is your price offer to a customer. When they say yes, '
            'turn it into an order.',
        buttonText: canManage ? 'Make a quote' : null,
        onButtonPressed: canManage
            ? () => context.pushAppRoute(AppRoutes.quotationEditor)
            : null,
      ),
      body: Column(
        children: [
          if (provider.errorMessage != null)
            ProviderErrorBanner(
              message: provider.errorMessage!,
              onDismiss: provider.clearError,
            ),
          if (!desk)
            Padding(
              padding: EdgeInsets.fromLTRB(side, 8, side, 4),
              child: Row(
                children: [
                  Expanded(
                    child: MetricCard(
                      label: 'Open quotes',
                      value: Money.compactWithSymbol(
                        symbol,
                        provider.pipelineValue,
                      ),
                      icon: Icons.request_quote_rounded,
                      color: AppTheme.indigoColor,
                      dense: true,
                      index: 0,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: MetricCard(
                      label: 'Said yes',
                      value: '${(provider.winRate * 100).round()}%',
                      icon: Icons.thumb_up_rounded,
                      color: AppTheme.successColor,
                      dense: true,
                      index: 1,
                    ),
                  ),
                ],
              ),
            ),
          if (!desk && ending.isNotEmpty)
            Padding(
              padding: EdgeInsets.fromLTRB(side, 6, side, 2),
              child: GlassPanel(
                useContentVariant: true,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.schedule_rounded,
                      size: 20,
                      color: AppTheme.warning(context),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        ending,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.4,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.textPri(context),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          OrderListTools(
            search: OrderSearch(
              controller: _search,
              hint: 'Search name, number or product',
              onChanged: (_) => setState(() {}),
            ),
            chips: [
              FilterChip(
                label: const Text('All'),
                selected: _filter == null,
                onSelected: (_) => setState(() => _filter = null),
              ),
              for (final status in QuotationStatus.values)
                FilterChip(
                  label: Text(QuotationModel.statusLabelOf(status)),
                  selected: _filter == status,
                  onSelected: (_) => setState(
                    () => _filter = _filter == status ? null : status,
                  ),
                ),
            ],
          ),
          Expanded(
            child: OrderRecords<QuotationModel>(
              records: quotations,
              columns: _columns(symbol),
              idOf: (q) => q.id,
              onOpen: _open,
              card: (_, q) => QuotationCard(
                quotation: q,
                symbol: symbol,
                onTap: () => _open(q),
              ),
              figures: OrderFigures([
                (
                  'Open quotes',
                  Money.withSymbol(symbol, provider.pipelineValue),
                  null,
                ),
                (
                  'Said yes',
                  '${(provider.winRate * 100).round()}%',
                  AppTheme.success(context),
                ),
              ], note: ending),
              nothing: typed.isEmpty
                  ? const EmptyStateWidget(
                      icon: Icons.request_quote_rounded,
                      title: 'Nothing here',
                      subtitle: 'No quote is in this state now. Tap All.',
                    )
                  : const EmptyStateWidget(
                      icon: Icons.search_off_rounded,
                      title: 'Nothing found',
                      subtitle: 'Try other words, or tap All.',
                    ),
            ),
          ),
        ],
      ),
    );
  }

  void _open(QuotationModel quotation) => openRecord(
    context,
    AppRoutes.quotationDetail,
    arguments: quotation.id,
    id: quotation.id,
  );

  List<RecordColumn<QuotationModel>> _columns(String symbol) => [
    RecordColumn(
      'Customer',
      flex: 3,
      by: (q) => QuotationCard.nameOf(q).toLowerCase(),
      cell: (context, q) => NameCell(
        QuotationCard.nameOf(q),
        picture: LetterBlock(QuotationCard.nameOf(q), size: 36),
        line: Records.roomFor(context, 740) ? null : q.quoteNumber,
      ),
    ),
    RecordColumn(
      'Number',
      width: 104,
      from: 740,
      by: (q) => q.quoteNumber,
      cell: (_, q) => TextCell(q.quoteNumber),
    ),
    RecordColumn(
      'Phone',
      width: 110,
      from: 1250,
      cell: (_, q) => TextCell(q.customerPhone),
    ),
    RecordColumn(
      'Made on',
      width: 100,
      from: 900,
      by: (q) => q.createdAt,
      cell: (_, q) => TextCell(AppDates.day.format(q.createdAt)),
    ),
    RecordColumn(
      'Valid until',
      width: 104,
      from: 600,
      by: (q) => q.validUntil,
      // While the customer may still answer, how long that is.
      cell: (context, q) => QuotationCard.isPressing(q)
          ? TextCell(
              QuotationCard.timeLeftOf(q)!,
              color: AppTheme.warning(context),
              strong: true,
            )
          : TextCell(
              q.validUntil == null ? '' : AppDates.day.format(q.validUntil!),
            ),
    ),
    RecordColumn(
      'Made by',
      width: 130,
      from: 1400,
      by: (q) => q.createdByName.toLowerCase(),
      cell: (_, q) => TextCell(q.createdByName),
    ),
    RecordColumn(
      'State',
      width: 100,
      by: (q) => q.effectiveStatus.index,
      cell: (context, q) => StatusBadge(
        q.statusLabel,
        color: QuotationCard.statusColor(context, q.effectiveStatus),
      ),
    ),
    RecordColumn(
      'Items',
      width: 56,
      end: true,
      from: 1040,
      by: (q) => q.lines.length,
      cell: (_, q) => FigureCell('${q.lines.length}', strong: false),
    ),
    RecordColumn(
      'Amount',
      width: 112,
      end: true,
      by: (q) => q.grandTotal,
      cell: (_, q) => FigureCell(Money.withSymbol(symbol, q.grandTotal)),
    ),
  ];
}

/// One quotation, summarised.
class QuotationCard extends StatelessWidget {
  const QuotationCard({
    super.key,
    required this.quotation,
    required this.symbol,
    this.onTap,
  });

  final QuotationModel quotation;
  final String symbol;
  final VoidCallback? onTap;

  static Color statusColor(BuildContext context, QuotationStatus status) =>
      switch (status) {
        QuotationStatus.draft => AppTheme.textTer(context),
        QuotationStatus.sent => AppTheme.info(context),
        QuotationStatus.accepted => AppTheme.success(context),
        QuotationStatus.declined => AppTheme.danger(context),
        QuotationStatus.expired => AppTheme.warning(context),
        QuotationStatus.converted => AppTheme.violet(context),
      };

  static String nameOf(QuotationModel quotation) =>
      quotation.customerName.isEmpty ? 'No customer' : quotation.customerName;

  /// How long the offer still stands. Only while the customer may answer it.
  static String? timeLeftOf(QuotationModel quotation) {
    final until = quotation.validUntil;
    if (until == null || quotation.status != QuotationStatus.sent) return null;
    if (quotation.hasLapsed) return 'Ended ${shortDate(until)}';
    final days = quotation.daysToExpiry ?? 0;
    return switch (days) {
      0 => 'Last day',
      <= 7 => '${howMany(days, 'day')} left',
      _ => 'Until ${shortDate(until)}',
    };
  }

  /// Whether it ends within a week, or ended without an answer.
  static bool isPressing(QuotationModel quotation) =>
      quotation.status == QuotationStatus.sent &&
      quotation.validUntil != null &&
      (quotation.hasLapsed || (quotation.daysToExpiry ?? 0) <= 7);

  @override
  Widget build(BuildContext context) => RecordCard(
    leading: LetterBlock(nameOf(quotation)),
    title: nameOf(quotation),
    subtitle: [
      if (quotation.quoteNumber.isNotEmpty) quotation.quoteNumber,
      shortDate(quotation.createdAt),
      howMany(quotation.lines.length, 'item'),
    ].join(', '),
    badges: [
      StatusBadge(
        quotation.statusLabel,
        color: statusColor(context, quotation.effectiveStatus),
      ),
    ],
    amount: Money.short(symbol, quotation.grandTotal),
    note: timeLeftOf(quotation),
    noteColor: quotation.hasLapsed ? AppTheme.warning(context) : null,
    onTap: onTap,
  );
}
