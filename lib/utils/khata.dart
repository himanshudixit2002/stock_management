import 'dart:math' as math;

import '../models/invoice_model.dart';
import '../models/khata_model.dart';
import 'date_formats.dart';

// The sums of a khata, without a screen or a database. Everything is counted in
// paise: added up in rupees, ten payments of 33.33 leave a debt nobody can pay.

int toPaise(num rupees) => (rupees * 100).round();
double fromPaise(int paise) => paise / 100;

/// Less than this settles itself. Nobody comes back with 82 paise.
const int _oneRupee = 100;

/// What somebody owes: what is left on their bills and of the balance from the
/// old book, less the money of theirs that is kept. Below nought when the shop
/// holds more of theirs than they owe.
///
/// The one answer to "how much?". [bills] are this person's own: sales for a
/// customer, purchases for a supplier, where it reads "what we owe them".
double owes({required Iterable<InvoiceModel> bills, KhataModel? khata}) {
  var paise = 0;
  for (final bill in bills) {
    paise += toPaise(bill.outstanding);
  }
  if (khata != null) paise += toPaise(khata.oldLeft) - toPaise(khata.kept);
  return fromPaise(paise);
}

/// How one person stands: how much, for what, and since when.
class Owed {
  Owed({
    required this.partyId,
    required this.name,
    required this.phone,
    required this.bills,
    required this.khata,
    DateTime? now,
  }) : total = owes(bills: bills, khata: khata),
       daysLate = bills.fold(0, (a, b) => math.max(a, b.daysLate(now: now))),
       since = _oldest(bills, khata);

  final String partyId;
  final String name;
  final String phone;

  /// The bills that are still open, oldest first.
  final List<InvoiceModel> bills;
  final KhataModel? khata;

  final double total;

  /// Of the bill that is latest. 0 when none is late, or no day was agreed.
  final int daysLate;

  /// The day of the oldest thing that is still open. Null when that is the balance
  /// of the old book, and nobody wrote down from when.
  final DateTime? since;

  bool get owesUs => total >= 0.005;

  int daysOld({DateTime? now}) {
    final day = since;
    if (day == null) return 0;
    return math.max(0, -AppDates.daysUntil(day, now: now));
  }

  /// `3 days late`, `12 days old`, `From the paper book`.
  String ageWords({DateTime? now}) => daysLate > 0
      ? (daysLate == 1 ? '1 day late' : '$daysLate days late')
      : since == null
      ? 'From the paper book'
      : switch (daysOld(now: now)) {
          0 => 'From today',
          1 => 'From yesterday',
          final days => '$days days old',
        };

  /// Who waits longest comes first: whoever is late, then the oldest debt, and an
  /// old book without a day is older than any bill in here.
  static int longestFirst(Owed a, Owed b, {DateTime? now}) {
    final late = b.daysLate.compareTo(a.daysLate);
    if (late != 0) return late;
    if ((a.since == null) != (b.since == null)) return a.since == null ? -1 : 1;
    final old = b.daysOld(now: now).compareTo(a.daysOld(now: now));
    return old != 0 ? old : b.total.compareTo(a.total);
  }

  static DateTime? _oldest(List<InvoiceModel> bills, KhataModel? khata) {
    final first = bills.firstOrNull?.invoiceDate;
    if (khata == null || khata.oldLeft < 0.005) return first;
    final old = khata.oldDate;
    if (old == null || first == null) return old;
    return old.isBefore(first) ? old : first;
  }
}

/// How everybody stands, worked out once from all bills and all khatas.
class OweBook {
  OweBook._(this._byId, this.people)
    : total = fromPaise(
        people.fold(0, (sum, p) => sum + math.max(0, toPaise(p.total))),
      ),
      held = fromPaise(
        people.fold(0, (sum, p) => sum + math.max(0, -toPaise(p.total))),
      );

  factory OweBook.of({
    required Iterable<InvoiceModel> bills,
    Iterable<KhataModel> khatas = const [],
    KhataSide side = KhataSide.customer,
    DateTime? now,
  }) {
    final open = <String, List<InvoiceModel>>{};
    for (final bill in bills) {
      if (side == KhataSide.customer ? !bill.isSales : !bill.isPurchase) {
        continue;
      }
      if (bill.outstanding <= 0) continue;
      (open[keyOf(bill)] ??= []).add(bill);
    }
    final records = {
      for (final k in khatas)
        if (k.side == side) k.partyId: k,
    };
    final byId = <String, Owed>{};
    for (final id in {...open.keys, ...records.keys}) {
      final own = (open[id] ?? <InvoiceModel>[])..sort(_byDay);
      final record = records[id];
      byId[id] = Owed(
        partyId: id,
        name: own.lastOrNull?.partyName.trim() ?? record?.partyName ?? '',
        phone: side == KhataSide.customer
            ? own
                      .map((b) => b.customerPhone.trim())
                      .where((p) => p.isNotEmpty)
                      .lastOrNull ??
                  ''
            : '',
        bills: own,
        khata: record,
        now: now,
      );
    }
    final people = byId.values.where((p) => p.total.abs() >= 0.005).toList()
      ..sort((a, b) => Owed.longestFirst(a, b, now: now));
    return OweBook._(byId, people);
  }

