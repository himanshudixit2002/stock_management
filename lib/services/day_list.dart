import '../config/routes.dart';
import '../models/day_closing_model.dart';
import '../models/goods_in.dart';
import '../models/invoice_model.dart';
import '../models/purchase_order_model.dart';
import '../models/transfer_order_model.dart';
import '../utils/currency.dart';
import '../utils/date_formats.dart';
import '../utils/khata.dart';
import '../utils/khata_words.dart';
import '../utils/owe_round.dart';
import 'asked_for.dart';
import 'bring_list.dart';
import 'day_end.dart';
import 'drawer_service.dart' show OpenShift;
import 'goods_to_do.dart';
import 'shop_tips.dart';

/// What the button of a line does.
enum DayDeed {
  /// Opens the page the line names.
  open,

  /// Writes to a customer about their bill, on WhatsApp.
  remind,

  /// Writes down that a bill of a supplier was paid.
  paid,

  /// It is done, and nothing more: the line goes.
  done,
}

/// What a line is about: its colour and its picture.
enum DayAbout { money, goods, drawer, notes }

/// One thing that waits today, in words, with one button.
class DayTask {
  const DayTask({
    required this.id,
    required this.about,
    required this.text,
    required this.button,
    this.deed = DayDeed.open,
    this.route = '',
    this.arguments,
    this.bill,
    this.owed,
  });

  /// The same for the same thing tomorrow, so that "Not today" is remembered.
  final String id;
  final DayAbout about;
  final String text;

  /// A word or two: `Remind`, `Order`.
  final String button;
  final DayDeed deed;
  final String route;
  final Object? arguments;

  /// The bill to pay.
  final InvoiceModel? bill;

  /// Whom to remind, and of how much: all they owe, not one bill of it.
  final Owed? owed;
}

/// How many lines a morning has at most. A list one can finish is a list one
/// starts.
const int mostTasks = 5;

/// The list of the morning. Each of [sources] is what one part of the shop has
/// waiting, the most pressing first. All first lines come before the second
/// ones, so that ten late customers do not hide the goods that come today.
List<DayTask> dayList(Iterable<List<DayTask>> sources) {
  final lists = [...sources];
  final seen = <String>{};
  return [
    for (var i = 0; i < mostTasks; i++)
      for (final list in lists)
        if (i < list.length && seen.add(list[i].id)) list[i],
  ].take(mostTasks).toList();
}

/// The lines of a part of the shop that has its own words for what waits there:
/// `(words: 'A parcel from Godown is here', route: …, arguments: …)`.
///
/// This is all a new part needs: a function that gives such lines, and one line
/// in the list on Home. [part] keeps "Not today" of one apart from another's.
List<DayTask> fromPart(
  String part,
  Iterable<({String words, String route, Object? arguments})> waiting, {
  DayAbout about = DayAbout.goods,
  String button = 'Open',
}) => [
  for (final w in waiting)
    DayTask(
      id:
          '$part-${switch (w.arguments) {
            final String id => id,
            final TransferOrderModel parcel => parcel.id,
            _ => w.words,
          }}',
      about: about,
      text: _noStop(w.words),
      button: button,
      route: w.route,
      arguments: w.arguments,
    ),
];

/// Deliveries that are not finished: what could not go in, a list that was left in
/// the middle, prices that a helper left open.
List<DayTask> deliveriesToDo(Iterable<GoodsToDo> waiting) => [
  for (final one in waiting)
    DayTask(
      id:
          'delivery-${switch (one.arguments) {
            final GoodsInStart start => start.deliveryId.isEmpty ? start.draftId : start.deliveryId,
            _ => one.words,
          }}',
      about: DayAbout.goods,
      text: _noStop(one.words),
      button: one.button,
      route: one.route,
      arguments: one.arguments,
    ),
];

/// Bills of the counter that the server did not take. Only this phone knows of them, and
/// only somebody who looks can put them right.
List<DayTask> billsNotTaken(int many) => [
  if (many > 0)
    DayTask(
      id: 'bills-not-taken-$many',
      about: DayAbout.money,
      text: many == 1
          ? 'A bill from the counter could not be saved'
          : '$many bills from the counter could not be saved',
      button: 'Look',
      route: AppRoutes.fastPos,
    ),
];

/// The lines of this list end without a full stop.
String _noStop(String words) =>
    words.endsWith('.') ? words.substring(0, words.length - 1) : words;

// --- The parts of the shop ---------------------------------------------------

