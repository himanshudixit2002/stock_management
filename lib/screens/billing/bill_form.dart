import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../models/billing_settings_model.dart';
import '../../models/customer_model.dart';
import '../../models/invoice_model.dart';
import '../../models/name_slip.dart';
import '../../models/pos_cart.dart' show PosDiscount;
import '../../models/product_model.dart';
import '../../models/quotation_model.dart';
import '../../models/sales_order_model.dart';
import '../../models/stock_hold_model.dart';
import '../../services/credit_control_service.dart' show CreditExposure;
import '../../services/khata_service.dart' show KhataParty;
import '../../utils/bill_sums.dart';
import '../../utils/buyer_habits.dart';
import '../../utils/gst_helpers.dart';
import '../../utils/helper_discount.dart' as reductions;
import '../../utils/khata.dart';
import '../../utils/order_billing.dart';
import '../../utils/pay_day.dart';
import '../stock/widgets/slip_rest.dart' show SlipLeft;
import 'bill_line.dart';

export 'bill_line.dart';

/// A product and how many of it, in base units, to start a bill with.
///
/// Pass a list of these as `items` in the route's arguments and each becomes a
/// line, as if it had been picked by hand.
typedef InvoiceStartItem = ({String productId, String name, int quantity});

/// Whether the money is there.
enum BillPaid { full, later, part }

/// How it comes.
enum BillWay {
  cash('Cash', 'in cash'),
  upi('UPI', 'by UPI'),
  card('Card', 'by card'),
  bank('Bank', 'by bank'),
  cheque('Cheque', 'by cheque'),
  both('Cash and UPI', 'in cash and UPI');

  const BillWay(this.label, this.words);

  final String label;
  final String words;

  /// As it is written on the payment.
  String get method => name;

  /// The one a payment says, or null for what nobody can choose here.
  static BillWay? of(String method) =>
      values.where((way) => way != both && way.method == method).firstOrNull;
}

/// The page "New bill" without the page: who it is for, the goods, how it is
/// paid, and the bill that comes of it.
///
/// It draws nothing and knows no providers, so that all a person can do to a bill
/// can be tested without a screen.
class BillForm extends ChangeNotifier {
  BillForm({
    required this.id,
    required this.shop,
    required this.productById,
    required this.priceFor,
    required this.startPlace,
    this.habitsOf,
    this.creditFor,
    this.isAdmin = false,
    this.askOwner = _askOwner,
    InvoiceType kind = InvoiceType.sales,
    DateTime? today,
  }) : _kind = kind,
       date = today ?? DateTime.now() {
    notes.text = shop().defaultNotes;
    _notesAtFirst = notes.text;
    _habits = habitsOf?.call('') ?? const BuyerHabits();
  }

  static String _askOwner() => 'Ask the owner';

  /// Of the bill to be, made before it is saved. Pressed twice, or tried again
  /// after a lost answer, it is the same bill.
  String id;

  final BillingSettings Function() shop;
  final ProductModel? Function(String id) productById;

  /// The price of one for this customer, or what it costs everybody.
  final double Function(ProductModel product, String customerId, int pieces)
  priceFor;
  final String Function() startPlace;
  final BuyerHabits Function(String customerId)? habitsOf;

  /// How somebody stands when they owe [more]. Null when nobody has to look.
  final CreditExposure? Function(CustomerModel customer, double more)?
  creditFor;
  final bool isAdmin;

  /// "Ask Ramesh", for what this person may not do.
  final String Function() askOwner;

  final notes = TextEditingController();
  late String _notesAtFirst;

  /// Whether somebody wrote a note, and it is not only what stands on every bill.
  bool get hasOwnNotes => notes.text.trim() != _notesAtFirst.trim();
  final vehicle = TextEditingController();
  final transporter = TextEditingController();

  /// Tells the page to draw again, after something was typed.
  void changed() => notifyListeners();

  @override
  void dispose() {
    for (final field in [
      notes,
      vehicle,
      transporter,
      buyerName,
      buyerAddress,
      partAmount,
      cashPart,
      reference,
    ]) {
      field.dispose();
    }
    for (final line in {...lines, ..._gone}) {
      line.dispose();
    }
    super.dispose();
  }

  // --- What kind of paper ----------------------------------------------------

  InvoiceType _kind;
  InvoiceType get kind => _kind;
  set kind(InvoiceType next) {
    if (next == _kind) return;
    _kind = next;
    notifyListeners();
  }

  /// A bill. The others are only paper: a delivery slip, or a bill before the
  /// sale. They move no goods, and nobody owes anything on them.
  bool get isSale => kind == InvoiceType.sales;

  // --- Where it comes from ---------------------------------------------------

  /// Unfinished, and opened again.
  InvoiceModel? draft;
  SalesOrderModel? order;
  QuotationModel? quotation;

  /// The delivery slip or the bill before the sale it is made from.
  String fromPaperId = '';

  /// The name slip its goods are tied up under. Money given for it pays this
  /// bill first.
  String slipId = '';

  /// The customer it is for. Empty when it has only a name on it: that one becomes
  /// whoever is chosen.
  String _slipOf = '';