  static final empty = OweBook._(const {}, const []);

  /// A bill made for a name alone, without a record, belongs to that name.
  static String keyOf(InvoiceModel bill) =>
      bill.partyId.isNotEmpty ? bill.partyId : bill.partyName.trim();

  final Map<String, Owed> _byId;

  /// Everybody with something open, who waits longest first.
  final List<Owed> people;

  /// All debts together. Money the shop holds for somebody else is not taken off:
  /// it pays nobody's bill but their own.
  final double total;

  /// Money the shop holds for people who owe nothing.
  final double held;

  Owed? operator [](String partyId) => _byId[partyId];

  double of(String partyId) => _byId[partyId]?.total ?? 0;
}

int _byDay(InvoiceModel a, InvoiceModel b) {
  final day = a.invoiceDate.compareTo(b.invoiceDate);
  return day != 0 ? day : a.createdAt.compareTo(b.createdAt);
}

// --- Spreading money over debts --------------------------------------------

/// One thing that is still to be paid: a bill, or the balance of the old book.
class Debt {
  const Debt({
    required this.billId,
    required this.number,
    required this.day,
    required this.left,
  });

  /// Empty for the old balance.
  final String billId;
  final String number;
  final DateTime? day;

  /// In paise.
  final int left;

  bool get isOld => billId.isEmpty;

  /// What to call it when a customer names it first.
  static const oldBalance = 'old';
  String get key => isOld ? oldBalance : billId;
}

/// Everything one person has open, in the order money pays it: the oldest first,
/// as in law and in every shop. What the customer names comes before that.
List<Debt> openDebts({
  required Iterable<InvoiceModel> bills,
  KhataModel? khata,
  String first = '',
}) {
  final open = bills.where((b) => b.outstanding > 0).toList()..sort(_byDay);
  final debts = [
    for (final b in open)
      Debt(
        billId: b.id,
        number: b.invoiceNumber,
        day: b.invoiceDate,
        left: toPaise(b.outstanding),
      ),
  ];
  final old = toPaise(khata?.oldLeft ?? 0);
  if (old > 0) {
    // The old book is older than any bill here, unless somebody wrote down a
    // later day for it.
    final day = khata!.oldDate;
    var at = 0;
    while (at < debts.length && day != null && debts[at].day!.isBefore(day)) {
      at++;
    }
    debts.insert(at, Debt(billId: '', number: '', day: day, left: old));
  }
  final named = debts.indexWhere((d) => d.key == first);
  if (named > 0) debts.insert(0, debts.removeAt(named));
  return debts;
}

/// What the money does to one debt.
class SpreadLine {
  const SpreadLine(this.debt, this.ways, this.letGo);

  final Debt debt;

  /// Paise by way of paying, kept money first.
  final List<(MoneyWay, int)> ways;
  final int letGo;

  int get paid => ways.fold(0, (all, way) => all + way.$2);
  int get after => debt.left - paid - letGo;
  bool get isTouched => paid > 0 || letGo > 0;
  bool get isDone => after == 0;
}

/// One amount, spread over what somebody owes.
class MoneySpread {
  const MoneySpread._({
    required this.lines,
    required this.kept,
    required this.rounding,
    required this.given,
    required this.keptBefore,
    required this.usedKept,
  });

  /// Every debt, also those the money did not reach.
  final List<SpreadLine> lines;

  /// More than they owe: stays with us, by way of paying.
  final List<(MoneyWay, int)> kept;

  /// Less than a rupee too much. Not worth keeping for anybody.
  final int rounding;
  final int given;
  final int keptBefore;
  final int usedKept;

  int get keptNow => kept.fold(0, (all, way) => all + way.$2);
  int get letGo => lines.fold(0, (all, line) => all + line.letGo);
  int get open => lines.fold(0, (all, line) => all + line.after);

  /// What they owed before this and what they owe after it, as [owes] says it.
  int get before =>
      lines.fold(0, (all, line) => all + line.debt.left) - keptBefore;
  int get after => open - (keptBefore - usedKept + keptNow);
}

