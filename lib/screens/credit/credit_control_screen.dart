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
import '../../utils/desk.dart';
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
import '../../widgets/records.dart';
import '../../widgets/sheet_fields.dart';
import '../billing/widgets/desk_tools.dart';
import '../pos/widgets/pos_ui.dart' show plainNumber;
import '../../widgets/show_sheet.dart';

/// Who owes what, against the credit you gave them.
class CreditControlScreen extends StatefulWidget {
  const CreditControlScreen({super.key});

  @override
  State<CreditControlScreen> createState() => _CreditControlScreenState();
}

class _CreditControlScreenState extends State<CreditControlScreen> {
  CreditVerdict? _filter;

  /// Only a computer has a box to type it in.
  String _search = '';

  Future<void> _editTerms(CustomerModel customer) async {
    final limitController = TextEditingController(
      text: customer.creditLimit == 0 ? '' : plainNumber(customer.creditLimit),
    );
    final termsController = TextEditingController(
      text: customer.paymentTermDays == 0 ? '' : '${customer.paymentTermDays}',
    );
    var hold = customer.creditHold;

    final saved = await showSheet<bool>(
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

  CustomerModel? _customerOf(CreditExposure exposure) => context
      .read<CustomerProvider>()
      .customers
      .where((c) => c.id == exposure.customerId)
      .firstOrNull;

  void _edit(CreditExposure exposure) {
    final customer = _customerOf(exposure);
    if (customer != null) _editTerms(customer);
  }

  void _remind(CreditExposure exposure) {
    final c = _customerOf(exposure);
    if (c == null) return;
    final overdueCount = context
        .read<BillingProvider>()
        .invoices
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
      totalDue: exposure.outstanding,
      overdueCount: overdueCount,
    );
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
      body: Desk.of(context)
          ? _table(book, exposures, symbol, canManage)
          : ResponsiveCenter(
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
                    child: Row(spacing: 8, children: _chips()),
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
                          onRemind: () => _remind(exposures[i]),
                          onEdit: canManage ? () => _edit(exposures[i]) : null,
                        ),
                      ),
                    ),
                ],
              ),
            ),
    );
  }

  List<Widget> _chips() => [
    FilterChip(
      label: const Text('All'),
      selected: _filter == null,
      onSelected: (_) => setState(() => _filter = null),
    ),
    for (final verdict in CreditVerdict.values)
      FilterChip(
        label: Text(CreditControlService.verdictLabel(verdict)),
        selected: _filter == verdict,
        onSelected: (_) =>
            setState(() => _filter = _filter == verdict ? null : verdict),
      ),
  ];

  /// A list to work down on a computer: who owes how much of what they may, how
  /// late it is, their phone, and the reminder at the end of the line.
  Widget _table(
    CreditBook book,
    List<CreditExposure> exposures,
    String symbol,
    bool canManage,
  ) {
    final phones = {
      for (final c in context.watch<CustomerProvider>().customers)
        c.id: c.phone,
    };
    final found = _search.isEmpty
        ? exposures
        : [
            for (final e in exposures)
              if (deskFinds(_search, [
                e.customerName,
                phones[e.customerId] ?? '',
              ]))
                e,
          ];
    return Column(
      children: [
        ListTools(
          search: DeskSearch(
            hint: 'Search name or phone',
            onChanged: (words) => setState(() => _search = words),
          ),
          chips: _chips(),
        ),
        Expanded(
          child: found.isEmpty
              ? EmptyStateWidget(
                  icon: Icons.credit_score_rounded,
                  title: _search.isEmpty
                      ? 'Nobody in this group'
                      : 'Nobody found',
                )
              : Records<CreditExposure>(
                  records: found,
                  idOf: (e) => e.customerId,
                  onOpen: canManage ? _edit : null,
                  top: 4,
                  head: DeskSums([
                    DeskSum(
                      'Owed',
                      Money.withSymbol(symbol, book.totalOutstanding),
                    ),
                    DeskSum(
                      'Late',
                      Money.withSymbol(symbol, book.totalOverdue),
                      color: book.totalOverdue > 0
                          ? AppTheme.danger(context)
                          : AppTheme.success(context),
                    ),
                    DeskSum('Blocked', '${book.blockedCount}'),
                    DeskSum('To watch', '${book.warningCount}'),
                  ]),
                  card: (context, e) => _ExposureCard(
                    exposure: e,
                    symbol: symbol,
                    onRemind: () => _remind(e),
                    onEdit: canManage ? () => _edit(e) : null,
                  ),
                  columns: _columns(symbol, phones),
                ),
        ),
      ],
    );
  }

  List<RecordColumn<CreditExposure>> _columns(
    String symbol,
    Map<String, String> phones,
  ) => [
    RecordColumn(
      'Customer',
      flex: 5,
      by: (e) => e.customerName.trim().toLowerCase(),
      cell: (context, e) {
        final name = e.customerName;
        return NameCell(
          name.isEmpty ? 'Unnamed customer' : name,
          picture: LetterBlock(name, size: 36),
          line: Records.roomFor(context, 1180)
              ? switch (e.openInvoices) {
                  0 => 'No open bills',
                  1 => '1 open bill',
                  final open => '$open open bills',
                }
              : e.reason,
        );
      },
    ),
    RecordColumn(
      'Phone',
      width: 112,
      from: 1300,
      cell: (_, e) => TextCell(phones[e.customerId] ?? ''),
    ),
    RecordColumn(
      'Owes',
      width: 108,
      end: true,
      by: (e) => e.outstanding,
      cell: (_, e) => FigureCell(Money.withSymbol(symbol, e.outstanding)),
    ),
    RecordColumn(
      'Limit',
      width: 90,
      end: true,
      from: 900,
      by: (e) => e.hasLimit ? e.creditLimit : null,
      cell: (_, e) => e.hasLimit
          ? FigureCell(Money.short(symbol, e.creditLimit), strong: false)
          : const TextCell('No limit'),
    ),
    RecordColumn(
      'How full',
      width: 130,
      from: 780,
      by: (e) => e.utilisation,
      cell: (context, e) => _HowFull(e),
    ),
    RecordColumn(
      'Late',
      width: 104,
      end: true,
      from: 1000,
      by: (e) => e.overdueAmount <= 0 ? null : e.overdueAmount,
      cell: (context, e) => FigureCell(
        e.overdueAmount <= 0 ? null : Money.withSymbol(symbol, e.overdueAmount),
        color: AppTheme.danger(context),
      ),
    ),
    RecordColumn(
      'Oldest',
      width: 84,
      end: true,
      from: 1090,
      by: (e) => e.oldestOverdueDays <= 0 ? null : e.oldestOverdueDays,
      cell: (_, e) => FigureCell(switch (e.oldestOverdueDays) {
        <= 0 => null,
        1 => '1 day',
        final days => '$days days',
      }, strong: false),
    ),
    RecordColumn(
      'State',
      width: 84,
      by: (e) => e.verdict.index,
      cell: (context, e) => StatusBadge(
        CreditControlService.verdictLabel(e.verdict),
        color: _ExposureCard.verdictColor(context, e.verdict),
      ),
    ),
    RecordColumn(
      'Why',
      flex: 4,
      from: 1180,
      cell: (context, e) => TextCell(
        e.reason,
        color: _ExposureCard.verdictColor(context, e.verdict),
      ),
    ),
    RecordColumn(
      '',
      width: 116,
      cell: (context, e) => e.outstanding > 0
          ? Tooltip(
              message: 'WhatsApp Reminder',
              child: TextButton.icon(
                onPressed: () => _remind(e),
                icon: const Icon(Icons.chat_rounded, size: 16),
                label: const Text('WhatsApp'),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
              ),
            )
          : const SizedBox.shrink(),
    ),
  ];
}

/// How much of the limit is used: a bar, and the part of a hundred beside it.
class _HowFull extends StatelessWidget {
  const _HowFull(this.exposure);

  final CreditExposure exposure;

  @override
  Widget build(BuildContext context) {
    final used = exposure.utilisation;
    if (used == null) return const TextCell('');
    return Row(
      children: [
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: used > 1 ? 1 : used,
              minHeight: 7,
              color: _ExposureCard.verdictColor(context, exposure.verdict),
              backgroundColor: AppTheme.well(context),
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(width: 44, child: TextCell('${(used * 100).round()}%')),
      ],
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