  /// What of each product had left with the order already.
  Map<String, int> _sentBefore = const {};

  /// What is kept aside for this very bill, by product and place.
  Map<String, Map<String, int>> keptForIt = const {};
  int tiedUpOf(String productId) =>
      (keptForIt[productId] ?? const {}).values.fold(0, (all, n) => all + n);

  /// Whether goods leave when it is saved.
  bool get movesGoods => isSale && draft?.stockDeducted != true;

  // --- Who -------------------------------------------------------------------

  CustomerModel? _customer;
  CustomerModel? get customer => _customer;

  BuyerHabits _habits = const BuyerHabits();

  /// What this customer takes and pays, or what the shop sells most.
  BuyerHabits get habits => _habits;

  /// Somebody said that nobody has to be named.
  bool saidWalkIn = false;

  /// Whether "Who buys?" has its answer.
  bool get knowsWho => _customer != null || saidWalkIn || partyName.isNotEmpty;

  /// Who buys, as it stands on the paper: for a big bill to somebody who is no
  /// customer of the shop, and for what their record does not say.
  final buyerName = TextEditingController();
  final buyerAddress = TextEditingController();
  String buyerPhone = '';
  String buyerState = '';

  /// How the shop calls somebody who only came in.
  static const walkIn = 'Walk-in Customer';

  String get partyName => _customer?.name ?? buyerName.text.trim();

  String get _address => buyerAddress.text.trim().isNotEmpty
      ? buyerAddress.text.trim()
      : _customer?.address.trim() ?? '';

  /// The code of the state they live in, or nothing.
  String get _state =>
      [
        buyerState,
        _customer?.state ?? '',
        _customer?.gstin ?? '',
      ].map(GstHelpers.stateCodeOf).where((s) => s.isNotEmpty).firstOrNull ??
      '';

  /// Takes this customer, or nobody. The usual order of things is goods first and
  /// name after, so the goods get their prices, but not where somebody typed one.
  ///
  /// The goods of a slip are for the person whose name is on it, and so is the
  /// money given for them. With another customer they go off the bill, and stay
  /// tied up.
  void setCustomer(CustomerModel? next) {
    if (_slipOf.isNotEmpty && next?.id != _slipOf) {
      _gone.addAll(lines.where((line) => line.isTied));
      lines.removeWhere((line) => line.isTied);
      slipId = _slipOf = '';
      keptForIt = const {};
    }
    final before = _customer?.id;
    _customer = next;
    saidWalkIn = next == null;
    buyerName.clear();
    buyerAddress.clear();
    buyerPhone = '';
    buyerState = '';
    if (before != next?.id) {
      _habits = habitsOf?.call(next?.id ?? '') ?? const BuyerHabits();
      lines.forEach(_offer);
      collectedBy = '';
    }
    notifyListeners();
  }

  /// The same person, written down anew: an address was added.
  void refreshCustomer(CustomerModel now) {
    if (now.id == _customer?.id) _customer = now;
  }

  // --- When ------------------------------------------------------------------

  DateTime date;
  DateTime? _due;

  /// By when they pay: the day somebody chose, or as it is agreed with them.
  DateTime get dueDay =>
      _due ??
      dueDateFor(
        day: date,
        payDay: _customer?.payDay ?? 0,
        termDays: _customer?.paymentTermDays ?? 0,
        shopDays: shop().defaultPaymentTermDays,
      );

  /// Whether any day is agreed. The day of the bill itself means none.
  bool get hasDueDay => _dayOf(dueDay).isAfter(_dayOf(date));

  /// Whether somebody chose it for this bill.
  bool get saidDueDay => _due != null;

  void setDate(DateTime day) {
    // From the calendar comes midnight. Today's bill has today's hour.
    final now = DateTime.now();
    final chosen = _due;
    final days = chosen == null
        ? 0
        : _dayOf(chosen).difference(_dayOf(date)).inDays;
    date = _dayOf(day) == _dayOf(now) ? now : day;
    if (chosen != null) _due = date.copyWith(day: date.day + days);
    notifyListeners();
  }

  void setDueDay(DateTime? day) {
    _due = day;
    notifyListeners();
  }

  /// By the calendar: a day is not always 24 hours long.
  static DateTime _dayOf(DateTime at) =>
      DateTime.utc(at.year, at.month, at.day);

  // --- Goods -----------------------------------------------------------------

  final List<BillLine> lines = [];

  String? _place;

  /// Where the goods leave from.
  String get place => _place ?? startPlace();
  set place(String next) {
    _place = next;
    // Whoever says it for the whole bill means all of it.
    for (final line in lines) {
      line.place = '';
    }
    notifyListeners();
  }

  String placeOf(BillLine line) => line.place.isEmpty ? place : line.place;

  void setLinePlace(BillLine line, String next) {
    line.place = next == place ? '' : next;
    notifyListeners();
  }

