import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../models/billing_settings_model.dart';
import '../../models/customer_model.dart';
import '../../models/name_slip.dart';
import '../../models/pos_cart.dart';
import '../../models/pos_slip.dart';
import '../../models/product_model.dart';
import '../../services/pos_draft_store.dart';
import '../../utils/helper_discount.dart' as reductions;
import '../../utils/stock_places.dart';

/// What happened when an item was rung up.
sealed class PosAddResult {
  const PosAddResult();
}

class PosAdded extends PosAddResult {
  const PosAdded(this.line, {this.notice = ''});

  final PosLine line;

  /// Something the cashier should know, such as where the item is coming from.
  final String notice;
}

/// None left where this counter sells from, and more than one other place has
/// some: the cashier has to say which.
class PosNeedsLocation extends PosAddResult {
  const PosNeedsLocation(this.options);

  final List<String> options;
}

class PosNotAdded extends PosAddResult {
  const PosNotAdded(this.reason);

  final String reason;
}

/// Not so many are free, and some that stand there are kept for others. Whoever
/// is at the counter has to say what happens.
class PosKept extends PosAddResult {
  const PosKept(this.reason, {required this.quantity});

  /// For somebody who may not know for whom they are kept.
  final String reason;

  /// How many were asked for.
  final int quantity;
}

/// The bills at one counter: the open one, the ones on hold, and the rules for
/// changing them.
///
/// Holds no widgets and reads no providers, so everything a cashier can do to
/// a bill is testable without a screen.
class PosController extends ChangeNotifier {
  PosController({
    required this.companyId,
    required this.userId,
    required this.newId,
    required this.settings,
    required this.productById,
    required this.priceFor,
    required this.locations,
    this.mainPlace,
    this.startPlace,
    this.isAdmin = false,
    this.askOwner = _askOwner,
    PosDraftStore store = const PosDraftStore(),
  }) : _store = store {
    _cart = _emptyBill();
  }

  final String companyId;
  final String userId;
  final bool isAdmin;

  /// "Ask Ramesh": who can do what this person may not.
  final String Function() askOwner;
  static String _askOwner() => 'Ask the owner';

  final String Function() newId;
  final BillingSettings Function() settings;
  final ProductModel? Function(String id) productById;
  final double Function(ProductModel product, String customerId, int quantity)
  priceFor;

  /// The shop's places.
  final List<String> Function() locations;

  /// The shop's main place, for goods that have none of their own.
  final String Function()? mainPlace;

  /// Where a bill takes goods from until somebody chooses another place.
  final String Function()? startPlace;
  final PosDraftStore _store;

  static const maxQuantity = 99999;

  late PosCart _cart;
  List<PosCart> _held = const [];
  PosCart? _undo;
  String _location = '';
  String _lastTouched = '';
  int _lineCount = 0;
  bool _restored = false;
  bool _saveQueued = false;
  bool _disposed = false;
  DateTime? _startedAt;

  /// Products of which somebody looked and found more than the records say.
  final Set<String> _moreThere = {};

  PosCart get cart => _cart;

  /// How long ago the first item went on the open bill. Null when that is not
  /// known, or says nothing: the bill was on hold, or is from before a restart.
  Duration? get timeOnBill => switch (_startedAt) {
    null => null,
    final since => DateTime.now().difference(since),
  };
  List<PosCart> get held => List.unmodifiable(_held);
  bool get restored => _restored;
  bool get canUndo => _undo != null;

  /// The line changed last, so the list can bring it into view and mark it.
  String get lastTouched => _lastTouched;

  String get defaultLocation =>
      mainPlace?.call() ?? locations().firstOrNull ?? 'Main';

  /// Where this counter takes its stock from.
  String get location {
    final start = startPlace?.call() ?? defaultLocation;
    if (_location.isEmpty) return start;
    final all = locations();
    // The remembered place may have been renamed or removed since.
    return all.isEmpty || all.contains(_location) ? _location : start;
  }

