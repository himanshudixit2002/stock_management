import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/stock_transaction_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/billing_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/stock_provider.dart';
import '../../providers/product_provider.dart';
import '../../utils/desk.dart';
import '../../utils/invoice_search.dart';
import '../../utils/responsive.dart';
import '../../widgets/app_bar_title_row.dart';
import '../../widgets/desk/record_pane.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/animated_list_item.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/record_card.dart';
import '../../widgets/records.dart';
import '../../widgets/shimmer_loading.dart';
import '../../widgets/provider_error_banner.dart';
import '../../utils/debouncer.dart';
import '../../utils/dialogs.dart';
import '../../widgets/scroll_to_top_button.dart';
import '../../utils/date_formats.dart';
import '../inventory/widgets/panel_table.dart';
import 'stock_words.dart';

class TransactionHistoryScreen extends StatefulWidget {
  const TransactionHistoryScreen({super.key});

  @override
  State<TransactionHistoryScreen> createState() =>
      _TransactionHistoryScreenState();
}

class _TransactionHistoryScreenState extends State<TransactionHistoryScreen> {
  TransactionType? _typeFilter;
  final _searchCtrl = TextEditingController();
  String _searchQuery = '';
  final _searchDebounce = Debouncer();
  final _scrollController = ScrollController();

  /// Called what the cards call them.
  static const List<(String, TransactionType?)> _kinds = [
    ('All', null),
    ('Came in', TransactionType.stockIn),
    ('Went out', TransactionType.stockOut),
    ('Damaged', TransactionType.damage),
    ('Moved', TransactionType.transfer),
    ('Corrected', TransactionType.adjustment),
    ('Kept aside', TransactionType.hold),
    ('Put back', TransactionType.holdRelease),
  ];

  @override
  void dispose() {
    _searchDebounce.cancel();
    _searchCtrl.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    _searchDebounce.run(() {
      if (mounted) setState(() => _searchQuery = value);
    });
  }

  Future<void> _onRefreshTransactions() async {
    final cid = context.read<ProductProvider>().companyId;
    if (cid.isEmpty) return;
    context.read<StockProvider>().initialize(companyId: cid);
    await Future<void>.delayed(const Duration(milliseconds: 350));
  }

  @override
  Widget build(BuildContext context) {
    final stockProvider = context.watch<StockProvider>();
    // Everything, and not only the days last chosen in Reports.
    final transactions = stockProvider.history;

    final filtered = transactions.where((t) {
      if (_typeFilter != null && t.type != _typeFilter) return false;
      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        return t.productName.toLowerCase().contains(q) ||
            t.location.toLowerCase().contains(q) ||
            t.userName.toLowerCase().contains(q) ||
            t.reason.toLowerCase().contains(q) ||
            // And as it stands on the card: "Bill INV-0006" for "INV #INV-0006".
            t.plainReason.toLowerCase().contains(q);
      }
      return true;
    }).toList();

