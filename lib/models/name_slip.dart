import '../utils/date_formats.dart';
import '../utils/paper_code.dart';
import 'stock_hold_model.dart';
import 'transfer_order_model.dart';

/// Goods that are tied up for one person, with their name on a slip of paper.
///
/// It is not a record of its own: every product on it is one line of what is kept
/// aside, and the lines name their slip. So everything that knows about kept-aside
/// stock knows about slips, also an app from before. Money given for it lies in
/// the khata of the person, under [id].
class NameSlip {
  NameSlip._(this.id, this.lines) : assert(lines.isNotEmpty);

  /// The one that all its lines name. For goods of an order its id, and for what
  /// was kept aside before there were slips, one that is made up.
  final String id;
  final List<StockHoldModel> lines;

  /// The same goods as a slip with the [id], after [SlipService.asSlip].
  NameSlip named(String id) => NameSlip._(id, [
    for (final line in lines)
      line.copyWith(sourceType: StockHoldSourceType.slip, sourceId: id),
  ]);

  StockHoldModel get _any => lines.first;

  bool get isSlip => _any.sourceType == StockHoldSourceType.slip;

  /// Goods of an order or a bill. That says when they go, not this list.
  bool get isOrder => _any.isOrderLinked;
  String get orderId => isOrder ? _any.sourceId : '';

  String get customerId => _any.customerId;
  String get phone => _any.customerPhone;

  /// Whose it is, or what stands on it in place of a name.
  String get name {
    if (_any.customerName.trim().isNotEmpty) return _any.customerName.trim();
    if (isOrder) return 'For an order';
    final said = _any.reason.trim();
    if (said.isNotEmpty) return said;
    final number = _any.challanNumber.trim();
    return number.isEmpty ? 'No name on it' : 'Challan $number';
  }

  /// Whether somebody's name is on it.
  bool get hasName => _any.customerName.trim().isNotEmpty;

  /// The digits to write on the paper and to say on the phone. Goods of an order go
  /// by its number, SO-0008: written on them are only the letters of its address.
  String get code => isSlip
      ? codeOf(id)
      : switch (PaperNumbers.of(orderId)) {
          final number? => paperCode('SO', orderId, number),
          null => _any.challanNumber.trim(),
        };

  static String codeOf(String id) => TransferOrderModel.codeOf(id);

  String get note => _any.notes.trim();
  String get byName => _any.createdByName;
  String get by => _any.createdBy;
  DateTime get since => _any.createdAt;

  /// The last day they wait for it. Null when nobody said one.
  DateTime? get until => _latest((line) => line.expiresAt);

  /// When they were last told that it waits, and by whom.
  DateTime? get remindedAt => _latest((line) => line.remindedAt);
  String get remindedBy => lines
      .where((line) => line.remindedAt == remindedAt)
      .map((line) => line.remindedByName)
      .firstWhere((name) => name.isNotEmpty, orElse: () => '');

  /// Mostly the same on all of them. A thing that was added later has its own.
  DateTime? _latest(DateTime? Function(StockHoldModel line) of) {
    DateTime? found;
    for (final line in lines) {
      final at = of(line);
      if (at != null && (found == null || at.isAfter(found))) found = at;
    }
    return found;
  }

  /// What was on it and went to somebody else, on the lines that are still there.
  List<StockHoldModel> get soldAway => [
    for (final line in lines)
      if (line.soldQuantity > 0) line,
  ];

  /// The last day has passed.
  bool isOver({DateTime? now}) =>
      until != null && AppDates.isOver(until!, now: now);

  /// How many days are left: 0 is today, below 0 is over. Null without a day.
  int? daysLeft({DateTime? now}) =>
      until == null ? null : AppDates.daysUntil(until!, now: now);

  int get pieces => lines.fold(0, (sum, l) => sum + l.remainingQuantity);

  /// The products on it. One that is tied in two places is one of them.
  List<String> get productIds => {for (final l in lines) l.productId}.toList();

  int remainingOf(String productId) => lines
      .where((l) => l.productId == productId)
      .fold(0, (sum, l) => sum + l.remainingQuantity);

  /// What it comes to at the prices of the day it was tied. Null when a price is
  /// missing: half a sum is a wrong one.
  double? get worth {
    var sum = 0.0;
    for (final l in lines) {
      if (l.price == null) return null;
      sum += l.price! * l.remainingQuantity;
    }
    return sum;
  }

  /// "Banarasi saree and 2 more".
  String get goods {
    final names = {for (final l in lines) l.productId: l.productName}.values;
    final others = names.length - 1;
    return '${names.first}${others > 0 ? ' and $others more' : ''}';
  }

  /// The slips that [holds] are the lines of, only what is still kept.
  ///
  /// Those that are over come first, then the soonest day, then those without
  /// one, the oldest first. [nameOfOrder] knows for whom an order is.
  static List<NameSlip> of(
    Iterable<StockHoldModel> holds, {
    String Function(String orderId)? nameOfOrder,
  }) {
    final byId = <String, List<StockHoldModel>>{};
    for (final hold in holds) {
      if (!hold.isOpen) continue;
      final line = hold.isOrderLinked && hold.customerName.isEmpty
          ? hold.copyWith(customerName: nameOfOrder?.call(hold.sourceId) ?? '')
          : hold;
      (byId[_idOf(hold)] ??= []).add(line);
    }
    return [
      for (final MapEntry(key: id, value: lines) in byId.entries)
        NameSlip._(id, lines..sort(_firstTied)),
    ]..sort(_soonest);
  }

  /// Before there were slips a number was typed, and most people typed "1". Two
  /// customers with a "1" became one, and freeing it freed the goods of both. What
  /// was kept aside together has the same moment.
  static String _idOf(StockHoldModel hold) => hold.sourceId.isNotEmpty
      ? hold.sourceId
      : 'before ${hold.challanNumber.trim()} '
            '${hold.createdAt.microsecondsSinceEpoch}';

  /// As they were tied up. The tenth thing is "-9", and "-10" comes after it.
  static int _firstTied(StockHoldModel a, StockHoldModel b) {
    final when = a.createdAt.compareTo(b.createdAt);
    if (when != 0) return when;
    final long = a.id.length.compareTo(b.id.length);
    return long != 0 ? long : a.id.compareTo(b.id);
  }

  static int _soonest(NameSlip a, NameSlip b) {
    final (x, y) = (a.until, b.until);
    if (x != null && y != null) {
      final days = AppDates.daysUntil(x).compareTo(AppDates.daysUntil(y));
      if (days != 0) return days;
    } else if (x != null || y != null) {
      return x != null ? -1 : 1;
    }
    return a.since.compareTo(b.since);
  }
}
