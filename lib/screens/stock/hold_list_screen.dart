import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../config/permissions.dart';
import '../../widgets/permission_gate.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/stock_hold_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/stock_provider.dart';
import '../../utils/dialogs.dart';
import '../../utils/responsive.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_bar_title_row.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/record_card.dart';
import 'stock_words.dart';

class HoldListScreen extends StatefulWidget {
  const HoldListScreen({super.key});

  @override
  State<HoldListScreen> createState() => _HoldListScreenState();
}

class _HoldListScreenState extends State<HoldListScreen> {
  String _search = '';

  bool _matches(BuildContext context, StockHoldModel hold) {
    if (_search.isEmpty) return true;
    final q = _search.toLowerCase();
    return hold.productName.toLowerCase().contains(q) ||
        hold.location.toLowerCase().contains(q) ||
        hold.challanNumber.toLowerCase().contains(q) ||
        hold.reason.toLowerCase().contains(q) ||
        hold.sourceId.toLowerCase().contains(q) ||
        // The name that stands on the card.
        customerOfHold(context, hold).toLowerCase().contains(q);
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.viewStockHolds,
      featureName: 'Kept aside',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final stockProvider = context.watch<StockProvider>();
    final all = stockProvider.stockHolds;

    // Group active holds by challan number (the dashboard's organizing key).
    final grouped = <String, List<StockHoldModel>>{};
    for (final hold in stockProvider.activeHolds) {
      if (hold.remainingQuantity <= 0) continue;
      if (!_matches(context, hold)) continue;
      grouped.putIfAbsent(hold.challanNumber.trim(), () => []).add(hold);
    }
    final challanKeys = grouped.keys.toList()
      ..sort((a, b) {
        if (a.isEmpty) return 1;
        if (b.isEmpty) return -1;
        return a.compareTo(b);
      });

    final totalHeld = stockProvider.activeHolds.fold<int>(
      0,
      (sum, hold) => sum + hold.remainingQuantity,
    );
    final activeCount = stockProvider.activeHolds.length;
    final consumedCount = all
        .where((hold) => hold.status == StockHoldStatus.consumed)
        .length;
    final releasedCount = all
        .where((hold) => hold.status == StockHoldStatus.released)
        .length;
    return Scaffold(
      backgroundColor: AppTheme.bg(context),
      appBar: AppBar(
        title: const AppBarTitleRow(
          icon: Icons.lock_clock_rounded,
          color: AppTheme.warningColor,
          title: 'Kept aside',
        ),
      ),
      floatingActionButton: challanKeys.isEmpty && _search.isEmpty
          ? null
          : FloatingActionButton.extended(
              tooltip: 'Keep stock aside',
              onPressed: () =>
                  Navigator.pushNamed(context, AppRoutes.stockHold),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Keep aside'),
            ),
      body: LayoutBuilder(
        builder: (context, box) {
          // Across a whole laptop the name and its figure stand too far apart
          // to be read together.
          final side = math.max(
            Responsive.horizontalPadding(context),
            (box.maxWidth - 760) / 2,
          );
          return Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(side, 8, side, 8),
                child: TextField(
                  decoration: const InputDecoration(
                    hintText: 'Search by name, challan or place',
                    prefixIcon: Icon(Icons.search_rounded),
                  ),
                  onChanged: (value) => setState(() => _search = value.trim()),
                ),
              ),
              Expanded(
                child: challanKeys.isEmpty
                    ? _search.isEmpty
                          ? EmptyStateWidget(
                              icon: Icons.lock_clock_outlined,
                              title: 'Nothing is kept aside',
                              subtitle:
                                  'Keep stock aside with a challan number.',
                              buttonText: 'Keep stock aside',
                              onButtonPressed: () => Navigator.pushNamed(
                                context,
                                AppRoutes.stockHold,
                              ),
                            )
                          : const EmptyStateWidget(
                              icon: Icons.search_off_rounded,
                              title: 'Nothing found',
                              subtitle: 'Try another name or challan.',
                            )
                    : RefreshIndicator(
                        color: AppTheme.primary(context),
                        onRefresh: () async {
                          final cid = context.read<ProductProvider>().companyId;
                          if (cid.isNotEmpty) {
                            context.read<StockProvider>().initialize(
                              companyId: cid,
                            );
                          }
                          await Future<void>.delayed(
                            const Duration(milliseconds: 400),
                          );
                        },
                        child: ListView.builder(
                          // The last card can be scrolled clear of the button,
                          // which stands above the phone's own ones.
                          padding: EdgeInsets.fromLTRB(
                            side,
                            0,
                            side,
                            96 + MediaQuery.paddingOf(context).bottom,
                          ),
                          physics: const AlwaysScrollableScrollPhysics(),
                          itemCount: challanKeys.length + 1,
                          itemBuilder: (context, index) {
                            if (index == 0) {
                              return _Counts(
                                held: totalHeld,
                                items: activeCount,
                                used: consumedCount,
                                freed: releasedCount,
                              );
                            }
                            final challan = challanKeys[index - 1];
                            return FadeSlideIn(
                              index: index,
                              child: _ChallanCard(
                                challan: challan,
                                holds: grouped[challan]!,
                                onUnhold: _openUnholdSheet,
                                onDespatch: _despatchHold,
                                onManageOrder: _manageOrder,
                              ),
                            );
                          },
                        ),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  void _despatchHold(StockHoldModel hold) {
    Navigator.pushNamed(
      context,
      AppRoutes.stockOut,
      arguments: HoldActionArgs(hold: hold),
    );
  }

  void _manageOrder(StockHoldModel hold) {
    if (hold.sourceId.isEmpty) {
      showInfoSnackBar(context, 'Its order was not found.');
      return;
    }
    Navigator.pushNamed(
      context,
      AppRoutes.salesOrderDetail,
      arguments: hold.sourceId,
    );
  }

  Future<void> _openUnholdSheet(StockHoldModel hold) async {
    final user = context.read<AuthProvider>().currentUser;
    if (user == null) return;
    final result = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppTheme.surface(context),
      constraints: Responsive.sheetConstraints(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _UnholdQuantitySheet(hold: hold),
    );
    if (!mounted || result == null) return;
    final ok = await context.read<StockProvider>().releaseStockHoldQuantity(
      holdId: hold.id,
      quantity: result,
      userId: user.uid,
      userName: user.name,
      reason: hold.challanNumber.isEmpty
          ? 'Freed by hand'
          : 'Free challan ${hold.challanNumber}',
    );
    if (!mounted) return;
    if (ok) {
      context.read<ProductProvider>().refreshProductsByIds([hold.productId]);
      HapticFeedback.mediumImpact();
      showInfoSnackBar(context, 'Freed $result ${hold.productName}');
    } else {
      showErrorSnackBar(
        context,
        context.read<StockProvider>().errorMessage ??
            'Could not free the stock.',
      );
    }
  }
}

/// How much is kept aside in all, and the way to let it go.
class _Counts extends StatelessWidget {
  const _Counts({
    required this.held,
    required this.items,
    required this.used,
    required this.freed,
  });

  final int held;
  final int items;
  final int used;
  final int freed;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GlassPanel(
        useContentVariant: true,
        padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
        child: Row(
          children: [
            Expanded(
              child: Wrap(
                spacing: 24,
                runSpacing: 10,
                children: [
                  _figure(context, held, 'kept aside'),
                  _figure(context, items, items == 1 ? 'item' : 'items'),
                  if (used > 0) _figure(context, used, 'used'),
                  if (freed > 0) _figure(context, freed, 'freed'),
                ],
              ),
            ),
            const SizedBox(width: 12),
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 44),
                padding: const EdgeInsets.symmetric(horizontal: 14),
              ),
              onPressed: () =>
                  Navigator.pushNamed(context, AppRoutes.stockRelease),
              child: const Text('Free or send'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _figure(BuildContext context, int value, String label) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        '$value',
        style: AppTheme.display(
          22,
          weight: FontWeight.w700,
          color: AppTheme.textPri(context),
        ),
      ),
      Text(
        label,
        style: TextStyle(fontSize: 12.5, color: AppTheme.textSec(context)),
      ),
    ],
  );
}

/// Everything kept aside on one challan.
class _ChallanCard extends StatelessWidget {
  const _ChallanCard({
    required this.challan,
    required this.holds,
    required this.onUnhold,
    required this.onDespatch,
    required this.onManageOrder,
  });

  final String challan;
  final List<StockHoldModel> holds;
  final void Function(StockHoldModel) onUnhold;
  final void Function(StockHoldModel) onDespatch;
  final void Function(StockHoldModel) onManageOrder;

  @override
  Widget build(BuildContext context) {
    final totalHeld = holds.fold<int>(0, (sum, h) => sum + h.remainingQuantity);
    final fromOrder =
        holds.isNotEmpty &&
        holds.first.sourceType == StockHoldSourceType.salesOrder;
    final customer = holds.isEmpty ? '' : customerOfHold(context, holds.first);
    final title = challan.isEmpty ? 'No challan' : 'Challan $challan';
    final count = holds.length == 1 ? '1 product' : '${holds.length} products';
    // Usually one. It is the order that is sent or cancelled, not its lines.
    final orders = {
      for (final hold in holds)
        if (!hold.isManual) hold.sourceId: hold,
    };

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: RecordCard(
        leading: customer.isEmpty
            ? const ToyBlock(
                icon: Icons.receipt_long_rounded,
                color: AppTheme.warningColor,
                size: 44,
              )
            : LetterBlock(customer),
        title: customer.isEmpty ? title : customer,
        subtitle: customer.isEmpty ? count : '$count, challan $challan',
        badges: [
          if (fromOrder)
            const StatusBadge('Sales order', color: AppTheme.infoColor),
        ],
        amount: '$totalHeld',
        amountColor: AppTheme.warning(context),
        note: 'kept aside',
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final hold in holds) ...[
              Divider(height: 17, color: AppTheme.dividerC(context)),
              _HoldRow(
                hold: hold,
                onUnhold: () => onUnhold(hold),
                onDespatch: () => onDespatch(hold),
              ),
            ],
            for (final hold in orders.values) ...[
              Divider(height: 17, color: AppTheme.dividerC(context)),
              _orderLine(context, hold),
            ],
          ],
        ),
      ),
    );
  }

