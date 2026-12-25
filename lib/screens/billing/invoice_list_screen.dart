import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/permissions.dart';
import '../../widgets/permission_gate.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../providers/auth_provider.dart';
import '../../models/invoice_model.dart';
import '../../providers/billing_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../utils/date_formats.dart';
import '../../utils/desk.dart';
import '../../utils/responsive.dart';
import '../../utils/invoice_search.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/desk/record_pane.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/record_card.dart';
import '../../widgets/records.dart';
import '../../widgets/shimmer_loading.dart';
import '../../widgets/provider_error_banner.dart';
import '../../utils/currency.dart';

class InvoiceListScreen extends StatefulWidget {
  const InvoiceListScreen({super.key});

  @override
  State<InvoiceListScreen> createState() => _InvoiceListScreenState();
}

class _InvoiceListScreenState extends State<InvoiceListScreen> {
  InvoiceType? _typeFilter;
  InvoiceStatus? _statusFilter;
  String _searchQuery = '';
  final _searchController = TextEditingController();

  static const _kinds = <(String, InvoiceType?)>[
    ('All bills', null),
    ('Sales', InvoiceType.sales),
    ('Purchase', InvoiceType.purchase),
    ('Challan', InvoiceType.deliveryChallan),
    ('Proforma', InvoiceType.proforma),
    ('Credit Note', InvoiceType.creditNote),
    ('Debit Note', InvoiceType.debitNote),
  ];

  Color _statusColor(BuildContext context, InvoiceStatus status) {
    final outline = Theme.of(context).colorScheme.outline;
    return switch (status) {
      InvoiceStatus.draft => outline,
      InvoiceStatus.sent => AppTheme.info(context),
      InvoiceStatus.partiallyPaid => AppTheme.warning(context),
      InvoiceStatus.paid => AppTheme.success(context),
      InvoiceStatus.overdue => AppTheme.danger(context),
      InvoiceStatus.cancelled => outline,
      InvoiceStatus.refunded => AppTheme.indigo(context),
    };
  }

