import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/app_navigation.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/job_work_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/job_work_provider.dart';
import '../../providers/settings_provider.dart';
import '../../utils/date_formats.dart';
import '../../utils/desk.dart';
import '../../utils/product_look.dart';
import '../../utils/responsive.dart';
import '../../widgets/animated_list_item.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/desk/record_pane.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/metric_card.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/provider_error_banner.dart';
import '../../widgets/record_card.dart';
import '../../widgets/records.dart';
import '../billing/widgets/desk_tools.dart';

/// Work sent out to subcontractors.
class JobWorkListScreen extends StatefulWidget {
  const JobWorkListScreen({super.key});

  @override
  State<JobWorkListScreen> createState() => _JobWorkListScreenState();
}

class _JobWorkListScreenState extends State<JobWorkListScreen> {
  JobWorkStatus? _filter;

  /// Only a computer has a box to type it in.
  String _search = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  void _load() {
    if (!mounted) return;
    final companyId = context.read<SettingsProvider>().companyId;
    if (companyId.isEmpty) return;
    context.read<JobWorkProvider>()
      ..clearError()
      ..initialize(companyId: companyId);
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.viewJobWork,
      featureName: 'Job work',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final provider = context.watch<JobWorkProvider>();
    final canManage = context.select<AuthProvider, bool>(
      (a) =>
          a.currentUser?.hasPermission(AppPermissions.manageJobWork) ?? false,
    );

    final orders = _filter == null
        ? provider.orders
        : provider.orders.where((o) => o.status == _filter).toList();

    final out = provider.atVendor.length;
    final late = provider.overdue.length;
    final error = provider.errorMessage;

    return AppScreenScaffold(
      icon: Icons.handyman_rounded,
      title: 'Job work',
      subtitle: [
        out == 1 ? '1 job is out' : '$out jobs are out',
        if (late > 0) '$late late',
      ].join(', '),
      iconColor: AppTheme.violetColor,
      isLoading: provider.isLoading && provider.orders.isEmpty,
      floatingActionButton: canManage && provider.orders.isNotEmpty
          ? FloatingActionButton.extended(
              onPressed: () => context.pushAppRoute(AppRoutes.createJobWork),
              icon: const Icon(Icons.add_rounded),
              label: const Text('New job work'),
            )
          : null,
      isEmpty: provider.orders.isEmpty && !provider.isLoading,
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
              icon: Icons.handyman_rounded,
              title: 'Nothing out for job work',
              subtitle:
                  'Send material to someone outside, like a tailor or a polish '
                  'shop. It still shows as yours, "With a worker", until it comes '
                  'back.',
              buttonText: canManage ? 'New job work' : null,
              onButtonPressed: canManage
                  ? () => context.pushAppRoute(AppRoutes.createJobWork)
                  : null,
            ),
      body: Desk.of(context)
          ? _desk(provider, orders)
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
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        Responsive.horizontalPadding(context),
                        8,
                        Responsive.horizontalPadding(context),
                        4,
                      ),
                      // As high as each other, also when one name takes two lines.
                      child: IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: MetricCard(
                                label: 'Parts sent out',
                                value: '${provider.unitsAtVendor}',
                                icon: Icons.outbox_rounded,
                                color: AppTheme.violetColor,
                                dense: true,
                                index: 0,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: MetricCard(
                                label: 'To come back',
                                value: '${provider.outputAwaited}',
                                icon: Icons.move_to_inbox_rounded,
                                color: provider.overdue.isEmpty
                                    ? AppTheme.successColor
                                    : AppTheme.dangerColor,
                                dense: true,
                                index: 1,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: EdgeInsets.symmetric(
                        horizontal: Responsive.horizontalPadding(context),
                        vertical: 6,
                      ),
                      child: Row(spacing: 8, children: _chips()),
                    ),
                    Expanded(
                      child: orders.isEmpty
                          ? _noneHere
                          : ListView.builder(
                              padding: EdgeInsets.fromLTRB(
                                Responsive.horizontalPadding(context),
                                4,
                                Responsive.horizontalPadding(context),
                                96,
                              ),
                              itemCount: orders.length,
                              itemBuilder: (context, i) => Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: JobWorkCard(
                                  order: orders[i],
                                  index: i,
                                  onTap: () => _open(orders[i]),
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
    icon: Icons.handyman_rounded,
    title: 'No job here',
    subtitle: 'Tap "All" to see every job.',
  );

  void _open(JobWorkOrderModel order) => openRecord(
    context,
    AppRoutes.jobWorkDetail,
    arguments: order.id,
    id: order.id,
  );

  List<Widget> _chips() => [
    FilterChip(
      label: const Text('All'),
      selected: _filter == null,
      onSelected: (_) => setState(() => _filter = null),
    ),
    for (final status in JobWorkStatus.values)
      FilterChip(
        label: Text(JobWorkOrderModel.statusLabelOf(status)),
        selected: _filter == status,
        onSelected: (_) =>
            setState(() => _filter = _filter == status ? null : status),
      ),
  ];

  Widget _desk(JobWorkProvider provider, List<JobWorkOrderModel> orders) {
    final found = _search.isEmpty
        ? orders
        : [
            for (final o in orders)
              if (deskFinds(_search, [
                o.outputProductName,
                o.vendorName,
                o.referenceNumber,
              ]))
                o,
          ];
    final late = provider.overdue.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (provider.errorMessage case final error?)
          ProviderErrorBanner(message: error, onDismiss: provider.clearError),
        ListTools(
          search: DeskSearch(
            hint: 'Search product, worker or number',
            onChanged: (words) => setState(() => _search = words),
          ),
          chips: _chips(),
        ),
        Expanded(
          child: found.isEmpty
              ? _search.isEmpty
                    ? _noneHere
                    : const EmptyStateWidget(
                        icon: Icons.search_off_rounded,
                        title: 'No job found',
                        subtitle: 'Try another word, or choose All.',
                      )
              : Records<JobWorkOrderModel>(
                  records: found,
                  idOf: (o) => o.id,
                  opensFirst: true,
                  onOpen: _open,
                  top: 4,
                  head: DeskSums([
                    DeskSum('Parts sent out', '${provider.unitsAtVendor}'),
                    DeskSum('To come back', '${provider.outputAwaited}'),
                    DeskSum(
                      'Late',
                      '$late',
                      color: late == 0
                          ? AppTheme.success(context)
                          : AppTheme.danger(context),
                    ),
                  ]),
                  card: (context, o) =>
                      JobWorkCard(order: o, index: 0, onTap: () => _open(o)),
                  columns: _columns,
                ),
        ),
      ],
    );
  }

  static final _columns = <RecordColumn<JobWorkOrderModel>>[
    RecordColumn(
      'What is made',
      flex: 3,
      by: (o) => o.outputProductName.toLowerCase(),
      cell: (context, o) {
        final product = o.outputProductName.trim();
        return NameCell(
          product.isEmpty ? 'Job work' : product,
          picture: ProductAvatar(
            look: ProductLook.named(product.isEmpty ? 'Job work' : product),
            size: 40,
          ),
          line: [
            if (!Records.roomFor(context, 980)) o.referenceNumber,
            if (!Records.roomFor(context, 820)) o.vendorName,
          ].where((words) => words.isNotEmpty).join(', '),
        );
      },
    ),
    RecordColumn(
      'Worker',
      from: 820,
      by: (o) => o.vendorName.toLowerCase(),
      cell: (_, o) => TextCell(o.vendorName),
    ),
    RecordColumn(
      'Number',
      width: 90,
      from: 980,
      by: (o) => o.referenceNumber.isEmpty ? null : o.referenceNumber,
      cell: (_, o) => TextCell(o.referenceNumber),
    ),
    RecordColumn(
      'Sent on',
      width: 100,
      from: 1240,
      by: (o) => o.issuedAt,
      cell: (_, o) =>
          TextCell(o.issuedAt == null ? '' : AppDates.day.format(o.issuedAt!)),
    ),
    RecordColumn(
      'Due back',
      width: 88,
      by: (o) => o.isOut ? o.expectedAt : null,
      cell: (context, o) => TextCell(
        o.isOut && o.expectedAt != null
            ? '${AppDates.shortDay.format(o.expectedAt!)}'
                  '${o.isOverdue ? ', late' : ''}'
            : '',
        color: o.isOverdue ? AppTheme.danger(context) : null,
        strong: o.isOverdue,
      ),
    ),
    RecordColumn(
      'Parts with them',
      width: 108,
      end: true,
      from: 1100,
      by: (o) => o.isOut ? o.componentUnitsAtVendor : null,
      cell: (_, o) => FigureCell(
        o.isOut ? '${o.componentUnitsAtVendor}' : null,
        strong: false,
      ),
    ),
    RecordColumn(
      'Came back',
      width: 96,
      end: true,
      by: (o) =>
          o.outputQuantity == 0 ? null : o.receivedQuantity / o.outputQuantity,
      // Before it goes out, and once it is cancelled, nothing can be back.
      cell: (_, o) => FigureCell(
        o.status == JobWorkStatus.draft || o.status == JobWorkStatus.cancelled
            ? null
            : '${o.receivedQuantity} of ${o.outputQuantity}',
      ),
    ),
    RecordColumn(
      'To make',
      width: 72,
      end: true,
      from: 900,
      by: (o) => o.outputQuantity,
      cell: (_, o) => FigureCell('${o.outputQuantity}', strong: false),
    ),
    RecordColumn(
      'State',
      width: 130,
      by: (o) => o.status.index,
      cell: (context, o) => StatusBadge(
        o.statusLabel,
        color: JobWorkCard.statusColor(context, o.status),
      ),
    ),
  ];
}

/// One job in the list: what is being made, who makes it, how much is back.
class JobWorkCard extends StatelessWidget {
  const JobWorkCard({
    super.key,
    required this.order,
    required this.index,
    this.onTap,
  });

