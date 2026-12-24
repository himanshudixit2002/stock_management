import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../models/customer_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/billing_provider.dart';
import '../../providers/customer_provider.dart';
import '../../services/credit_control_service.dart';
import '../../utils/currency.dart';
import '../../utils/dialogs.dart';
import '../../utils/responsive.dart';
import '../../utils/whatsapp_share_ui.dart';
import '../../widgets/animated_list_item.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/metric_card.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/record_card.dart';
import '../../widgets/sheet_fields.dart';
import '../pos/widgets/pos_ui.dart' show plainNumber;

/// Who owes what, against the credit you gave them.
class CreditControlScreen extends StatefulWidget {
  const CreditControlScreen({super.key});

  @override
  State<CreditControlScreen> createState() => _CreditControlScreenState();
}

class _CreditControlScreenState extends State<CreditControlScreen> {
  CreditVerdict? _filter;

  Future<void> _editTerms(CustomerModel customer) async {
    final limitController = TextEditingController(
      text: customer.creditLimit == 0 ? '' : plainNumber(customer.creditLimit),
    );
    final termsController = TextEditingController(
      text: customer.paymentTermDays == 0 ? '' : '${customer.paymentTermDays}',
    );
    var hold = customer.creditHold;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (sheetCtx) => SheetFields(
        controllers: [limitController, termsController],
        child: StatefulBuilder(
          builder: (sheetCtx, setSheet) => SlideUpSheet(
            title: customer.name,
            subtitle: 'How much may they buy without paying?',
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                20,
                14,
                20,
                MediaQuery.viewInsetsOf(sheetCtx).bottom + 20,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: limitController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Credit limit',
                      prefixText: '${Money.symbolOf(context, listen: false)} ',
                      helperText:
                          'Zero means no limit. Credit sales will not stop.',
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: termsController,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(
                      labelText: 'Days to pay',
                      helperText: 'If empty, the business setting is used',
                    ),
                  ),
                  const SizedBox(height: 6),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: hold,
                    onChanged: (value) => setSheet(() => hold = value),
                    title: const Text('Stop credit'),
                    subtitle: const Text(
                      'No more credit for this customer, whatever the limit is',
                    ),
                  ),
                  const SizedBox(height: 12),
                  ShimmerButton(
                    label: 'Save',
                    onPressed: () => Navigator.pop(sheetCtx, true),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    final limit = double.tryParse(limitController.text.trim()) ?? 0;
    final terms = int.tryParse(termsController.text.trim()) ?? 0;
    if (saved != true || !mounted) return;

    final provider = context.read<CustomerProvider>();
    final ok = await provider.updateCustomer(
      customer.copyWith(
        creditLimit: limit,
        paymentTermDays: terms,
        creditHold: hold,
        updatedAt: DateTime.now(),
      ),
    );
    if (!mounted) return;
    if (ok) {
      showSuccessSnackBar(context, 'Credit terms updated.');
    } else {
      showErrorSnackBar(context, 'Could not update the credit terms.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.viewCreditControl,
      featureName: 'Credit Control',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final customers = context.watch<CustomerProvider>().customers;
    final billing = context.watch<BillingProvider>();
    final invoices = billing.invoices;
    final symbol = Money.symbolOf(context);
    final canManage = context.select<AuthProvider, bool>(
      (a) =>
          a.currentUser?.hasPermission(AppPermissions.manageCreditLimits) ??
          false,
    );

    final book = CreditControlService.book(
      customers: customers,
      invoices: invoices,
      symbol: symbol,
    );
    final exposures = _filter == null
        ? book.exposures
        : book.exposures.where((e) => e.verdict == _filter).toList();

    return AppScreenScaffold(
      icon: Icons.credit_score_rounded,
      title: 'Credit Control',
      subtitle: book.exposures.length == 1
          ? '1 customer has credit'
          : '${book.exposures.length} customers have credit',
      // Until the bills have come, "Nobody is on credit" may not be true.
      isLoading:
          book.exposures.isEmpty &&
          !billing.hasLoaded &&
          billing.errorMessage == null,
      isEmpty: book.exposures.isEmpty,
      emptyState: const EmptyStateWidget(
        icon: Icons.credit_score_rounded,
        title: 'Nobody is on credit',
        subtitle:
            'When a customer owes you money or has a credit limit, you see it '
            'here. The app checks it before the next credit sale.',
      ),
      body: ResponsiveCenter(
        maxWidth: 720,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            // One height for both, also when the amount is so long that it is
            // drawn smaller.
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: MetricCard(
                      label: 'Owed',
                      value: Money.withSymbol(
                        symbol,
                        book.totalOutstanding,
                        decimals: 0,
                      ),
                      icon: Icons.account_balance_wallet_rounded,
                      color: book.totalOverdue > 0
                          ? AppTheme.warningColor
                          : AppTheme.successColor,
                      caption: book.totalOverdue > 0
                          ? '${Money.withSymbol(symbol, book.totalOverdue, decimals: 0)} late'
                          : 'Nothing late',
                      index: 0,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: MetricCard(
                      label: 'Blocked',
                      value: '${book.blockedCount}',
                      icon: Icons.block_rounded,
                      color: book.blockedCount == 0
                          ? AppTheme.successColor
                          : AppTheme.dangerColor,
                      caption: '${book.warningCount} to watch',
                      index: 1,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              // Up to the edge of the screen, so it is seen that there is more.
              clipBehavior: Clip.none,
              child: Row(
                spacing: 8,
                children: [
                  FilterChip(
                    label: const Text('All'),
                    selected: _filter == null,
                    onSelected: (_) => setState(() => _filter = null),
                  ),
                  for (final verdict in CreditVerdict.values)
                    FilterChip(
                      label: Text(CreditControlService.verdictLabel(verdict)),
                      selected: _filter == verdict,
                      onSelected: (_) => setState(
                        () => _filter = _filter == verdict ? null : verdict,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            if (exposures.isEmpty)
              const EmptyStateWidget(
                icon: Icons.credit_score_rounded,
                title: 'Nobody in this group',
              ),
            for (var i = 0; i < exposures.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: AnimatedListItem(
                  index: i,
                  child: _ExposureCard(
                    exposure: exposures[i],
                    symbol: symbol,
                    onRemind: () {
                      final idx = customers.indexWhere(
                        (c) => c.id == exposures[i].customerId,
                      );
                      if (idx == -1) return;
                      final c = customers[idx];
                      final overdueCount = invoices
                          .where(
                            (inv) =>
                                inv.customerId == c.id &&
                                !inv.isVendorSide &&
                                !inv.isCreditNote &&
                                !inv.isNonTaxDocument &&
                                inv.outstanding > 0 &&
                                inv.overdueDays > 0,
                          )
                          .length;
                      shareCustomerReminderOnWhatsApp(
                        context,
                        phone: c.phone,
                        customerName: c.name,
                        totalDue: exposures[i].outstanding,
                        overdueCount: overdueCount,
                      );
                    },
                    onEdit: canManage
                        ? () {
                            final idx = customers.indexWhere(
                              (c) => c.id == exposures[i].customerId,
                            );
                            if (idx != -1) _editTerms(customers[idx]);
                          }
                        : null,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ExposureCard extends StatelessWidget {
  const _ExposureCard({
    required this.exposure,
    required this.symbol,
    this.onEdit,
    this.onRemind,
  });

  final CreditExposure exposure;
  final String symbol;
  final VoidCallback? onEdit;
  final VoidCallback? onRemind;

  static Color verdictColor(BuildContext context, CreditVerdict verdict) =>
      switch (verdict) {
        CreditVerdict.ok => AppTheme.success(context),
        CreditVerdict.warning => AppTheme.warning(context),
        CreditVerdict.blocked => AppTheme.danger(context),
      };

  String get _facts {
    final open = exposure.openInvoices;
    final days = exposure.oldestOverdueDays;
    return [
      switch (open) {
        0 => 'No open bills',
        1 => '1 open bill',
        _ => '$open open bills',
      },
      if (exposure.overdueAmount > 0)
        '${Money.withSymbol(symbol, exposure.overdueAmount)} late'
            '${switch (days) {
              0 => '',
              1 => ' by 1 day',
              _ => ' by up to $days days',
            }}',
    ].join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final color = verdictColor(context, exposure.verdict);
    final utilisation = exposure.utilisation;
    final name = exposure.customerName;
    final remind = exposure.outstanding > 0 && onRemind != null;

    return RecordCard(
      onTap: onEdit,
      leading: LetterBlock(name),
      title: name.isEmpty ? 'Unnamed customer' : name,
      subtitle: _facts,
      badges: [
        StatusBadge(
          CreditControlService.verdictLabel(exposure.verdict),
          color: color,
        ),
      ],
      amount: Money.withSymbol(symbol, exposure.outstanding),
      note: exposure.hasLimit
          ? 'of ${Money.short(symbol, exposure.creditLimit)}'
          : 'no limit set',
      footer: utilisation == null && exposure.reason.isEmpty && !remind
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (utilisation != null)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: utilisation > 1 ? 1 : utilisation,
                      minHeight: 7,
                      color: color,
                      backgroundColor: AppTheme.well(context),
                    ),
                  ),
                if (exposure.reason.isNotEmpty || remind)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Wrap(
                      spacing: 12,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (exposure.reason.isNotEmpty)
                          Text(
                            exposure.reason,
                            style: TextStyle(
                              fontSize: 13,
                              height: 1.4,
                              fontWeight: FontWeight.w600,
                              color: color,
                            ),
                          ),
                        if (remind)
                          TextButton.icon(
                            onPressed: onRemind,
                            icon: const Icon(Icons.chat_rounded, size: 16),
                            label: const Text('WhatsApp Reminder'),
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}
