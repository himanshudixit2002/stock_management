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
import '../../utils/responsive.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/metric_card.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/provider_error_banner.dart';
import '../../widgets/record_card.dart';
import '../../widgets/record_list.dart';
import '../orders/widgets/order_kit.dart';

/// The sales pipeline: everything offered, and what came of it.
class QuotationListScreen extends StatefulWidget {
  const QuotationListScreen({super.key});

  @override
  State<QuotationListScreen> createState() => _QuotationListScreenState();
}

class _QuotationListScreenState extends State<QuotationListScreen> {
  QuotationStatus? _filter;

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

    final quotations = _filter == null
        ? provider.quotations
        : provider.quotations
              .where((q) => q.effectiveStatus == _filter)
              .toList();
    final side = Responsive.horizontalPadding(context);
    final soon = provider.expiringSoon.length;
    final late = provider.lapsed.length;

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
          if (soon + late > 0)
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
                        [
                          if (soon > 0)
                            '${howMany(soon, 'quote')} '
                                '${soon == 1 ? 'ends' : 'end'} within a week.',
                          if (late > 0)
                            '${howMany(late, 'quote')} ended without an answer.',
                        ].join(' '),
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
          OrderChips(
            children: [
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
            child: quotations.isEmpty
                ? const EmptyStateWidget(
                    icon: Icons.request_quote_rounded,
                    title: 'Nothing here',
                    subtitle: 'No quote is in this state now. Tap All.',
                  )
                : RecordList(
                    count: quotations.length,
                    top: 4,
                    card: (_, i) => QuotationCard(
                      quotation: quotations[i],
                      symbol: symbol,
                      onTap: () => context.pushAppRoute(
                        AppRoutes.quotationDetail,
                        extra: quotations[i].id,
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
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
  String? get _timeLeft {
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
    note: _timeLeft,
    noteColor: quotation.hasLapsed ? AppTheme.warning(context) : null,
    onTap: onTap,
  );
}