/// Spreads [ways] over [debts], from the first to the last.
///
/// Kept money goes first: [freeKept] is theirs, and must not lie in a drawer
/// while their bills are open. [heldKept] is meant for a name slip and stays.
///
/// What is left of the last debt the money reached settles itself when it is
/// under a rupee. [letGo] is let go on top of that. With [keepAll] nothing is
/// paid and all of it is kept: a deposit.
MoneySpread spreadMoney({
  required List<Debt> debts,
  required List<MoneyWay> ways,
  double freeKept = 0,
  double heldKept = 0,
  double letGo = 0,
  bool keepAll = false,
}) {
  final purse = <(MoneyWay, int)>[
    for (final way in ways)
      if (toPaise(way.amount) > 0) (way, toPaise(way.amount)),
  ];
  final given = purse.fold(0, (all, way) => all + way.$2);
  final free = keepAll ? 0 : math.max(0, toPaise(freeKept));
  if (free > 0) purse.insert(0, (const MoneyWay(MoneyWay.advance, 0), free));

  var at = 0;
  final lines = <SpreadLine>[];
  for (final debt in debts) {
    var left = debt.left;
    final paid = <(MoneyWay, int)>[];
    while (!keepAll && left > 0 && at < purse.length) {
      final (way, has) = purse[at];
      final part = math.min(left, has);
      if (part > 0) paid.add((way, part));
      left -= part;
      purse[at] = (way, has - part);
      if (has == part) at++;
    }
    final settles = paid.isNotEmpty && left < _oneRupee;
    lines.add(SpreadLine(debt, paid, settles ? left : 0));
  }

  // Let go only once there is no money left to pay with.
  var mercy = toPaise(letGo);
  for (var i = 0; i < lines.length && mercy > 0; i++) {
    final line = lines[i];
    final part = math.min(line.after, mercy);
    if (part <= 0) continue;
    mercy -= part;
    lines[i] = SpreadLine(line.debt, line.ways, line.letGo + part);
  }

  final rest = [
    for (final (way, has) in purse)
      if (!way.isAdvance && has > 0) (way, has),
  ];
  final over = rest.fold(0, (all, way) => all + way.$2);
  final odd = !keepAll && over > 0 && over < _oneRupee && debts.isNotEmpty;
  final stillFree = purse.isNotEmpty && purse.first.$1.isAdvance
      ? purse.first.$2
      : 0;
  return MoneySpread._(
    lines: lines,
    kept: odd ? const [] : rest,
    rounding: odd ? over : 0,
    given: given,
    keptBefore: math.max(0, toPaise(freeKept)) + toPaise(heldKept),
    usedKept: free > 0 ? free - stillFree : 0,
  );
}

// --- The lines of the page --------------------------------------------------

enum KhataLineKind {
  /// What stood there before the first line of this page.
  forward,

  /// The balance from the paper book.
  old,

  /// Goods on a bill.
  bill,

  /// Money that changed hands for it.
  money,

  /// Goods that came back.
  back,

  /// Money handed back.
  moneyBack,

  /// Let go.
  letGo,
}

/// One line of the khata. Amounts are in paise.
class KhataLine {
  const KhataLine({
    required this.at,
    required this.kind,
    this.gave = 0,
    this.got = 0,
    this.left = 0,
    this.struck = false,
    this.bill,
    this.receipt,
    this.methods = const [],
    this.isUndated = false,
    this.loose = 0,
    int? counts,
  }) : _counts = counts;

  final DateTime at;
  final KhataLineKind kind;

  /// The old book, and nobody wrote down from which day: [at] is only its place on
  /// the page.
  final bool isUndated;

  /// The left hand column: what they took. With a supplier, what we took.
  final int gave;

  /// The right hand column: what they gave for it.
  final int got;

  /// What is left after this line.
  final int left;

  /// Struck through: it was wrong, or cancelled. It stays on the page and counts
  /// for nothing.
  final bool struck;
  final InvoiceModel? bill;
  final ReceiptModel? receipt;

  /// How it was paid, for money that has no [receipt].
  final List<String> methods;

  /// Goods went back for so much, and it was taken off no bill and given to
  /// nobody. It stands in the words of the line and in no column: there it would
  /// look like money, and what is left would not change.
  final int loose;

  /// What it changes when that is not [gave] less [got].
  final int? _counts;
  int get counts => struck ? 0 : (_counts ?? gave - got);

  KhataLine _with(int left, {int? counts}) => KhataLine(
    at: at,
    kind: kind,
    gave: gave,
    got: got,
    left: left,
    struck: struck,
    bill: bill,
    receipt: receipt,
    methods: methods,
    isUndated: isUndated,
    loose: loose,
    counts: counts ?? _counts,
  );
}

