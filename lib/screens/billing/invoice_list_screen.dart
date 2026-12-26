import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../widgets/permission_gate.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../providers/auth_provider.dart';
import '../../models/invoice_model.dart';
import '../../models/khata_model.dart';
import '../../providers/billing_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../utils/back_rights.dart';
import '../../utils/bill_words.dart';
import '../../utils/date_formats.dart';
import '../../utils/give_back_ui.dart' show chooseWhoseVan;
import '../../utils/desk.dart';
import '../../utils/responsive.dart';
import '../../utils/invoice_search.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/desk/record_pane.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/khata/khata_data.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/record_card.dart';
import '../../widgets/records.dart';
import '../../widgets/shimmer_loading.dart';
import '../../widgets/provider_error_banner.dart';
import '../../utils/currency.dart';
import '../../widgets/head_actions.dart';

/// Which bills are shown. "What is left to pay" is the one question of the evening,
/// and it took three taps before: not paid, part paid, late.
enum _Show {
  all('All'),
  left('Left to pay'),
  late('Late'),
  paid('Paid'),
  notFinished('Not finished'),
  cancelled('Cancelled');

  const _Show(this.label);

  final String label;

  bool has(InvoiceModel bill) => switch (this) {
    all => true,
    left => bill.outstanding > 0 && !bill.isDraft && !bill.isCancelled,
    late => billStateOf(bill) == BillState.late,
    paid => billStateOf(bill) == BillState.paid,
    notFinished => bill.isDraft,
    cancelled => bill.isCancelled,
  };
}

/// Every bill, the newest first: who, whether it is paid, and what is left.
class InvoiceListScreen extends StatefulWidget {
  const InvoiceListScreen({super.key});

  @override
  State<InvoiceListScreen> createState() => _InvoiceListScreenState();
}

class _InvoiceListScreenState extends State<InvoiceListScreen> {
  InvoiceType? _typeFilter;
  _Show _show = _Show.all;
  String _searchQuery = '';
  final _searchController = TextEditingController();

  static const _allKinds = <(String, InvoiceType?)>[
    ('All papers', null),
    ("Customers' bills", InvoiceType.sales),
    ("Suppliers' bills", InvoiceType.purchase),
    ('Delivery slips', InvoiceType.deliveryChallan),
    ('Bills before the sale', InvoiceType.proforma),
    ('Goods came back', InvoiceType.creditNote),
    ('Goods went back', InvoiceType.debitNote),
  ];

  /// A supplier's bill says what the goods cost, and that is not for everybody.
  bool get _seesBuying =>
      KhataRights.of(context, listen: false).seeSide(KhataSide.supplier);

  List<(String, InvoiceType?)> get _kinds => _seesBuying
      ? _allKinds
      : [
          for (final kind in _allKinds)
            if (kind.$2 != InvoiceType.purchase &&
                kind.$2 != InvoiceType.debitNote)
              kind,
        ];