  PosCart _emptyBill() => PosCart(id: newId(), createdAt: DateTime.now());

  // --- Opening and saving --------------------------------------------------

  Future<void> restore() async {
    final location = await _store.loadLocation(companyId);
    final drafts = await _store.load(companyId, userId);
    if (_disposed) return;
    _location = location;
    _held = drafts.held;
    // Anything rung up while this was loading wins over the saved bill, which
    // goes to the held list instead of being dropped.
    final open = drafts.open;
    if (open != null && open.isNotEmpty) {
      if (_cart.isEmpty) {
        _cart = open;
      } else {
        _held = [open, ..._held];
      }
    }
    _restored = true;
    notifyListeners();
    _queueSave();
  }

  void _changed({bool keepUndo = false}) {
    if (!keepUndo) _undo = null;
    notifyListeners();
    _queueSave();
  }

  /// One write per burst of changes: a held-down "+" would otherwise rewrite
  /// the whole bill dozens of times a second.
  ///
  /// Nothing is written before [restore] has read what is there, or an item
  /// rung up in the first moments would overwrite the bill being loaded.
  void _queueSave() {
    if (_saveQueued || !_restored) return;
    _saveQueued = true;
    scheduleMicrotask(() {
      _saveQueued = false;
      unawaited(flush());
    });
  }

  Future<bool> flush() =>
      _store.save(companyId, userId, PosDrafts(open: _cart, held: _held));

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void setLocation(String value) {
    _location = value;
    unawaited(_store.saveLocation(companyId, value));
    notifyListeners();
  }

  // --- Stock ---------------------------------------------------------------

  /// Units of [product] this bill can still take from [place]. What is tied up
  /// for this customer is free for them, and for nobody else.
  int freeAt(ProductModel product, String place) {
    if (!isShelf(place)) return 0;
    final unlocated = product.locationQuantities.isEmpty;
    final there = unlocated
        ? (place == defaultLocation ? product.quantity : 0)
        : math.max(0, product.locationQuantities[place] ?? 0) -
              (product.heldLocationQuantities[place] ?? 0) +
              _allowed(product.id, place);
    final left = math.min(
      there - _cart.quantityOf(product.id, place),
      product.sellableQuantity +
          _allowed(product.id) -
          _cart.quantityOf(product.id),
    );
    return math.max(0, left);
  }

  /// How many of what is kept aside this bill may take: those of its own slip,
  /// and those that somebody allowed. With a [place] only what is kept there.
  int _allowed(String productId, [String? place]) {
    final own = _cart.slip?.goods[productId] ?? const <String, int>{};
    return [
      for (final MapEntry(key: at, value: many) in own.entries)
        if (place == null || at == place) many,
      for (final some in _cart.lent)
        if (some.productId == productId &&
            (place == null || some.place == place))
          some.many,
    ].fold(0, (all, many) => all + many);
  }

  /// Pieces of [product] that stand on a shelf and are kept for others than the
  /// person of this bill.
  int keptForOthers(ProductModel product) => math.max(
    0,
    product.shelfQuantity - product.sellableQuantity - _allowed(product.id),
  );

  /// The pieces on this bill that are kept for others, by the line of their slip.
  /// Only those without which it does not work: what is free goes first.
  Map<PosLent, int> get soldFromOthers {
    final found = <PosLent, int>{};
    if (_cart.lent.isEmpty) return found;
    final wanted = <(String, String), int>{};
    for (final line in _cart.lines) {
      if (line.fromSlip || line.isCustom) continue;
      final at = (line.productId, line.location);
      wanted[at] = (wanted[at] ?? 0) + line.quantity;
    }
    for (final MapEntry(key: (id, place), value: many) in wanted.entries) {
      final product = productById(id);
      if (product == null) continue;
      final free = product.locationQuantities.isEmpty
          ? product.availableQuantity
          : product.availableAtLocation(place);
      var missing = many - free;
      final some = [
        for (final lent in _cart.lent)
          if (lent.productId == id) lent,
      ]..sort((a, b) => a.place == place ? -1 : (b.place == place ? 1 : 0));
      for (final lent in some) {
        final left = lent.many - (found[lent] ?? 0);
        final take = math.min(missing, left);
        if (take <= 0) continue;
        found[lent] = (found[lent] ?? 0) + take;
        missing -= take;
      }
    }
    return found;
  }