    final desk = Desk.of(context);
    final search = TextField(
      controller: _searchCtrl,
      decoration: InputDecoration(
        hintText: 'Search by product, place or person',
        prefixIcon: const Icon(Icons.search_rounded),
        suffixIcon: _searchQuery.isNotEmpty
            ? IconButton(
                icon: const Icon(Icons.clear_rounded),
                tooltip: 'Clear search',
                onPressed: () {
                  _searchDebounce.cancel();
                  _searchCtrl.clear();
                  setState(() => _searchQuery = '');
                },
              )
            : null,
        isDense: desk,
        contentPadding: desk ? const EdgeInsets.symmetric(vertical: 12) : null,
      ),
      onChanged: _onSearchChanged,
    );
    final chips = [
      for (final (label, type) in _kinds)
        ChoiceChip(
          label: Text(label),
          selected: _typeFilter == type,
          onSelected: (_) => setState(() => _typeFilter = type),
        ),
    ];
    final count = Text(
      filtered.length == 1 ? '1 change' : '${filtered.length} changes',
      style: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w500,
        color: AppTheme.textSec(context),
      ),
    );

    return PageScaffold(
      backgroundColor: AppTheme.bg(context),
      appBar: AppBar(
        title: AppBarTitleRow(
          icon: Icons.history_rounded,
          color: AppTheme.primaryColor,
          title: 'Full History',
        ),
      ),
      body: DeskBody(
        child: LayoutBuilder(
          builder: (context, box) {
            // Across a whole laptop the name and its figure stand too far apart
            // to be read together. A computer has a table.
            final side = desk
                ? Responsive.horizontalPadding(context)
                : math.max(
                    Responsive.horizontalPadding(context),
                    (box.maxWidth - 760) / 2,
                  );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (stockProvider.errorMessage != null)
                  Padding(
                    padding: EdgeInsets.fromLTRB(side, 8, side, 0),
                    child: ProviderErrorBanner(
                      message: stockProvider.errorMessage!,
                      onDismiss: () => stockProvider.clearError(),
                      onRetry: () {
                        final cid = context.read<ProductProvider>().companyId;
                        if (cid.isNotEmpty) {
                          stockProvider.initialize(companyId: cid);
                        }
                      },
                    ),
                  ),
                if (desk)
                  ListTools(
                    search: search,
                    searchWidth: 250,
                    chips: chips,
                    end: count,
                  )
                else ...[
                  Padding(
                    padding: EdgeInsets.fromLTRB(side, 8, side, 4),
                    child: search,
                  ),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: EdgeInsets.symmetric(horizontal: side),
                    child: Row(spacing: 8, children: chips),
                  ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(side, 4, side, 8),
                    child: count,
                  ),
                ],
                Expanded(
                  child: RefreshIndicator(
                    color: AppTheme.primary(context),
                    onRefresh: _onRefreshTransactions,
                    child: _buildTransactionListBody(
                      context,
                      stockProvider: stockProvider,
                      filtered: filtered,
                      side: side,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
      floatingActionButton: ScrollToTopButton(controller: _scrollController),
    );
  }

  Widget _buildTransactionListBody(
    BuildContext context, {
    required StockProvider stockProvider,
    required List<StockTransactionModel> filtered,
    required double side,
  }) {
    if (stockProvider.isLoading && stockProvider.allTransactions.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.symmetric(horizontal: side),
        children: [
          SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.4,
            child: const ShimmerLoading(layout: ShimmerLayout.listTile),
          ),
        ],
      );
    }

    if (filtered.isEmpty) {
      final looking = _typeFilter != null || _searchQuery.isNotEmpty;
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.symmetric(horizontal: side),
        children: [
          SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.45,
            child: EmptyStateWidget(
              icon: Icons.history_rounded,
              title: looking ? 'Nothing found' : 'Nothing yet',
              subtitle: looking
                  ? 'Try another word, or tap All.'
                  : 'Stock that comes in or goes out shows here.',
            ),
          ),
        ],
      );
    }

    if (Desk.of(context)) return _table(filtered);

    // Each day stands once above its changes, not again in every one of them.
    final entries = <Object>[];
    DateTime? day;
    for (final change in filtered) {
      final date = DateUtils.dateOnly(change.date);
      if (date != day) entries.add(day = date);
      entries.add(change);
    }

    return ListView.builder(
      controller: _scrollController,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        side,
        0,
        side,
        24 + MediaQuery.paddingOf(context).bottom,
      ),
      itemCount: entries.length,
      itemBuilder: (context, index) => AnimatedListItem(
        index: index,
        child: switch (entries[index]) {
          final StockTransactionModel change => Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _ChangeCard(change: change),
          ),
          final DateTime date => Padding(
            padding: EdgeInsets.fromLTRB(2, index == 0 ? 4 : 14, 2, 8),
            child: Text(
              dayHeading(date),
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          _ => const SizedBox.shrink(),
        },
      ),
    );
  }
}

