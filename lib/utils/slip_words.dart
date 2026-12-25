import '../config/permissions.dart';
import '../config/routes.dart';
import '../models/name_slip.dart';
import '../models/user_model.dart';
import 'currency.dart';
import 'date_formats.dart';
import 'parcel_words.dart' show Waiting;
import 'slip_money.dart' show LooseMoney;
import 'whatsapp_share.dart';

/// Who may do what with goods that are tied up for a person.
extension SlipRights on UserModel {
  bool get maySeeSlips => hasPermission(AppPermissions.viewStockHolds);
  bool get mayTieSlips => hasPermission(AppPermissions.holdStock);

  /// Whoever makes bills is asked for goods that are kept, and has to know for
  /// whom.
  bool get mayKnowForWhom =>
      maySeeSlips || hasPermission(AppPermissions.createInvoices);

  /// Whoever tied it may untie it. The goods of others are for people with the
  /// right to do so.
  bool mayUntie(NameSlip slip) =>
      hasPermission(AppPermissions.releaseStock) ||
      slip.by == uid && mayTieSlips;
}

/// A name as one calls it, for a button: "Shree Ganesh" for the whole firm. A
/// button with all of it was too small to read.
String calledShort(String name, {int most = 18}) {
  final whole = name.trim();
  if (whole.length <= most) return whole;
  final words = whole.split(RegExp(r'\s+'));
  var short = words.first;
  for (final word in words.skip(1)) {
    if (short.length + 1 + word.length > most) break;
    short = '$short $word';
  }
  return short;
}

/// "Till Sunday", "Till tomorrow", "2 days over".
String dayWords(DateTime day, {DateTime? now}) =>
    switch (AppDates.daysUntil(day, now: now)) {
      -1 => 'Over since yesterday',
      final days when days < 0 => '${-days} days over',
      0 => 'Till today',
      1 => 'Till tomorrow',
      final days when days < 7 => 'Till ${AppDates.of('EEEE').format(day)}',
      _ => 'Till ${AppDates.shortDay.format(day)}',
    };

/// The words for a slip, the same on the tag, in the list and at the counter.
extension SlipWords on NameSlip {
  String untilWords({DateTime? now}) =>
      until == null ? 'No day' : dayWords(until!, now: now);

  /// "It stays till Sunday."
  static String staysWords(DateTime? day, {DateTime? now}) => day == null
      ? 'It stays, without a day.'
      : 'It stays ${dayWords(day, now: now).replaceFirst('Till', 'till')}.';

  bool get wasRemindedToday =>
      remindedAt != null && AppDates.daysUntil(remindedAt!) == 0;

  /// "3 pcs", or "2 things" when they cannot be added up. [unitOf] knows what a
  /// product is counted in.
  String sizeBy(String Function(String productId) unitOf) {
    final units = {for (final id in productIds) unitOf(id)};
    return units.length == 1
        ? '$pieces ${units.single}'.trim()
        : '${productIds.length} things';
  }

  /// "₹500 given, ₹1,340 to pay". Empty when there is no money to speak of.
  /// [total] is what the bill will come to.
  String moneyWords(String symbol, {required double? total, double given = 0}) {
    return [
      if (given > 0) '${Money.short(symbol, given)} given',
      if (total != null && total > given)
        '${Money.short(symbol, total - given)} to pay'
      else if (total != null && total > 0)
        'nothing to pay',
    ].join(', ');
  }