  Widget _orderLine(BuildContext context, StockHoldModel hold) {
    final gone = orderIsGone(context, hold);
    return Row(
      children: [
        Expanded(
          child: Text(
            gone ? 'Its order is gone.' : 'Send it or cancel it in the order.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        const SizedBox(width: 10),
        OutlinedButton(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, 44),
            padding: const EdgeInsets.symmetric(horizontal: 16),
          ),
          onPressed: () => gone
              ? Navigator.pushNamed(
                  context,
                  AppRoutes.stockRelease,
                  arguments: HoldActionArgs(hold: hold),
                )
              : onManageOrder(hold),
          child: Text(gone ? 'Free or send' : 'Open the order'),
        ),
      ],
    );
  }
}

class _HoldRow extends StatelessWidget {
  const _HoldRow({
    required this.hold,
    required this.onUnhold,
    required this.onDespatch,
  });

  final StockHoldModel hold;
  final VoidCallback onUnhold;
  final VoidCallback onDespatch;

  @override
  Widget build(BuildContext context) {
    final row = Row(
      children: [
        ProductAvatar(
          look: lookOf(context, hold.productId, hold.productName),
          size: 36,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                hold.productName.isEmpty ? unknownProduct : hold.productName,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14.5,
                  height: 1.25,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textPri(context),
                ),
              ),
              Text(
                hold.hasLocation ? hold.location : 'Any place',
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.35,
                  color: AppTheme.textSec(context),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        Text(
          '${hold.remainingQuantity}',
          style: AppTheme.display(
            15.5,
            weight: FontWeight.w700,
            color: AppTheme.textPri(context),
          ),
        ),
      ],
    );
    if (!hold.isManual) return row;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row,
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          spacing: 8,
          children: [
            TextButton(onPressed: onUnhold, child: const Text('Free')),
            OutlinedButton(
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
              onPressed: onDespatch,
              child: const Text('Send'),
            ),
          ],
        ),
      ],
    );
  }
}

