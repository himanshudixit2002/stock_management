import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../models/invoice_model.dart';
import '../../models/return_model.dart';
import '../../providers/billing_provider.dart';
import '../../providers/return_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/database_service.dart';
import '../../utils/dialogs.dart';
import '../../utils/give_back.dart';
import '../../utils/back_rights.dart';
import '../../utils/sale_refund.dart' show billOfReturn;
import '../../utils/stock_rights.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/khata/khata_data.dart' show askOwner;
import '../../widgets/not_found_state.dart';
import '../../widgets/animations.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/record_card.dart';
import '../../widgets/records.dart' show FigureCell, TextCell;
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../billing/widgets/goods_back_sheet.dart';
import '../orders/widgets/order_kit.dart';
import 'give_back_screen.dart';
import 'returns_list_screen.dart' show ReturnCard;
import 'widgets/gave_form.dart';
import 'widgets/visit_sheet.dart';

class ReturnDetailScreen extends StatelessWidget {
  final String returnId;

  const ReturnDetailScreen({super.key, required this.returnId});

  /// The order it came from, in plain words.
  ///
  /// What is saved with a return names the state twice, says "2 line(s)" and
  /// ends with the id of a document. An old return may have other lines: those
  /// are shown as they are.
  static List<(String, String)> _orderFacts(ReturnModel ret, String symbol) {
    if (ret.relatedOrderId.isEmpty) return const [];
    final lines = ret.relatedOrderSummary
        .split('\n')
        .where((l) => l.isNotEmpty && !l.startsWith('Document ID:'))
        .toList();
    final kind = lines.isEmpty ? '' : lines.first.split(' · ').first;
    final parts = lines.length < 2 ? const <String>[] : lines[1].split(' · ');
    final total = parts.length < 4
        ? null
        : double.tryParse(parts.last.replaceFirst('Total ', ''));
    return [
      if (total == null)
        ('Order', lines.join('\n'))
      else ...[
        ('Order', '$kind, ${parts[1]}'),
        ('Order total', Money.withSymbol(symbol, total)),
        if (lines.length > 2)
          (
            'On that order',
            lines[2]
                .replaceFirst('Lines: ', '')
                .replaceAll(RegExp(r' \(rcvd \d+\)'), ''),
          ),
      ],
      ('Order number', ReturnCard.orderOf(ret)),
    ];
  }

  /// Goods in one of these states do not go back on the shelf.
  static String? _stateOf(ReturnItem item) =>
      switch (item.condition.trim().toLowerCase()) {
        'damaged' => 'Damaged',
        'defective' => 'Not working',
        'expired' => 'Expired',
        'broken' => 'Broken',
        _ => null,
      };

