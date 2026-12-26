import 'package:flutter/material.dart';

import '../../../config/feature_visibility.dart';
import '../../../config/permissions.dart';
import '../../../config/routes.dart';
import '../../../models/expense_model.dart';
import '../../../models/khata_model.dart';
import '../../../models/money_move_model.dart';
import '../../../services/khata_service.dart';
import '../../../utils/dialogs.dart';
import '../../../widgets/desk/record_pane.dart';
import '../../../widgets/khata/khata_data.dart';
import '../../../widgets/khata/khata_sheets.dart';

/// What stands behind an amount of money, to be opened from its line: the slip of
/// the khata, the bill, or the expense.
///
/// The same from every list of money, so that a line that opens in the Day book
/// opens in the payments and in the drawer too.
class MoneyDoor {
  const MoneyDoor._({
    required this.bills,
    required this.suppliers,
    required this.expenses,
  });

  factory MoneyDoor.of(BuildContext context) {
    final vis = FeatureVisibility.watch(context);
    return MoneyDoor._(
      bills: vis.allowsId('invoices'),
      suppliers: KhataRights.of(context).seeSide(KhataSide.supplier),
      expenses:
          vis.has(AppPermissions.manageExpenses) && vis.isOpen('expenses'),
    );
  }

  final bool bills;
  final bool suppliers;

  /// An expense opens in its form, for those who may change it.
  final bool expenses;

  /// Whether there is something behind [move] that this person may see.
  bool opens(MoneyMove move) {
    if (move.what == MoneyFor.supplier && !suppliers) return false;
    if (move.slipId.isNotEmpty || move.billId.isNotEmpty) return bills;
    return move.expenseId.isNotEmpty && expenses;
  }

  /// Opens it: beside the list on a computer, where [id] marks its line.
  void open(
    BuildContext context,
    MoneyMove move, {
    required String id,
    List<ExpenseModel> expenses = const [],
  }) {
    if (!opens(move)) return;
    if (move.slipId.isNotEmpty) {
      _openSlip(context, move.slipId);
    } else if (move.billId.isNotEmpty) {
      final waits = allBills(
        context,
        listen: false,
      ).any((b) => b.id == move.billId && b.hasTemporaryNumber);
      if (waits) {
        showInfoSnackBar(
          context,
          'This bill waits for the internet. Then you can open it.',
        );
        return;
      }
      openRecord(
        context,
        AppRoutes.invoiceDetail,
        arguments: move.billId,
        id: id,
      );
    } else {
      final expense = expenses.where((e) => e.id == move.expenseId).firstOrNull;
      if (expense == null) return;
      openRecord(context, AppRoutes.expenseEditor, arguments: expense, id: id);
    }
  }

  static void _openSlip(BuildContext context, String id) {
    final khatas = khatasOf(context, listen: false);
    if (khatas.receiptById(id) case final slip?) {
      showSlip(context, slip);
      return;
    }
    // Taken without internet: what it paid is worked out from what is open.
    for (final waiting in khatas.waiting) {
      if (waiting.ask.receiptId != id) continue;
      final KhataParty(id: party, :name, :side) = waiting.ask.party;
      final view = khataView(
        context,
        party.isEmpty ? name.trim() : party,
        side: side,
        listen: false,
      );
      final slip = view.receipts.where((r) => r.id == id).firstOrNull;
      if (slip != null) showSlip(context, slip, isWaiting: true);
      return;
    }
  }
}