/// The khata of one person, oldest line first, with the balance running down the
/// side. The last line says what [owes] says.
///
/// [papers] are their bills, and the notes for goods that went back. [receipts] are
/// theirs as well.
///
/// One "Take money" is one line, however many bills it paid. And one visit is one
/// line: what was paid on the day of a bill stands beside it.
List<KhataLine> khataLines({
  required Iterable<InvoiceModel> papers,
  Iterable<ReceiptModel> receipts = const [],
  KhataModel? khata,
}) {
  final slips = {for (final r in receipts) r.id: r};
  final bills = [
    for (final p in papers)
      if ((p.isSales || p.isPurchase) && !p.isDraft) p,
  ];
  final notes = <String, List<InvoiceModel>>{};
  for (final p in papers) {
    if (!(p.isCreditNote || p.isDebitNote) || p.isDraft || p.isCancelled) {
      continue;
    }
    (notes[p.creditedInvoiceId] ??= []).add(p);
  }
  final lines = <KhataLine>[];

  for (final bill in bills) {
    final moment = _momentOf(bill);
    final total = toPaise(bill.grandTotal);
    if (bill.isCancelled) {
      lines.add(
        KhataLine(
          at: moment,
          kind: KhataLineKind.bill,
          gave: total,
          struck: true,
          bill: bill,
        ),
      );
      continue;
    }
    var sum = total;
    var atOnce = 0;
    final ways = <String>{};
    final place = lines.length;

    var listed = 0;
    for (final p in bill.payments) {
      final amount = toPaise(p.amount);
      listed += amount;
      sum -= amount;
      if (p.method == MoneyWay.advance) continue;
      if (slips.containsKey(ReceiptModel.receiptOf(p.id))) continue;
      if (AppDates.daysUntil(p.date, now: moment) <= 0) {
        atOnce += amount;
        if (p.method.isNotEmpty) ways.add(p.method);
        continue;
      }
      lines.add(
        KhataLine(
          at: p.date,
          kind: KhataLineKind.money,
          got: amount,
          bill: bill,
          methods: [p.method],
        ),
      );
    }

    var forgiven = 0;
    for (final slip in slips.values) {
      if (!slip.stands) continue;
      for (final part in slip.spread) {
        if (part.billId == bill.id) forgiven += toPaise(part.letGo);
      }
    }
    // For goods that came back nothing is let go any more, and nobody paid it: they
    // are worth that much less. The last ones took it with them.
    final back = notes[bill.id] ?? const <InvoiceModel>[];
    final worths = [for (final note in back) toPaise(note.grandTotal)];
    var again = math.max(0, forgiven - toPaise(bill.letGoAmount));
    for (var i = worths.length - 1; i >= 0 && again > 0; i--) {
      final less = math.min(again, worths[i]);
      worths[i] -= less;
      again -= less;
    }
    var noted = 0;
    for (final (i, note) in back.indexed) {
      final worth = worths[i];
      noted += worth;
      sum -= worth;
      final at = note.invoiceDate.isBefore(moment) ? moment : note.invoiceDate;
      lines.add(
        KhataLine(at: at, kind: KhataLineKind.back, got: worth, bill: note),
      );
      for (final p in note.payments) {
        final amount = toPaise(p.amount);
        sum += amount;
        // They left it here for the next bill. No money moved.
        if (p.method == MoneyWay.advance) continue;
        lines.add(
          KhataLine(
            at: at,
            kind: KhataLineKind.moneyBack,
            gave: amount,
            bill: note,
            methods: [p.method],
          ),
        );
      }
    }

    sum -= forgiven;

    // Bills from before the khata, and from other apps, can say "paid" or
    // "credited" without a line that tells how. The page must still end with
    // what is owed, so what is missing gets a line of its own.
    final missing = sum - toPaise(bill.outstanding);
    // Tax rounded on a credit note leaves a paisa on the bill, which counts as
    // paid. No line for that.
    var crumb = 0;
    if (missing.abs() == 1) {
      crumb = missing;
    } else if (missing != 0) {
      final paid = toPaise(bill.amountPaid) - listed;
      final off = toPaise(bill.creditedAmount) - noted - forgiven;
      if (missing > 0 && (paid > 0 || off <= 0)) {
        atOnce += missing;
      } else {
        lines.add(
          KhataLine(
            at: moment,
            kind: missing > 0 ? KhataLineKind.back : KhataLineKind.moneyBack,
            got: missing > 0 ? missing : 0,
            gave: missing < 0 ? -missing : 0,
            bill: bill,
          ),
        );
      }
    }
    lines.insert(
      place,
      KhataLine(
        at: moment,
        kind: KhataLineKind.bill,
        gave: total,
        got: atOnce,
        bill: bill,
        methods: ways.toList(),
        counts: total - atOnce - crumb,
      ),
    );
  }

  // Goods went back that stand on no bill in here. What was given for them counts,
  // and nothing else: there is no debt it could come off.
  final counted = {
    for (final bill in bills)
      if (!bill.isCancelled) bill.id,
  };
  for (final MapEntry(key: billId, value: back) in notes.entries) {
    if (counted.contains(billId)) continue;
    for (final note in back) {
      final at = _momentOf(note);
      final given = note.payments.fold(0, (all, p) => all + toPaise(p.amount));
      lines.add(
        KhataLine(
          at: at,
          kind: KhataLineKind.back,
          got: given,
          loose: math.max(0, toPaise(note.grandTotal) - given),
          bill: note,
        ),
      );
      for (final p in note.payments) {
        if (p.method == MoneyWay.advance) continue;
        lines.add(
          KhataLine(
            at: at,
            kind: KhataLineKind.moneyBack,
            gave: toPaise(p.amount),
            bill: note,
            methods: [p.method],
          ),
        );
      }
    }
  }

  for (final slip in slips.values) {
    final amount = toPaise(slip.amount);
    if (slip.kind == ReceiptKind.used || (amount == 0 && slip.letGo == 0)) {
      continue;
    }
    if (amount > 0) {
      final out = slip.kind == ReceiptKind.givenBack;
      lines.add(
        KhataLine(
          at: slip.date,
          kind: out ? KhataLineKind.moneyBack : KhataLineKind.money,
          gave: out ? amount : 0,
          got: out ? 0 : amount,
          struck: !slip.stands,
          receipt: slip,
          counts: out ? null : toPaise(slip.rounding) - amount,
        ),
      );
    }
    final mercy = toPaise(slip.letGo);
    if (mercy > 0) {
      lines.add(
        KhataLine(
          at: slip.date,
          kind: KhataLineKind.letGo,
          got: mercy,
          struck: !slip.stands,
          receipt: slip,
        ),
      );
    }
  }

  final ordered = [for (final (i, line) in lines.indexed) (i, line)]
    ..sort((a, b) {
      final at = a.$2.at.compareTo(b.$2.at);
      return at != 0 ? at : a.$1.compareTo(b.$1);
    });
  final out = [for (final (_, line) in ordered) line];

  if (khata != null && khata.hasOld) {
    final old = toPaise(khata.old);
    final day = khata.oldDate ?? out.firstOrNull?.at ?? DateTime.now();
    var at = 0;
    while (khata.oldDate != null &&
        at < out.length &&
        out[at].at.isBefore(day)) {
      at++;
    }
    out.insert(
      at,
      KhataLine(
        at: day,
        kind: KhataLineKind.old,
        isUndated: khata.oldDate == null,
        gave: old > 0 ? old : 0,
        got: old < 0 ? -old : 0,
      ),
    );
  }

  // Slips this phone has not loaded, or a khata somebody changed past the app.
  final end = toPaise(owes(bills: bills, khata: khata));
  final gap = end - out.fold<int>(0, (all, line) => all + line.counts);
  if (gap != 0) {
    out.insert(
      0,
      KhataLine(
        at: out.firstOrNull?.at ?? DateTime.now(),
        kind: KhataLineKind.forward,
        gave: gap > 0 ? gap : 0,
        got: gap < 0 ? -gap : 0,
      ),
    );
  }

  var left = 0;
  return [for (final line in out) line._with(left += line.counts)];
}