extension on _TransactionHistoryScreenState {
  /// Day by day, with what a card says in four lines beside each other. Sorted
  /// by a product or a person the days are gone, so each line has its own.
  Widget _table(List<StockTransactionModel> changes) {
    final bills = _mayOpenBills(context);
    String? billOf(StockTransactionModel t) =>
        bills ? invoiceNumberFromStockReason(t.reason) : null;
    String note(StockTransactionModel t) => switch (billOf(t)) {
      final bill? => 'Bill $bill',
      // "10 box became 240 pcs" is too long for the column of two words.
      null when t.type == TransactionType.unitConversion => t.happened,
      null => t.plainReason,
    };
    String what(StockTransactionModel t) =>
        t.type == TransactionType.unitConversion ? 'new unit' : t.happened;
    return Records<StockTransactionModel>(
      controller: _scrollController,
      top: 4,
      records: changes,
      idOf: (t) => t.id,
      groupOf: (t) => dayHeading(DateUtils.dateOnly(t.date)),
      // The bill behind it, or else the product it happened to.
      onOpen: (t) {
        if (billOf(t) case final bill?) {
          _openBill(context, bill, id: t.id);
          return;
        }
        final product = context.read<ProductProvider>().productById(
          t.productId,
        );
        if (product == null) {
          showInfoSnackBar(context, 'This product is not here any more.');
          return;
        }
        openRecord(
          context,
          AppRoutes.productDetail,
          arguments: product,
          id: t.id,
        );
      },
      columns: [
        RecordColumn(
          'Product',
          flex: 3,
          by: (t) => t.productTitle.toLowerCase(),
          cell: (context, t) => NameCell(
            t.productTitle,
            picture: ProductAvatar(
              look: lookOf(context, t.productId, t.productName),
              size: 36,
            ),
            line: [
              if (!Records.roomFor(context, 750)) AppDates.time.format(t.date),
              if (!Records.roomFor(context, 860)) t.location,
              if (!Records.roomFor(context, 1000)) t.userName,
            ].where((w) => w.isNotEmpty).join(', '),
          ),
        ),
        RecordColumn(
          'When',
          width: 124,
          // Beside an open bill the headings with the days are enough.
          from: 750,
          by: (t) => t.date,
          cell: (_, t) => TextCell(
            '${AppDates.shortDay.format(t.date)}, '
            '${AppDates.time.format(t.date)}',
          ),
        ),
        RecordColumn(
          'What happened',
          width: 116,
          by: what,
          cell: (context, t) =>
              TextCell(what(t)[0].toUpperCase() + what(t).substring(1)),
        ),
        RecordColumn(
          'Place',
          flex: 2,
          from: 860,
          by: (t) => t.location.isEmpty ? null : t.location.toLowerCase(),
          cell: (_, t) => TextCell(t.location),
        ),
        RecordColumn(
          'Who',
          width: 130,
          from: 1000,
          by: (t) => t.userName.isEmpty ? null : t.userName.toLowerCase(),
          cell: (_, t) => TextCell(t.userName),
        ),
        RecordColumn(
          'Why',
          flex: 2,
          by: (t) => note(t).isEmpty ? null : note(t).toLowerCase(),
          cell: (context, t) => TextCell(
            note(t),
            strong: billOf(t) != null,
            color: billOf(t) == null ? null : AppTheme.primary(context),
          ),
        ),
        RecordColumn(
          'How many',
          width: 80,
          end: true,
          by: (t) => t.quantity,
          cell: (context, t) => FigureCell(t.figure, color: t.color(context)),
        ),
      ],
      card: (_, t) => _ChangeCard(change: t),
    );
  }
}

/// Whether this person may open the bill behind a change.
bool _mayOpenBills(BuildContext context) {
  final user = context.watch<AuthProvider>().currentUser;
  final billingOn = context.watch<BillingSettingsProvider>().billingEnabled;
  return billingOn &&
      (user?.hasPermission(AppPermissions.viewInvoices) ?? false);
}

/// [id] is the line of the table the bill opens beside.
void _openBill(BuildContext context, String number, {String? id}) {
  // The movement records the invoice *number*; the detail route takes the
  // document id, so passing the number always opened "invoice not found".
  final invoice = context.read<BillingProvider>().getInvoiceByInvoiceNumber(
    number,
  );
  if (invoice == null) {
    showInfoSnackBar(
      context,
      'Bill $number is not loaded yet. Find it under Billing.',
    );
    return;
  }
  openRecord(
    context,
    AppRoutes.invoiceDetail,
    arguments: invoice.id,
    id: id ?? invoice.id,
  );
}

class _ChangeCard extends StatelessWidget {
  const _ChangeCard({required this.change});

  final StockTransactionModel change;

  @override
  Widget build(BuildContext context) {
    final bill = switch (invoiceNumberFromStockReason(change.reason)) {
      final number? when _mayOpenBills(context) => number,
      _ => null,
    };
    final reason = change.plainReason;
    final facts = [
      if (change.location.isNotEmpty) change.location,
      // The last line says it already.
      if (reason.isNotEmpty && reason != 'Bill $bill') reason,
    ];
    final quiet = TextStyle(
      fontSize: 12.5,
      height: 1.4,
      color: AppTheme.textSec(context),
    );
    return RecordCard(
      leading: ProductAvatar(
        look: lookOf(context, change.productId, change.productName),
      ),
      title: change.productTitle,
      subtitle: [
        AppDates.time.format(change.date),
        if (change.userName.isNotEmpty) change.userName,
      ].join(', '),
      amount: change.figure,
      amountColor: change.color(context),
      note: change.happened,
      // The whole card, not only a line of small letters.
      onTap: bill == null
          ? null
          : () => _openBill(context, bill, id: change.id),
      badges: [
        if (facts.isNotEmpty || bill != null)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // On lines of their own. In one line with the time, a move between
              // two places with long names pushed out who had made it.
              for (final fact in facts) Text(fact, style: quiet),
              if (bill != null)
                Text(
                  'Open bill $bill',
                  style: quiet.copyWith(
                    fontWeight: FontWeight.w600,
                    color: AppTheme.primary(context),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}