  List<InvoiceModel> _filteredInvoices(List<InvoiceModel> papers) {
    final found = [
      for (final bill in papers)
        if (_typeFilter == null || bill.invoiceType == _typeFilter)
          if (_show.has(bill))
            if (_searchQuery.isEmpty ||
                invoiceMatchesSearch(bill, _searchQuery))
              bill,
    ];
    if (_searchQuery.isEmpty) return found;
    // 590 stands in many phone numbers. The bill of 590 comes first.
    return [
      for (final bill in found)
        if (isJustThatInvoice(bill, _searchQuery)) bill,
      for (final bill in found)
        if (!isJustThatInvoice(bill, _searchQuery)) bill,
    ];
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
    final papers = _seesBuying
        ? billing.invoices
        : [
            for (final bill in billing.invoices)
              if (!bill.isVendorSide) bill,
          ];
    final invoices = _filteredInvoices(papers);
    final canCreate =
        user?.hasPermission(AppPermissions.createInvoices) ?? false;
    // Until the bills have come, none does not mean that there are none.
    final waiting =
        papers.isEmpty &&
        (billing.isLoading ||
            (!billing.hasLoaded && billing.errorMessage == null));
    // Then there is nothing to look through, and the page has a button of its
    // own for the first bill.
    final noneYet = papers.isEmpty && !waiting;

    return AppScreenScaffold(
      icon: Icons.receipt_long_rounded,
      title: 'Billing',
      actions: [
        HeadActions([
          if (canCreate)
            HeadAction(
              icon: Icons.note_add_rounded,
              word: 'Other papers',
              tooltip: 'Another kind of paper',
              choices: [
                for (final (type, words) in [
                  if (_seesBuying) (InvoiceType.purchase, "A supplier's bill"),
                  (InvoiceType.deliveryChallan, 'A delivery slip'),
                  (InvoiceType.proforma, 'A bill before the sale'),
                  if (BackRights.of(context, listen: false).took &&
                      pageIsOpen(context, AppRoutes.returns))
                    (InvoiceType.debitNote, 'Goods go back to a supplier'),
                ])
                  (
                    words,
                    // By itself that was only a paper: nothing left the stock, and
                    // the shop still owed for it.
                    () => type == InvoiceType.debitNote
                        ? chooseWhoseVan(context)
                        : Navigator.pushNamed(
                            context,
                            AppRoutes.createInvoice,
                            arguments: <String, dynamic>{'type': type},
                          ),
                  ),
              ],
            ),
          if (pageIsOpen(context, AppRoutes.billingReports))
            HeadAction(
              icon: Icons.bar_chart_rounded,
              word: 'Report',
              tooltip: 'Bills and payments',
              onTap: () =>
                  Navigator.pushNamed(context, AppRoutes.billingReports),
            ),
        ]),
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
          if (!noneYet) _filters(papers),
          Expanded(
            child: RefreshIndicator(
              color: AppTheme.primary(context),
              onRefresh: _onRefreshInvoices,
              child: _buildInvoiceScrollable(
                context,
                billing: billing,
                waiting: waiting,
                noneYet: noneYet,
                papers: papers,
                invoices: invoices,
                sym: sym,
                canCreate: canCreate,
              ),
            ),
          ),
        ],
      ),
      // One button that shines. An empty list has its own.
      floatingActionButton:
          canCreate && !noneYet && (invoices.isNotEmpty || !_showsAll(papers))
          ? FloatingActionButton.extended(
              onPressed: () =>
                  Navigator.pushNamed(context, AppRoutes.createInvoice),
              icon: const Icon(Icons.add_rounded),
              label: const Text('New bill'),
            )
          : null,
    );
  }

  Widget _buildInvoiceScrollable(
    BuildContext context, {
    required BillingProvider billing,
    required bool waiting,
    required bool noneYet,
    required List<InvoiceModel> papers,
    required List<InvoiceModel> invoices,
    required String sym,
    required bool canCreate,
  }) {
    final hPad = Responsive.horizontalPadding(context);

    // Room under the last card for the button, which otherwise sat on top of it.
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
          noneYet
              ? EmptyStateWidget(
                  icon: Icons.receipt_long_rounded,
                  title: 'No bills yet',
                  subtitle: 'Make your first bill. It will show here.',
                  buttonText: canCreate ? 'New bill' : null,
                  onButtonPressed: canCreate
                      ? () => Navigator.pushNamed(
                          context,
                          AppRoutes.createInvoice,
                        )
                      : null,
                )
              : _nothing(papers),
        ],
      );
    }

    return Records<InvoiceModel>(
      // The totals are for every bill of the chosen kind. Over a list of only
      // the late ones they would be read as the total of the late ones.
      head: _show == _Show.all && _searchQuery.isEmpty
          ? _buildTotals(billing, sym)
          : null,
      records: invoices,
      idOf: (invoice) => invoice.id,
      opensFirst: true,
      // An unfinished one opens the page to write on.
      offers: (invoice) => !invoice.isDraft,
      onOpen: (invoice) => _open(context, invoice),
      columns: _columns(sym),
      top: 4,
      bottom: bottomPad,
      card: (context, invoice) => _InvoiceCard(
        invoice: invoice,
        symbol: sym,
        isNamed: _typeFilter == null,
      ),
    );
  }

  /// Whether an empty list offers to show more.
  bool _showsAll(List<InvoiceModel> papers) =>
      _searchQuery.isEmpty ||
      papers.any((i) => invoiceMatchesSearch(i, _searchQuery));

  /// Nothing here. When it is among the others, one tap shows it.
  Widget _nothing(List<InvoiceModel> papers) {
    final others = _searchQuery.isEmpty
        ? 0
        : papers.where((i) => invoiceMatchesSearch(i, _searchQuery)).length;
    return EmptyStateWidget(
      icon: Icons.search_off_rounded,
      title: _searchQuery.isEmpty ? 'None of these' : 'No bill found',
      subtitle: others > 0
          ? 'There ${others == 1 ? 'is one' : 'are $others'} among the others.'
          : _searchQuery.isEmpty
          ? 'There is no such bill now.'
          : 'Try the name, the phone number, the number of the bill or an '
                'amount.',
      buttonText: others > 0
          ? 'Show ${others == 1 ? 'it' : 'them'}'
          : _searchQuery.isEmpty
          ? 'Show all'
          : null,
      onButtonPressed: () => setState(() {
        _show = _Show.all;
        _typeFilter = null;
      }),
    );
  }

  List<RecordColumn<InvoiceModel>> _columns(String sym) => [
    RecordColumn(
      switch (_typeFilter) {
        InvoiceType.purchase || InvoiceType.debitNote => 'Supplier',
        // Suppliers stand among them, for who may see their bills.
        null when _seesBuying => 'Name',
        _ => 'Customer',
      },
      flex: 3,
      by: (i) => i.partyName.trim().toLowerCase(),
      cell: (context, i) {
        final name = billNameOf(i);
        return NameCell(
          name,
          picture: _pictureOf(i, size: 36),
          line: [
            if (_typeFilter == null && i.isPurchase) paperNameOf(i.invoiceType),
            if (!Records.roomFor(context, 760)) ...[
              if (i.invoiceNumber.isNotEmpty) i.invoiceNumber,
              AppDates.shortDay.format(i.invoiceDate),
            ],
          ].join(', '),
        );
      },
    ),
    RecordColumn(
      'Number',
      width: 104,
      from: 760,
      by: (i) => i.invoiceNumber,
      cell: (_, i) => TextCell(i.invoiceNumber),
    ),
    RecordColumn(
      'Date',
      width: 100,
      from: 760,
      by: (i) => i.invoiceDate,
      cell: (_, i) => TextCell(AppDates.day.format(i.invoiceDate)),
    ),
    RecordColumn(
      'Pay by',
      width: 100,
      from: 1060,
      by: (i) => i.dueDate,
      cell: (_, i) => TextCell(
        _due(i) > 0 && i.hasPayDay ? AppDates.day.format(i.dueDate) : '',
      ),
    ),
    RecordColumn(
      'State',
      width: 128,
      by: _stateOf,
      cell: (context, i) => _badge(context, i),
    ),
    RecordColumn(
      'Left to pay',
      width: 112,
      end: true,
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
      cell: (_, i) =>
          FigureCell(Money.withSymbol(sym, i.grandTotal), strong: false),
    ),
  ];

  /// Not the stored amount: a draft and a cancelled bill still carry what they
  /// would ask for, and nobody owes it.
  static double _due(InvoiceModel invoice) => invoice.outstanding;

  /// The letter of a name. Somebody who came in off the street has none, and "W" for
  /// "Walk-in" looked like a customer.
  static Widget _pictureOf(InvoiceModel bill, {double size = 40}) {
    final name = billNameOf(bill);
    return isWalkIn(bill)
        ? ToyBlock(
            icon: Icons.directions_walk_rounded,
            color: AppTheme.primaryColor,
            size: size,
          )
        : LetterBlock(name, size: size);
  }

  /// How it stands, in a word or two. A paper that nobody pays only says what it is.
  static String _stateOf(InvoiceModel bill) => switch (billStateOf(bill)) {
    BillState.paper => paperTitleOf(bill),
    _ => billStateWords(bill),
  };

  static Widget _badge(BuildContext context, InvoiceModel bill) => StatusBadge(
    _stateOf(bill),
    color: switch (billStateOf(bill)) {
      BillState.paid => AppTheme.success(context),
      BillState.late => AppTheme.danger(context),
      BillState.partly || BillState.notPaid => AppTheme.warning(context),
      BillState.notFinished => AppTheme.indigo(context),
      BillState.cancelled || BillState.paper => AppTheme.textSec(context),
    },
  );

  /// An unfinished one opens where somebody stopped writing.
  static void _open(BuildContext context, InvoiceModel invoice) {
    final user = context.read<AuthProvider>().currentUser;
    if (invoice.isDraft &&
        (user?.hasPermission(AppPermissions.createInvoices) ?? false)) {
      Navigator.pushNamed(
        context,
        AppRoutes.createInvoice,
        arguments: <String, dynamic>{
          'draftId': invoice.id,
          'type': invoice.invoiceType,
        },
      );
      return;
    }
    openRecord(
      context,
      AppRoutes.invoiceDetail,
      arguments: invoice.id,
      id: invoice.id,
    );
  }

  /// What is still to come in, or with supplier bills chosen, to go out. The same
  /// number as on "Who owes": with old balances, and without the money the shop
  /// holds for somebody.
  ///
  /// The sums of the whole shop are for those who may see its reports.
  Widget? _buildTotals(BillingProvider billing, String sym) {
    final user = context.read<AuthProvider>().currentUser;
    if (!(user?.hasPermission(AppPermissions.viewReports) ?? false)) {
      return null;
    }
    final buying = _typeFilter == InvoiceType.purchase;
    if (_typeFilter != null && !buying && _typeFilter != InvoiceType.sales) {
      return null;
    }
    var paid = 0.0;
    for (final i in billing.invoices) {
      if (i.isDraft || i.isCancelled) continue;
      if (buying ? i.isPurchase : i.isSales) paid += i.amountPaid;
      // Money that was handed back for returned goods.
      if (!buying && i.isCreditNote) paid -= i.amountPaid;
    }
    return _Totals(
      symbol: sym,
      label: buying ? 'To pay' : 'To collect',
      left: oweBook(
        context,
        side: buying ? KhataSide.supplier : KhataSide.customer,
      ).total,
      paid: paid,
    );
  }

  /// One line on a computer, two on a phone: search with the kind of paper, and what
  /// is asked about them.
  Widget _filters(List<InvoiceModel> papers) {
    final waiting = papers.where((bill) => bill.isDraft).length;
    final desk = Desk.of(context);
    final kind = _kinds.firstWhere((kind) => kind.$2 == _typeFilter).$1;
    final kinds = PopupMenuButton<(String, InvoiceType?)>(
      key: const Key('bills-kind'),
      tooltip: 'What kind of paper',
      onSelected: (kind) => setState(() => _typeFilter = kind.$2),
      itemBuilder: (_) => [
        for (final kind in _kinds)
          CheckedPopupMenuItem(
            value: kind,
            checked: kind.$2 == _typeFilter,
            child: Text(kind.$1),
          ),
      ],
      child: desk
          ? MenuChoice(kind)
          : Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: AppTheme.primaryTint(context),
                borderRadius: BorderRadius.circular(AppTheme.radiusMD),
              ),
              child: Icon(
                Icons.filter_list_rounded,
                color: AppTheme.primaryText(context),
              ),
            ),
    );
    final search = TextField(
      controller: _searchController,
      style: TextStyle(color: AppTheme.textPri(context)),
      decoration: InputDecoration(
        hintText: 'Name, number or amount',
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
      ),
      onChanged: (v) => setState(() => _searchQuery = v.trim()),
    );
    return ListTools(
      search: desk
          ? search
          : Row(
              children: [
                Expanded(child: search),
                const SizedBox(width: 8),
                kinds,
              ],
            ),
      chips: [
        // On a phone the menu is only a picture, so what was chosen stands here.
        if (!desk && _typeFilter != null)
          InputChip(
            label: Text(kind),
            onDeleted: () => setState(() => _typeFilter = null),
            deleteButtonTooltipMessage: 'All papers again',
          ),
        for (final show in _Show.values)
          ChoiceChip(
            key: Key('bills-${show.name}'),
            label: Text(
              // Somebody was called away and has to come back to these.
              show == _Show.notFinished && waiting > 0
                  ? '$waiting not finished'
                  : show.label,
            ),
            selected: _show == show,
            onSelected: (_) => setState(() => _show = show),
          ),
      ],
      end: desk ? kinds : null,
    );
  }
}