  List<InvoiceModel> _filteredInvoices(List<InvoiceModel> invoices) {
    var result = invoices;
    if (_typeFilter != null) {
      result = result.where((i) => i.invoiceType == _typeFilter).toList();
    }
    if (_statusFilter != null) {
      result = result.where((i) => i.status == _statusFilter).toList();
    }
    if (_searchQuery.isNotEmpty) {
      result = result
          .where((i) => invoiceMatchesSearch(i, _searchQuery))
          .toList();
    }
    return result;
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _onRefreshInvoices() async {
    final cid = context.read<ProductProvider>().companyId;
    if (cid.isEmpty) return;
    context.read<BillingProvider>().initialize(companyId: cid);
    await Future<void>.delayed(const Duration(milliseconds: 350));
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.viewInvoices,
      featureName: 'Invoices',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final user = context.watch<AuthProvider>().currentUser;

    final billing = context.watch<BillingProvider>();
    final bs = context.watch<BillingSettingsProvider>().settings;
    final sym = Money.symbolOrFallback(bs.currencySymbol);
    final invoices = _filteredInvoices(billing.invoices);
    final canCreate =
        user?.hasPermission(AppPermissions.createInvoices) ?? false;
    // Until the bills have come, none does not mean that there are none.
    final waiting =
        billing.invoices.isEmpty &&
        (billing.isLoading ||
            (!billing.hasLoaded && billing.errorMessage == null));
    // Then there is nothing to look through, and the page has a button of its
    // own for the first bill.
    final noneYet = billing.invoices.isEmpty && !waiting;

    return AppScreenScaffold(
      icon: Icons.receipt_long_rounded,
      title: 'Billing',
      actions: [
        if (canCreate)
          PopupMenuButton<InvoiceType>(
            tooltip: 'New document',
            icon: const Icon(Icons.note_add_rounded),
            onSelected: (type) => Navigator.pushNamed(
              context,
              AppRoutes.createInvoice,
              arguments: <String, dynamic>{'type': type},
            ),
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: InvoiceType.sales,
                child: Text('New Tax Invoice'),
              ),
              PopupMenuItem(
                value: InvoiceType.purchase,
                child: Text('New Purchase Bill'),
              ),
              PopupMenuItem(
                value: InvoiceType.deliveryChallan,
                child: Text('New Delivery Challan'),
              ),
              PopupMenuItem(
                value: InvoiceType.proforma,
                child: Text('New Proforma Invoice'),
              ),
              PopupMenuItem(
                value: InvoiceType.debitNote,
                child: Text('New Debit Note'),
              ),
            ],
          ),
        IconButton(
          icon: const Icon(Icons.bar_chart_rounded),
          tooltip: 'Bills and payments',
          onPressed: () =>
              Navigator.pushNamed(context, AppRoutes.billingReports),
        ),
      ],
      body: Column(
        children: [
          if (billing.errorMessage != null)
            Padding(
              padding: EdgeInsets.fromLTRB(
                Responsive.horizontalPadding(context),
                8,
                Responsive.horizontalPadding(context),
                0,
              ),
              child: ProviderErrorBanner(
                message: billing.errorMessage!,
                onDismiss: () => context.read<BillingProvider>().clearError(),
                onRetry: () {
                  final cid = context.read<ProductProvider>().companyId;
                  if (cid.isNotEmpty) {
                    context.read<BillingProvider>().initialize(companyId: cid);
                  }
                },
              ),
            ),
          if (!noneYet) _buildFilters(),
          Expanded(
            child: RefreshIndicator(
              color: AppTheme.primary(context),
              onRefresh: _onRefreshInvoices,
              child: _buildInvoiceScrollable(
                context,
                billing: billing,
                waiting: waiting,
                invoices: invoices,
                sym: sym,
                canCreate: canCreate,
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: canCreate && !noneYet
          ? Semantics(
              label: 'New invoice',
              button: true,
              child: FloatingActionButton.extended(
                tooltip: 'New invoice',
                onPressed: () =>
                    Navigator.pushNamed(context, AppRoutes.createInvoice),
                icon: const Icon(Icons.add),
                label: const Text('New Invoice'),
              ),
            )
          : null,
    );
  }

  Widget _buildInvoiceScrollable(
    BuildContext context, {
    required BillingProvider billing,
    required bool waiting,
    required List<InvoiceModel> invoices,
    required String sym,
    required bool canCreate,
  }) {
    final hPad = Responsive.horizontalPadding(context);

    // Room under the last card for the New Invoice button, which otherwise
    // sat on top of it.
    final bottomPad = canCreate ? 96.0 : 16.0;

    if (waiting) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 8),
        children: const [ShimmerLoading(itemCount: 5)],
      );
    }

    if (invoices.isEmpty) {
      // Sized by the empty state itself rather than a fraction of the screen
      // height, which overflowed short phones, landscape and large text.
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(hPad, 8, hPad, bottomPad),
        children: [
          billing.invoices.isEmpty
              ? EmptyStateWidget(
                  icon: Icons.receipt_long_rounded,
                  title: 'No bills yet',
                  subtitle: 'Make your first bill. It will show here.',
                  buttonText: canCreate ? 'New invoice' : null,
                  onButtonPressed: canCreate
                      ? () => Navigator.pushNamed(
                          context,
                          AppRoutes.createInvoice,
                        )
                      : null,
                )
              : const EmptyStateWidget(
                  icon: Icons.search_off_rounded,
                  title: 'No bills found',
                  subtitle: 'Try another word, or choose All bills and All.',
                ),
        ],
      );
    }

    return Records<InvoiceModel>(
      // The totals are for every bill of the chosen kind. Over a list of only
      // the late ones they would be read as the total of the late ones.
      head: _statusFilter == null && _searchQuery.isEmpty
          ? _buildTotals(billing, sym)
          : null,
      records: invoices,
      idOf: (invoice) => invoice.id,
      onOpen: (invoice) => _open(context, invoice),
      columns: _columns(sym),
      top: 4,
      bottom: bottomPad,
      card: (context, invoice) => _InvoiceCard(
        invoice: invoice,
        symbol: sym,
        badges: _badges(context, invoice),
      ),
    );
  }

