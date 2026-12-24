import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../models/service_job_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/service_job_provider.dart';
import '../../providers/settings_provider.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/dialogs.dart';
import '../../utils/product_look.dart';
import '../../utils/responsive.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/not_found_state.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/product_picker.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/record_card.dart';
import '../../widgets/sheet_fields.dart';
import 'service_job_list_screen.dart' show ServiceJobCard;

/// One repair: diagnose it, fit parts, charge for it, hand it back.
class ServiceJobDetailScreen extends StatefulWidget {
  const ServiceJobDetailScreen({super.key, required this.jobId});

  final String jobId;

  @override
  State<ServiceJobDetailScreen> createState() => _ServiceJobDetailScreenState();
}

class _ServiceJobDetailScreenState extends State<ServiceJobDetailScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final companyId = context.read<SettingsProvider>().companyId;
      if (companyId.isNotEmpty) {
        context.read<ServiceJobProvider>().initialize(companyId: companyId);
      }
    });
  }

  Future<void> _addPart(ServiceJobModel job) async {
    final products = context.read<ProductProvider>().analyticsProducts;
    final picked = await showProductPicker(
      context: context,
      products: products,
      title: 'Which part?',
    );
    if (picked == null || !mounted) return;

    final quantityController = TextEditingController(text: '1');
    final priceController = TextEditingController(
      text: job.isUnderWarranty ? '0' : picked.sellingPrice.toStringAsFixed(2),
    );
    var chargeable = !job.isUnderWarranty;

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (sheetCtx, setSheet) => SheetFields(
          controllers: [quantityController, priceController],
          child: _Sheet(
            title: 'Add a part',
            button: 'Add part',
            children: [
              Row(
                children: [
                  ProductAvatar.of(picked),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      picked.name,
                      style: Theme.of(sheetCtx).textTheme.titleMedium,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: quantityController,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(labelText: 'How many'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: priceController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Price for one',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: chargeable,
                onChanged: (value) => setSheet(() => chargeable = value),
                title: const Text('Charge the customer'),
                subtitle: const Text(
                  'Stock still goes out for a warranty part, but nobody pays for it',
                ),
              ),
            ],
          ),
        ),
      ),
    );

    final quantity = int.tryParse(quantityController.text.trim()) ?? 0;
    final price = double.tryParse(priceController.text.trim()) ?? 0;
    if (confirmed != true || !mounted || quantity <= 0) return;

    final provider = context.read<ServiceJobProvider>();
    final ok = await provider.updateJob(
      job.copyWith(
        parts: [
          ...job.parts,
          ServicePart(
            productId: picked.id,
            productName: picked.name,
            unit: picked.baseUnit,
            quantity: quantity,
            unitPrice: price,
            chargeable: chargeable,
          ),
        ],
        updatedAt: DateTime.now(),
      ),
    );
    if (!mounted) return;
    if (ok) {
      showSuccessSnackBar(
        context,
        'Part added. Stock goes out when you take it.',
      );
    } else {
      showErrorSnackBar(context, provider.errorMessage ?? 'Could not add.');
    }
  }

  Future<void> _addCharge(ServiceJobModel job) async {
    final labelController = TextEditingController(text: 'Labour');
    final amountController = TextEditingController();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => SheetFields(
        controllers: [labelController, amountController],
        child: AlertDialog(
          scrollable: true,
          constraints: const BoxConstraints(maxWidth: 440),
          title: const Text('Add a charge'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: labelController,
                textInputAction: TextInputAction.next,
                scrollPadding: const EdgeInsets.only(bottom: 100),
                decoration: const InputDecoration(labelText: 'What for'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: amountController,
                autofocus: true,
                textInputAction: TextInputAction.done,
                scrollPadding: const EdgeInsets.only(bottom: 100),
                onSubmitted: (_) => Navigator.pop(ctx, true),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(labelText: 'Amount'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );

    final label = labelController.text.trim();
    final amount = double.tryParse(amountController.text.trim()) ?? 0;
    if (confirmed != true || !mounted || amount <= 0) return;

    final provider = context.read<ServiceJobProvider>();
    final ok = await provider.updateJob(
      job.copyWith(
        charges: [
          ...job.charges,
          ServiceCharge(
            label: label.isEmpty ? 'Charge' : label,
            amount: amount,
          ),
        ],
        updatedAt: DateTime.now(),
      ),
    );
    if (!mounted) return;
    if (ok) {
      showSuccessSnackBar(context, 'Charge added.');
    } else {
      showErrorSnackBar(context, provider.errorMessage ?? 'Could not add.');
    }
  }

  static int _unitsToTake(ServiceJobModel job) =>
      job.unissuedParts.fold(0, (sum, part) => sum + part.quantity);

  static String _countOf(int parts) => parts == 1 ? '1 part' : '$parts parts';

  Future<void> _issueParts(ServiceJobModel job) async {
    final locations = context.read<SettingsProvider>().locations;
    var location = locations.isNotEmpty ? locations.first : 'Main';

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (sheetCtx, setSheet) => _Sheet(
          title: 'Take parts from stock',
          button: 'Take parts',
          children: [
            Text(
              '${_countOf(_unitsToTake(job))} will come out of stock for good.',
              style: TextStyle(fontSize: 14, color: AppTheme.textSec(sheetCtx)),
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              initialValue: locations.contains(location) ? location : null,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Take from'),
              items: [
                for (final l in locations)
                  DropdownMenuItem(
                    value: l,
                    child: Text(
                      l,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (value) {
                if (value != null) setSheet(() => location = value);
              },
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;

    final user = context.read<AuthProvider>().currentUser;
    final provider = context.read<ServiceJobProvider>();
    final units = await provider.issueParts(
      job: job,
      location: location,
      userId: user?.uid ?? '',
      userName: user?.name ?? '',
    );
    if (!mounted) return;
    if (units == null) {
      showErrorSnackBar(
        context,
        provider.errorMessage ?? 'Could not take the parts from stock.',
      );
      return;
    }
    context.read<ProductProvider>().invalidateAnalytics();
    showSuccessSnackBar(context, '${_countOf(units)} taken from $location.');
  }

  Future<void> _setStatus(
    ServiceJobModel job,
    ServiceJobStatus status, {
    bool askResolution = false,
  }) async {
    var resolution = '';
    if (askResolution) {
      final controller = TextEditingController(text: job.resolution);
      final entered = await showDialog<String>(
        context: context,
        builder: (ctx) => SheetFields(
          controllers: [controller],
          child: AlertDialog(
            scrollable: true,
            constraints: const BoxConstraints(maxWidth: 440),
            title: const Text('What was done?'),
            content: TextField(
              controller: controller,
              autofocus: true,
              maxLines: 3,
              scrollPadding: const EdgeInsets.only(bottom: 100),
              decoration: const InputDecoration(
                hintText: 'Replaced the board, cleaned the heads…',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, controller.text),
                child: const Text('Finish'),
              ),
            ],
          ),
        ),
      );
      resolution = (entered ?? '').trim();
      if (entered == null || !mounted) return;
    }

    final user = context.read<AuthProvider>().currentUser;
    final provider = context.read<ServiceJobProvider>();
    final ok = await provider.setStatus(
      job: job,
      status: status,
      userId: user?.uid ?? '',
      userName: user?.name ?? '',
      resolution: resolution,
    );
    if (!mounted) return;
    if (ok) {
      showSuccessSnackBar(
        context,
        'This repair is now "${ServiceJobModel.statusLabelOf(status)}".',
      );
    } else {
      showErrorSnackBar(context, provider.errorMessage ?? 'Could not update.');
    }
  }

  Future<void> _cancel(ServiceJobModel job) async {
    final sure = await showConfirmDialog(
      context,
      title: 'Cancel this repair?',
      message: 'It stays in the list as cancelled. You cannot open it again.',
      confirmLabel: 'Cancel repair',
      cancelLabel: 'Keep it',
    );
    if (sure && mounted) await _setStatus(job, ServiceJobStatus.cancelled);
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
    final job = provider.byId(widget.jobId);
    final symbol = Money.symbolOf(context);

    if (job == null) {
      return AppScreenScaffold(
        icon: Icons.build_circle_rounded,
        title: 'Repair',
        iconColor: AppTheme.infoColor,
        isLoading: provider.isLoading,
        body: const NotFoundState(
          icon: Icons.build_circle_rounded,
          title: 'Repair not found',
          message: 'It may have been deleted since this link was opened.',
        ),
      );
    }

    final user = context.watch<AuthProvider>().currentUser;
    final canManage =
        user?.hasPermission(AppPermissions.manageServiceJobs) ?? false;
    final canClose =
        user?.hasPermission(AppPermissions.closeServiceJobs) ?? false;
    final busy = provider.isBusy;

    // What may be done now, the likely next step first. That one is marigold.
    final steps = <(IconData, String, VoidCallback)>[
      if (canManage && job.canIssueParts)
        (
          Icons.outbox_rounded,
          'Take ${_countOf(_unitsToTake(job))} from stock',
          () => _issueParts(job),
        ),
      if (canManage && job.isOpen && job.status == ServiceJobStatus.received)
        (
          Icons.search_rounded,
          'Problem found',
          () => _setStatus(job, ServiceJobStatus.diagnosed),
        ),
      if (canManage && job.canResolve)
        (
          Icons.done_all_rounded,
          'Finish the repair',
          () => _setStatus(job, ServiceJobStatus.resolved, askResolution: true),
        ),
      if (canClose && job.canClose)
        (
          Icons.task_alt_rounded,
          'Give it back and close',
          () => _setStatus(job, ServiceJobStatus.closed),
        ),
      if (canManage &&
          job.isOpen &&
          job.status != ServiceJobStatus.awaitingParts &&
          job.status != ServiceJobStatus.resolved)
        (
          Icons.hourglass_top_rounded,
          'Waiting for parts',
          () => _setStatus(job, ServiceJobStatus.awaitingParts),
        ),
    ];

    final badges = [
      StatusBadge(
        job.statusLabel,
        color: ServiceJobCard.statusColor(context, job.status),
      ),
      StatusBadge(
        ServiceJobModel.warrantyLabelOf(job.warrantyState),
        color: job.isUnderWarranty
            ? AppTheme.success(context)
            : AppTheme.textSec(context),
      ),
    ];
    final below = ServiceJobCard.tight(context);
    final product = job.productName.trim();
    final customer = [
      if (job.customerName.isNotEmpty) job.customerName,
      if (job.customerPhone.isNotEmpty) job.customerPhone,
    ].join(', ');

    return AppScreenScaffold(
      icon: Icons.build_circle_rounded,
      title: job.jobNumber.isEmpty ? 'Repair' : job.jobNumber,
      subtitle: job.customerName.isEmpty ? job.productName : job.customerName,
      iconColor: ServiceJobCard.statusColor(context, job.status),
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
                leading: product.isEmpty
                    ? LetterBlock(
                        customer.isEmpty ? 'Repair' : customer,
                        size: 52,
                      )
                    : ProductAvatar(look: ProductLook.named(product), size: 52),
                title: product.isNotEmpty
                    ? product
                    : customer.isNotEmpty
                    ? customer
                    : 'Repair',
                subtitle: product.isEmpty ? null : customer,
                badges: below ? const [] : badges,
                footer: below
                    ? Wrap(spacing: 6, runSpacing: 5, children: badges)
                    : null,
                amount: Money.short(symbol, job.billableTotal),
                note: 'to charge',
              ),
              const SizedBox(height: 12),
              _Facts([
                if (job.faultDescription.isNotEmpty)
                  ('Problem', job.faultDescription, false),
                if (job.resolution.isNotEmpty)
                  ('What was done', job.resolution, false),
                if (job.promisedAt case final promised?)
                  (
                    'Promised for',
                    '${AppDates.day.format(promised)}'
                        '${job.isOverdue ? ', late' : ''}',
                    job.isOverdue,
                  ),
                (
                  'Came in',
                  [
                    AppDates.day.format(job.receivedAt),
                    if (job.isOpen && job.ageDays > 0)
                      job.ageDays == 1
                          ? '1 day ago'
                          : '${job.ageDays} days ago',
                  ].join(', '),
                  false,
                ),
                if (job.closedAt case final closed?)
                  ('Closed on', AppDates.day.format(closed), false),
                if (job.technicianName.isNotEmpty)
                  ('Repaired by', job.technicianName, false),
                if (job.serialNumber.isNotEmpty)
                  ('Serial number', job.serialNumber, false),
                if (job.notes.isNotEmpty) ('Notes', job.notes, false),
              ]),
              const SizedBox(height: 12),
              GlassSectionCard(
                title: 'Parts',
                trailing: canManage && job.canEdit
                    ? TextButton.icon(
                        onPressed: busy ? null : () => _addPart(job),
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('Add part'),
                      )
                    : null,
                child: job.parts.isEmpty
                    ? const _NothingYet('No parts used yet.')
                    : Column(
                        children: [
                          for (final (i, part) in job.parts.indexed) ...[
                            if (i > 0) const Divider(),
                            _PartRow(part: part, symbol: symbol),
                          ],
                        ],
                      ),
              ),
              const SizedBox(height: 12),
              GlassSectionCard(
                title: 'Work and other charges',
                trailing: canManage && job.canEdit
                    ? TextButton.icon(
                        onPressed: busy ? null : () => _addCharge(job),
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('Add'),
                      )
                    : null,
                child: job.charges.isEmpty
                    ? const _NothingYet('Nothing charged for the work yet.')
                    : Column(
                        children: [
                          for (final (i, charge) in job.charges.indexed) ...[
                            if (i > 0) const Divider(),
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      charge.label,
                                      style: Theme.of(
                                        context,
                                      ).textTheme.titleMedium,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  _Amount(Money.short(symbol, charge.amount)),
                                ],
                              ),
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
              if (steps.length > 1) ...[
                const SizedBox(height: 10),
                ResponsiveFormRow(
                  stackedSpacing: 10,
                  children: [
                    for (final (icon, label, onPressed) in steps.skip(1))
                      OutlinedButton.icon(
                        onPressed: busy ? null : onPressed,
                        icon: Icon(icon, size: 20),
                        label: Text(label),
                      ),
                  ],
                ),
              ],
              if (canManage && job.canCancel) ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppTheme.danger(context),
                  ),
                  onPressed: busy ? null : () => _cancel(job),
                  icon: const Icon(Icons.close_rounded, size: 20),
                  label: const Text('Cancel this repair'),
                ),
              ],
              if (job.isOpen && job.hasUnissuedParts) ...[
                const SizedBox(height: 12),
                Text(
                  'Take the parts from stock before you finish the repair. '
                  'This keeps your stock numbers right.',
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.4,
                    color: AppTheme.textSec(context),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A sheet that asks for something and says yes with one button.
class _Sheet extends StatelessWidget {
  const _Sheet({
    required this.title,
    required this.button,
    required this.children,
  });

  final String title;
  final String button;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: SlideUpSheet(
      title: title,
      // A switch draws its ripple on the nearest Material, and the one under
      // the sheet is hidden by the sheet's own colour.
      child: Material(
        type: MaterialType.transparency,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ...children,
              const SizedBox(height: 18),
              ShimmerButton(
                label: button,
                icon: Icons.check_rounded,
                onPressed: () => Navigator.pop(context, true),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// What is known about the repair, a line for each: its name, what it is, and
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
  const _PartRow({required this.part, required this.symbol});

  final ServicePart part;
  final String symbol;

  @override
  Widget build(BuildContext context) => Padding(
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
                '${'${part.quantity} ${part.unit}'.trim()}, '
                '${part.issued ? 'taken from stock' : 'not taken from stock yet'}',
                style: TextStyle(
                  fontSize: 13,
                  color: part.issued
                      ? AppTheme.textSec(context)
                      : AppTheme.warning(context),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        _Amount(part.chargeable ? Money.short(symbol, part.lineTotal) : 'Free'),
      ],
    ),
  );
}

/// An amount at the end of a row. A long one is drawn smaller, so that the name
/// keeps the most room.
class _Amount extends StatelessWidget {
  const _Amount(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 120),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        text,
        style: AppTheme.display(
          16,
          weight: FontWeight.w700,
          color: AppTheme.textPri(context),
        ),
      ),
    ),
  );
}

class _NothingYet extends StatelessWidget {
  const _NothingYet(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TextStyle(fontSize: 14, color: AppTheme.textSec(context)),
  );
}
