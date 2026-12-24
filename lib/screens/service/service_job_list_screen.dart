import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/app_navigation.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/service_job_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/service_job_provider.dart';
import '../../providers/settings_provider.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/product_look.dart';
import '../../utils/responsive.dart';
import '../../widgets/animated_list_item.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/metric_card.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/provider_error_banner.dart';
import '../../widgets/record_card.dart';

/// Repairs and warranty jobs on the bench.
class ServiceJobListScreen extends StatefulWidget {
  const ServiceJobListScreen({super.key});

  @override
  State<ServiceJobListScreen> createState() => _ServiceJobListScreenState();
}

class _ServiceJobListScreenState extends State<ServiceJobListScreen> {
  ServiceJobStatus? _filter;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  void _load() {
    if (!mounted) return;
    final companyId = context.read<SettingsProvider>().companyId;
    if (companyId.isEmpty) return;
    context.read<ServiceJobProvider>()
      ..clearError()
      ..initialize(companyId: companyId);
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.viewServiceJobs,
      featureName: 'Service Jobs',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final provider = context.watch<ServiceJobProvider>();
    final symbol = Money.symbolOf(context);
    final canManage = context.select<AuthProvider, bool>(
      (a) =>
          a.currentUser?.hasPermission(AppPermissions.manageServiceJobs) ??
          false,
    );

    final jobs = _filter == null
        ? provider.jobs
        : provider.jobs.where((j) => j.status == _filter).toList();

    final inShop = provider.open.length;
    final error = provider.errorMessage;

    return AppScreenScaffold(
      icon: Icons.build_circle_rounded,
      title: 'Service & Repairs',
      subtitle: inShop == 1
          ? '1 item in the shop'
          : '$inShop items in the shop',
      iconColor: AppTheme.infoColor,
      isLoading: provider.isLoading && provider.jobs.isEmpty,
      floatingActionButton: canManage && provider.jobs.isNotEmpty
          ? FloatingActionButton.extended(
              onPressed: () => context.pushAppRoute(AppRoutes.createServiceJob),
              icon: const Icon(Icons.add_rounded),
              label: const Text('New repair'),
            )
          : null,
      isEmpty: provider.jobs.isEmpty && !provider.isLoading,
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
              icon: Icons.build_circle_rounded,
              title: 'Nothing in for repair',
              subtitle:
                  'Write the serial number when an item comes in. The app '
                  'checks its warranty. Parts you use go out of stock.',
              buttonText: canManage ? 'New repair' : null,
              onButtonPressed: canManage
                  ? () => context.pushAppRoute(AppRoutes.createServiceJob)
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
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                // As high as each other, also when one name takes two lines.
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: MetricCard(
                          label: 'Late',
                          value: '${provider.overdue.length}',
                          icon: Icons.schedule_rounded,
                          color: provider.overdue.isEmpty
                              ? AppTheme.successColor
                              : AppTheme.dangerColor,
                          dense: true,
                          index: 0,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: MetricCard(
                          label: 'Not billed yet',
                          value: Money.compactWithSymbol(
                            symbol,
                            provider.openBillableValue,
                          ),
                          icon: Icons.receipt_long_rounded,
                          color: AppTheme.infoColor,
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
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 6,
                ),
                child: Row(
                  spacing: 8,
                  children: [
                    FilterChip(
                      label: const Text('All'),
                      selected: _filter == null,
                      onSelected: (_) => setState(() => _filter = null),
                    ),
                    for (final status in ServiceJobStatus.values)
                      FilterChip(
                        label: Text(ServiceJobModel.statusLabelOf(status)),
                        selected: _filter == status,
                        onSelected: (_) => setState(
                          () => _filter = _filter == status ? null : status,
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: jobs.isEmpty
                    ? const EmptyStateWidget(
                        icon: Icons.build_circle_rounded,
                        title: 'No repair here',
                        subtitle: 'Tap "All" to see every repair.',
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                        itemCount: jobs.length,
                        itemBuilder: (context, i) => Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: ServiceJobCard(
                            job: jobs[i],
                            index: i,
                            symbol: symbol,
                            onTap: () => context.pushAppRoute(
                              AppRoutes.serviceJobDetail,
                              extra: jobs[i].id,
                            ),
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

/// One repair in the list: the toy of what is on the bench, and whose it is.
class ServiceJobCard extends StatelessWidget {
  const ServiceJobCard({
    super.key,
    required this.job,
    required this.index,
    required this.symbol,
    this.onTap,
  });

  final ServiceJobModel job;
  final int index;
  final String symbol;
  final VoidCallback? onTap;

  /// A small phone, or big letters. Beside an amount two words are cut off then,
  /// so they get the whole width below.
  static bool tight(BuildContext context) =>
      MediaQuery.sizeOf(context).width <
      MediaQuery.textScalerOf(context).scale(340);

  static Color statusColor(BuildContext context, ServiceJobStatus status) =>
      switch (status) {
        ServiceJobStatus.received => AppTheme.info(context),
        ServiceJobStatus.diagnosed => AppTheme.indigo(context),
        ServiceJobStatus.inProgress => AppTheme.violet(context),
        ServiceJobStatus.awaitingParts => AppTheme.warning(context),
        ServiceJobStatus.resolved => AppTheme.success(context),
        ServiceJobStatus.closed => AppTheme.textSec(context),
        ServiceJobStatus.cancelled => AppTheme.danger(context),
      };

  @override
  Widget build(BuildContext context) {
    final customer = job.customerName.trim();
    final product = job.productName.trim();
    final promised = job.promisedAt;
    // Once it is finished, the day it was promised for says nothing any more.
    final waiting = job.isOpen && job.status != ServiceJobStatus.resolved;
    final serial = job.serialNumber.trim();
    final cameIn = AppDates.shortDay.format(job.receivedAt);
    final badges = [
      StatusBadge(job.statusLabel, color: statusColor(context, job.status)),
      if (job.warrantyState != WarrantyState.unknown)
        StatusBadge(
          ServiceJobModel.warrantyLabelOf(job.warrantyState),
          color: job.isUnderWarranty
              ? AppTheme.success(context)
              : AppTheme.textSec(context),
        ),
    ];
    final below = tight(context);

    return AnimatedListItem(
      index: index,
      child: RecordCard(
        leading: product.isEmpty
            ? LetterBlock(customer.isEmpty ? 'Repair' : customer)
            : ProductAvatar(look: ProductLook.named(product)),
        title: customer.isNotEmpty
            ? customer
            : product.isNotEmpty
            ? product
            : 'Repair',
        subtitle: [
          if (job.jobNumber.isNotEmpty) job.jobNumber,
          if (customer.isNotEmpty && product.isNotEmpty) product,
        ].join(', '),
        badges: below ? const [] : badges,
        amount: job.billableTotal > 0
            ? Money.short(symbol, job.billableTotal)
            : null,
        note: !waiting || promised == null
            ? null
            : job.isOverdue
            ? 'Late since ${AppDates.shortDay.format(promised)}'
            : 'Promised ${AppDates.shortDay.format(promised)}',
        noteColor: job.isOverdue ? AppTheme.danger(context) : null,
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            if (below) Wrap(spacing: 6, runSpacing: 5, children: badges),
            Text(
              serial.isEmpty
                  ? 'Came in $cameIn'
                  : 'Serial number $serial, came in $cameIn',
              style: TextStyle(fontSize: 13, color: AppTheme.textSec(context)),
            ),
          ],
        ),
        onTap: onTap,
      ),
    );
  }
}
