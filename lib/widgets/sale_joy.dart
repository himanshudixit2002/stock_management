import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config/motion.dart';
import '../config/permissions.dart';
import '../config/theme.dart';
import '../models/invoice_model.dart';
import '../providers/auth_provider.dart';
import '../services/big_day.dart';
import '../services/day_sales.dart';
import '../utils/currency.dart';
import '../utils/shop_bills.dart';
import '../utils/shop_clock.dart';
import 'brand/toy_elephant.dart';

// The end of a sale, the same at the counter and on "New bill". That page ended on
// a plain paper, and the counter with an elephant.

/// The elephant rolls in with what was just sold, trunk up.
///
/// The seconds are counted from the first item to the money, and are only said
/// when they are known and worth hearing.
class SoldScene extends StatelessWidget {
  const SoldScene({
    super.key,
    required this.amount,
    required this.took,
    required this.goods,
  });

  final String amount;

  /// From the first item to the end. Null when nobody knows.
  final Duration? took;

  /// What was sold, for the elephant to carry.
  final List<String> goods;

  String? get _speed {
    final seconds = took?.inSeconds;
    if (seconds == null || seconds >= 180) return null;
    if (seconds < 1) return 'Bill made in a second';
    return seconds < 90
        ? 'Bill made in $seconds ${seconds == 1 ? 'second' : 'seconds'}'
        : 'Bill made in 2 minutes';
  }

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(AppTheme.radiusLG),
    child: ColoredBox(
      color: AppTheme.peacock,
      child: SizedBox(
        height: 132,
        child: LayoutBuilder(
          builder: (context, box) {
            final width = math.min(box.maxWidth * .36, 128.0);
            return Stack(
              children: [
                const Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: 22,
                  child: ColoredBox(color: AppTheme.sceneFloor),
                ),
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: 1, end: 0),
                  duration: reduceMotion(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 900),
                  curve: Curves.easeOutQuart,
                  builder: (context, left, _) => Positioned(
                    right: 14 + (box.maxWidth - width) * left,
                    bottom: 9,
                    child: ToyElephant(
                      width: width,
                      load: ElephantLoad.crate,
                      goods: goods,
                      rolled: -(box.maxWidth - width) * left / width,
                      happy: true,
                    ),
                  ),
                ),
                Positioned(
                  left: 18,
                  right: width + 24,
                  top: 0,
                  bottom: 18,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: ExcludeSemantics(
                          child: Text(
                            amount,
                            style: AppTheme.display(28, color: Colors.white),
                          ),
                        ),
                      ),
                      if (_speed case final speed?)
                        Text(
                          speed,
                          maxLines: 2,
                          style: const TextStyle(
                            fontSize: 14,
                            height: 1.3,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.marigold,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    ),
  );
}

/// "Today so far ₹1,240, 14 bills": the day adds up in front of whoever sold.
/// Nothing for somebody who may not see bills.
class DaySoFar extends StatelessWidget {
  const DaySoFar({
    super.key,
    required this.bill,
    required this.symbol,
    this.isFirstEver = false,
    this.gap = 0,
  });

  /// The one that was just made.
  final InvoiceModel bill;
  final String symbol;

  /// The first of the shop has words of its own, and is no bohni.
  final bool isFirstEver;

  /// Room above it, only when it says something.
  final double gap;

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().currentUser;
    if (user == null || !user.hasPermission(AppPermissions.viewInvoices)) {
      return const SizedBox.shrink();
    }
    // Who may not see the reports sees what they sold themselves.
    final own = !user.hasPermission(AppPermissions.viewReports);
    final bills = watchShopBills(context);
    // The list of bills can be a moment behind the sale just made.
    final all = [...bills, if (!bills.any((i) => i.id == bill.id)) bill];
    final now = ShopClock.now();
    final day = DaySales.of(all, now: now, by: own ? user.uid : null);
    if (day.bills == 0) return const SizedBox.shrink();
    final isBohni =
        !isFirstEver &&
        DaySales.of(all.where((i) => i.id != bill.id), now: now).bills == 0;
    final joy = own
        ? day.isBestOfWeek
              ? 'Best day of the week!'
              : null
        : joyOf(day, all, now: now, symbol: symbol, bill: bill);
    return Padding(
      padding: EdgeInsets.only(top: gap),
      child: Row(
        children: [
          Icon(
            isBohni ? Icons.storefront_rounded : Icons.trending_up_rounded,
            size: 20,
            color: AppTheme.primary(context),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              isBohni
                  ? 'Bohni! The first sale of today.'
                  : '${own ? 'You sold' : 'Today so far'} '
                        '${Money.short(symbol, day.sold)}${own ? ' today' : ''}, '
                        '${day.bills == 1 ? '1 bill' : '${day.bills} bills'}'
                        '${joy == null ? '' : '. $joy'}',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppTheme.textPri(context),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