  /// Places that can still give up a unit, this counter's first, then by how
  /// much they hold. What is on the way lies in none of them.
  List<String> placesWith(ProductModel product) {
    final all = {...locations(), ...product.shelves.keys}
      ..removeWhere((l) => l.trim().isEmpty);
    if (all.isEmpty) all.add(defaultLocation);
    final here = location;
    return all.where((l) => freeAt(product, l) > 0).toList()..sort((a, b) {
      if (a == here) return -1;
      if (b == here) return 1;
      return freeAt(product, b).compareTo(freeAt(product, a));
    });
  }

  // --- Lines ---------------------------------------------------------------

  /// With [moreThere] somebody looked: there are more than the records say.
  PosAddResult add(
    ProductModel product, {
    int quantity = 1,
    String? from,
    bool moreThere = false,
  }) {
    if (moreThere) _moreThere.add(product.id);
    // Taken off and rung up again, it is still the one with their name on it.
    final tied = from == null ? _addTied(product, quantity) : null;
    if (tied != null && tied.$2 == quantity) return PosAdded(tied.$1);
    quantity -= tied?.$2 ?? 0;

    final allowShort = settings().allowSaleBeyondStock;
    var place = from ?? location;
    var notice = '';

    if (from == null && freeAt(product, place) < quantity) {
      final elsewhere = placesWith(
        product,
      ).where((l) => l != place && freeAt(product, l) >= quantity).toList();
      if (elsewhere.length > 1) return PosNeedsLocation(elsewhere);
      if (elsewhere.length == 1) {
        notice = '${product.name} is coming from ${elsewhere.single}.';
        // One stands right here, and whoever is quick takes that one.
        if ((product.heldLocationQuantities[place] ?? 0) > 0 &&
            (product.locationQuantities[place] ?? 0) > 0) {
          notice = 'What stands in $place is kept aside for somebody. $notice';
        }
        place = elsewhere.single;
      }
    }

    final free = freeAt(product, place);
    if (free < quantity) {
      if (_isKept(product)) {
        return PosKept(_shortMessage(product, place, free), quantity: quantity);
      }
      if (!allowShort) return PosNotAdded(_shortMessage(product, place, free));
      notice = free <= 0
          ? 'Your records show no ${product.name} at $place.'
          : 'Your records show only ${product.formatQuantity(free)} more of '
                '${product.name} at $place.';
    }

    if (_cart.isEmpty) _startedAt = DateTime.now();
    final existing = _cart.lines
        .where(
          (l) =>
              !l.fromSlip && l.productId == product.id && l.location == place,
        )
        .firstOrNull;
    final PosLine line;
    if (existing != null) {
      line = _repriced(
        existing.copyWith(
          quantity: math.min(existing.quantity + quantity, maxQuantity),
        ),
      );
      _replace(line);
    } else {
      line = PosLine.forProduct(
        product,
        id: _nextLineId(),
        quantity: quantity,
        unitPrice: priceFor(product, _cart.customerId, quantity),
        location: place,
      );
      _cart = _cart.copyWith(lines: [..._cart.lines, line]);
    }
    _lastTouched = line.id;
    _changed();
    return PosAdded(line, notice: notice);
  }

  /// Something not in the product list, sold by name and price.
  PosLine addCustom({
    required String name,
    required double price,
    int quantity = 1,
    double? taxRate,
  }) {
    if (_cart.isEmpty) _startedAt = DateTime.now();
    final line = PosLine(
      id: _nextLineId(),
      name: name.trim().isEmpty ? 'Other item' : name.trim(),
      quantity: quantity,
      unitPrice: price,
      listPrice: price,
      taxRate: taxRate,
    );
    _cart = _cart.copyWith(lines: [..._cart.lines, line]);
    _lastTouched = line.id;
    _changed();
    return line;
  }

