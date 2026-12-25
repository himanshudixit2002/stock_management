/// What a piece of money was for.
enum MoneyFor {
  /// Paid on a bill, on the day the bill was made.
  bill,

  /// Paid on a bill of an earlier day, or on the balance of the old book.
  oldBill,

  /// A customer's money that the shop keeps for later, or gives back.
  kept,

  /// Given back for goods that came back.
  givenBack,
  supplier,
  expense,

  /// Change that was put into the drawer.
  putIn,
  home,
  bank,

  /// Put in or taken out, from before anybody was asked what for.
  unsaid,
}

/// One amount of money that came or went.
///
/// The Day book, the drawer and the reports all read the one list that
/// [shopMoney] makes. Each had worked it out for itself, and a payment that was
/// in one was missing in the other.
class MoneyMove {
  const MoneyMove({
    required this.id,
    required this.at,
    required this.what,
    required this.amount,
    required this.way,
    this.title = '',
    this.who = '',
    this.note = '',
    this.reference = '',
    this.by = '',
    this.byName = '',
    this.counter = '',
    this.billId = '',
    this.expenseId = '',
    this.slipId = '',
    this.isElsewhere = false,
  });

  final String id;
  final DateTime at;
  final MoneyFor what;

  /// More than 0 came in, less than 0 went out.
  final double amount;

  /// One of [payWays].
  final String way;

  /// The number of the bill, or the kind of expense.
  final String title;

  /// The customer or the supplier.
  final String who;
  final String note;

  /// The number of a cheque or of a UPI payment.
  final String reference;

  /// The person who wrote it, when that is known.
  final String by;
  final String byName;

  /// The shift it surely belongs to: rung up at that counter, and paid there and
  /// then. Empty when nobody can say.
  final String counter;

  final String billId;
  final String expenseId;
  final String slipId;

  /// Cash no drawer is asked for: paid from another pocket, or taken home when the
  /// drawer had been counted.
  final bool isElsewhere;

  bool get isCash => way == 'cash';

  /// Paid by a customer, or given back to one.
  bool get isFromCustomer => switch (what) {
    MoneyFor.bill ||
    MoneyFor.oldBill ||
    MoneyFor.kept ||
    MoneyFor.givenBack => true,
    _ => false,
  };

  /// Carried from one place to another. The shop has as much as before.
  bool get isMoved => switch (what) {
    MoneyFor.putIn || MoneyFor.home || MoneyFor.bank => true,
    _ => false,
  };

  /// Written with a day and no time, as a day from the calendar is.
  bool get isDayOnly =>
      at.hour == 0 && at.minute == 0 && at.second == 0 && at.millisecond == 0;
}

/// All cash of one kind that went through a drawer.
class DrawerLine {
  const DrawerLine(this.what, this.amount, this.count, [this.moves = const []]);

  final MoneyFor what;
  final double amount;
  final int count;

  /// What it is made of. Empty for a drawer that was closed long ago: then only
  /// the sums were kept.
  final List<MoneyMove> moves;

  /// As it reads on paper, one line under the other.
  String get label => switch (what) {
    MoneyFor.bill => 'Paid in cash',
    MoneyFor.oldBill => 'Old credit paid',
    MoneyFor.kept => 'Kept for customers',
    MoneyFor.putIn => 'Change put in',
    MoneyFor.givenBack => 'Given back',
    MoneyFor.supplier => amount > 0 ? 'Back from suppliers' : 'To suppliers',
    MoneyFor.expense => 'Shop expenses',
    MoneyFor.home => 'Taken home',
    MoneyFor.bank => 'To the bank',
    MoneyFor.unsaid => 'Put in or taken out',
  };

  Map<String, dynamic> toMap() => {
    'what': what.name,
    'amount': amount,
    'count': count,
  };

  /// Null for a kind that only a later version knows.
  static DrawerLine? fromMap(Object? map) {
    if (map is! Map) return null;
    final what = MoneyFor.values.asNameMap()['${map['what']}'];
    final amount = map['amount'];
    if (what == null || amount is! num) return null;
    final count = map['count'];
    return DrawerLine(
      what,
      amount.toDouble(),
      count is num ? count.toInt() : 0,
    );
  }

  static List<DrawerLine> listFrom(Object? list) => [
    if (list is List)
      for (final map in list) ?fromMap(map),
  ];
}

/// Notes and coins by what is printed on them, as `{500: 12, 10: 4}`. A stored
/// map can only have words for keys.
Map<String, int> padToMap(Map<int, int> pad) => {
  for (final MapEntry(key: note, value: count) in pad.entries)
    if (count > 0) '$note': count,
};

Map<int, int> padFrom(Object? map) => {
  if (map is Map)
    for (final MapEntry(key: note, value: count) in map.entries)
      if (int.tryParse('$note') case final worth? when count is num)
        worth: count.toInt(),
};