/// The time a bill takes its place on the page. One dated by the calendar has the
/// midnight of its day, and would stand above what was paid that morning.
DateTime _momentOf(InvoiceModel bill) =>
    AppDates.daysUntil(bill.createdAt, now: bill.invoiceDate) == 0
    ? bill.createdAt
    : bill.invoiceDate;

/// One page of the book.
class KhataPage {
  const KhataPage(this.lines, {this.forward, this.isAgreed = false});

  final List<KhataLine> lines;

  /// Brought forward from the page before, in paise. Null on the first page.
  final int? forward;

  /// Both went through the pages before this one and agreed.
  final bool isAgreed;
}

/// Cuts [lines] into pages of [perPage], as a book does. The last page is the one
/// that is open, so it is the first that may be short.
///
/// From [matched], the day both agreed on the balance, a new page begins, and it is
/// there at once, before anything stands on it. When [lines] are not the whole
/// khata, [before] is what was left ahead of them.
List<KhataPage> khataPages(
  List<KhataLine> lines, {
  int perPage = 16,
  DateTime? matched,
  int before = 0,
}) {
  final forward = before == 0 ? null : before;
  if (lines.isEmpty) return [KhataPage(const [], forward: forward)];
  // The first line that is newer than what they agreed on.
  var agreed = 0;
  if (matched != null) {
    agreed = lines.indexWhere((l) => l.at.isAfter(matched));
    if (agreed < 0) agreed = lines.length;
  }
  final pages = <KhataPage>[];
  void write(int start, int end) {
    for (var from = start; from < end; from += perPage) {
      pages.add(
        KhataPage(
          lines.sublist(from, math.min(from + perPage, end)),
          forward: from == 0 ? forward : lines[from - 1].left,
          isAgreed: from == agreed && from > 0,
        ),
      );
    }
  }

  write(0, agreed);
  write(agreed, lines.length);
  if (agreed == lines.length) {
    pages.add(KhataPage(const [], forward: lines.last.left, isAgreed: true));
  }
  return pages;
}

// --- Money by day ------------------------------------------------------------

enum OffBill {
  /// For the balance of the old book.
  old,

  /// Given before, for later.
  kept,

  /// Kept money that was given back.
  givenBack,

  /// The paise beyond the last rupee.
  rounding,
}