  /// Sets a line's quantity, zero removing it. Returns why it could not.
  String? setQuantity(String lineId, int quantity) {
    final line = _cart.lineById(lineId);
    if (line == null) return null;
    if (quantity <= 0) {
      removeLine(lineId);
      return null;
    }
    if (quantity > maxQuantity) return 'That is more than one bill can hold.';
    final product = productById(line.productId);
    if (product != null && quantity > line.quantity) {
      final more = quantity - line.quantity;
      if (line.fromSlip && more > tiedLeft(line)) {
        return 'Only ${product.formatQuantity(line.quantity + tiedLeft(line))} '
            'of ${product.name} are tied up at this price. Tap it on the shelf '
            'for another.';
      }
      final free = freeAt(product, line.location);
      if (more > free &&
          (_isKept(product) || !settings().allowSaleBeyondStock)) {
        return _shortMessage(product, line.location, free + line.quantity);
      }
    }
    _replace(_repriced(line.copyWith(quantity: quantity)));
    _lastTouched = lineId;
    _changed();
    return null;
  }

  String? changeQuantity(String lineId, int by) {
    final line = _cart.lineById(lineId);
    return line == null ? null : setQuantity(lineId, line.quantity + by);
  }

  void setPrice(String lineId, double price) {
    final line = _cart.lineById(lineId);
    if (line == null || price < 0) return;
    _replace(
      line.copyWith(
        unitPrice: price,
        priceEdited: (price - line.listPrice).abs() > 0.004,
      ),
    );
    _lastTouched = lineId;
    _changed();
  }

  void setLineDiscount(String lineId, PosDiscount discount) {
    final line = _cart.lineById(lineId);
    if (line == null) return;
    _replace(line.copyWith(discount: discount));
    _lastTouched = lineId;
    _changed();
  }

  /// Moves a line to another place, joining a line already there.
  String? setLineLocation(String lineId, String place) {
    final line = _cart.lineById(lineId);
    final product = line == null ? null : productById(line.productId);
    if (line == null || product == null || place == line.location) return null;
    if (line.fromSlip) {
      return 'It is tied up in ${line.location}, and leaves from there.';
    }
    final free = freeAt(product, place);
    if (free < line.quantity && !settings().allowSaleBeyondStock) {
      return _shortMessage(product, place, free);
    }
    final twin = _cart.lines
        .where(
          (l) =>
              !l.fromSlip &&
              l.productId == line.productId &&
              l.location == place,
        )
        .firstOrNull;
    if (twin == null) {
      _replace(line.copyWith(location: place));
      _lastTouched = lineId;
    } else {
      _cart = _cart.copyWith(
        lines: [
          for (final l in _cart.lines)
            if (l.id == twin.id)
              _repriced(l.copyWith(quantity: l.quantity + line.quantity))
            else if (l.id != lineId)
              l,
        ],
      );
      _lastTouched = twin.id;
    }
    _changed();
    return null;
  }

  void removeLine(String lineId) {
    _undo = _cart;
    _cart = _cart.copyWith(
      lines: _cart.lines.where((l) => l.id != lineId).toList(),
    );
    _changed(keepUndo: true);
  }

  void clear() {
    if (_cart.isEmpty) return;
    _undo = _cart;
    _cart = _emptyBill();
    _changed(keepUndo: true);
  }

  /// Puts back what [removeLine] or [clear] took away.
  void undo() {
    final previous = _undo;
    if (previous == null) return;
    _cart = previous;
    _changed();
  }

  // --- The bill ------------------------------------------------------------

  void setDiscount(PosDiscount discount) {
    _cart = _cart.copyWith(discount: discount);
    _changed();
  }

  void setCollectedBy(String name) {
    _cart = _cart.copyWith(collectedBy: name.trim());
    _changed();
  }