/// Customers who said they pay today or should have by now, or whose day it is, and
/// then those who are late. Whoever was asked in the last days, or named a day to
/// come, is left in peace, as in the round.
List<DayTask> whoPaysToday(
  OweBook book, {
  required DateTime now,
  required String symbol,
}) {
  final today = DateTime(now.year, now.month, now.day);
  final said = <DayTask>[], due = <DayTask>[], late = <DayTask>[];
  for (final person in book.people) {
    if (!person.owesUs) continue;
    final name = person.name.trim().isEmpty ? 'A customer' : person.name.trim();
    // To the paisa, as in their khata and in the message they get.
    final sum = Money.short(symbol, person.total);
    DayTask task(String text) => DayTask(
      id: 'get-${person.partyId}',
      about: DayAbout.money,
      text: text,
      button: 'Remind',
      deed: DayDeed.remind,
      owed: person,
    );
    switch (turnOf(person.khata, now: now)) {
      case RoundTurn.promised:
        final day = person.khata!.promisedOn!;
        said.add(task('${promiseWords(day, who: name, now: now)}, $sum'));
        continue;
      // Until the day they named, and for some days after they were asked.
      case RoundTurn.later || RoundTurn.asked:
        continue;
      case RoundTurn.ask:
        break;
    }
    final days = person.daysLate;
    if (days > 0) {
      late.add(
        task(
          '$name has $sum left to pay, '
          '${days == 1 ? '1 day' : '$days days'} late',
        ),
      );
    } else if (person.bills.any(
      (b) => b.hasPayDay && _daysBetween(b.dueDate, today) == 0,
    )) {
      due.add(task('Today is the day for $name to pay $sum'));
    }
  }
  return [...said, ...due, ...late];
}

/// Bills of suppliers whose day it is, or was.
List<DayTask> whomToPay(
  Iterable<InvoiceModel> bills, {
  required DateTime now,
  required String symbol,
}) {
  final today = DateTime(now.year, now.month, now.day);
  final open = [
    for (final b in bills)
      if (b.isPurchase &&
          b.outstanding > 0 &&
          b.hasPayDay &&
          _daysBetween(b.dueDate, today) >= 0)
        b,
  ]..sort((a, b) => a.dueDate.compareTo(b.dueDate));
  return [
    for (final b in open)
      DayTask(
        id: 'pay-${b.id}',
        about: DayAbout.money,
        text:
            'Pay ${b.vendorName.trim().isEmpty ? 'the supplier' : b.vendorName.trim()} '
            '${Money.short(symbol, b.outstanding)}, '
            '${switch (b.daysLate(now: now)) {
              0 => 'today is the day',
              1 => '1 day late',
              final days => '$days days late',
            }}',
        button: 'I have paid',
        deed: DayDeed.paid,
        bill: b,
      ),
  ];
}

/// Goods that should come today, or should have come.
List<DayTask> goodsToCome(
  Iterable<PurchaseOrderModel> orders, {
  required DateTime now,
}) {
  final today = DateTime(now.year, now.month, now.day);
  final coming = [
    for (final o in orders)
      if ((o.status == POStatus.sent || o.status == POStatus.partial) &&
          _daysBetween(o.expectedDate, today) >= 0 &&
          // Longer ago nobody waits for it any more.
          _daysBetween(o.expectedDate, today) <= 14)
        o,
  ]..sort((a, b) => b.expectedDate.compareTo(a.expectedDate));
  return [
    for (final o in coming)
      DayTask(
        id: 'come-${o.id}',
        about: DayAbout.goods,
        text: () {
          final who = o.vendorName.trim().isEmpty
              ? 'a supplier'
              : o.vendorName.trim();
          return switch (_daysBetween(o.expectedDate, today)) {
            0 => 'Goods from $who come today',
            1 => 'Goods from $who should have come yesterday',
            < 7 =>
              'Goods from $who should have come on '
                  '${AppDates.of('EEEE').format(o.expectedDate)}',
            _ =>
              'Goods from $who should have come on '
                  '${AppDates.of('d MMM').format(o.expectedDate)}',
          };
        }(),
        button: 'Open',
        route: AppRoutes.purchaseOrderDetail,
        arguments: o.id,
      ),
  ];
}

/// What people ask for and is not there, in one line however much it is, and what
/// goes off today or tomorrow. From the same tips as Nova's.
List<DayTask> goodsToSee(List<ShopTip> tips) {
  final gone = [
    for (final tip in tips.whereType<FinishedTip>())
      if (tip.plan.onTheWay <= 0) tip,
  ];
  final soon = [
    for (final tip in tips.whereType<ExpiryTip>())
      if (tip.days >= 0 && tip.days <= 1) tip,
  ];
  return [
    if (gone.firstOrNull case final first?)
      DayTask(
        id: 'buy-${first.product.id}',
        about: DayAbout.goods,
        text: switch (gone.length) {
          1 =>
            '${first.product.name} is finished. '
                '${first.plan.speed} go',
          2 => '${first.product.name} and ${gone[1].product.name} are finished',
          final n =>
            '${first.product.name}, ${gone[1].product.name} and ${n - 2} more '
                'are finished',
        },
        button: 'Order',
        route: AppRoutes.reorderSuggestions,
      ),
    for (final tip in soon)
      DayTask(
        id: 'old-${tip.product.id}',
        about: DayAbout.goods,
        text:
            '${tip.units} ${tip.product.name} '
            '${tip.days == 0 ? 'can be sold only today' : 'can be sold until tomorrow'}',
        button: 'Open',
        route: AppRoutes.productDetail,
        arguments: tip.product,
      ),
  ];
}

