import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../models/invoice_model.dart';
import '../../models/khata_model.dart';
import '../../models/user_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/billing_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/khata_provider.dart';
import '../../providers/pos_sync_provider.dart';
import '../../providers/shop_day_provider.dart';
import '../../services/khata_service.dart';
import '../../utils/khata.dart';
import '../../utils/owe_round.dart';

/// Every bill this device knows of, those made without internet among them.
///
/// The same list again while nothing changed, so that what is worked out from it
/// is worked out once.
List<InvoiceModel> allBills(BuildContext context, {bool listen = true}) {
  final bills = listen
      ? context.watch<BillingProvider>().invoices
      : context.read<BillingProvider>().invoices;
  final sync = listen
      ? context.watch<PosSyncProvider?>()
      : context.read<PosSyncProvider?>();
  final waiting = sync?.waiting ?? const <WaitingSale>[];
  if (waiting.isEmpty) return bills;
  final joined = _joined;
  if (joined != null &&
      identical(joined.$1, bills) &&
      identical(joined.$2, waiting)) {
    return joined.$3;
  }
  final all = [...bills, for (final w in waiting) w.invoice];
  _joined = (bills, waiting, all);
  return all;
}

(List<InvoiceModel>, List<WaitingSale>, List<InvoiceModel>)? _joined;

final _none = KhataProvider();

/// The khatas of the shop. Without any around, a page still has the bills.
KhataProvider khatasOf(BuildContext context, {bool listen = true}) =>
    (listen
        ? context.watch<KhataProvider?>()
        : context.read<KhataProvider?>()) ??
    _none;

/// How everybody stands: what each owes, for what, and since when.
OweBook oweBook(
  BuildContext context, {
  KhataSide side = KhataSide.customer,
  bool listen = true,
}) {
  return khatasOf(
    context,
    listen: listen,
  ).book(allBills(context, listen: listen), side: side);
}

/// The khata of one person, with what still waits on this device.
KhataView khataView(
  BuildContext context,
  String partyId, {
  KhataSide side = KhataSide.customer,
  bool listen = true,
}) {
  return khatasOf(context, listen: listen).viewOf(
    partyId,
    invoices: allBills(context, listen: listen),
    side: side,
  );
}

/// What money from [party] can be used for. A name that was only typed on a bill
/// is nobody the shop knows, and many are called "Walk-in": then it is for the one
/// bill they came with.
KhataView viewToPay(
  BuildContext context,
  KhataParty party, {
  String billId = '',
  bool listen = true,
}) => party.id.isNotEmpty
    ? khataView(context, party.id, side: party.side, listen: listen)
    : KhataView(
        papers: [
          for (final bill in khataView(
            context,
            party.name.trim(),
            side: party.side,
            listen: listen,
          ).papers)
            if (bill.id == billId) bill,
        ],
        khata: null,
        receipts: const [],
      );

/// [bill] as it is printed or sent: with what else they owe at its foot, when the
/// shop wants that.
InvoiceModel withOldDues(BuildContext context, InvoiceModel bill) {
  final settings = context.read<BillingSettingsProvider>().settings;
  if (!settings.showDuesOnBill ||
      !bill.isSales ||
      bill.isDraft ||
      bill.isCancelled ||
      bill.customerId.isEmpty ||
      !KhataRights.of(context, listen: false).see) {
    return bill;
  }
  final khata = khataView(context, bill.customerId, listen: false);
  // Without this bill: a sale of a moment ago may be among them, or not yet.
  return bill.copyWith(
    owedBefore: owes(
      bills: khata.bills.where((b) => b.id != bill.id),
      khata: khata.khata,
    ),
  );
}

/// "Ask Ramesh", for what somebody may not do.
String askOwner(BuildContext context) => context.read<AuthProvider>().askOwner;

/// What somebody may do with money. Asked in one place, so that a key is not
/// shown on one page and refused on the next.
class KhataRights {
  const KhataRights._(this._user);

  factory KhataRights.of(BuildContext context, {bool listen = true}) =>
      KhataRights._(
        listen
            ? context.watch<AuthProvider>().currentUser
            : context.read<AuthProvider>().currentUser,
      );

  final UserModel? _user;

  bool _has(String permission) => _user?.hasPermission(permission) ?? false;

  /// Bills, and with them what people owe.
  bool get see => _has(AppPermissions.viewInvoices);
  bool get take => see && _has(AppPermissions.recordPayments);

  /// Everybody who owes, in one list. A single khata opens without it, or nobody
  /// at the counter could take the money.
  bool get seeWhoOwes =>
      see &&
      (_has(AppPermissions.viewCreditControl) ||
          _has(AppPermissions.viewReports));

  /// The khata of a supplier says what the goods cost. That stays in the owner's
  /// cupboard.
  bool seeSide(KhataSide side) =>
      see && (side == KhataSide.customer || (_user?.seesCosts ?? false));
  bool takeSide(KhataSide side) => take && seeSide(side);

  /// Strike a slip through, and let go more than [mostToLetGo].
  bool get correct => see && _has(AppPermissions.editInvoices);

  /// Write down what stood in the paper book.
  bool writeOld(KhataSide side) =>
      seeSide(side) &&
      _has(
        side == KhataSide.customer
            ? AppPermissions.editCustomers
            : AppPermissions.editVendors,
      );

  /// A helper may round off, not give away. The rules hold the same number.
  static const double mostToLetGo = 10;
}

/// The till shift that is open for whoever is signed in, so that the evening's
/// count knows of money taken for an old bill. Home has asked for the open ones
/// already; all shifts would be two hundred.
String openShiftOf(BuildContext context) {
  final user = context.read<AuthProvider>().currentUser;
  if (user == null) return '';
  return context.read<ShopDayProvider?>()?.shiftFor(user.uid) ?? '';
}

/// How old the money is that people owe, from green to red, for a bar in parts.
List<({String name, double value, Color color, IconData icon})> ageParts(
  BuildContext context,
  Map<DebtAge, double> ages,
) {
  final colors = [
    AppTheme.success(context),
    AppTheme.warning(context).withValues(alpha: .6),
    AppTheme.warning(context),
    AppTheme.danger(context),
  ];
  return [
    for (final age in DebtAge.values)
      (
        name: age.label,
        value: ages[age] ?? 0,
        color: colors[age.index],
        icon: Icons.schedule_rounded,
      ),
  ];
}
