import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/app_navigation.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/requisition_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/requisition_provider.dart';
import '../../providers/settings_provider.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/desk.dart';
import '../../utils/goods_count.dart';
import '../../utils/product_look.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/desk/record_pane.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/provider_error_banner.dart';
import '../../widgets/record_card.dart';
import '../../widgets/records.dart';
import '../orders/widgets/order_kit.dart';

/// Requests to buy, and the approval queue over them.
class RequisitionListScreen extends StatefulWidget {
  const RequisitionListScreen({super.key});

  @override
  State<RequisitionListScreen> createState() => _RequisitionListScreenState();
}

class _RequisitionListScreenState extends State<RequisitionListScreen> {
  /// True while the approval queue is showing rather than the whole list. The
  /// queue is the default view for anyone who can approve, because that is the
  /// job this screen exists to unblock.
  bool _queueOnly = false;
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
        context.read<RequisitionProvider>().initialize(companyId: companyId);
      }
      final canApprove =
          context.read<AuthProvider>().currentUser?.hasPermission(
            AppPermissions.approveRequisitions,
          ) ??
          false;
      if (canApprove) setState(() => _queueOnly = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.viewRequisitions,
      featureName: 'Stock requests',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final provider = context.watch<RequisitionProvider>();
    final canCreate = context.select<AuthProvider, bool>(
      (a) =>
          a.currentUser?.hasPermission(AppPermissions.createRequisitions) ??
          false,
    );
    final pending = provider.pendingApproval;
    // Only a computer has the search, so only there it may leave something out.
    final typed = Desk.of(context) ? _search.text : '';
    final rows = [
      for (final r in _queueOnly ? pending : provider.requisitions)
        if (orderFound(typed, [
          RequisitionCard.titleOf(r),
          r.referenceNumber,
          r.requestedByName,
          r.vendorName,
          r.department,
          for (final line in r.lines) line.productName,
        ]))
          r,
    ];
    final symbol = Money.symbolOf(context);

    return AppScreenScaffold(
      icon: Icons.assignment_rounded,
      title: 'Stock requests',
      subtitle: pending.isEmpty
          ? 'Nothing to approve'
          : '${pending.length} to approve${provider.staleCount > 0 ? ', ${provider.staleCount} late' : ''}',
      isLoading: provider.isLoading && provider.requisitions.isEmpty,
      floatingActionButton: canCreate && provider.requisitions.isNotEmpty
          ? FloatingActionButton.extended(
              onPressed: () =>
                  context.pushAppRoute(AppRoutes.createRequisition),
              icon: const Icon(Icons.add_rounded),
              label: const Text('New request'),
            )
          : null,
      isEmpty: provider.requisitions.isEmpty && !provider.isLoading,
      emptyState: EmptyStateWidget(
        icon: Icons.assignment_rounded,
        title: 'No stock requests yet',
        subtitle:
            'Ask for stock here. When someone approves it, it goes on the '
            'list to buy.',
        buttonText: canCreate ? 'Make a request' : null,
        onButtonPressed: canCreate
            ? () => context.pushAppRoute(AppRoutes.createRequisition)
            : null,
      ),
      body: Column(
        children: [
          if (provider.errorMessage != null)
            ProviderErrorBanner(
              message: provider.errorMessage!,
              onDismiss: provider.clearError,
            ),
          OrderListTools(
            search: OrderSearch(
              controller: _search,
              hint: 'Search request, product or person',
              onChanged: (_) => setState(() {}),
            ),
            chips: [
              ChoiceChip(
                label: Text('To approve (${pending.length})'),
                selected: _queueOnly,
                onSelected: (_) => setState(() => _queueOnly = true),
              ),
              ChoiceChip(
                label: Text('All (${provider.requisitions.length})'),
                selected: !_queueOnly,
                onSelected: (_) => setState(() => _queueOnly = false),
              ),
            ],
          ),
          Expanded(
            child: OrderRecords<RequisitionModel>(
              records: rows,
              columns: _columns(
                symbol,
                seesCosts:
                    context.watch<AuthProvider>().currentUser?.seesCosts ??
                    false,
              ),
              idOf: (r) => r.id,
              onOpen: _open,
              card: (_, r) => RequisitionCard(
                requisition: r,
                symbol: symbol,
                onTap: () => _open(r),
              ),
              nothing: typed.isEmpty
                  ? const EmptyStateWidget(
                      icon: Icons.assignment_turned_in_rounded,
                      title: 'Nothing to approve',
                      subtitle: 'No request is waiting for an answer.',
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

  void _open(RequisitionModel requisition) => openRecord(
    context,
    AppRoutes.requisitionDetail,
    arguments: requisition,
    id: requisition.id,
  );

  List<RecordColumn<RequisitionModel>> _columns(
    String symbol, {
    required bool seesCosts,
  }) => [
    RecordColumn(
      'Request',
      flex: 3,
      by: (r) => RequisitionCard.titleOf(r).toLowerCase(),
      cell: (context, r) => NameCell(
        RequisitionCard.titleOf(r),
        picture: RequisitionCard.pictureOf(r, size: 36),
        line: [
          if (r.referenceNumber.isNotEmpty) r.referenceNumber,
          if (!Records.roomFor(context, 860) && r.requestedByName.isNotEmpty)
            'asked by ${r.requestedByName}',
        ].join(', '),
      ),
    ),
    RecordColumn(
      'Asked by',
      width: 130,
      from: 860,
      by: (r) => r.requestedByName.toLowerCase(),
      cell: (_, r) => TextCell(r.requestedByName),
    ),
    RecordColumn(
      'Supplier',
      from: 1300,
      by: (r) => r.vendorName.isEmpty ? null : r.vendorName.toLowerCase(),
      cell: (_, r) => TextCell(r.vendorName),
    ),
    RecordColumn(
      'Urgent',
      width: 100,
      from: 980,
      by: (r) => -r.urgency.index,
      cell: (context, r) => TextCell(
        r.urgencyLabel,
        color: r.urgency.index > RequisitionUrgency.normal.index
            ? RequisitionCard.urgencyColor(context, r.urgency)
            : null,
        strong: r.urgency.index > RequisitionUrgency.normal.index,
      ),
    ),
    RecordColumn(
      'Needed by',
      width: 100,
      from: 600,
      by: (r) => r.neededBy,
      cell: (context, r) => TextCell(
        r.neededBy == null ? '' : AppDates.day.format(r.neededBy!),
        color:
            r.status == RequisitionStatus.submitted &&
                r.neededBy != null &&
                AppDates.daysUntil(r.neededBy!) < 0
            ? AppTheme.danger(context)
            : null,
      ),
    ),
    RecordColumn(
      'State',
      width: 142,
      by: (r) => r.status.index,
      // Late is one that waits too long for its answer.
      cell: (context, r) {
        final badges = RequisitionCard.badgesOf(context, r);
        return r.isStale() ? badges.last : badges.first;
      },
    ),
    RecordColumn(
      'Units',
      width: 64,
      end: true,
      from: 1100,
      by: (r) => r.totalQuantity,
      cell: (_, r) => FigureCell('${r.totalQuantity}', strong: false),
    ),
    if (seesCosts)
      RecordColumn(
        'About',
        width: 104,
        end: true,
        by: (r) => r.estimatedTotal > 0 ? r.estimatedTotal : null,
        cell: (_, r) => FigureCell(
          r.estimatedTotal > 0
              ? Money.withSymbol(symbol, r.estimatedTotal)
              : null,
        ),
      ),
  ];
}

/// One requisition, summarised.
class RequisitionCard extends StatelessWidget {
  const RequisitionCard({
    super.key,
    required this.requisition,
    required this.symbol,
    this.onTap,
  });

  final RequisitionModel requisition;
  final String symbol;
  final VoidCallback? onTap;

  static Color statusColor(BuildContext context, RequisitionStatus status) =>
      switch (status) {
        RequisitionStatus.draft => AppTheme.textTer(context),
        RequisitionStatus.submitted => AppTheme.warning(context),
        RequisitionStatus.approved => AppTheme.success(context),
        RequisitionStatus.rejected => AppTheme.danger(context),
        RequisitionStatus.converted => AppTheme.indigo(context),
        RequisitionStatus.cancelled => AppTheme.textTer(context),
      };

  static Color urgencyColor(BuildContext context, RequisitionUrgency urgency) =>
      switch (urgency) {
        RequisitionUrgency.low => AppTheme.textTer(context),
        RequisitionUrgency.normal => AppTheme.info(context),
        RequisitionUrgency.high => AppTheme.warning(context),
        RequisitionUrgency.critical => AppTheme.danger(context),
      };

  static String titleOf(RequisitionModel requisition) =>
      requisition.title.isEmpty ? 'Untitled request' : requisition.title;

  /// The first thing asked for.
  static Widget pictureOf(RequisitionModel requisition, {double size = 44}) =>
      requisition.lines.isEmpty
      ? ToyBlock(
          icon: Icons.assignment_rounded,
          color: AppTheme.indigoColor,
          size: size,
        )
      : ProductAvatar(
          look: ProductLook.named(requisition.lines.first.productName),
          size: size,
        );

  static List<Widget> badgesOf(
    BuildContext context,
    RequisitionModel requisition,
  ) => [
    StatusBadge(
      requisition.statusLabel,
      color: statusColor(context, requisition.status),
    ),
    if (requisition.urgency != RequisitionUrgency.normal)
      StatusBadge(
        requisition.urgencyLabel,
        color: urgencyColor(context, requisition.urgency),
      ),
    if (requisition.isStale())
      StatusBadge('Late', color: AppTheme.danger(context)),
  ];

  @override
  Widget build(BuildContext context) => RecordCard(
    leading: pictureOf(requisition),
    title: titleOf(requisition),
    subtitle: [
      if (requisition.referenceNumber.isNotEmpty) requisition.referenceNumber,
      thingsOf(requisition.lines.length),
      if (requisition.requestedByName.isNotEmpty)
        'asked by ${requisition.requestedByName}',
    ].join(', '),
    badges: badgesOf(context, requisition),
    amount:
        requisition.estimatedTotal > 0 &&
            (context.watch<AuthProvider>().currentUser?.seesCosts ?? false)
        ? Money.short(symbol, requisition.estimatedTotal)
        : piecesSaid(requisition.totalQuantity),
    note: requisition.neededBy == null
        ? null
        : 'needed ${shortDate(requisition.neededBy!)}',
    onTap: onTap,
  );
}