/// What the place this phone stands in has nearly sold, while another one still
/// has it. One line, however much it is.
List<DayTask> goodsToBring(List<BringList> lists) => [
  if (lists.firstOrNull case final list?)
    DayTask(
      id: 'bring-${list.to}',
      about: DayAbout.goods,
      text: list.said,
      button: 'Look',
      route: AppRoutes.bringGoods,
      arguments: BringStart(to: list.to, from: list.from),
    ),
];

/// What customers wanted more than once and the shop did not have.
List<DayTask> askedForAgain(Iterable<AskedItem> items) => [
  for (final item in items)
    if (item.times > 1)
      DayTask(
        id: 'asked-${item.words}',
        about: DayAbout.goods,
        text:
            'Customers asked for "${item.words}" ${item.times} times, and it is '
            'not here',
        button: 'Done',
        deed: DayDeed.done,
      ),
];

/// The small notes that ran low when the drawer was counted last.
List<DayTask> notesForToday(
  DayClosing? last, {
  required DateTime now,
  required String symbol,
}) {
  if (last == null || last.bring.isEmpty) return const [];
  // Closed on Saturday, opened on Monday: still wanted. A week later not.
  final days = _daysBetween(last.day, DateTime(now.year, now.month, now.day));
  if (days < 1 || days > 4) return const [];
  return [
    DayTask(
      id: 'notes-${DayClosing.keyOf(last.day)}',
      about: DayAbout.notes,
      text: 'Bring ${notesInWords(symbol, last.bring)}',
      button: 'Done',
      deed: DayDeed.done,
    ),
  ];
}

/// Shifts that nobody closed on their own day, as (id, counter, opened).
List<DayTask> drawersLeftOpen(
  Iterable<OpenShift> shifts, {
  required DateTime now,
}) {
  final today = DateTime(now.year, now.month, now.day);
  return [
    for (final (:id, :counter, :opened, by: _) in shifts)
      if (_daysBetween(opened, today) >= 1)
        DayTask(
          id: 'drawer-$id',
          about: DayAbout.drawer,
          text: _daysBetween(opened, today) < 7
              ? 'The drawer at $counter is open since '
                    '${AppDates.of('EEEE').format(opened)}'
              : 'The drawer at $counter is open since '
                    '${AppDates.of('d MMM').format(opened)}',
          button: 'Count',
          route: AppRoutes.registerSessionDetail,
          arguments: id,
        ),
  ];
}

/// Calendar days from [day] to [today]: 0 on the day itself, less before it.
int _daysBetween(DateTime day, DateTime today) => DateTime.utc(
  today.year,
  today.month,
  today.day,
).difference(DateTime.utc(day.year, day.month, day.day)).inDays;

// --- Not today ---------------------------------------------------------------

/// Lines somebody has set aside. Kept on the phone: another person may well want
/// to see them.
class SetAside {
  const SetAside([this._until = const {}]);

  /// Which line, how often it was set aside, and until which day it stays away.
  final Map<String, (int, DateTime)> _until;

  bool hides(String id, DateTime now) =>
      _until[id]?.$2.isAfter(DateTime(now.year, now.month, now.day)) ?? false;

  /// Away until tomorrow, and for a week when it is set aside again: whoever does
  /// it twice does not want to hear of it.
  SetAside withOne(String id, DateTime now) {
    final times = (_until[id]?.$1 ?? 0) + 1;
    return SetAside({
      for (final MapEntry(:key, :value) in _until.entries)
        // What is long over is forgotten, or the list would only grow.
        if (now.difference(value.$2).inDays < 30) key: value,
      id: (
        times,
        DateTime(now.year, now.month, now.day + (times >= 2 ? 7 : 1)),
      ),
    });
  }

  SetAside without(String id) => SetAside({..._until}..remove(id));

  /// As `id|times|2026-12-26`, one text for each.
  List<String> toTexts() => [
    for (final MapEntry(:key, value: (times, until)) in _until.entries)
      '$key|$times|${AppDates.isoDay.format(until)}',
  ];

  factory SetAside.fromTexts(Iterable<String> texts) {
    final until = <String, (int, DateTime)>{};
    for (final text in texts) {
      final parts = text.split('|');
      if (parts.length < 3) continue;
      final day = DateTime.tryParse(parts.last);
      final times = int.tryParse(parts[parts.length - 2]);
      if (day == null || times == null) continue;
      until[parts.take(parts.length - 2).join('|')] = (times, day);
    }
    return SetAside(until);
  }
}