  List<RecordColumn<InvoiceModel>> _columns(String sym) => [
    RecordColumn(
      _typeFilter == InvoiceType.purchase ||
              _typeFilter == InvoiceType.debitNote
          ? 'Supplier'
          : 'Customer',
      flex: 3,
      by: (i) => i.partyName.trim().toLowerCase(),
      cell: (context, i) {
        final name = i.partyName.trim();
        return NameCell(
          name.isEmpty ? 'No name' : name,
          picture: LetterBlock(name.isEmpty ? i.invoiceNumber : name, size: 36),
          line: [
            if (_typeFilter == null && !i.isSales) i.typeLabel,
            if (!Records.roomFor(context, 720)) i.invoiceNumber,
          ].join(' '),
        );
      },
    ),
    RecordColumn(
      'Number',
      width: 104,
      from: 720,
      by: (i) => i.invoiceNumber,
      cell: (_, i) => TextCell(i.invoiceNumber),
    ),
    RecordColumn(
      'Date',
      width: 100,
      from: 600,
      by: (i) => i.invoiceDate,
      cell: (_, i) => TextCell(AppDates.day.format(i.invoiceDate)),
    ),
    RecordColumn(
      'Pay by',
      width: 100,
      from: 1060,
      by: (i) => i.dueDate,
      cell: (_, i) => TextCell(
        i.isPaid || i.isCancelled || i.isNonTaxDocument || i.isCreditNote
            ? ''
            : AppDates.day.format(i.dueDate),
      ),
    ),
    RecordColumn(
      'State',
      width: 116,
      by: (i) => i.statusLabel,
      cell: (context, i) => _badges(context, i, kind: false).last,
    ),
    RecordColumn(
      'Left to pay',
      width: 112,
      end: true,
      from: 820,
      by: _due,
      cell: (context, i) => FigureCell(
        _due(i) <= 0 ? null : Money.withSymbol(sym, _due(i)),
        color: AppTheme.danger(context),
      ),
    ),
    RecordColumn(
      'Total',
      width: 112,
      end: true,
      by: (i) => i.grandTotal,
      cell: (_, i) => FigureCell(Money.withSymbol(sym, i.grandTotal)),
    ),
  ];

  /// A cancelled bill still carries what it once asked for. Nobody owes it.
  static double _due(InvoiceModel invoice) =>
      invoice.isCancelled ? 0 : invoice.amountDue;

  List<Widget> _badges(
    BuildContext context,
    InvoiceModel invoice, {
    bool kind = true,
  }) {
    // A credit note is money we owe back. It cannot be paid late to us.
    final daysLate = invoice.isCreditNote ? 0 : invoice.overdueDays;
    return [
      // Nearly every bill is a sale, so only another kind is worth a word.
      if (kind && !invoice.isSales)
        StatusBadge(invoice.typeLabel, color: AppTheme.textSec(context)),
      if (!invoice.isOverdue || daysLate == 0)
        StatusBadge(
          invoice.statusLabel,
          color: _statusColor(context, invoice.status),
        ),
      if (daysLate > 0)
        StatusBadge(
          daysLate == 1 ? '1 day late' : '$daysLate days late',
          color: AppTheme.danger(context),
        ),
    ];
  }

  static void _open(BuildContext context, InvoiceModel invoice) => openRecord(
    context,
    AppRoutes.invoiceDetail,
    arguments: invoice.id,
    id: invoice.id,
  );

  Widget _buildTotals(BillingProvider billing, String sym) {
    List<InvoiceModel> source = billing.invoices;
    if (_typeFilter != null) {
      source = source.where((i) => i.invoiceType == _typeFilter).toList();
    }
    final invoiced = source
        .where((i) => !i.isCancelled)
        .fold(0.0, (s, i) => s + i.grandTotal);
    final received = source
        .where((i) => !i.isCancelled)
        .fold(0.0, (s, i) => s + i.amountPaid);
    return _Totals(symbol: sym, billed: invoiced, paid: received);
  }

  /// One line: search, the states, and what kind of bill.
  Widget _tools(Widget search) => ListTools(
    search: search,
    chips: [
      ChoiceChip(
        label: const Text('All'),
        selected: _statusFilter == null,
        onSelected: (_) => setState(() => _statusFilter = null),
      ),
      for (final status in InvoiceStatus.values)
        ChoiceChip(
          label: Text(InvoiceModel.labelFor(status)),
          selected: _statusFilter == status,
          onSelected: (_) => setState(() => _statusFilter = status),
        ),
    ],
    end: PopupMenuButton<(String, InvoiceType?)>(
      tooltip: 'What kind of bill',
      onSelected: (kind) => setState(() => _typeFilter = kind.$2),
      itemBuilder: (_) => [
        for (final kind in _kinds)
          CheckedPopupMenuItem(
            value: kind,
            checked: kind.$2 == _typeFilter,
            child: Text(kind.$1),
          ),
      ],
      child: MenuChoice(_kinds.firstWhere((kind) => kind.$2 == _typeFilter).$1),
    ),
  );