/// Money of a day that stands on no bill.
class OffBillMoney {
  const OffBillMoney({
    required this.receipt,
    required this.what,
    required this.method,
    required this.amount,
  });

  final ReceiptModel receipt;
  final OffBill what;
  final String method;

  /// Above nought came in, below nought went out.
  final double amount;
}

/// The money of [receipts] that no bill knows of: for the old balance, kept for
/// later, given back. Day book, drawer and reports add it to the payments on the
/// bills, and then have all of it, once.
///
/// Give [from] and [to] (that day no longer counts) for some days. A slip that
/// was taken back counts on no day.
List<OffBillMoney> moneyOffBills(
  Iterable<ReceiptModel> receipts, {
  DateTime? from,
  DateTime? to,
}) {
  final out = <OffBillMoney>[];
  for (final r in receipts) {
    if (!r.stands || r.kind == ReceiptKind.used) continue;
    if (from != null && r.date.isBefore(from)) continue;
    if (to != null && !r.date.isBefore(to)) continue;
    final sign = moneyComesIn(r) ? 1 : -1;
    void add(OffBill what, String method, double amount) {
      if (amount.abs() < 0.005) return;
      out.add(
        OffBillMoney(
          receipt: r,
          what: what,
          method: method,
          amount: sign * amount,
        ),
      );
    }

    if (r.kind == ReceiptKind.givenBack) {
      for (final way in r.ways) {
        add(OffBill.givenBack, way.method, way.amount);
      }
      continue;
    }
    for (final part in r.spread) {
      if (!part.isOld) continue;
      for (final way in part.ways) {
        if (!way.isAdvance) add(OffBill.old, way.method, way.amount);
      }
    }
    for (final way in r.keptWays) {
      add(OffBill.kept, way.method, way.amount);
    }
    add(OffBill.rounding, r.ways.lastOrNull?.method ?? 'cash', r.rounding);
  }
  return out;
}

/// Whether the money of [receipt] came to the shop. What a customer gives does,
/// and what a supplier hands back.
bool moneyComesIn(ReceiptModel receipt) =>
    (receipt.side == KhataSide.customer) !=
    (receipt.kind == ReceiptKind.givenBack);

/// Whether a payment on a bill is new money. Kept money that is used was counted
/// on the day it came.
bool isNewMoney(PaymentRecord payment) => payment.method != MoneyWay.advance;

// --- What a slip changes -----------------------------------------------------

/// [bill] after money was put on it, or taken off again with [remove]. [letGo] is
/// in paise, below nought to ask for it after all.
InvoiceModel billAfter(
  InvoiceModel bill, {
  List<PaymentRecord> add = const [],
  Set<String> remove = const {},
  int letGo = 0,
  DateTime? now,
}) {
  var paid = toPaise(bill.amountPaid);
  for (final p in add) {
    paid += toPaise(p.amount);
  }
  for (final p in bill.payments) {
    if (remove.contains(p.id)) paid -= toPaise(p.amount);
  }
  final next = bill.copyWith(
    payments: [
      for (final p in bill.payments)
        if (!remove.contains(p.id)) p,
      ...add,
    ],
    amountPaid: fromPaise(paid),
    creditedAmount: fromPaise(toPaise(bill.creditedAmount) + letGo),
    letGoAmount: fromPaise(toPaise(bill.letGoAmount) + letGo),
    // Any state in which something can be owed. What it is comes below.
    status: InvoiceStatus.sent,
  );
  final left = next.outstanding;
  return next.copyWith(
    amountDue: left,
    status: left <= 0
        ? InvoiceStatus.paid
        : next.daysLate(now: now) > 0
        ? InvoiceStatus.overdue
        : paid > 0
        ? InvoiceStatus.partiallyPaid
        : InvoiceStatus.sent,
  );
}

/// What one "Take money" writes: the slip, the bills it paid, and what is then
/// left of the old balance and of the kept money, in paise.
class TakePlan {
  const TakePlan({
    required this.spread,
    required this.receipt,
    required this.bills,
    required this.oldLeft,
    required this.kept,
    required this.keptFor,
  });

  final MoneySpread spread;
  final ReceiptModel receipt;

  /// Each bill as it is afterwards, and the payments that are new on it.
  final List<(InvoiceModel, List<PaymentRecord>)> bills;
  final int oldLeft;
  final int kept;
  final Map<String, double> keptFor;
}

