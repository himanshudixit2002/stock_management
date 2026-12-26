import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/invoice_model.dart';
import '../utils/currency.dart';
import '../utils/date_formats.dart';
import '../utils/hidden_amounts.dart';
import 'day_sales.dart';

/// What the widget needs to know of the shop.
class TodayFacts {
  const TodayFacts({required this.bills, required this.symbol, this.by});

  final List<InvoiceModel> bills;
  final String symbol;

  /// Set for somebody who sees only what they sold themselves.
  final String? by;
}

/// Today's sale on the home screen of an Android phone, with a button for a new
/// bill. The other half is TodayWidget.kt.
///
/// A widget cannot look into the shop by itself. It says what this phone knew when
/// the app was last open, and at what time that was.
class TodayWidget {
  TodayWidget._();
  static final TodayWidget instance = TodayWidget._();

  static const _channel = MethodChannel('smartshelfkart/today_widget');

  static bool get _isHere {
    if (kIsWeb) return false;
    try {
      return Platform.isAndroid;
    } catch (_) {
      return false;
    }
  }

  Timer? _soon;
  Map<String, String>? _shown;

  /// Writes on the widget whenever one of [changes] says that something was sold.
  /// [facts] is null while nobody is signed in: then the amounts go. [onNewBill] is
  /// the button.
  VoidCallback watch(
    Listenable changes,
    TodayFacts? Function() facts, {
    required VoidCallback onNewBill,
  }) {
    if (!_isHere) return () {};
    void later() {
      _soon?.cancel();
      _soon = Timer(
        const Duration(seconds: 2),
        () => unawaited(_write(facts())),
      );
    }

    final all = Listenable.merge([changes, HiddenAmounts.instance])
      ..addListener(later);
    void tapped(Object? what) {
      if (what == 'new_bill') onNewBill();
    }

    _channel.setMethodCallHandler((call) async {
      if (call.method == 'tapped') tapped(call.arguments);
    });
    // The tap that opened the app came before anybody listened.
    unawaited(
      _channel
          .invokeMethod<String>('listen')
          .then(tapped)
          .catchError((Object _) {}),
    );
    later();
    return () {
      all.removeListener(later);
      _soon?.cancel();
      _channel.setMethodCallHandler(null);
    };
  }

  Future<void> _write(TodayFacts? facts) async {
    final words = facts == null ? null : wordsFor(facts, now: DateTime.now());
    if (mapEquals(words, _shown) && _shown != null) return;
    _shown = words;
    try {
      await _channel.invokeMethod<void>('show', words);
    } catch (_) {
      // Nobody has the widget, or an old Android has none.
    }
  }

  @visibleForTesting
  static Map<String, String> wordsFor(
    TodayFacts facts, {
    required DateTime now,
  }) {
    final day = DaySales.of(facts.bills, now: now, by: facts.by);
    final hidden = HiddenAmounts.instance.value;
    final at = AppDates.time.format(now);
    return {
      // The widget compares it with its own day: after midnight this is old.
      'day': AppDates.isoDay.format(now),
      'title': facts.by == null ? 'Sold today' : 'You sold today',
      'amount': hidden
          ? '${facts.symbol} ${HiddenAmounts.dots}'
          : Money.short(facts.symbol, day.sold.round()),
      'line': switch (day.bills) {
        0 => 'No sale yet, at $at',
        1 => '1 bill, at $at',
        final n => '$n bills, at $at',
      },
    };
  }
}