  /// Writes the price into [line]: what this customer paid the last time while
  /// that still stands, else what it costs them today. A price somebody typed
  /// stays.
  void _offer(BillLine line) {
    final product = productById(line.productId);
    if (product == null || line.isAgreed) return;
    final typed = !line.asksPrice && line.isTyped;
    line.usual = priceFor(product, _customer?.id ?? '', line.pieces);
    final last = _habits.prices[product.id];
    // In another unit, or with GST counted the other way, it says nothing.
    final counts =
        last != null &&
        last.unit == product.baseUnit &&
        last.gstInside == shop().taxInclusive &&
        last.net > 0;
    line.last = counts ? last : null;
    final theirs = counts && last.standsAt(line.usual) ? last : null;
    final price = line.unitPrice, discount = line.discountPercent;
    line.offer(
      theirs?.price ?? line.usual,
      discount: shop().enableDiscounts ? theirs?.discount ?? 0 : 0,
    );
    if (!typed) return;
    line
      ..show(price)
      ..discount.text = BillLine.figure(discount);
  }

  /// Puts [product] on the bill, or more of it when it is there already.
  ///
  /// Without [pieces] a new line begins with one box, or one piece of what comes
  /// in none. A scanned code is one piece in the hand.
  (BillLine line, bool grew) add(
    ProductModel product, {
    int? pieces,
    bool scanned = false,
  }) {
    final there = lines
        .where((l) => l.productId == product.id && l.place.isEmpty)
        .firstOrNull;
    if (there != null) {
      there.pieces += pieces ?? (scanned ? 1 : stepOf(there));
      manyChanged(there);
      return (there, true);
    }
    final line = BillLine.of(product);
    line.tax.text = _rate(gstRateOf(product, shop()));
    if (pieces ?? (scanned ? 1 : null) case final many?) line.pieces = many;
    _begun ??= DateTime.now();
    lines.add(line);
    _offer(line);
    notifyListeners();
    return (line, false);
  }

  /// Something that is not in the product list, by its name and price.
  BillLine addOther({required String name, required double price}) {
    final line = BillLine(productId: '', name: name.trim())
      ..offer(price)
      ..tax.text = _rate(gstRateOf(null, shop()));
    _begun ??= DateTime.now();
    lines.add(line);
    notifyListeners();
    return line;
  }

  DateTime? _begun;

  /// From the first thing on the bill until now. Null for a bill that was begun
  /// somewhere else: from an order, or another day.
  Duration? get timeSoFar => switch (_begun) {
    final at? => DateTime.now().difference(at),
    null => null,
  };

  /// How many of [line] was typed. A price list can ask less for more.
  void manyChanged(BillLine line) {
    _offer(line);
    notifyListeners();
  }

  /// Lines that were taken off. They can come back as long as the page is open.
  final List<BillLine> _gone = [];

  /// Takes [line] off the bill. Call what comes back to have it there again.
  VoidCallback remove(BillLine line) {
    final at = lines.indexOf(line);
    if (at < 0) return () {};
    lines.removeAt(at);
    _gone.add(line);
    notifyListeners();
    return () {
      if (!_gone.remove(line)) return;
      lines.insert(math.min(at, lines.length), line);
      notifyListeners();
    };
  }

  /// How many one more is: a box while there are only whole ones.
  int stepOf(BillLine line) =>
      line.hasPacks && line.pieces > 0 && line.pieces % line.unitsPerPack == 0
      ? line.unitsPerPack
      : 1;

  /// Where not so many are as are on the bill, line by line.
  ///
  /// What the page knows. The database looks once more when it is saved.
  Map<BillLine, LineShort> get shorts {
    if (!movesGoods) return const {};
    final found = <BillLine, LineShort>{};
    final gone = {..._sentBefore};
    final kept = {
      for (final MapEntry(:key, :value) in keptForIt.entries) key: {...value},
    };
    final taken = <(String, String), int>{};
    for (final line in lines) {
      final product = productById(line.productId);
      if (product == null) continue;
      var needed = line.pieces;
      final before = math.min(gone[line.productId] ?? 0, needed);
      if (before > 0) {
        gone[line.productId] = gone[line.productId]! - before;
        needed -= before;
      }
      final own = kept[line.productId];
      if (own != null) {
        for (final place in own.keys.toList()) {
          final some = math.min(own[place]!, needed);
          own[place] = own[place]! - some;
          needed -= some;
        }
      }
      if (needed <= 0) continue;
      // They are kept aside for this order, but this person may not see where.
      // The database knows it when the bill is saved.
      if (own == null && _maybeKept(line.productId)) continue;
      final place = placeOf(line);
      int free(String at) =>
          (product.locationQuantities.isEmpty
              ? (at == startPlace() ? product.availableQuantity : 0)
              : product.availableAtLocation(at)) -
          (taken[(line.productId, at)] ?? 0);
      final here = free(place);
      if (here < needed) {
        final others = [
          for (final other in product.shelves.keys)
            if (other != place && free(other) > 0) MapEntry(other, free(other)),
        ]..sort((a, b) => b.value.compareTo(a.value));
        found[line] = LineShort(
          place: place,
          needed: needed,
          here: math.max(0, here),
          elsewhere: Map.fromEntries(others),
        );
      }
      final key = (line.productId, place);
      taken[key] = (taken[key] ?? 0) + needed;
    }
    return found;
  }

  bool _maybeKept(String productId) {
    final order = this.order;
    return order != null &&
        order.status == SOStatus.confirmed &&
        order.items.any((i) => i.productId == productId);
  }