/// Works out [draft], a slip that says who, when and in what [ReceiptModel.ways],
/// against [bills] and [khata] as they are now.
TakePlan planTake({
  required ReceiptModel draft,
  required List<InvoiceModel> bills,
  KhataModel? khata,
  double letGo = 0,
  String first = '',
}) {
  final byId = {for (final b in bills) b.id: b};
  final spread = spreadMoney(
    debts: openDebts(bills: bills, khata: khata, first: first),
    ways: draft.ways,
    freeKept: khata?.freeKept ?? 0,
    heldKept: khata?.keptForSlips ?? 0,
    letGo: letGo,
    keepAll: draft.keepFor.isNotEmpty,
  );

  MoneyWay part((MoneyWay, int) way) =>
      MoneyWay(way.$1.method, fromPaise(way.$2), reference: way.$1.reference);

  var n = 0;
  final parts = <ReceiptPart>[];
  final changed = <(InvoiceModel, List<PaymentRecord>)>[];
  var oldLeft = toPaise(khata?.oldLeft ?? 0);
  for (final line in spread.lines) {
    if (!line.isTouched) continue;
    final ways = line.ways.map(part).toList();
    if (line.debt.isOld) {
      oldLeft = line.after;
      parts.add(ReceiptPart(ways: ways, letGo: fromPaise(line.letGo)));
      continue;
    }
    final payments = [
      for (final way in ways)
        PaymentRecord(
          id: ReceiptModel.paymentId(draft.id, n++),
          amount: way.amount,
          date: draft.date,
          method: way.method,
          referenceNumber: way.reference,
        ),
    ];
    final bill = byId[line.debt.billId]!;
    changed.add((
      billAfter(bill, add: payments, letGo: line.letGo, now: draft.date),
      payments,
    ));
    parts.add(
      ReceiptPart(
        billId: bill.id,
        number: bill.invoiceNumber,
        ways: ways,
        letGo: fromPaise(line.letGo),
        paymentIds: [for (final p in payments) p.id],
      ),
    );
  }

  final keptFor = {...?khata?.keptFor};
  if (draft.keepFor.isNotEmpty && spread.keptNow > 0) {
    keptFor[draft.keepFor] = fromPaise(
      toPaise(keptFor[draft.keepFor] ?? 0) + spread.keptNow,
    );
  }
  return TakePlan(
    spread: spread,
    receipt: ReceiptModel(
      id: draft.id,
      partyId: draft.partyId,
      side: draft.side,
      kind: spread.given == 0 && spread.usedKept > 0
          ? ReceiptKind.used
          : ReceiptKind.taken,
      partyName: draft.partyName,
      partyPhone: draft.partyPhone,
      date: draft.date,
      amount: fromPaise(spread.given),
      ways: draft.ways,
      spread: parts,
      keptWays: spread.kept.map(part).toList(),
      keepFor: draft.keepFor,
      rounding: fromPaise(spread.rounding),
      owedBefore: fromPaise(spread.before),
      owedAfter: fromPaise(spread.after),
      takenBy: draft.takenBy,
      takenByName: draft.takenByName,
      sentBy: draft.sentBy,
      registerSessionId: draft.registerSessionId,
      note: draft.note,
      createdAt: draft.createdAt,
    ),
    bills: changed,
    oldLeft: oldLeft,
    kept: spread.keptBefore - spread.usedKept + spread.keptNow,
    keptFor: keptFor,
  );
}

/// One bill that opens again: as it is afterwards, the payments that go off it, and
/// what stays of one that goes off only in part.
typedef BillReopened = ({
  InvoiceModel bill,
  Set<String> remove,
  List<PaymentRecord> add,
});

/// What is left when a slip is taken back, or why that cannot be done.
class UndoPlan {
  const UndoPlan({
    required this.bills,
    required this.oldLeft,
    required this.kept,
    required this.keptFor,
    this.slips = const [],
  }) : problem = null;

  const UndoPlan.not(String this.problem)
    : bills = const [],
      slips = const [],
      oldLeft = 0,
      kept = 0,
      keptFor = const {};

  final String? problem;
  final List<BillReopened> bills;

  /// Slips that fall with it: they only put its money on other bills.
  final List<ReceiptModel> slips;
  final int oldLeft;
  final int kept;
  final Map<String, double> keptFor;
}

