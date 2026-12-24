import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/app_navigation.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/job_work_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/job_work_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/dialogs.dart';
import '../../utils/product_look.dart';
import '../../utils/responsive.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/not_found_state.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/record_card.dart';
import 'job_work_list_screen.dart' show JobWorkCard;

/// One job work order: issue it, receive it, close it.
class JobWorkDetailScreen extends StatefulWidget {
  const JobWorkDetailScreen({super.key, required this.orderId});

  final String orderId;

  @override
  State<JobWorkDetailScreen> createState() => _JobWorkDetailScreenState();
}

class _JobWorkDetailScreenState extends State<JobWorkDetailScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final companyId = context.read<SettingsProvider>().companyId;
      if (companyId.isNotEmpty) {
        context.read<JobWorkProvider>().initialize(companyId: companyId);
      }
    });
  }

  static String _countOf(int parts) => parts == 1 ? '1 part' : '$parts parts';

  Future<void> _issue(JobWorkOrderModel order) async {
    final parts = order.issueQuantities.values.fold(0, (a, b) => a + b);
    final confirmed = await showConfirmDialog(
      context,
      title: 'Send the parts out?',
      message:
          '${_countOf(parts)} will go from ${order.issueLocation} to '
          '"At vendor". They are still yours, and still count in your stock '
          'value.',
      confirmLabel: 'Send',
      icon: Icons.outbox_rounded,
      iconColor: AppTheme.primaryColor,
    );
    if (!confirmed || !mounted) return;

    final user = context.read<AuthProvider>().currentUser;
    final provider = context.read<JobWorkProvider>();
    final ok = await provider.issue(
      order: order,
      userId: user?.uid ?? '',
      userName: user?.name ?? '',
    );
    if (!mounted) return;
    if (ok) {
      context.read<ProductProvider>().invalidateAnalytics();
      HapticFeedback.mediumImpact();
      showSuccessSnackBar(context, 'Parts sent to ${order.vendorName}.');
    } else {
      showErrorSnackBar(
        context,
        provider.errorMessage ?? 'Could not send the parts.',
      );
    }
  }

  Future<void> _receive(JobWorkOrderModel order) async {
    final back = await showModalBottomSheet<({int units, bool closeJob})>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _CameBackSheet(expected: order.remainingOutput),
    );
    if (back == null || !mounted) return;
    final (:units, :closeJob) = back;

    final user = context.read<AuthProvider>().currentUser;
    final provider = context.read<JobWorkProvider>();
    final unitCost = await provider.receive(
      order: order,
      units: units,
      userId: user?.uid ?? '',
      userName: user?.name ?? '',
      closeShort: closeJob,
    );
    if (!mounted) return;
    if (unitCost == null) {
      showErrorSnackBar(
        context,
        provider.errorMessage ?? 'Could not take the goods in.',
      );
      return;
    }
    context.read<ProductProvider>().invalidateAnalytics();
    HapticFeedback.mediumImpact();
    showSuccessSnackBar(
      context,
      '$units came back, at '
      '${Money.of(context, unitCost, listen: false)} each.',
    );
  }

  Future<void> _close(JobWorkOrderModel order) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Close this job?',
      message: order.componentUnitsAtVendor > 0
          ? '${_countOf(order.componentUnitsAtVendor)} still with the supplier will come back to ${order.issueLocation}.'
          : 'The job is closed with what has already come back.',
      confirmLabel: 'Close job',
      icon: Icons.inventory_rounded,
      iconColor: AppTheme.primaryColor,
    );
    if (!confirmed || !mounted) return;

    final user = context.read<AuthProvider>().currentUser;
    final provider = context.read<JobWorkProvider>();
    final ok = await provider.close(
      order: order,
      userId: user?.uid ?? '',
      userName: user?.name ?? '',
    );
    if (!mounted) return;
    if (ok) {
      context.read<ProductProvider>().invalidateAnalytics();
      showSuccessSnackBar(context, 'Job closed.');
    } else {
      showErrorSnackBar(context, provider.errorMessage ?? 'Could not close.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.viewJobWork,
      featureName: 'Job Work',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final provider = context.watch<JobWorkProvider>();
    final order = provider.byId(widget.orderId);
    final symbol = Money.symbolOf(context);

    if (order == null) {
      return AppScreenScaffold(
        icon: Icons.handyman_rounded,
        title: 'Job work',
        iconColor: AppTheme.violetColor,
        isLoading: provider.isLoading,
        body: const NotFoundState(
          icon: Icons.handyman_rounded,
          title: 'Job not found',
          message: 'It may have been deleted since this link was opened.',
        ),
      );
    }

    final user = context.watch<AuthProvider>().currentUser;
    final canManage =
        user?.hasPermission(AppPermissions.manageJobWork) ?? false;
    final canIssue = user?.hasPermission(AppPermissions.issueJobWork) ?? false;
    final canReceive =
        user?.hasPermission(AppPermissions.receiveJobWork) ?? false;
    final busy = provider.isBusy;

    // What may be done now. The first is the likely next step, and marigold.
    final steps = <(IconData, String, VoidCallback)>[
      if (canIssue && order.canIssue)
        (Icons.outbox_rounded, 'Send the parts', () => _issue(order)),
      if (canReceive && order.canReceive)
        (Icons.move_to_inbox_rounded, 'Goods came back', () => _receive(order)),
      if (canManage && order.canClose)
        (
          Icons.assignment_turned_in_rounded,
          order.componentUnitsAtVendor > 0
              ? 'Close and take the rest back'
              : 'Close job',
          () => _close(order),
        ),
    ];
    final product = order.outputProductName.trim();

    return AppScreenScaffold(
      icon: Icons.handyman_rounded,
      title: order.referenceNumber.isEmpty
          ? order.outputProductName
          : order.referenceNumber,
      subtitle: order.vendorName,
      iconColor: JobWorkCard.statusColor(context, order.status),
      actions: [
        if (canManage && order.canEdit)
          IconButton(
            tooltip: 'Edit',
            onPressed: () =>
                context.pushAppRoute(AppRoutes.createJobWork, extra: order),
            icon: const Icon(Icons.edit_rounded),
          ),
      ],
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: Responsive.formMaxWidth(context),
          ),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              RecordCard(
                leading: ProductAvatar(
                  look: ProductLook.named(
                    product.isEmpty ? 'Job work' : product,
                  ),
                  size: 52,
                ),
                title: product.isEmpty ? 'Job work' : product,
                subtitle: order.vendorName.isEmpty
                    ? null
                    : 'Made by ${order.vendorName}',
                badges: [
                  StatusBadge(
                    order.statusLabel,
                    color: JobWorkCard.statusColor(context, order.status),
                  ),
                  if (order.isOverdue)
                    StatusBadge('Late', color: AppTheme.danger(context)),
                ],
                footer: Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _Figure('${order.outputQuantity}', 'to make'),
                      ),
                      Expanded(
                        child: _Figure(
                          '${order.receivedQuantity}',
                          'came back',
                        ),
                      ),
                      Expanded(
                        child: _Figure(
                          '${order.componentUnitsAtVendor}',
                          order.componentUnitsAtVendor == 1
                              ? 'part with them'
                              : 'parts with them',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _Facts([
                if (order.expectedAt case final due?)
                  (
                    'Due back',
                    '${AppDates.day.format(due)}'
                        '${order.isOverdue ? ', late' : ''}',
                    order.isOverdue,
                  ),
                if (order.issuedAt case final sent?)
                  (
                    'Sent on',
                    [
                      AppDates.day.format(sent),
                      switch (order.daysOut ?? 0) {
                        0 => null,
                        1 => '1 day ago',
                        final days => '$days days ago',
                      },
                    ].nonNulls.join(', '),
                    false,
                  ),
                if (order.issueLocation.isNotEmpty)
                  ('Parts go from', order.issueLocation, false),
                if (order.receiveLocation.isNotEmpty)
                  ('Goods come to', order.receiveLocation, false),
                (
                  'Their charge',
                  order.chargesPlanned == 0
                      ? 'Nothing'
                      : '${Money.short(symbol, order.chargesPlanned)}, '
                            '${Money.short(symbol, order.chargePerOutputUnit)} '
                            'each',
                  false,
                ),
                if (order.notes.isNotEmpty) ('Notes', order.notes, false),
              ]),
              const SizedBox(height: 12),
              GlassSectionCard(
                title: 'Parts',
                child: Column(
                  children: [
                    for (final (i, part) in order.components.indexed) ...[
                      if (i > 0) const Divider(),
                      _PartRow(
                        part: part,
                        // Nothing is with them yet: say what will be needed.
                        needed: order.status == JobWorkStatus.draft
                            ? order.lineQuantityFor(part, order.outputQuantity)
                            : null,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 20),
              if (steps.firstOrNull
                  case (final icon, final label, final onPressed)?)
                ShimmerButton(
                  icon: icon,
                  label: label,
                  onPressed: busy ? null : onPressed,
                ),
              for (final (icon, label, onPressed) in steps.skip(1)) ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: busy ? null : onPressed,
                  icon: Icon(icon, size: 20),
                  label: Text(label),
                ),
              ],
              if (order.canIssue && !canIssue)
                Text(
                  'This job is ready to go. You need the Issue Job Work '
                  'permission to send it.',
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.4,
                    color: AppTheme.textSec(context),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Asks how many finished goods came back, and whether that was all.
class _CameBackSheet extends StatefulWidget {
  const _CameBackSheet({required this.expected});

  /// How many are still to come.
  final int expected;

  @override
  State<_CameBackSheet> createState() => _CameBackSheetState();
}

class _CameBackSheetState extends State<_CameBackSheet> {
  late final _count = TextEditingController(text: '${widget.expected}');
  bool _closeJob = false;

  @override
  void dispose() {
    _count.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final units = int.tryParse(_count.text.trim()) ?? 0;
    // The app never takes in more than the job was for.
    final tooMany = units > widget.expected;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SlideUpSheet(
        title: 'Goods came back',
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'They go into your stock. The parts used to make them are '
                'taken out.',
                style: TextStyle(
                  fontSize: 14,
                  height: 1.4,
                  color: AppTheme.textSec(context),
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _count,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: 'How many came back',
                  helperText: '${widget.expected} still to come',
                  errorText: tooMany
                      ? 'Only ${widget.expected} still to come'
                      : null,
                ),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _closeJob,
                onChanged: (value) => setState(() => _closeJob = value),
                title: const Text('Close the job with this'),
                subtitle: const Text('Use this when the rest will not come'),
              ),
              const SizedBox(height: 18),
              ShimmerButton(
                label: 'Put in stock',
                icon: Icons.check_rounded,
                onPressed: units <= 0 || tooMany
                    ? null
                    : () => Navigator.pop(context, (
                        units: units,
                        closeJob: _closeJob,
                      )),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A count with a word or two under it.
class _Figure extends StatelessWidget {
  const _Figure(this.value, this.label);

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(value, style: Theme.of(context).textTheme.headlineMedium),
      Text(
        label,
        style: TextStyle(fontSize: 13, color: AppTheme.textSec(context)),
      ),
    ],
  );
}

/// What is known about the job, a line for each: its name, what it is, and
/// whether that is something to worry about.
class _Facts extends StatelessWidget {
  const _Facts(this.facts);

  final List<(String, String, bool)> facts;

  @override
  Widget build(BuildContext context) => GlassPanel(
    useContentVariant: true,
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
    child: Column(
      children: [
        for (final (i, (label, value, bad)) in facts.indexed) ...[
          if (i > 0) const Divider(),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 11),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 116,
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 14,
                      color: AppTheme.textTer(context),
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    value,
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.35,
                      fontWeight: FontWeight.w600,
                      color: bad
                          ? AppTheme.danger(context)
                          : AppTheme.textPri(context),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    ),
  );
}

class _PartRow extends StatelessWidget {
  const _PartRow({required this.part, this.needed});

  final JobWorkComponent part;

  /// How many the whole job takes, while none has been sent.
  final int? needed;

  @override
  Widget build(BuildContext context) {
    final needed = this.needed;
    final withThem = part.atVendorQuantity;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          ProductAvatar(look: ProductLook.named(part.productName), size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  part.productName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Text(
                  needed != null
                      ? '${part.quantityPerOutput} for each'
                      : '${part.issuedQuantity} sent, '
                            '${part.consumedQuantity} used',
                  style: TextStyle(
                    fontSize: 13,
                    color: AppTheme.textSec(context),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          // The name keeps the most room: a long unit or a big count is drawn
          // smaller.
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 120),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: needed != null
                  ? Text(
                      '$needed ${part.unit}'.trim(),
                      style: AppTheme.display(
                        16,
                        weight: FontWeight.w700,
                        color: AppTheme.textPri(context),
                      ),
                    )
                  : withThem > 0
                  ? Text(
                      '$withThem with them',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.violet(context),
                      ),
                    )
                  : null,
            ),
          ),
        ],
      ),
    );
  }
}
