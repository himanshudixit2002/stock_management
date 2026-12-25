import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../config/feature_visibility.dart';
import '../config/permissions.dart';
import '../models/drawer_move_model.dart';
import '../models/expense_model.dart';
import '../models/khata_model.dart';
import '../models/register_session_model.dart';
import '../providers/auth_provider.dart';
import '../providers/expense_provider.dart';
import '../providers/khata_provider.dart';
import '../providers/register_session_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/shop_day_provider.dart';
import '../services/cash_drawer.dart';
import '../services/register_tally_service.dart';
import '../services/shop_money.dart';
import 'shop_bills.dart';
import 'shop_clock.dart';

/// Loads what the drawer is worked out from, as far as this person may see it.
void loadDrawer(BuildContext context) {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!context.mounted) return;
    final companyId = context.read<SettingsProvider>().companyId;
    if (companyId.isEmpty) return;
    final vis = FeatureVisibility.read(context);
    final shifts = vis.has(AppPermissions.viewRegisterSessions);
    if (shifts) {
      context.read<RegisterSessionProvider?>()?.ensureLoaded(
        companyId: companyId,
      );
    }
    context.read<ShopDayProvider?>()?.ensureLoaded(
      companyId: companyId,
      mayRead: shifts,
    );
    if (seesExpenses(vis)) {
      unawaited(context.read<ExpenseProvider>().ensureLoaded(companyId));
    } else {
      context.read<ShopDayProvider?>()?.askWhatWasPaidOut();
    }
  });
}

bool seesExpenses(FeatureVisibility vis) =>
    vis.has(AppPermissions.viewExpenses) ||
    vis.has(AppPermissions.manageExpenses);

/// The money slips of the khata, with those that still wait on this device.
List<ReceiptModel> watchSlips(BuildContext context) =>
    _withWaiting(context.watch<KhataProvider?>());

/// The same for a button, once.
List<ReceiptModel> readSlips(BuildContext context) =>
    _withWaiting(context.read<KhataProvider?>());

(List<ReceiptModel>, List<WaitingMoney>, List<ReceiptModel>)? _lastSlips;

/// The reports know by the list itself that nothing has changed, so the same two
/// lists give the same list again.
List<ReceiptModel> _withWaiting(KhataProvider? khata) {
  if (khata == null) return const [];
  final sent = khata.receipts, waiting = khata.waiting;
  if (waiting.isEmpty) return sent;
  if (_lastSlips case (
    final s,
    final w,
    final all,
  ) when identical(s, sent) && identical(w, waiting)) {
    return all;
  }
  final here = {for (final r in sent) r.id};
  final all = [
    for (final w in waiting)
      if (!here.contains(w.ask.receiptId)) w.ask.draft(),
    ...sent,
  ];
  _lastSlips = (sent, waiting, all);
  return all;
}

/// Cash that left the drawer without a bill, as far as this person may see it.
List<DrawerMove> watchCashNotes(BuildContext context) =>
    context.watch<ShopDayProvider?>()?.notes ?? const [];

/// The expenses of the shop, or for somebody who may not see them those that were
/// paid out of the drawer.
List<ExpenseModel> _expenses(BuildContext context) =>
    seesExpenses(FeatureVisibility.watch(context))
    ? context.watch<ExpenseProvider>().expenses
    : context.watch<ShopDayProvider?>()?.knownExpenses ?? const [];

/// All money of the shop since [from], for a page that listens.
List<MoneyMove> watchShopMoney(
  BuildContext context, {
  required DateTime from,
  DateTime? until,
}) => shopMoney(
  bills: watchShopBills(context),
  expenses: _expenses(context),
  shifts: context.watch<RegisterSessionProvider?>()?.sessions ?? const [],
  notes: watchCashNotes(context),
  slips: watchSlips(context),
  when: (at) => !at.isBefore(from) && (until == null || at.isBefore(until)),
);

/// Everything [watchAllMoney] was worked out from, and what came of it.
(List<Object>, List<MoneyMove>)? _allMoney;

/// All money of the shop, whenever it was, for the list of payments. The same list
/// again while nothing has changed: it is asked for with every letter somebody
/// types in the search.
List<MoneyMove> watchAllMoney(BuildContext context) {
  final days = context.watch<ShopDayProvider?>();
  final bills = watchShopBills(context);
  final expenses = _expenses(context);
  final shifts =
      context.watch<RegisterSessionProvider?>()?.sessions ??
      const <RegisterSessionModel>[];
  final notes = days?.notes ?? const <DrawerMove>[];
  final before = days?.paidBefore ?? const <DrawerMove>[];
  final slips = watchSlips(context);
  final from = [bills, expenses, shifts, notes, before, slips];
  if (_allMoney case (
    final was,
    final money,
  ) when from.indexed.every((f) => identical(f.$2, was[f.$1]))) {
    return money;
  }
  final money = shopMoney(
    bills: bills,
    expenses: expenses,
    shifts: shifts,
    notes: [...notes, ...before],
    slips: slips,
  );
  _allMoney = (from, money);
  return money;
}

/// What is missing in the sums for somebody who may not see all of it, or null. A
/// sum with a part missing has to say so.
String? missingMoney(BuildContext context) {
  final vis = FeatureVisibility.watch(context);
  final expenses = seesExpenses(vis);
  final shifts = vis.has(AppPermissions.viewRegisterSessions);
  if (expenses && shifts) return null;
  if (shifts &&
      (context.watch<ShopDayProvider?>()?.knowsWhatWasPaidOut ?? false)) {
    return 'Of the shop expenses only those paid out of the drawer are in this. '
        '${context.watch<AuthProvider>().askOwner} if you need to see them all.';
  }
  final what = expenses
      ? 'Cash put in or taken out is'
      : shifts
      ? 'Shop expenses are'
      : 'Shop expenses and cash put in or taken out are';
  return '$what not in this. ${context.watch<AuthProvider>().askOwner} if you '
      'need to see ${expenses ? 'it' : 'them'}.';
}

/// What a shift took and what its drawer should hold.
RegisterTally watchTally(
  BuildContext context,
  RegisterSessionModel shift, {
  Map<String, bool> told = const {},
}) => RegisterTallyService.tally(
  session: shift,
  invoices: watchShopBills(context),
  expenses: _expenses(context),
  notes: watchCashNotes(context),
  slips: watchSlips(context),
  all: context.watch<RegisterSessionProvider?>()?.sessions ?? const [],
  told: told,
);

/// The drawer of a shop without shifts: from the last count until now.
///
/// Never counted before, it begins this morning, and only [startTyped] can say
/// what was in it.
CashDrawer watchDrawer(
  BuildContext context, {
  double? startTyped,
  Map<String, bool> told = const {},
}) {
  final last = context.watch<ShopDayProvider?>()?.lastCount;
  final today = ShopClock.today;
  final since = last?.closedAt ?? today;
  final span = DrawerSpan(
    since: since,
    // Closed after midnight it was still the day before, so a payment that says
    // only "today" was not in it.
    fromDay: last == null
        ? today
        : DateTime(last.day.year, last.day.month, last.day.day + 1),
    told: told,
  );
  return CashDrawer.of(
    span,
    start: last == null ? startTyped : last.stays ?? last.counted,
    money: watchShopMoney(
      context,
      from: ShopClock.dayOf(since).subtract(const Duration(days: 1)),
    ),
  );
}
