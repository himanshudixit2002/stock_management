import '../models/drawer_move_model.dart';
import '../models/expense_model.dart';
import '../models/invoice_model.dart';
import '../models/khata_model.dart';
import '../models/pos_cart.dart' show roundMoney;
import '../models/register_session_model.dart';
import 'cash_drawer.dart';
import 'shop_money.dart';

/// What a shift took, and what the drawer should therefore hold.
class RegisterTally {
  const RegisterTally({
    required this.openingFloat,
    required this.cashTakings,
    required this.otherTakings,
    required this.creditSales,
    required this.salesTotal,
    required this.refundTotal,
    required this.invoiceCount,
    required this.takingsByMethod,
    required this.movementTotal,
    required this.expectedCash,
    this.drawer,
  });

  final double openingFloat;

  /// Payments taken in cash, net of cash refunds.
  final double cashTakings;

  /// Payments taken by every other method.
  final double otherTakings;

  /// Rung up but not paid — a credit sale leaves the drawer alone.
  final double creditSales;

  /// Face value of the shift's sales documents.
  final double salesTotal;

  /// Value refunded through credit notes rung up on this shift.
  final double refundTotal;

  final int invoiceCount;

  /// Takings keyed by payment method, in the spelling the tills used.
  final Map<String, double> takingsByMethod;

  /// All other cash: to suppliers, for expenses, taken home, change put in.
  final double movementTotal;

  /// Float + cash takings + movements. What should be in the drawer.
  final double expectedCash;

  /// The same, line by line.
  final CashDrawer? drawer;

  double get totalTakings => cashTakings + otherTakings;

  /// Counted minus expected: negative is short, positive is over.
  double varianceFor(double countedCash) => countedCash - expectedCash;

  static const RegisterTally empty = RegisterTally(
    openingFloat: 0,
    cashTakings: 0,
    otherTakings: 0,
    creditSales: 0,
    salesTotal: 0,
    refundTotal: 0,
    invoiceCount: 0,
    takingsByMethod: {},
    movementTotal: 0,
    expectedCash: 0,
  );
}

/// Turns a shift's invoices into the figures a cash-up needs.
///
/// Pure and synchronous, and deliberately so: the close screen shows the
/// operator's counted figure first and only then reveals these, so the numbers
/// must be derivable from data already on the device rather than fetched at the
/// moment of reveal.
class RegisterTallyService {
  RegisterTallyService._();

  /// Payment methods that put notes in the drawer.
  ///
  /// Matched loosely on purpose: tills are configured by hand, and "Cash",
  /// "CASH " and "cash on hand" are the same thing to a drawer. An empty method
  /// counts as cash, because that is what an old POS sale with no method
  /// recorded actually was.
  static bool isCashMethod(String method) {
    final normalised = method.trim().toLowerCase();
    if (normalised.isEmpty) return true;
    return normalised.contains('cash');
  }

  /// The shift from the bills and the money of the whole shop.
  ///
  /// The shift belongs to the counter and not to whoever opened it: while no
  /// other counter is open, every bill and all cash of that time are its own.
  /// [all] are all shifts, to know whether one was.
  static RegisterTally tally({
    required RegisterSessionModel session,
    required Iterable<InvoiceModel> invoices,
    Iterable<ExpenseModel> expenses = const [],
    Iterable<DrawerMove> notes = const [],
    Iterable<ReceiptModel> slips = const [],
    Iterable<RegisterSessionModel> all = const [],
    Map<String, bool> told = const {},
  }) {
    // Not saved yet, so nothing can belong to it.
    if (session.id.isEmpty) return RegisterTally.empty;
    final span = DrawerSpan.ofShift(session, all: all, told: told);
    // A day more than needed: the clock of another phone can be behind.
    final from = session.openedAt.subtract(const Duration(days: 1));
    bool near(DateTime at) => at.isAfter(from);
    final drawer = CashDrawer.of(
      span,
      start: session.openingFloat,
      money: shopMoney(
        bills: invoices,
        expenses: expenses,
        shifts: [session],
        notes: notes,
        slips: slips,
        when: near,
      ),
    );

    var creditSales = 0.0;
    var salesTotal = 0.0;
    var refundTotal = 0.0;
    var bills = 0;
    for (final bill in invoices) {
      if (bill.isCancelled || bill.isDraft || !near(bill.invoiceDate)) continue;
      if (!bill.isSales && !bill.isCreditNote) continue;
      final here = span.holds(
        MoneyMove(
          id: bill.id,
          at: bill.invoiceDate,
          what: MoneyFor.bill,
          amount: bill.grandTotal,
          way: '',
          by: bill.createdBy,
          counter: bill.registerSessionId,
        ),
      );
      if (here != true) continue;
      if (bill.isCreditNote) {
        // Goods coming back, and no bill.
        refundTotal += bill.grandTotal;
      } else {
        bills++;
        salesTotal += bill.grandTotal;
        creditSales += bill.outstanding;
      }
    }

    double paid(bool cash) => drawer.byWay.entries.fold(
      0.0,
      (sum, e) => isCashMethod(e.key) == cash ? sum + e.value : sum,
    );
    final cashTakings = paid(true);
    return RegisterTally(
      openingFloat: session.openingFloat,
      cashTakings: cashTakings,
      otherTakings: paid(false),
      creditSales: roundMoney(creditSales),
      salesTotal: roundMoney(salesTotal),
      refundTotal: roundMoney(refundTotal),
      invoiceCount: bills,
      takingsByMethod: drawer.byWay,
      movementTotal: roundMoney(drawer.change - cashTakings),
      expectedCash: drawer.shouldBe ?? session.openingFloat,
      drawer: drawer,
    );
  }
}
