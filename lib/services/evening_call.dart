import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/invoice_model.dart';
import '../utils/currency.dart';
import '../utils/date_formats.dart';
import 'day_end.dart';
import 'local_notification_service.dart';

/// One message that comes by itself in the evening.
typedef EveningMessage = ({DateTime at, String title, String body});

/// What the shop looks like when the messages are planned.
class EveningFacts {
  const EveningFacts({
    required this.bills,
    required this.isClosed,
    required this.symbol,
    required this.mayClose,
    this.hidesAmounts = false,
  });

  final List<InvoiceModel> bills;

  /// Whether today was closed already.
  final bool isClosed;
  final String symbol;

  /// Somebody covered the amounts in the app. A message lies open on the phone.
  final bool hidesAmounts;

  /// Whether the person on this phone may close the day at all.
  final bool mayClose;
}

/// "₹19,776 today. Close the day?": one message on this phone, at the hour the
/// shop closes. Whoever forgets to count in the evening cannot do it in the morning.
///
/// Off until somebody says yes. It comes once and never again on the same evening,
/// not on a day that is closed already, and not on the day of the week the shop
/// rests. A phone that is not opened for a week goes quiet.
class EveningCall extends ChangeNotifier {
  EveningCall._();
  static final EveningCall instance = EveningCall._();

  static const String _key = 'evening_call_minute';

  /// So many evenings are planned ahead.
  static const int _ahead = 7;

  int? _minute;
  bool _isRead = false;
  EveningFacts Function()? _facts;
  Timer? _soon;

  bool get isSupported => LocalNotificationService.instance.isSupported;

  /// Minutes after midnight. Null when it is off.
  int? get minute => switch (_minute) {
    final m? when m >= 0 => m,
    _ => null,
  };

  /// Whether somebody said yes or no to it on this phone.
  bool get wasAsked => _minute != null;

  /// Whether what was said is known already.
  bool get isRead => _isRead;

  Future<void> load() async {
    if (_isRead) return;
    final prefs = await SharedPreferences.getInstance();
    _minute = prefs.getInt(_key);
    _isRead = true;
    notifyListeners();
  }

  /// Switches it on for [minute], or off with null. Asks Android for the right to
  /// show messages, and gives back whether it may.
  Future<bool> set(int? minute) async {
    _minute = minute ?? -1;
    _isRead = true;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_key, _minute!);
    final may =
        minute == null ||
        await LocalNotificationService.instance.ensurePermission();
    await _plan();
    return may;
  }

  /// Plans again whenever one of [changes] says that something was sold or the day
  /// was closed. [facts] are asked for a little later, once for many changes.
  VoidCallback watch(Listenable changes, EveningFacts Function() facts) {
    if (!isSupported) return () {};
    _facts = facts;
    void later() {
      _soon?.cancel();
      _soon = Timer(const Duration(seconds: 4), () => unawaited(_plan()));
    }

    changes.addListener(later);
    unawaited(load().then((_) => later()));
    return () {
      changes.removeListener(later);
      _soon?.cancel();
      _facts = null;
    };
  }

  Future<void> _plan() async {
    final facts = _facts?.call();
    final at = minute;
    await LocalNotificationService.instance.planEvenings(
      facts == null || at == null || !facts.mayClose
          ? const []
          : messagesFor(facts, minute: at, now: DateTime.now()),
    );
  }

  @visibleForTesting
  static List<EveningMessage> messagesFor(
    EveningFacts facts, {
    required int minute,
    required DateTime now,
  }) {
    final resting = restDays(facts.bills, now: now);
    final today = dayToClose(now);
    final messages = <EveningMessage>[];
    // One more than is planned: the first can be over already.
    for (var i = 0; i <= _ahead && messages.length < _ahead; i++) {
      // By the calendar and not by 24 hours.
      final at = DateTime(now.year, now.month, now.day + i, 0, minute);
      if (!at.isAfter(now)) continue;
      // A shop that closes at half past midnight is asked about the day before.
      final day = dayToClose(at);
      if (day != today) {
        if (resting.contains(day.weekday)) continue;
        // What will be sold by then nobody knows yet. As soon as the app is open
        // on that day it is planned again, with the amount.
        messages.add((at: at, title: 'Close the day?', body: _body));
        continue;
      }
      if (facts.isClosed) continue;
      final sofar = DayFacts.of(today, bills: facts.bills, money: const []);
      if (sofar.bills == 0 && resting.contains(day.weekday)) continue;
      messages.add((
        at: at,
        title: sofar.sold > 0 && !facts.hidesAmounts
            ? '${Money.short(facts.symbol, sofar.sold.round())} '
                  '${_until(now, at)}. Close the day?'
            : 'Close the day?',
        body: _body,
      ));
    }
    return messages;
  }

  static const _body = 'See what came in today, and count the drawer.';

  /// The sum is written down now and read in the evening. Another counter may sell
  /// for hours while this phone lies in a pocket, so it says from when it is.
  static String _until(DateTime now, DateTime at) =>
      at.difference(now) <= const Duration(hours: 1)
      ? 'today'
      : 'until ${AppDates.time.format(now)}';

  /// The days of the week on which nothing was sold in the last three weeks, though
  /// the shop sold on others.
  @visibleForTesting
  static Set<int> restDays(
    Iterable<InvoiceModel> bills, {
    required DateTime now,
  }) {
    final since = DateTime(now.year, now.month, now.day - 21);
    final today = DateTime(now.year, now.month, now.day);
    final open = <int>{};
    var isOld = false;
    for (final bill in bills) {
      if (!bill.isSales || bill.isDraft || bill.isCancelled) continue;
      if (bill.invoiceDate.isBefore(since)) isOld = true;
      final day = dayToClose(bill.invoiceDate);
      if (day.isBefore(since) || !day.isBefore(today)) continue;
      open.add(day.weekday);
    }
    // A shop from last week has no habits yet.
    if (!isOld || open.length < 3) return const {};
    return {
      for (var day = 1; day <= 7; day++)
        if (!open.contains(day)) day,
    };
  }
}