  void setNote(String note) {
    _cart = _cart.copyWith(note: note.trim());
    _changed();
  }

  /// Picking the customer after ringing up is the usual order of events, so
  /// the bill takes that customer's prices, except where a price was typed in.
  ///
  /// The slip of somebody else goes off the bill, and can be put back on it.
  void setCustomer(CustomerModel? customer) {
    final slip = _cart.slip;
    final other =
        slip != null &&
        slip.customerId.isNotEmpty &&
        slip.customerId != customer?.id;
    if (other) {
      _undo = _cart;
      _cart = _cart.withoutSlip();
    }
    _cart = _cart.withCustomer(customer);
    _cart = _cart.copyWith(lines: _cart.lines.map(_repriced).toList());
    _changed(keepUndo: other);
  }

  // --- Goods that are kept aside -------------------------------------------

  /// The person of [slip] stands here: their name and what is tied up for them go
  /// on the bill, at the price that stands on the slip.
  ///
  /// What was rung up of the same things before anybody knew who it is, and
  /// [asked] more of [product] just now, are theirs too and not on top of them.
  /// Gives why it cannot be, or null.
  String? takeSlip(
    NameSlip slip, {
    CustomerModel? customer,
    ProductModel? product,
    int asked = 0,
  }) {
    if (_cart.slip case final other? when other.id != slip.id) {
      return 'The slip of ${other.name} is on this bill. Finish it first.';
    }
    final tied = PosSlip.of(slip);
    if (_cart.isEmpty) _startedAt = DateTime.now();
    var lines = [
      for (final line in _cart.lines)
        if (!line.fromSlip) line,
    ];
    final theirs = <PosLine>[];
    for (final MapEntry(key: id, value: places) in tied.goods.entries) {
      final goods = productById(id);
      // It cannot be sold any more. On the slip it says so.
      if (goods == null) continue;
      final many = tied.keptOf(id);
      final rung = lines
          .where((l) => l.productId == id)
          .fold(0, (all, l) => all + l.quantity);
      final wanted = rung + (id == product?.id ? asked : 0);
      lines = _atMost(lines, id, math.max(0, wanted - many));
      for (final MapEntry(key: at, value: some) in _where(places).entries) {
        theirs.add(_tiedLine(goods, some, at, tied));
      }
    }
    _cart = _cart
        .withCustomer(
          customer ??
              CustomerModel(
                // Only a name on a paper: the shop has no record of them.
                id: slip.customerId,
                name: slip.name,
                phone: slip.phone,
                createdAt: slip.since,
                updatedAt: slip.since,
              ),
        )
        .copyWith(slip: tied, lines: [...theirs, ...lines]);
    _cart = _cart.copyWith(lines: _cart.lines.map(_repriced).toList());
    _lastTouched = theirs.lastOrNull?.id ?? '';
    _changed();
    return null;
  }

  /// Takes the goods of the slip off the bill. They stay tied up.
  void leaveSlip() {
    if (_cart.slip == null) return;
    _undo = _cart;
    _cart = _cart.withoutSlip();
    _changed(keepUndo: true);
  }

  /// [slip] as it is now: some of it may have been put back or handed out since.
  void slipIs(NameSlip slip) {
    if (_cart.slip?.id != slip.id) return;
    final now = PosSlip.of(slip);
    final before = _cart.slip!.goods;
    if (now.goods.length == before.length &&
        now.goods.entries.every((g) => mapEquals(g.value, before[g.key]))) {
      return;
    }
    _cart = _cart.copyWith(slip: now);
    _changed(keepUndo: true);
  }

  /// [some] that are kept for somebody else may go with this bill.
  void lend(PosLent some) {
    final before = _cart.lent
        .where((l) => l.lineId == some.lineId)
        .fold(0, (all, l) => all + l.many);
    _cart = _cart.copyWith(
      lent: [
        for (final other in _cart.lent)
          if (other.lineId != some.lineId) other,
        some.withMany(before + some.many),
      ],
    );
    _changed();
  }