/// What is still to be paid, and how much of it all has been paid.
class _Totals extends StatelessWidget {
  const _Totals({
    required this.symbol,
    required this.label,
    required this.left,
    required this.paid,
  });

  final String symbol;
  final String label;
  final double left;
  final double paid;

  @override
  Widget build(BuildContext context) {
    final billed = left + paid;
    final words = TextStyle(
      fontSize: 13,
      height: 1.35,
      color: AppTheme.textSec(context),
    );
    final open = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: words.copyWith(fontWeight: FontWeight.w600)),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            Money.withSymbol(symbol, left),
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
              children: [open, const SizedBox(height: 10), progress],
            )
          : Row(
              children: [
                open,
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

  /// Bills of customers and of suppliers stand in one list.
  final bool isNamed;

  const _InvoiceCard({
    required this.invoice,
    required this.symbol,
    required this.isNamed,
  });

  @override
  Widget build(BuildContext context) {
    final name = billNameOf(invoice);
    final left = _InvoiceListScreenState._due(invoice);
    final total = Money.withSymbol(symbol, invoice.grandTotal);
    // What is still to come stands in front. Of a paid bill, what it was.
    final open = left > 0;
    return RecordCard(
      leading: _InvoiceListScreenState._pictureOf(invoice),
      title: name,
      subtitle: [
        if (isNamed && invoice.isPurchase) paperNameOf(invoice.invoiceType),
        if (invoice.invoiceNumber.isNotEmpty) invoice.invoiceNumber,
        AppDates.day.format(invoice.invoiceDate),
      ].join(', '),
      amount: open ? Money.withSymbol(symbol, left) : total,
      amountColor: open ? AppTheme.danger(context) : null,
      note: !open
          ? null
          : left < invoice.grandTotal - 0.01
          ? 'left of $total'
          : 'to pay',
      badges: [_InvoiceListScreenState._badge(context, invoice)],
      onTap: () => _InvoiceListScreenState._open(context, invoice),
    );
  }
}