  /// Does what [fix] says about a line that has too few.
  void mend(BillLine line, LineShort short, ShortFix fix) {
    switch (fix) {
      case ShortFix.otherPlace:
        setLinePlace(line, short.better!);
      case ShortFix.allPlaces:
        _takeFromAll(line, short);
      case ShortFix.whatIsThere:
        line.pieces = line.pieces - short.needed + short.inAll;
        short.elsewhere.isEmpty
            ? manyChanged(line)
            : _takeFromAll(line, short.all);
    }
  }

  /// Takes what is there at the place of [line], and the rest from where some
  /// more are: one line for each place.
  void _takeFromAll(BillLine line, LineShort short) {
    final product = productById(line.productId);
    if (product == null) return;
    var left = short.needed - short.here;
    final at = lines.indexOf(line);
    line.pieces = line.pieces - left;
    var next = at + (line.pieces > 0 ? 1 : 0);
    if (line.pieces == 0) _gone.add(lines.removeAt(at));
    for (final MapEntry(key: place, value: free) in short.elsewhere.entries) {
      if (left <= 0) break;
      final some = math.min(left, free);
      left -= some;
      final more = BillLine.of(product)
        ..pieces = some
        ..pricePer(box: line.perBox)
        ..offerAs(line)
        ..tax.text = line.tax.text
        ..usual = line.usual
        ..last = line.last
        ..isAgreed = line.isAgreed
        ..place = place == this.place ? '' : place;
      lines.insert(next++, more);
    }
    notifyListeners();
  }

  // --- Off the price ---------------------------------------------------------

  /// Off the whole bill.
  PosDiscount discount = PosDiscount.none;
  void setDiscount(PosDiscount next) {
    discount = next;
    notifyListeners();
  }

  /// Whether the prices have GST in them, when that is not what the shop does.
  bool? gstInside;

  /// Whether it goes to the full rupee, when that is not what the shop does.
  bool? roundsOff;
  bool reverseCharge = false;

  /// Why this is more than a helper may give, or null.
  ///
  /// It counts from the price the app wrote in, so whatever was agreed with this
  /// customer before is theirs, whoever stands here.
  String? get discountProblem {
    var usual = 0.0, asked = 0.0;
    for (final line in lines) {
      asked += line.amount;
      usual += line.offered > 0 ? line.pieces * line.offered : line.amount;
    }
    asked *= 1 - discount.percentOf(asked) / 100;
    return reductions.discountProblem(
      reductions.reductionPercent(usual: usual, asked: asked),
      shop(),
      isAdmin: isAdmin,
      askOwner: askOwner(),
    );
  }

  // --- Money -----------------------------------------------------------------

  BillPaid? _said;

  /// Whether it is paid: what somebody said, or as this customer mostly does.
  ///
  /// Null when nobody can know: a customer who never bought before. Taken for paid
  /// it would be money that nobody asks for again.
  BillPaid? get paid =>
      _said ??
      (_agreedFirst
          ? BillPaid.later
          : _customer == null
          ? BillPaid.full
          : switch (_habits.paysAtOnce) {
              null => null,
              true => BillPaid.full,
              false => BillPaid.later,
            });

  /// It was ordered or quoted. The money mostly comes after the goods.
  bool _agreedFirst = false;

  /// Whether somebody chose it here, and it is not only what the app thinks.
  bool get saidPaid => _said != null;

  BillWay? _way;
  BillWay get way => _way ?? BillWay.of(_habits.way) ?? BillWay.cash;

  /// How much of it, when it is a part.
  final partAmount = TextEditingController();

  /// Of cash and UPI together, what is cash. The rest is UPI.
  final cashPart = TextEditingController();
  final reference = TextEditingController();

  /// Who carries unpaid goods home, when it is not the customer.
  String collectedBy = '';

  /// Money of this customer that the shop holds.
  double held = 0;
  bool usesHeld = true;

  void setPaid(BillPaid next) {
    _said = next;
    notifyListeners();
  }

  void setWay(BillWay next) {
    _way = next;
    notifyListeners();
  }

  void setCollectedBy(String name) {
    collectedBy = name.trim();
    notifyListeners();
  }

  void setUsesHeld(bool uses) {
    usesHeld = uses;
    notifyListeners();
  }

  double get total => written().grandTotal;

  /// What of [held] this bill takes.
  double get usedHeld =>
      isSale && usesHeld && held > 0 ? math.min(held, total) : 0;

  /// What is left to be paid after that, now or later.
  double get toPay => fromPaise(toPaise(total) - toPaise(usedHeld));

  /// How much changes hands now.
  double get taken => switch (paid) {
    _ when !isSale => 0,
    BillPaid.later || null => 0,
    BillPaid.full => toPay,
    BillPaid.part => _amount(partAmount),
  };

  /// What they will still owe for this bill.
  double get due => math.max(0, fromPaise(toPaise(toPay) - toPaise(taken)));

  /// The part of [taken] that is cash.
  double get cash => switch (way) {
    BillWay.cash => taken,
    BillWay.both => math.min(_amount(cashPart), taken),
    _ => 0,
  };

