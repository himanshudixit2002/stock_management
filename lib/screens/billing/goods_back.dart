import 'package:flutter/widgets.dart';

import '../../models/invoice_model.dart';
import '../../models/khata_model.dart' show MoneyWay;
import '../../models/return_model.dart';
import '../../utils/bill_words.dart';
import '../../utils/currency.dart';
import '../../utils/sale_refund.dart';

/// What becomes of the money for goods that came back.
enum MoneyBack {
  cash('Cash'),
  upi('UPI'),
  keep('Keep it'),
  card('Card'),
  bank('Bank');

  const MoneyBack(this.label);

  final String label;

  /// "in cash", for the button.
  String get words => switch (this) {
    cash => 'in cash',
    upi => 'by UPI',
    card => 'on their card',
    bank => 'by bank',
    keep => '',
  };
}

/// The supplier who takes a broken thing back.
typedef Taker = ({String id, String name});

/// What comes back on one bill, while somebody says it: which goods, which of them
/// are broken, and what becomes of the money.
class GoodsBack extends ChangeNotifier {
  /// [notes] are the credit notes of [bill] so far. With [asked] a return is
  /// finished that was agreed on: what comes back stands on it already.
  ///
  /// [takers] says who takes which product back when it is broken, and
  /// [toTakers] whether that is what this shop did the last time.
  GoodsBack(
    this.bill, {
    Iterable<InvoiceModel> notes = const [],
    this.asked,
    this.onlyMoney = false,
    this.takers = const {},
    this.toTakers = false,
  }) : lines = refundableLines(bill, notes) {
    way = _asTheyPaid;
    final asked = this.asked;
    if (asked == null) {
      // One thing on the bill: nobody has to say which.
      if (open.length == 1 && open.single.left == 1) {
        _many[open.single.index] = 1;
      }
      return;
    }
    for (final item in asked.items) {
      var some = item.quantity;
      for (final line in lines) {
        if (some <= 0) break;
        if (line.item.productId != item.productId) continue;
        final free = line.left - many(line);
        final take = some < free ? some : free;
        if (take <= 0) continue;
        _many[line.index] = many(line) + take;
        if (item.isUnsellable) _broken[line.index] = broken(line) + take;
        some -= take;
      }
      if (some > 0) alongside.add(item.copyWith(quantity: some));
    }
    reason.text = {
      for (final item in asked.items)
        if (item.reason.trim().isNotEmpty) item.reason.trim(),
    }.join(', ');
  }

  /// As it stands now, see [look].
  InvoiceModel bill;
  final ReturnModel? asked;
  List<RefundableLine> lines;

  /// Somebody else took some of it back, or money for it, while this was open.
  bool hasChanged = false;

  /// On the return and not on this bill. It comes in without any money.
  final List<ReturnItem> alongside = [];

  final _many = <int, int>{};
  final _broken = <int, int>{};

  /// Who takes what back, by product.
  final Map<String, Taker> takers;

  /// Broken ones wait for the van of who brought them, and are no loss. One answer
  /// for the whole bill: nobody claims the cup and not the plate.
  bool toTakers;

  /// No goods: the price was wrong.
  bool onlyMoney;
  final amount = TextEditingController();
  final reason = TextEditingController();
  late MoneyBack way;

  /// Where the goods go, or empty: each to where it left from.
  String place = '';

  @override
  void dispose() {
    amount.dispose();
    reason.dispose();
    super.dispose();
  }

  /// The bill as it is [now]. What was said stays, as far as that much is still
  /// with the customer.
  void look(InvoiceModel now, Iterable<InvoiceModel> notes) {
    if ((now.creditedAmount - bill.creditedAmount).abs() < 0.005 &&
        (now.amountPaid - bill.amountPaid).abs() < 0.005) {
      return;
    }
    bill = now;
    lines = refundableLines(now, notes);
    hasChanged = true;
    for (final line in lines) {
      final most = line.left;
      if (many(line) > most) {
        most == 0 ? _many.remove(line.index) : _many[line.index] = most;
      }
      if (broken(line) > many(line)) {
        many(line) == 0
            ? _broken.remove(line.index)
            : _broken[line.index] = many(line);
      }
    }
    notifyListeners();
  }

  // --- The goods ---------------------------------------------------------------

  int many(RefundableLine line) => _many[line.index] ?? 0;

  /// How many of [many] cannot be sold again.
  int broken(RefundableLine line) => _broken[line.index] ?? 0;
  int good(RefundableLine line) => many(line) - broken(line);
  Map<int, int> get allBroken => {..._broken};

  /// Broken things that somebody would take back, by product.
  Map<String, Taker> get claims => {
    for (final line in lines)
      if (broken(line) > 0)
        if (takers[line.item.productId] case final taker?)
          line.item.productId: taker,
    for (final item in alongside)
      if (item.isUnsellable)
        if (takers[item.productId] case final taker?) item.productId: taker,
  };

