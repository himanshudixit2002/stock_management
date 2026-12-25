import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/motion.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../widgets/desk/record_pane.dart';
import '../../widgets/permission_gate.dart';
import '../../config/theme.dart';
import '../../providers/auth_provider.dart';
import '../../providers/stock_provider.dart';
import '../../providers/product_provider.dart';
import '../../models/stock_transaction_model.dart';
import '../../utils/desk.dart';
import '../../utils/responsive.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/record_card.dart';
import '../../widgets/records.dart';
import '../../widgets/shimmer_loading.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/animated_list_item.dart';
import '../../utils/date_formats.dart';
import '../stock/stock_words.dart';

class ActivityTimelineScreen extends StatefulWidget {
  const ActivityTimelineScreen({super.key});

  @override
  State<ActivityTimelineScreen> createState() => _ActivityTimelineScreenState();
}

class _ActivityTimelineScreenState extends State<ActivityTimelineScreen> {
  final ScrollController _scrollController = ScrollController();
  static const int _pageSize = 30;
  int _visibleCount = _pageSize;
  bool _loadingMore = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_loadingMore) return;
    final maxScroll = _scrollController.position.maxScrollExtent;
    final currentScroll = _scrollController.position.pixels;
    if (currentScroll >= maxScroll - 200) {
      _loadMore();
    }
  }

  void _loadMore() {
    // The rows shown here, with the ones that were taken back. Counted without
    // them, the last ones never came and the wheel at the end kept turning.
    final total = context.read<StockProvider>().history.length;
    if (_visibleCount >= total) return;
    setState(() => _loadingMore = true);
    Future.delayed(const Duration(milliseconds: 300), () {
      if (mounted) {
        setState(() {
          _visibleCount = (_visibleCount + _pageSize).clamp(0, total);
          _loadingMore = false;
        });
      }
    });
  }

  Map<DateTime, List<StockTransactionModel>> _groupByDay(
    List<StockTransactionModel> transactions,
  ) {
    final grouped = <DateTime, List<StockTransactionModel>>{};
    for (final tx in transactions) {
      grouped.putIfAbsent(DateUtils.dateOnly(tx.date), () => []).add(tx);
    }
    return grouped;
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.viewActivityTimeline,
      featureName: 'Activity Timeline',
      child: Builder(builder: _buildContent),
    );
  }

  Future<void> _onRefresh() async {
    final cid = context.read<ProductProvider>().companyId;
    if (cid.isEmpty) return;
    context.read<StockProvider>().initialize(companyId: cid);
    await Future<void>.delayed(const Duration(milliseconds: 350));
  }

  Widget _buildContent(BuildContext context) {
    final stockProvider = context.watch<StockProvider>();
    final allTx = stockProvider.history;
    final isLoading = stockProvider.isLoading;

    return AppScreenScaffold(
      icon: Icons.timeline_rounded,
      title: 'Activity Timeline',
      maxWidth: Desk.of(context) ? 1440 : null,
      isLoading: isLoading && allTx.isEmpty,
      shimmerLayout: ShimmerLayout.listTile,
      isEmpty: !isLoading && allTx.isEmpty,
      emptyState: const EmptyStateWidget(
        icon: Icons.timeline_rounded,
        title: 'Nothing yet',
        subtitle: 'Stock that comes in or goes out shows here.',
      ),
      body: RefreshIndicator(
        color: AppTheme.primary(context),
        onRefresh: _onRefresh,
        child: Desk.of(context)
            ? _table(context, allTx)
            : LayoutBuilder(
                builder: (context, box) => _buildTimeline(
                  allTx,
                  // Across a whole laptop the name and its figure stand too far apart
                  // to be read together.
                  math.max(
                    Responsive.horizontalPadding(context),
                    (box.maxWidth - 760) / 2,
                  ),
                ),
              ),
      ),
    );
  }

  /// Every change in one line, with what a tap shows on a phone.
  Widget _table(BuildContext context, List<StockTransactionModel> changes) {
    final sees =
        context.watch<AuthProvider>().currentUser?.hasPermission(
          AppPermissions.viewProducts,
        ) ??
        false;
    final products = context.watch<ProductProvider>();
    return Records<StockTransactionModel>(
      records: [...changes]..sort((a, b) => b.date.compareTo(a.date)),
      idOf: (t) => t.id,
      groupOf: (t) => dayHeading(t.date),
      top: 4,
      onOpen: !sees
          ? null
          : (t) {
              if (products.productById(t.productId) case final product?) {
                openRecord(
                  context,
                  AppRoutes.productDetail,
                  arguments: product,
                  id: t.id,
                );
              }
            },
      card: (_, t) => _ChangeCard(key: ValueKey(t.id), change: t),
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
              if (!Records.roomFor(context, 700)) t.location,
              if (!Records.roomFor(context, 900)) t.plainReason,
            ].where((w) => w.isNotEmpty).join(', '),
          ),
        ),
        RecordColumn(
          'What happened',
          width: 130,
          by: (t) => t.happened,
          cell: (_, t) =>
              TextCell(t.happened[0].toUpperCase() + t.happened.substring(1)),
        ),
        RecordColumn(
          'How many',
          width: 72,
          end: true,
          by: (t) => t.signedEffect ?? t.quantity,
          cell: (context, t) => FigureCell(t.figure, color: t.color(context)),
        ),
        RecordColumn(
          'Where',
          width: 120,
          from: 700,
          by: (t) => t.location.toLowerCase(),
          cell: (_, t) => TextCell(t.location),
        ),
        RecordColumn(
          'Why',
          flex: 2,
          from: 900,
          by: (t) => t.plainReason.toLowerCase(),
          cell: (context, t) => Tooltip(
            message: t.plainReason,
            child: TextCell(
              [
                t.plainReason,
                t.vendorName,
              ].where((w) => w.isNotEmpty).join(', '),
            ),
          ),
        ),
        RecordColumn(
          'Who',
          width: 120,
          from: 600,
          by: (t) => t.userName.toLowerCase(),
          cell: (_, t) => TextCell(t.userName),
        ),
        RecordColumn(
          'When',
          width: 116,
          by: (t) => t.date,
          cell: (_, t) => TextCell(AppDates.of('d MMM, h:mm a').format(t.date)),
        ),
      ],
    );
  }

  Widget _buildTimeline(List<StockTransactionModel> allTx, double side) {
    final sorted = List<StockTransactionModel>.from(allTx)
      ..sort((a, b) => b.date.compareTo(a.date));
    final visible = sorted.take(_visibleCount).toList();
    final grouped = _groupByDay(visible);
    final days = grouped.keys.toList();

    return ListView.builder(
      controller: _scrollController,
      padding: EdgeInsets.fromLTRB(side, 4, side, 24),
      physics: const AlwaysScrollableScrollPhysics(),
      itemCount: days.length + (_visibleCount < allTx.length ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == days.length) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Center(
              child: SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          );
        }
        final day = days[index];
        return AnimatedListItem(
          index: index,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(2, index == 0 ? 4 : 14, 2, 8),
                child: Text(
                  dayHeading(day),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              for (final tx in grouped[day]!)
                Padding(
                  // An opened card stays open when a new change comes in above.
                  key: ValueKey(tx.id),
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _ChangeCard(change: tx),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// One change. A tap shows the rest of what is known about it.
class _ChangeCard extends StatefulWidget {
  const _ChangeCard({super.key, required this.change});

  final StockTransactionModel change;

  @override
  State<_ChangeCard> createState() => _ChangeCardState();
}

class _ChangeCardState extends State<_ChangeCard> {
  bool _expanded = false;

  /// How long ago, today. Under an earlier day the time on the clock says more.
  static String _when(DateTime date) {
    final now = DateTime.now();
    final ago = now.difference(date);
    if (!DateUtils.isSameDay(date, now)) return AppDates.time.format(date);
    if (ago.inSeconds < 60) return 'just now';
    if (ago.inMinutes < 60) return '${ago.inMinutes} min ago';
    return ago.inHours == 1 ? '1 hour ago' : '${ago.inHours} hours ago';
  }

  @override
  Widget build(BuildContext context) {
    final change = widget.change;
    final card = RecordCard(
      leading: ProductAvatar(
        look: lookOf(context, change.productId, change.productName),
      ),
      title: change.productTitle,
      subtitle: [
        if (change.userName.isNotEmpty) change.userName,
        _when(change.date),
      ].join(', '),
      amount: change.figure,
      amountColor: change.color(context),
      note: change.happened,
      trailing: Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 6, 0),
        child: AnimatedRotation(
          turns: _expanded ? 0.5 : 0,
          duration: const Duration(milliseconds: 200),
          child: Icon(
            Icons.expand_more_rounded,
            size: 20,
            color: AppTheme.iconMute(context),
          ),
        ),
      ),
      footer: _expanded ? _facts(context) : null,
      onTap: () => setState(() => _expanded = !_expanded),
    );
    if (reduceMotion(context)) return card;
    return AnimatedSize(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: card,
    );
  }

  Widget _facts(BuildContext context) {
    final change = widget.change;
    final reason = change.plainReason;
    final facts = [
      if (change.location.isNotEmpty) ('Where', change.location),
      if (reason.isNotEmpty) ('Why', reason),
      if (change.vendorName.isNotEmpty) ('Supplier', change.vendorName),
      ('When', AppDates.dayTime.format(change.date)),
    ];
    return Padding(
      // As far from the edge as the words above stand from the other one.
      padding: const EdgeInsets.only(right: 10),
      child: Column(
        children: [
          for (final (label, value) in facts) ...[
            Divider(height: 17, color: AppTheme.dividerC(context)),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 76,
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 13.5,
                      color: AppTheme.textTer(context),
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    value,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