  List<(BillWay, double)> get _purse {
    final rest = fromPaise(toPaise(taken) - toPaise(cash));
    return [
      if (cash > 0) (BillWay.cash, cash),
      if (rest > 0) (way == BillWay.both ? BillWay.upi : way, rest),
    ];
  }

  /// How this customer stands with what this bill leaves open. Null when it
  /// leaves nothing open.
  CreditExposure? get credit {
    final customer = _customer;
    if (!isSale || customer == null || due <= 0) return null;
    // Money of theirs that is used up here was taken off what they owe before.
    return creditFor?.call(
      customer,
      fromPaise(toPaise(due) + toPaise(usedHeld)),
    );
  }

  /// From here on the law wants no cash, from one person on one day.
  static const double mostCash = 200000;

  /// This customer gets nothing on credit, so what is open now has to be paid. The
  /// button cannot be pressed then. It does not choose "Paid" by itself either:
  /// whoever taps twice would write down money that never came.
  bool get mustPayNow => isSale && due > 0 && (credit?.isBlocked ?? false);

  /// What the button says: exactly what will be written down.
  String saveWords(String Function(double) money) {
    switch (kind) {
      case InvoiceType.deliveryChallan:
        return 'Save the delivery slip';
      case InvoiceType.proforma:
        return 'Save the proforma';
      default:
    }
    if (total <= 0) return 'Save the bill';
    if (toPay <= 0) return 'Save, paid with their money';
    if (mustPayNow) return 'They have to pay now';
    final name = partyName;
    // A long name would make the words too small to read.
    final who = name.isEmpty || name.length > 16 ? 'they' : name;
    return switch (paid) {
      null => 'Save, ${money(toPay)}',
      BillPaid.later =>
        'Save, ${who == 'they' ? 'they owe' : '$who owes'} ${money(due)}',
      BillPaid.full => 'Save, ${money(taken)} ${way.words}',
      BillPaid.part =>
        taken > 0 && due > 0
            ? 'Save, ${money(taken)} paid, ${money(due)} left'
            : 'Save, ${money(toPay)}',
    };
  }

  // --- Is it a bill? ---------------------------------------------------------

  /// Whether there is anything somebody would miss.
  bool get isBegun =>
      (lines.isNotEmpty || _customer != null || hasOwnNotes) &&
      _asItCame != _asItIs;

  /// All that is on the bill, to see whether anybody has changed it.
  String get _asItIs => '${written(at: DateTime(2000)).toMap()}';
  String? _asItCame;

  /// It was filled from a slip, an order or a draft just now. Whoever goes back
  /// without touching it loses nothing, and is not asked whether to throw it away.
  void isUntouched() => _asItCame = _asItIs;

  /// Why the goods are not ready, or null.
  String? get goodsProblem {
    if (lines.isEmpty) return 'Put something on the bill first.';
    for (final line in lines) {
      if (line.pieces <= 0) {
        return 'How many ${line.name}? Write a number, or take it off.';
      }
    }
    if (isSale && total <= 0) {
      return 'This bill comes to nothing. Write a price first.';
    }
    return discountProblem;
  }

  /// Why it cannot be saved yet, in the order the page is read, or null. What the
  /// goods lack is in [shorts].
  String? problem(String Function(double) money) {
    if (goodsProblem case final no?) return no;
    if (!isSale) {
      return partyName.isEmpty ? 'Who is this for? Choose a customer.' : null;
    }
    if (lacksBuyer) {
      return 'A bill of ${money(bigBill)} or more needs their name, address and '
          'state.';
    }
    // Nothing to pay, or all of it with money the shop holds.
    if (toPay <= 0) return null;
    if (paid == null) return 'Is it paid? Choose one.';
    if (paid == BillPaid.part) {
      if (taken <= 0) return 'How much did they pay? Write the amount.';
      if (toPaise(taken) > toPaise(toPay)) {
        return 'That is more than the bill. Write ${money(toPay)} or less.';
      }
    }
    if (way == BillWay.both &&
        taken > 0 &&
        (_amount(cashPart) <= 0 ||
            toPaise(_amount(cashPart)) >= toPaise(taken))) {
      return 'How much of it was cash? The rest is UPI.';
    }
    if (due <= 0) return null;
    if (_customer == null) {
      return '${money(due)} is still to pay. Choose who owes it.';
    }
    final stands = credit;
    return stands != null && stands.isBlocked
        ? '${stands.customerName}: ${stands.reason} Take the money now, or '
              'finish it later.'
        : null;
  }

  /// From this amount on a bill to somebody without a GST number has to say who
  /// they are and where they live (rule 46 of the GST rules).
  static const double bigBill = 50000;

  /// Whether to ask who buys. Only a shop with GST has to know.
  bool get asksBuyer =>
      isSale &&
      shop().enableTax &&
      total >= bigBill &&
      (_customer?.gstin ?? '').trim().isEmpty;

  /// Whether something of that is still missing.
  bool get lacksBuyer =>
      asksBuyer && (partyName.isEmpty || _address.isEmpty || _state.isEmpty);

  // --- The bill --------------------------------------------------------------