/// Works out taking back [receipt], against their [bills] as they are now.
///
/// When a part of it was kept and paid a later bill, that bill opens again too: the
/// money was never there. [used] are the slips that did nothing but put kept money
/// on bills.
UndoPlan planUndo({
  required ReceiptModel receipt,
  required List<InvoiceModel> bills,
  List<ReceiptModel> used = const [],
  KhataModel? khata,
  DateTime? now,
}) {
  final byId = {for (final b in bills) b.id: b};
  final open = <String, BillReopened>{};
  var oldLeft = toPaise(khata?.oldLeft ?? 0);
  var kept = toPaise(khata?.kept ?? 0);
  final keptFor = {...?khata?.keptFor};

  if (receipt.kind == ReceiptKind.givenBack) {
    kept += toPaise(receipt.amount);
    if (receipt.keepFor.isNotEmpty) {
      keptFor[receipt.keepFor] = fromPaise(
        toPaise(keptFor[receipt.keepFor] ?? 0) + toPaise(receipt.amount),
      );
    }
    return UndoPlan(
      bills: const [],
      oldLeft: oldLeft,
      kept: kept,
      keptFor: keptFor,
    );
  }

  // More came off a bill than it was worth: goods came back, and money was handed
  // out for them. Without its payment that money was never theirs.
  bool isOver(InvoiceModel bill) =>
      toPaise(bill.amountPaid) + toPaise(bill.creditedAmount) >
      toPaise(bill.grandTotal);

  void takeOff(
    InvoiceModel bill,
    Set<String> payments, {
    int letGo = 0,
    List<PaymentRecord> add = const [],
  }) {
    final before = open[bill.id];
    open[bill.id] = (
      bill: billAfter(
        before?.bill ?? bill,
        remove: payments,
        add: add,
        // Goods that came back may have taken some of it with them.
        letGo: -math.min(letGo, toPaise((before?.bill ?? bill).letGoAmount)),
        now: now,
      ),
      remove: {...?before?.remove, ...payments},
      add: [
        for (final p in before?.add ?? const <PaymentRecord>[])
          if (!payments.contains(p.id)) p,
        ...add,
      ],
    );
  }

  String? undo(ReceiptModel slip) {
    for (final part in slip.spread) {
      if (part.isOld) continue;
      final bill = byId[part.billId];
      if (bill == null) return 'Bill ${part.number} is not there any more.';
      if (isOver(bill)) {
        return 'Goods of bill ${part.number} came back later, and money was '
            'given for them. So this cannot be taken back.';
      }
    }
    for (final part in slip.spread) {
      if (part.isOld) {
        oldLeft += toPaise(part.paid) + toPaise(part.letGo);
      } else {
        takeOff(
          byId[part.billId]!,
          part.paymentIds.toSet(),
          letGo: toPaise(part.letGo),
        );
      }
    }
    kept += toPaise(slip.usedKept);
    return null;
  }

  if (undo(receipt) case final problem?) return UndoPlan.not(problem);

  final fallen = <ReceiptModel>[];
  final mine = toPaise(receipt.kept);
  if (mine > 0) {
    final meant = receipt.keepFor;
    int has() => meant.isNotEmpty
        ? toPaise(keptFor[meant] ?? 0)
        : kept - keptFor.values.fold<int>(0, (all, v) => all + toPaise(v));
    if (meant.isEmpty) {
      // The newest first: what was paid long ago stays paid.
      final uses = <(DateTime, InvoiceModel?, PaymentRecord?, ReceiptModel?)>[
        for (final bill in bills)
          if (!isOver(bill))
            for (final p in bill.payments)
              if (p.method == MoneyWay.advance &&
                  ReceiptModel.receiptOf(p.id) == null)
                (p.date, bill, p, null),
        for (final slip in used)
          if (slip.stands && slip.kind == ReceiptKind.used)
            (slip.date, null, null, slip),
      ]..sort((a, b) => b.$1.compareTo(a.$1));
      for (final (_, bill, payment, slip) in uses) {
        final short = mine - has();
        if (short <= 0) break;
        if (slip != null) {
          if (undo(slip) == null) fallen.add(slip);
          continue;
        }
        final paid = toPaise(payment!.amount);
        final off = math.min(short, paid);
        takeOff(
          bill!,
          {payment.id},
          add: [
            if (paid > off)
              PaymentRecord(
                id: payment.id,
                amount: fromPaise(paid - off),
                date: payment.date,
                method: payment.method,
                referenceNumber: payment.referenceNumber,
                notes: payment.notes,
              ),
          ],
        );
        kept += off;
      }
    }
    if (has() < mine) {
      return UndoPlan.not(
        meant.isNotEmpty
            ? 'The part you kept was used for a later bill. So this cannot be '
                  'taken back.'
            : 'The part you kept went out again later. Strike that line '
                  'through first.',
      );
    }
    final left = has() - mine;
    kept -= mine;
    if (meant.isNotEmpty) {
      if (left > 0) {
        keptFor[meant] = fromPaise(left);
      } else {
        keptFor.remove(meant);
      }
    }
  }
  return UndoPlan(
    bills: open.values.toList(),
    slips: fallen,
    oldLeft: oldLeft,
    kept: kept,
    keptFor: keptFor,
  );
}

/// The khata after the balance of the old book is set to [amount], in paise, or
/// null when that is not possible.
///
/// Set, never added to: whoever imports a list twice must not owe twice. What was
/// paid of the old balance before stays paid.
({int oldLeft, int kept})? planOldBalance(KhataModel? khata, double amount) {
  final next = toPaise(amount);
  final change = next - toPaise(khata?.old ?? 0);
  final left = toPaise(khata?.oldLeft ?? 0);
  final kept = toPaise(khata?.kept ?? 0);
  final oldLeft = math.min(math.max(left + change, 0), math.max(next, 0));
  final keptNow = oldLeft - (left - kept + change);
  if (keptNow < toPaise(khata?.keptForSlips ?? 0)) return null;
  return (oldLeft: oldLeft, kept: keptNow);
}