  /// To send to the person it is for. With [wanted] somebody else asks for it, and
  /// they are asked if they still want it.
  String message({
    required String shop,
    required String symbol,
    required String Function(String productId, int many) amountOf,
    required double? total,
    double given = 0,
    bool wanted = false,
    WhatsAppShareLanguage language = WhatsAppShareLanguage.english,
    DateTime? now,
  }) {
    final hinglish = language == WhatsAppShareLanguage.hinglish;
    final at = shop.trim();
    final day = until == null
        ? null
        : '${AppDates.of('EEEE').format(until!)}, '
              '${AppDates.shortDay.format(until!)}';
    final over = isOver(now: now);
    final left = (total ?? 0) - given;
    return [
      hinglish
          ? 'Namaste $name, aapka saamaan ${at.isEmpty ? 'hamare paas' : '$at mein'} '
                'alag rakha hai:'
          : 'Hello $name, this is kept for you${at.isEmpty ? '' : ' at $at'}:',
      '',
      for (final id in productIds)
        '- ${lines.firstWhere((l) => l.productId == id).productName}: '
            '${amountOf(id, remainingOf(id))}',
      '',
      if (day != null && !over)
        hinglish
            ? '$day tak aapke liye rakha rahega.'
            : 'We keep it for you till $day.',
      if (wanted)
        hinglish
            ? 'Koi aur bhi yeh maang raha hai. Kya aapko abhi bhi chahiye?'
            : 'Somebody else is asking for it. Do you still want it?'
      else if (day != null && over)
        hinglish
            ? 'Humne $day tak aapke liye rakha. Kya aapko abhi bhi chahiye?'
            : 'We waited till $day. Do you still want it?',
      if (given > 0)
        hinglish
            ? 'Aapne ${Money.short(symbol, given)} diye hain.'
            : 'You gave ${Money.short(symbol, given)}.',
      if (left > 0)
        hinglish
            ? '${Money.short(symbol, left)} dena baaki hai.'
            : '${Money.short(symbol, left)} is left to pay.',
      if (code.isNotEmpty)
        hinglish ? 'Parchi number: $code' : 'Slip number: $code',
    ].join('\n').trim();
  }
}

/// What stands in the code on a printed tag. The counter knows by it that this is
/// a slip and not a product.
String slipCodeOf(String slipId) => 'KEPT-$slipId';

/// The slip a scanned [code] is for, or null when it is something else.
String? slipIdIn(String code) {
  final text = code.trim();
  return text.length > 5 && text.toUpperCase().startsWith('KEPT-')
      ? text.substring(5)
      : null;
}

/// The last days one mostly says: tomorrow, Sunday, in a week.
List<(String, DateTime)> slipDays({DateTime? now}) {
  final at = now ?? DateTime.now();
  DateTime day(int ahead) => DateTime(at.year, at.month, at.day + ahead);
  final sunday = DateTime.sunday - at.weekday;
  return [
    ('Today', day(0)),
    ('Tomorrow', day(1)),
    // On a Saturday tomorrow is Sunday, and on a Sunday it is today.
    if (sunday > 1) ('Sunday', day(sunday)),
    ('A week', day(7)),
  ];
}

/// What waits with the kept-aside goods, for Home and for the evening: who comes
/// today, and who did not come.
///
/// [leftOf] knows what is still to pay for a slip. [loose] is money for goods that
/// are gone: somebody has to say what becomes of it.
List<Waiting> waitingSlips(
  Iterable<NameSlip> slips, {
  required String symbol,
  required double? Function(NameSlip slip) leftOf,
  List<LooseMoney> loose = const [],
  DateTime? now,
}) {
  final mine = slips.where((s) => !s.isOrder).toList();
  Waiting one(NameSlip slip, String words) =>
      (words: words, route: AppRoutes.nameSlip, arguments: slip.id);
  Waiting all(String words) =>
      (words: words, route: AppRoutes.stockHolds, arguments: null);

  final today = mine.where((s) => s.daysLeft(now: now) == 0).toList();
  final over = mine.where((s) => s.isOver(now: now)).toList();
  return [
    if (today case [final slip])
      one(
        slip,
        [
          'Today is the last day for ${slip.name}: ${slip.goods}',
          if (leftOf(slip) case final left? when left > 0)
            '${Money.short(symbol, left)} to take',
        ].join(', '),
      )
    else if (today.isNotEmpty)
      all('${today.length} people come today for what you kept for them.'),
    if (over case [final slip])
      one(slip, '${slip.name} did not come for ${slip.goods}.')
    else if (over.isNotEmpty)
      all('${over.length} people did not come for what you kept for them.'),
    for (final money in loose.take(2))
      all(
        '${Money.short(symbol, money.amount)} of '
        '${money.khata.partyName.isEmpty ? 'a customer' : money.khata.partyName} '
        'lies here for goods that are gone. What happens with it?',
      ),
  ];
}