  /// The goods on [lines] are tied up for their customer now, so they are off this
  /// bill. When nothing else was on it, the next customer comes.
  void tiedUp(Iterable<String> lines) {
    final gone = lines.toSet();
    final rest = [
      for (final line in _cart.lines)
        if (!gone.contains(line.id)) line,
    ];
    if (rest.isEmpty) return startNext();
    _cart = _cart.copyWith(lines: rest);
    _changed();
  }

  /// How many more of the thing on [line] are tied up for this customer there.
  int tiedLeft(PosLine line) => math.max(
    0,
    (_where(_cart.slip?.goods[line.productId] ?? const {})[line.location] ??
            0) -
        _cart.fromSlipOf(line.productId, line.location),
  );

  /// What is kept wherever it lies leaves from this counter.
  Map<String, int> _where(Map<String, int> places) {
    final found = <String, int>{};
    for (final MapEntry(key: place, value: many) in places.entries) {
      final at = place.trim().isEmpty || !isShelf(place) ? location : place;
      found[at] = (found[at] ?? 0) + many;
    }
    return found;
  }

  PosLine _tiedLine(
    ProductModel product,
    int quantity,
    String place,
    PosSlip slip,
  ) => PosLine.forProduct(
    product,
    id: _nextLineId(),
    quantity: quantity,
    unitPrice:
        slip.prices[product.id] ??
        priceFor(product, slip.customerId, slip.keptOf(product.id)),
    location: place,
    fromSlip: true,
  );

  /// Puts up to [quantity] of what is tied up for this customer on the bill, and
  /// says how many it were. Null when nothing more of it is tied up.
  (PosLine, int)? _addTied(ProductModel product, int quantity) {
    final slip = _cart.slip;
    if (slip == null) return null;
    PosLine? touched;
    var open = quantity;
    for (final MapEntry(key: place, value: many) in _where(
      slip.goods[product.id] ?? const {},
    ).entries) {
      final left = many - _cart.fromSlipOf(product.id, place);
      final take = math.min(open, left);
      if (take <= 0) continue;
      final line = _cart.lines
          .where(
            (l) =>
                l.fromSlip && l.productId == product.id && l.location == place,
          )
          .firstOrNull;
      if (line == null) {
        touched = _tiedLine(product, take, place, slip);
        _cart = _cart.copyWith(lines: [..._cart.lines, touched]);
      } else {
        touched = line.copyWith(quantity: line.quantity + take);
        _replace(touched);
      }
      open -= take;
    }
    if (touched == null) return null;
    _lastTouched = touched.id;
    _changed();
    return (touched, quantity - open);
  }

  /// [lines] with no more than [most] of a product, the first ones first.
  static List<PosLine> _atMost(
    List<PosLine> lines,
    String productId,
    int most,
  ) {
    var left = most;
    final kept = <PosLine>[];
    for (final line in lines) {
      if (line.productId != productId) {
        kept.add(line);
        continue;
      }
      final many = math.min(line.quantity, left);
      left -= many;
      if (many > 0) kept.add(line.copyWith(quantity: many));
    }
    return kept;
  }

  bool _isKept(ProductModel product) =>
      !_moreThere.contains(product.id) && keptForOthers(product) > 0;

  /// The customer's prices came, or changed, with goods already on the bill.
  void pricesChanged() {
    final lines = _cart.lines.map(_repriced).toList();
    if (lines.indexed.every(
      (l) => l.$2.unitPrice == _cart.lines[l.$1].unitPrice,
    )) {
      return;
    }
    _cart = _cart.copyWith(lines: lines);
    _changed();
  }

  /// Why this bill's reductions are more than the cashier may give, or null.
  String? get discountProblem => reductions.discountProblem(
    _cart.reductionPercent,
    settings(),
    isAdmin: isAdmin,
    askOwner: askOwner(),
  );

  // --- Holding -------------------------------------------------------------