  /// The bill as it stands on the page.
  InvoiceModel written({
    InvoiceStatus status = InvoiceStatus.sent,
    String userId = '',
    String userName = '',
    String registerSessionId = '',
    DateTime? at,
  }) {
    final now = at ?? DateTime.now();
    final settings = shop();
    final name = partyName;
    final off = settings.enableDiscounts ? discount : PosDiscount.none;
    final bill = InvoiceModel(
      id: id,
      invoiceType: kind,
      // It gets one when it is saved. One from before has it already.
      invoiceNumber: draft?.invoiceNumber ?? '',
      customerId: _customer?.id ?? '',
      customerName: name.isEmpty ? walkIn : name,
      customerPhone: _customer?.phone ?? buyerPhone,
      customerAddress: _address,
      customerGstin: _customer?.gstin ?? '',
      status: status,
      reverseCharge: reverseCharge,
      items: [
        for (final line in lines)
          InvoiceItem(
            productId: line.productId,
            productName: line.name,
            hsnCode: line.hsnCode,
            quantity: line.pieces,
            unit: line.baseUnit,
            unitPrice: line.unitPrice,
            costPrice: line.costPrice,
            discountPercent: settings.enableDiscounts
                ? line.discountPercent
                : 0,
            taxRate: settings.enableTax ? line.taxRate : 0,
            location: movesGoods && line.productId.isNotEmpty
                ? placeOf(line)
                : '',
            unitCostAtSale: line.costAtSale,
            listPrice:
                line.isAgreed ||
                    line.usual <= 0 ||
                    (line.net - line.usual).abs() < 0.005
                ? null
                : line.usual,
          ),
      ],
      discountPercent: off.isPercent ? off.value : 0,
      discountAmount: off.isPercent ? 0 : off.value,
      invoiceDate: date,
      dueDate: dueDay.isBefore(date) ? date : dueDay,
      notes: notes.text.trim(),
      termsText: settings.invoiceFooter,
      vehicleNumber: vehicle.text.trim().toUpperCase(),
      transporterName: transporter.text.trim(),
      linkedSalesOrderId: order?.id ?? '',
      quotationId: quotation?.id ?? '',
      fromPaperId: fromPaperId,
      nameSlipId: slipId,
      registerSessionId: registerSessionId,
      createdBy: userId,
      createdByName: userName,
      createdAt: now,
      updatedAt: now,
    );
    return withSums(
      bill,
      shop: settings,
      gstInside: gstInside,
      roundsOff: roundsOff,
      partyState: _state,
    );
  }

  /// The bill to save, with the money that changed hands. What is paid with money
  /// the shop holds is not in it: that is taken when the bill is saved.
  InvoiceModel finished({
    required String userId,
    required String userName,
    String registerSessionId = '',
    DateTime? at,
  }) {
    final now = at ?? DateTime.now();
    final owes = due > 0;
    final bill = written(
      userId: userId,
      userName: userName,
      registerSessionId: registerSessionId,
      at: now,
    ).copyWith(collectedBy: owes ? collectedBy : '');
    final payments = [
      for (final (index, (way, amount)) in _purse.indexed)
        PaymentRecord(
          id: 'pay-$id-$index',
          amount: amount,
          date: now,
          method: way.method,
          referenceNumber: way == BillWay.cash ? '' : reference.text.trim(),
        ),
    ];
    return payments.isEmpty ? bill : billAfter(bill, add: payments, now: now);
  }

  /// The same, to go on with another time. Nobody owes anything on it yet.
  InvoiceModel unfinished({
    required String userId,
    required String userName,
    DateTime? at,
  }) {
    final before = draft;
    final bill = written(
      status: InvoiceStatus.draft,
      userId: before?.createdBy ?? userId,
      userName: before?.createdByName ?? userName,
      at: at,
    );
    return bill.copyWith(
      amountDue: 0,
      createdAt: before?.createdAt,
      stockDeducted: before?.stockDeducted,
    );
  }

  // --- Filling it in ---------------------------------------------------------

  void _clearLines() {
    // Their fields may still be on the screen.
    _gone.addAll(lines);
    lines.clear();
  }

  /// A line for [pieces] of a product as it is today, or, when the shop has it no
  /// more, as it stood on the old paper.
  BillLine _lineFor(
    String productId,
    String name,
    int pieces, {
    InvoiceItem? old,
  }) {
    final product = productById(productId);
    final line = product != null
        ? BillLine.of(product)
        : BillLine(
            productId: productId,
            name: name,
            hsnCode: old?.hsnCode ?? '',
            baseUnit: old?.unit ?? 'pcs',
            packUnit: old?.unit ?? 'pcs',
            costPrice: old?.costPrice ?? 0,
          );
    line.pieces = pieces;
    line.tax.text = _rate(old?.taxRate ?? gstRateOf(product, shop()));
    lines.add(line);
    _offer(line);
    return line;
  }

  void _agreed(BillLine line, double price, {double discount = 0}) => line
    ..isAgreed = true
    ..usual = price
    ..offer(price, discount: discount);