  Widget _buildFilters() {
    final hPad = Responsive.horizontalPadding(context);
    final search = TextField(
      controller: _searchController,
      style: TextStyle(color: AppTheme.textPri(context)),
      decoration: InputDecoration(
        hintText: 'Search name, number, phone or amount',
        prefixIcon: const Icon(Icons.search, size: 20),
        suffixIcon: _searchQuery.isNotEmpty
            ? IconButton(
                tooltip: 'Clear search',
                icon: const Icon(Icons.clear, size: 18),
                onPressed: () {
                  _searchController.clear();
                  setState(() => _searchQuery = '');
                },
              )
            : null,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
      ),
      onChanged: (v) => setState(() => _searchQuery = v.trim()),
    );
    if (Desk.of(context)) return _tools(search);
    final kinds = _Choices<InvoiceType?>(
      options: _kinds,
      chosen: _typeFilter,
      onChosen: (type) => setState(() => _typeFilter = type),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (Responsive.isMobile(context)) ...[
          Padding(
            padding: EdgeInsets.fromLTRB(hPad, 4, hPad, 4),
            child: search,
          ),
          kinds,
        ] else
          Padding(
            padding: EdgeInsets.fromLTRB(hPad, 4, 0, 0),
            child: Row(
              children: [
                SizedBox(width: 340, child: search),
                Expanded(child: kinds),
              ],
            ),
          ),
        _Choices<InvoiceStatus?>(
          options: [
            ('All', null),
            for (final status in InvoiceStatus.values)
              (InvoiceModel.labelFor(status), status),
          ],
          chosen: _statusFilter,
          onChosen: (status) => setState(() => _statusFilter = status),
        ),
      ],
    );
  }
}

/// One line of choices, which can be pulled sideways when it is too long. A
/// phone has two of them; on a computer the kinds are a list that opens.
class _Choices<T> extends StatelessWidget {
  const _Choices({
    required this.options,
    required this.chosen,
    required this.onChosen,
  });

  final List<(String, T)> options;
  final T chosen;
  final ValueChanged<T> onChosen;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: EdgeInsets.symmetric(
      horizontal: Responsive.horizontalPadding(context),
    ),
    child: Row(
      spacing: 8,
      children: [
        for (final (label, value) in options)
          ChoiceChip(
            label: Text(label),
            selected: chosen == value,
            onSelected: (_) => onChosen(value),
          ),
      ],
    ),
  );
}

/// What is still to be paid, and how much of everything billed has been paid.
class _Totals extends StatelessWidget {
  const _Totals({
    required this.symbol,
    required this.billed,
    required this.paid,
  });

  final String symbol;
  final double billed;
  final double paid;

  @override
  Widget build(BuildContext context) {
    final words = TextStyle(
      fontSize: 13,
      height: 1.35,
      color: AppTheme.textSec(context),
    );
    final left = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Left to pay', style: words.copyWith(fontWeight: FontWeight.w600)),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            Money.withSymbol(symbol, billed - paid),
            style: AppTheme.display(24, color: AppTheme.textPri(context)),
          ),
        ),
      ],
    );
    final progress = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: billed > 0 ? (paid / billed).clamp(0.0, 1.0) : 0,
            minHeight: 8,
            color: AppTheme.success(context),
            backgroundColor: AppTheme.well(context),
          ),
        ),
        const SizedBox(height: 7),
        Text(
          '${Money.withSymbol(symbol, paid)} paid of '
          '${Money.withSymbol(symbol, billed)}',
          style: words,
        ),
      ],
    );
    return GlassPanel(
      useContentVariant: true,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 13),
      child: Responsive.isMobile(context)
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [left, const SizedBox(height: 10), progress],
            )
          : Row(
              children: [
                left,
                const SizedBox(width: 32),
                Expanded(child: progress),
              ],
            ),
    );
  }
}

class _InvoiceCard extends StatelessWidget {
  final InvoiceModel invoice;
  final String symbol;
  final List<Widget> badges;

  const _InvoiceCard({
    required this.invoice,
    required this.symbol,
    required this.badges,
  });

  @override
  Widget build(BuildContext context) {
    final name = invoice.partyName.trim();
    final date = AppDates.day.format(invoice.invoiceDate);
    final due = _InvoiceListScreenState._due(invoice);
    return RecordCard(
      leading: LetterBlock(name.isEmpty ? invoice.invoiceNumber : name),
      title: name.isEmpty ? invoice.invoiceNumber : name,
      subtitle: name.isEmpty ? date : '${invoice.invoiceNumber}, $date',
      amount: Money.withSymbol(symbol, invoice.grandTotal),
      note: due <= 0
          ? null
          : due < invoice.grandTotal
          ? 'Due ${Money.withSymbol(symbol, due)}'
          : 'Not paid',
      noteColor: AppTheme.danger(context),
      badges: badges,
      onTap: () => _InvoiceListScreenState._open(context, invoice),
    );
  }
}