class _UnholdQuantitySheet extends StatefulWidget {
  final StockHoldModel hold;

  const _UnholdQuantitySheet({required this.hold});

  @override
  State<_UnholdQuantitySheet> createState() => _UnholdQuantitySheetState();
}

class _UnholdQuantitySheetState extends State<_UnholdQuantitySheet> {
  late final TextEditingController _controller;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: '${widget.hold.remainingQuantity}',
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final qty = int.tryParse(_controller.text.trim());
    if (qty == null || qty <= 0) {
      setState(() => _error = 'Enter a valid quantity');
      return;
    }
    if (qty > widget.hold.remainingQuantity) {
      setState(
        () => _error =
            'Cannot be more than what is kept aside (${widget.hold.remainingQuantity})',
      );
      return;
    }
    Navigator.pop(context, qty);
  }

  @override
  Widget build(BuildContext context) {
    final hold = widget.hold;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppTheme.dividerStrongC(context),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Free stock',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              RecordCard(
                leading: ProductAvatar(
                  look: lookOf(context, hold.productId, hold.productName),
                ),
                title: hold.productName.isEmpty
                    ? unknownProduct
                    : hold.productName,
                subtitle: [
                  hold.hasLocation ? hold.location : 'Any place',
                  if (hold.challanNumber.isNotEmpty)
                    'challan ${hold.challanNumber}',
                ].join(', '),
                amount: '${hold.remainingQuantity}',
                amountColor: AppTheme.warning(context),
                note: 'kept aside',
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _controller,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.done,
                scrollPadding: const EdgeInsets.only(bottom: 100),
                autofocus: true,
                onSubmitted: (_) => _submit(),
                decoration: InputDecoration(
                  labelText: 'How many to free',
                  errorText: _error,
                ),
              ),
              const SizedBox(height: 16),
              ShimmerButton(label: 'Free', onPressed: _submit),
            ],
          ),
        ),
      ),
    );
  }
}