  void hold({String label = ''}) {
    if (_cart.isEmpty) return;
    _held = [_cart.copyWith(label: label.trim()), ..._held];
    _cart = _emptyBill();
    _changed();
  }

  /// Brings a held bill back, holding the open one in its place. Returns what
  /// has changed in the catalogue since it was put aside.
  List<String> resume(String billId) {
    final bill = _held.where((b) => b.id == billId).firstOrNull;
    if (bill == null) return const [];
    _held = [
      if (_cart.isNotEmpty) _cart,
      for (final b in _held)
        if (b.id != billId) b,
    ];
    _cart = bill;
    _startedAt = null;
    final notes = _catchUp();
    _changed();
    return notes;
  }

  void discardHeld(String billId) {
    _held = _held.where((b) => b.id != billId).toList();
    _changed();
  }

  /// Starts the next customer after a sale is saved or queued.
  void startNext() {
    _cart = _emptyBill();
    _startedAt = null;
    _lastTouched = '';
    _moreThere.clear();
    _changed();
  }

  /// Gives the open bill a fresh id, for when its old one turns out to have
  /// been used by the same bill in another window.
  void renumber() {
    _cart = _cart.renumbered(newId());
    _changed();
  }

  /// Brings the open bill up to date with today's names and prices.
  List<String> catchUp() {
    if (_cart.isEmpty) return const [];
    final notes = _catchUp();
    if (notes.isNotEmpty) _changed();
    return notes;
  }

  List<String> _catchUp() {
    final notes = <String>[];
    final discountsOn = settings().enableDiscounts;
    final lines = <PosLine>[];
    for (final line in _cart.lines) {
      var next = discountsOn || line.discount.isNone
          ? line
          : line.copyWith(discount: PosDiscount.none);
      final product = line.isCustom ? null : productById(line.productId);
      if (!line.isCustom && product == null) {
        notes.add('${line.name} is no longer in your products.');
      } else if (product != null) {
        next = _repriced(
          next.copyWith(
            name: product.name,
            location: shelfOr(next.location, location),
          ),
        );
        if ((next.unitPrice - line.unitPrice).abs() > 0.004) {
          notes.add('${product.name} has a new price.');
        }
      }
      lines.add(next);
    }
    _cart = _cart.copyWith(
      lines: lines,
      discount: discountsOn ? null : PosDiscount.none,
    );
    return notes;
  }

  // --- Helpers -------------------------------------------------------------

  /// The line at the price its quantity earns. Price lists can have quantity
  /// slabs, so a price fixed at the first unit undersold or overcharged a
  /// larger one. A price typed in by hand stays.
  PosLine _repriced(PosLine line) {
    if (line.priceEdited || line.isCustom || line.fromSlip) return line;
    final product = productById(line.productId);
    if (product == null) return line;
    final price = priceFor(product, _cart.customerId, line.quantity);
    return line.copyWith(unitPrice: price, listPrice: price);
  }

  void _replace(PosLine line) {
    _cart = _cart.copyWith(
      lines: [
        for (final l in _cart.lines)
          if (l.id == line.id) line else l,
      ],
    );
  }

  String _nextLineId() =>
      '${DateTime.now().microsecondsSinceEpoch}-${_lineCount++}';

  String _shortMessage(ProductModel product, String place, int free) {
    if (free > 0) {
      return 'Only ${product.formatQuantity(free)} of ${product.name} left at '
          '$place.';
    }
    if (keptForOthers(product) case final kept when kept > 0) {
      return '${product.name}: ${product.formatQuantity(kept)} '
          '${kept == 1 ? 'is' : 'are'} there, but kept aside for somebody.';
    }
    // It may stand at the door already. Then the parcel has to be opened first.
    return product.onTheRoad > 0 && placesWith(product).isEmpty
        ? '${product.name}: ${product.formatQuantity(product.onTheRoad)} on the '
              'way. Open the parcel first.'
        : '${product.name} is out of stock at $place.';
  }
}