  final JobWorkOrderModel order;
  final int index;
  final VoidCallback? onTap;

  static Color statusColor(BuildContext context, JobWorkStatus status) =>
      switch (status) {
        JobWorkStatus.draft => AppTheme.textSec(context),
        JobWorkStatus.issued => AppTheme.violet(context),
        JobWorkStatus.partiallyReceived => AppTheme.info(context),
        JobWorkStatus.completed => AppTheme.success(context),
        JobWorkStatus.closed => AppTheme.warning(context),
        JobWorkStatus.cancelled => AppTheme.danger(context),
      };

  /// "50 parts with them for 11 days": what is out, and since when.
  String get _withThem {
    final parts = order.componentUnitsAtVendor;
    final days = order.daysOut ?? 0;
    return [
      if (parts == 0)
        'Out'
      else if (parts == 1)
        '1 part with them'
      else
        '$parts parts with them',
      if (days == 1) 'for 1 day' else if (days > 1) 'for $days days',
    ].join(' ');
  }

  @override
  Widget build(BuildContext context) {
    final product = order.outputProductName.trim();
    final due = order.expectedAt;
    // Before it goes out, and once it is cancelled, nothing can be back.
    final went =
        order.status != JobWorkStatus.draft &&
        order.status != JobWorkStatus.cancelled;
    final badges = [
      StatusBadge(order.statusLabel, color: statusColor(context, order.status)),
      if (order.isOverdue) StatusBadge('Late', color: AppTheme.danger(context)),
    ];
    // On a small phone, or with big letters, two words are cut off beside the
    // count. Then they get the whole width below.
    final below =
        MediaQuery.sizeOf(context).width <
        MediaQuery.textScalerOf(context).scale(340);

    return AnimatedListItem(
      index: index,
      child: RecordCard(
        leading: ProductAvatar(
          look: ProductLook.named(product.isEmpty ? 'Job work' : product),
        ),
        title: product.isEmpty ? 'Job work' : product,
        subtitle: [
          if (order.referenceNumber.isNotEmpty) order.referenceNumber,
          if (order.vendorName.isNotEmpty) order.vendorName,
          if (order.isOut && due != null)
            'due ${AppDates.shortDay.format(due)}',
        ].join(', '),
        badges: below ? const [] : badges,
        amount: went
            ? '${order.receivedQuantity} of ${order.outputQuantity}'
            : '${order.outputQuantity}',
        note: went
            ? 'came back'
            : order.status == JobWorkStatus.draft
            ? 'to make'
            : 'not made',
        footer: !below && !order.isOut
            ? null
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [
                  if (below) Wrap(spacing: 6, runSpacing: 5, children: badges),
                  if (order.isOut)
                    Text(
                      _withThem,
                      style: TextStyle(
                        fontSize: 13,
                        color: AppTheme.textSec(context),
                      ),
                    ),
                ],
              ),
        onTap: onTap,
      ),
    );
  }
}