  void _takeCustomer(
    CustomerModel? customer, {
    required String id,
    required String name,
    String phone = '',
    required DateTime since,
  }) => setCustomer(
    customer ??
        (id.isEmpty
            ? null
            // Not loaded, or hidden since. It is still their bill.
            : CustomerModel(
                id: id,
                name: name,
                phone: phone,
                createdAt: since,
                updatedAt: since,
              )),
  );

  void fillGoods(Iterable<InvoiceStartItem> goods) {
    _clearLines();
    for (final one in goods) {
      if (productById(one.productId) == null) continue;
      _lineFor(one.productId, one.name, one.quantity);
    }
    notifyListeners();
  }

  /// The goods of [bill] once more, at what they cost today, beside those that are
  /// here already. What the shop has no more stays away.
  void addAllOf(InvoiceModel bill) {
    final many = <String, int>{};
    for (final item in bill.items) {
      if (item.quantity <= 0) continue;
      final id = item.productId;
      if (id.isNotEmpty) {
        // Two lines of one thing, from two places: the place is chosen anew.
        many[id] = (many[id] ?? 0) + item.quantity;
      } else if (!lines.any((l) => l.name == item.productName)) {
        _lineFor(
          '',
          item.productName,
          item.quantity,
          old: item,
        ).offer(item.unitPrice);
      }
    }
    for (final MapEntry(key: id, value: pieces) in many.entries) {
      final product = productById(id);
      if (product == null || lines.any((l) => l.productId == id)) continue;
      _lineFor(id, product.name, pieces);
    }
    notifyListeners();
  }

  /// Whether all of [bill] that can be is on this one.
  bool hasAllOf(InvoiceModel bill) => bill.items.every(
    (item) => item.productId.isEmpty
        ? lines.any((l) => l.name == item.productName)
        : productById(item.productId) == null ||
              lines.any((l) => l.productId == item.productId),
  );

  /// What of [from] is on no bill yet. The price is the one of the order.
  void fillOrder(SalesOrderModel from, {CustomerModel? customer}) {
    order = from;
    _sentBefore = sentWithoutBill(from);
    _agreedFirst = true;
    _takeCustomer(
      customer,
      id: from.customerId,
      name: from.customerName,
      since: from.createdAt,
    );
    _clearLines();
    for (final item in from.items) {
      final open = openToBill(from, item);
      if (open.sent + open.toGo <= 0) continue;
      _agreed(
        _lineFor(item.productId, item.productName, open.sent + open.toGo),
        item.unitPrice,
      );
    }
    notifyListeners();
  }

  /// The goods that are tied up under a name, at the price of that day.
  void fillSlip(NameSlip from, {CustomerModel? customer}) {
    _tiedUnder(from);
    _takeCustomer(
      customer,
      id: from.customerId,
      name: from.name,
      phone: from.phone,
      since: from.since,
    );
    if (_customer == null && from.hasName) {
      buyerName.text = from.name;
      buyerPhone = from.phone;
    }
    _clearLines();
    final names = {for (final l in from.lines) l.productId: l.productName};
    for (final MapEntry(key: id, value: name) in names.entries) {
      _tiedLine(from, id, name);
    }
    notifyListeners();
  }

  /// The goods that are tied up for this customer come on the bill that is begun.
  /// What is on it already of the same things is a part of them.
  void joinSlip(NameSlip slip) {
    _tiedUnder(slip);
    final before = [...lines];
    lines.clear();
    final names = {for (final l in slip.lines) l.productId: l.productName};
    for (final MapEntry(key: id, value: name) in names.entries) {
      _tiedLine(slip, id, name);
    }
    for (final line in before) {
      final tied = names.containsKey(line.productId)
          ? slip.remainingOf(line.productId)
          : 0;
      final more = line.pieces - tied;
      if (more > 0) {
        if (tied > 0) line.pieces = more;
        lines.add(line);
      } else {
        _gone.add(line);
      }
    }
    notifyListeners();
  }

  void _tiedLine(NameSlip slip, String id, String name) {
    final line = _lineFor(id, name, slip.remainingOf(id))..isTied = true;
    final price = slip.lines.firstWhere((l) => l.productId == id).price;
    if (price != null) _agreed(line, price);
  }

  void _tiedUnder(NameSlip slip) {
    slipId = slip.isSlip ? slip.id : '';
    _slipOf = slip.customerId;
    keptForIt = keptOn(slip.lines);
  }

  /// What stays of the slip when [bill] is made of it. Null when it is done.
  SlipLeft? slipLeftBy(InvoiceModel bill) {
    if (slipId.isEmpty) return null;
    final goods = keptForIt.keys.any(
      (id) =>
          tiedUpOf(id) >
          bill.items
              .where((item) => item.productId == id)
              .fold(0, (all, item) => all + item.quantity),
    );
    final left = SlipLeft(
      slipId: slipId,
      party: KhataParty(
        id: bill.customerId,
        name: bill.customerName,
        phone: bill.customerPhone,
      ),
      goods: goods,
      money: goods ? 0 : fromPaise(toPaise(held) - toPaise(usedHeld)),
    );
    return left.isNothing ? null : left;
  }