  /// What becomes of the broken ones, to say it afterwards. Empty without any.
  String get brokenWords {
    final bad = {
      for (final line in lines)
        if (broken(line) > 0) line.item.productId,
      for (final item in alongside)
        if (item.isUnsellable) item.productId,
    };
    if (bad.isEmpty) return '';
    final claims = toTakers ? this.claims : const <String, Taker>{};
    if (claims.isEmpty) return ' What is broken is written off.';
    final names = {for (final taker in claims.values) taker.name};
    return ' What is broken waits for '
        '${names.length == 1 ? 'the next van of ${names.single}' : 'the vans of the suppliers'}'
        '${claims.length < bad.length ? ', the rest of it is written off' : ''}.';
  }

  void setToTakers({required bool goesBack}) {
    toTakers = goesBack;
    notifyListeners();
  }

  /// Lines of which something is still with the customer.
  List<RefundableLine> get open => [
    for (final line in lines)
      if (line.left > 0) line,
  ];
  bool get isAll => open.isNotEmpty && open.every((l) => many(l) == l.left);

  void setMany(RefundableLine line, int count) {
    final next = count.clamp(0, line.left);
    if (next == 0) {
      _many.remove(line.index);
      _broken.remove(line.index);
    } else {
      _many[line.index] = next;
      if (broken(line) > next) _broken[line.index] = next;
    }
    notifyListeners();
  }

  void setAll({required bool all}) {
    _many.clear();
    if (!all) _broken.clear();
    if (all) {
      for (final line in open) {
        _many[line.index] = line.left;
      }
    }
    notifyListeners();
  }

  void setBroken(RefundableLine line, int count) {
    final next = count.clamp(0, many(line));
    next == 0 ? _broken.remove(line.index) : _broken[line.index] = next;
    notifyListeners();
  }

  /// Something goes back among the goods for sale.
  bool get hasGoodOnes =>
      !onlyMoney &&
      (lines.any((l) => good(l) > 0) ||
          alongside.any((item) => !item.isUnsellable));

  /// The one place they all left from, or empty.
  String get leftFrom {
    final places = {
      for (final line in lines)
        if (good(line) > 0) line.item.location,
    };
    return places.length == 1 ? places.single : '';
  }

  void setPlace(String next) {
    place = next;
    notifyListeners();
  }

  // --- The money ---------------------------------------------------------------

  /// Kept money belongs to somebody the shop knows. Many shops have a customer
  /// called "Walk-in", and that is nobody.
  bool get mayKeep => bill.customerId.isNotEmpty && !isWalkIn(bill);

  MoneyBack get _asTheyPaid {
    final last = bill.payments.lastOrNull?.method ?? '';
    if (last == MoneyWay.advance) {
      return mayKeep ? MoneyBack.keep : MoneyBack.cash;
    }
    return MoneyBack.values.asNameMap()[last] ?? MoneyBack.cash;
  }

  void setWay(MoneyBack next) {
    way = next;
    notifyListeners();
  }

  void setOnlyMoney({required bool isOnlyMoney}) {
    onlyMoney = isOnlyMoney;
    notifyListeners();
  }

  void changed() => notifyListeners();

  /// The most that can be given back without goods.
  double get most => worthLeftOn(bill);
  double get typed => double.tryParse(amount.text.trim()) ?? 0;

  RefundQuote get quote => onlyMoney
      ? quoteMoney(source: bill, amount: typed)
      : quoteRefund(source: bill, lines: lines, quantities: _many);

  /// Of [quote], what one line brings: written beside it in red.
  double worthOf(RefundableLine line) => many(line) == 0
      ? 0
      : quoteRefund(
          source: bill,
          lines: lines,
          quantities: {line.index: many(line)},
        ).total;

  /// Why it cannot be done like this, or null.
  String? problem(String symbol) => !onlyMoney
      ? (quote.isEmpty ? 'Say what came back.' : null)
      : typed <= 0
      ? 'Write how much it is.'
      : typed > most + 0.005
      ? 'This bill has only ${Money.short(symbol, most)} left on it.'
      : null;

  /// What the button does, in words: nobody should have to guess where the money
  /// goes.
  String saveWords(String symbol) {
    final quote = this.quote;
    final back = Money.short(symbol, quote.moneyBack);
    final money = quote.moneyBack <= 0
        ? '${Money.short(symbol, quote.total)} less to pay'
        : way == MoneyBack.keep
        ? 'keep $back for them'
        : 'give $back ${way.words}';
    return onlyMoney
        ? '${money[0].toUpperCase()}${money.substring(1)}'
        : 'Take back, $money';
  }

  /// Whose money it is: "Asha", or "the customer".
  String get who {
    final name = billNameOf(bill);
    return name == 'Just came in' ? 'the customer' : name;
  }
}