  @override
  Widget build(BuildContext context) {
    final ret = context.watch<ReturnProvider>().getReturnById(returnId);
    if (ret == null) {
      return PageScaffold(
        appBar: AppBar(title: const Text('Return')),
        body: NotFoundState(
          icon: Icons.assignment_return_rounded,
          title: 'Return not found',
          message: 'This return is not here. Someone may have deleted it.',
          onGoBack: () => Navigator.of(context).pop(),
        ),
      );
    }

    if (ret.isPile && ret.takenAt == null) {
      return GiveBackScreen(supplierId: ret.vendorId);
    }
    final symbol = Money.symbolOf(context);
    final kind = ret.type == ReturnType.customerReturn
        ? 'Customer return'
        : 'Went back to the supplier';

    return OrderPage(
      icon: Icons.assignment_return_rounded,
      title: 'Return',
      number: ret.isPile ? '' : orderNumber('RET', ret.id),
      head: OrderHead(
        picture: LetterBlock(ReturnCard.nameOf(ret), size: 52),
        title: ReturnCard.nameOf(ret),
        line: '$kind, ${shortDate(ret.createdAt)}',
        amount: ret.refundAmount > 0
            ? '${ret.type == ReturnType.customerReturn ? 'Refund' : 'Less to pay'} '
                  '${Money.withSymbol(symbol, ret.refundAmount)}'
            : null,
        badges: [
          StatusBadge(
            ret.statusLabel,
            color: ReturnCard.statusColor(context, ret.status),
          ),
        ],
      ),
      goods: OrderGoods(
        lines: [
          for (final item in ret.items)
            OrderLine(
              name: item.productName,
              words: ret.isPile ? item.whyWords() : item.reason,
              note: ret.isPile ? null : _stateOf(item),
              noteColor: AppTheme.warning(context),
              amount: item.unit.isEmpty
                  ? howMany(item.quantity, 'unit')
                  : '${item.quantity} ${item.unit}',
            ),
        ],
        columns: const [
          OrderColumn.name(),
          OrderColumn('Reason', width: 200, end: false),
          OrderColumn('Condition', width: 100, end: false),
          OrderColumn('How many', width: 76),
        ],
        rows: [
          for (final item in ret.items)
            [
              OrderName(item.productName),
              Text(
                ret.isPile
                    ? item.whyWords()
                    : item.reason.isEmpty
                    ? '–'
                    : item.reason,
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.35,
                  color: AppTheme.textSec(context),
                ),
              ),
              TextCell(
                _stateOf(item) ?? 'Good',
                color: _stateOf(item) == null
                    ? null
                    : AppTheme.warning(context),
                strong: _stateOf(item) != null,
              ),
              FigureCell('${item.quantity}'),
            ],
        ],
      ),
      facts: [
        if (ret.takenAt case final day?) ...[
          ('They took it on', AppDates.day.format(day)),
          ('Written down by', ret.takenByName),
          (
            'They gave',
            gaveWords(
              ret,
              symbol: symbol,
              seesCosts: BackRights.of(context).seesCosts,
            ),
          ),
        ] else ...[
          ('Made on', AppDates.day.format(ret.createdAt)),
          ('Made by', ret.createdByName),
        ],
        ('Note', ret.notes),
        ..._orderFacts(ret, symbol),
      ],
      next: _nextStep(context, ret),
    );
  }

  Widget? _nextStep(BuildContext context, ReturnModel ret) {
    final user = context.watch<AuthProvider>().currentUser;
    final canReject =
        user?.hasPermission(AppPermissions.rejectReturns) ?? false;
    final canApprove =
        user?.hasPermission(AppPermissions.approveReturns) ?? false;
    if (ret.isPile) {
      final rights = BackRights.of(context);
      final open = ret.status == ReturnStatus.approved;
      if (!(open && rights.took) && !rights.mayUndo(ret)) return null;
      return open
          ? ShimmerButton(
              label: 'What did they give?',
              onPressed: () => showVisit(context, ret),
            )
          : OutlinedButton(
              onPressed: () => showVisit(context, ret),
              child: const Text('Was this wrong?'),
            );
    }
    switch (ret.status) {
      case ReturnStatus.pending:
        if (!canReject && !canApprove) return null;
        return Row(
          spacing: 12,
          children: [
            if (canReject)
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _rejectReturn(context, ret),
                  icon: const Icon(Icons.close_rounded),
                  label: const Text('Reject'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppTheme.danger(context),
                  ),
                ),
              ),
            if (canApprove)
              Expanded(
                child: ShimmerButton(
                  onPressed: () => _approveReturn(context, ret),
                  icon: Icons.check_rounded,
                  label: 'Approve',
                ),
              ),
          ],
        );
      case ReturnStatus.approved:
        if (!(user?.hasPermission(AppPermissions.processReturns) ?? false)) {
          return null;
        }
        return ShimmerButton(
          onPressed: () => _showProcessDialog(context, ret),
          icon: Icons.inventory_2_rounded,
          label: 'Finish return',
        );
      case ReturnStatus.processed:
      case ReturnStatus.rejected:
        return null;
    }
  }

  /// Why a step did not work. Without a reason it was only a second tap, while
  /// the first is being saved.
  static void _sayWhy(BuildContext context) {
    final reason = context.read<ReturnProvider>().errorMessage;
    if (reason != null) showErrorSnackBar(context, reason);
  }

  Future<void> _approveReturn(BuildContext context, ReturnModel ret) async {
    final updated = ret.copyWith(
      status: ReturnStatus.approved,
      updatedAt: DateTime.now(),
    );
    final success = await context.read<ReturnProvider>().updateReturn(updated);
    if (context.mounted && success) {
      HapticFeedback.mediumImpact();
      showOrderDone(context, message: 'Return approved');
    } else if (context.mounted) {
      _sayWhy(context);
    }
  }

  Future<void> _rejectReturn(BuildContext context, ReturnModel ret) async {
    final confirm = await showConfirmDialog(
      context,
      title: 'Reject this return?',
      message: 'It stays in the list, marked rejected. No stock moves.',
      confirmLabel: 'Reject',
    );
    if (!confirm || !context.mounted) return;
    final updated = ret.copyWith(
      status: ReturnStatus.rejected,
      updatedAt: DateTime.now(),
    );
    final success = await context.read<ReturnProvider>().updateReturn(updated);
    if (context.mounted && success) {
      HapticFeedback.mediumImpact();
      showOrderDone(context, message: 'Return rejected');
    } else if (context.mounted) {
      _sayWhy(context);
    }
  }

  /// The goods were sold with [bill]: they come back together with their money, in
  /// one step. The stock was put right alone before, and the bill still wanted all
  /// of the money.
  Future<void> _finishWithBill(
    BuildContext context,
    ReturnModel ret,
    InvoiceModel bill,
  ) async {
    if (!mayTakeBack(context.read<AuthProvider>().currentUser)) {
      showInfoSnackBar(
        context,
        'Money goes back with these goods, and you may not do that. '
        '${askOwner(context)} to finish this return.',
        duration: const Duration(seconds: 7),
      );
      return;
    }
    await showGoodsBack(context, bill, asked: ret);
  }

  Future<void> _showProcessDialog(BuildContext context, ReturnModel ret) async {
    final sold = ret.type == ReturnType.customerReturn
        ? billOfReturn(ret, context.read<BillingProvider>().invoices)
        : null;
    if (sold != null) return _finishWithBill(context, ret, sold);
    final locations = context.read<SettingsProvider>().locations;
    if (locations.isEmpty) {
      showErrorSnackBar(context, 'Add places in Settings first');
      return;
    }

    String? selectedLocation;
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          // With large letters the words and the field are taller than a phone.
          scrollable: true,
          title: const Text('Finish this return'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                ret.type == ReturnType.customerReturn
                    ? 'The items go back into stock at the place you choose. No '
                          'bill of theirs has them, so nothing is written down '
                          'about money.'
                    : 'The items leave your stock from the place you choose.',
              ),
              if (ret.relatedOrderId.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  ret.type == ReturnType.customerReturn
                      ? 'The customer order will also change to show what came back.'
                      : 'The list they came with then says what you gave back.',
                ),
              ],
              const SizedBox(height: 16),
              OrderPlaceField(
                places: locations,
                place: selectedLocation,
                onPicked: (place) =>
                    setDialogState(() => selectedLocation = place),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(minimumSize: const Size(88, 44)),
              onPressed: selectedLocation != null
                  ? () => Navigator.pop(ctx, selectedLocation)
                  : null,
              child: const Text('Finish'),
            ),
          ],
        ),
      ),
    );

    if (result == null || !context.mounted) return;
    final user = context.read<AuthProvider>().currentUser;
    if (user == null) return;

    final success = await context.read<ReturnProvider>().processReturn(
      returnModel: ret,
      userId: user.uid,
      userName: user.name,
      location: result,
      db: DatabaseService()
        ..setCompanyId(context.read<SettingsProvider>().companyId),
    );

    if (context.mounted && success) {
      final products = context.read<ProductProvider>()..invalidateAnalytics();
      unawaited(
        products.refreshProductsByIds([
          for (final item in ret.items) item.productId,
        ]),
      );
      HapticFeedback.mediumImpact();
      showOrderDone(context, message: 'Return done');
      // The goods moved, but the money may need a hand.
      final note = context.read<ReturnProvider>().errorMessage;
      if (note != null) {
        showInfoSnackBar(context, note, duration: const Duration(seconds: 9));
      }
    } else if (context.mounted) {
      showErrorSnackBar(
        context,
        context.read<ReturnProvider>().errorMessage ?? 'Could not do it',
      );
    }
  }
}