  /// How many of each product [holds] keep, by the place where they lie.
  static Map<String, Map<String, int>> keptOn(Iterable<StockHoldModel> holds) {
    final kept = <String, Map<String, int>>{};
    for (final hold in holds) {
      if (!hold.isOpen) continue;
      final places = kept[hold.productId] ??= {};
      places[hold.location] =
          (places[hold.location] ?? 0) + hold.remainingQuantity;
    }
    return kept;
  }

  /// Everything on [from], at the prices that were promised, and added up in the
  /// same way.
  void fillQuotation(QuotationModel from, {CustomerModel? customer}) {
    quotation = from;
    gstInside = from.taxInclusive;
    roundsOff = from.roundsOff;
    _agreedFirst = true;
    _takeCustomer(
      customer,
      id: from.customerId,
      name: from.customerName,
      phone: from.customerPhone,
      since: from.createdAt,
    );
    _clearLines();
    for (final item in from.lines) {
      if (item.quantity <= 0) continue;
      final line = _lineFor(item.productId, item.productName, item.quantity);
      _agreed(line, item.unitPrice, discount: item.discountPercent);
      line.tax.text = _rate(item.taxRate);
    }
    if (from.notes.isNotEmpty) notes.text = from.notes;
    notifyListeners();
  }

  /// An unfinished bill, with everything that is on it.
  void fillDraft(
    InvoiceModel from, {
    CustomerModel? customer,
    SalesOrderModel? order,
    QuotationModel? quotation,
    NameSlip? slip,
  }) {
    draft = from;
    id = from.id;
    _kind = from.invoiceType;
    this.order = order;
    this.quotation = quotation;
    if (order != null) _sentBefore = sentWithoutBill(order);
    if (quotation != null) roundsOff = quotation.roundsOff;
    if (slip != null) _tiedUnder(slip);
    _agreedFirst = order != null || quotation != null;
    _fillPaper(
      from,
      customer: customer,
      isAgreed: _agreedFirst || slip != null || from.fromPaperId.isNotEmpty,
    );
    for (final line in lines) {
      line.isTied = keptForIt.containsKey(line.productId) && slip != null;
    }
    fromPaperId = from.fromPaperId;
    notes.text = from.notes;
    // Nobody chose that day, it was the day on which it was begun.
    if (_dayOf(from.invoiceDate) != _dayOf(from.createdAt)) {
      date = from.invoiceDate;
    }
    final days = _dayOf(
      from.dueDate,
    ).difference(_dayOf(from.invoiceDate)).inDays;
    final usual = dueDateFor(
      day: from.invoiceDate,
      payDay: _customer?.payDay ?? 0,
      termDays: _customer?.paymentTermDays ?? 0,
      shopDays: shop().defaultPaymentTermDays,
    );
    if (_dayOf(from.dueDate) != _dayOf(usual)) {
      _due = _dayOf(date) == _dayOf(from.invoiceDate)
          ? from.dueDate
          : date.copyWith(day: date.day + math.max(0, days));
    }
    notifyListeners();
  }

  /// The goods and the customer of a delivery slip, or of a bill before the sale.
  void fillFromPaper(InvoiceModel from, {CustomerModel? customer}) {
    fromPaperId = from.id;
    _fillPaper(from, customer: customer, isAgreed: true);
    if (from.notes.isNotEmpty) notes.text = from.notes;
    notifyListeners();
  }

  void _fillPaper(
    InvoiceModel from, {
    CustomerModel? customer,
    required bool isAgreed,
  }) {
    _takeCustomer(
      customer,
      id: from.customerId,
      name: from.customerName,
      phone: from.customerPhone,
      since: from.createdAt,
    );
    if (_customer == null && from.customerName != walkIn) {
      buyerName.text = from.customerName;
      buyerPhone = from.customerPhone;
      buyerAddress.text = from.customerAddress;
      buyerState = from.placeOfSupply;
    }
    gstInside = from.taxInclusive;
    reverseCharge = from.reverseCharge;
    vehicle.text = from.vehicleNumber;
    transporter.text = from.transporterName;
    // A bill had both once. In rupees they come to the same.
    discount = from.discountPercent > 0 && from.discountAmount > 0
        ? PosDiscount.amount(from.invoiceDiscount)
        : from.discountAmount > 0
        ? PosDiscount.amount(from.discountAmount)
        : PosDiscount.percent(from.discountPercent);
    _clearLines();
    for (final item in from.items) {
      final line = _lineFor(
        item.productId,
        item.productName,
        item.quantity,
        old: item,
      );
      if (isAgreed || item.productId.isEmpty) {
        _agreed(line, item.unitPrice, discount: item.discountPercent);
      } else {
        line
          ..show(item.unitPrice)
          ..discount.text = BillLine.figure(item.discountPercent);
      }
      if (item.location.isNotEmpty && item.location != place) {
        line.place = item.location;
      }
      if (from.isDraft) line.costAtSale = item.unitCostAtSale;
    }
  }

  static double _amount(TextEditingController field) =>
      fromPaise(math.max(0, toPaise(double.tryParse(field.text.trim()) ?? 0)));

  /// `18`, or `0` where a thing has none: an empty field would ask for it.
  static String _rate(double rate) => rate == 0 ? '0' : BillLine.figure(rate);
}
