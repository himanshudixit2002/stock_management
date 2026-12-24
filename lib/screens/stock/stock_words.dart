import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/theme.dart';
import '../../models/product_model.dart';
import '../../models/stock_hold_model.dart';
import '../../models/stock_transaction_model.dart';
import '../../providers/product_provider.dart';
import '../../providers/sales_order_provider.dart';
import '../../utils/date_formats.dart';
import '../../utils/product_look.dart';

const unknownProduct = 'Unknown product';

/// The picture of a product of which a record keeps only the id and the name.
///
/// While the product is in memory its category helps to find the toy, so it
/// looks the same here as in the product list.
ProductLook lookOf(BuildContext context, String productId, String name) {
  final product = context.watch<ProductProvider>().productById(productId);
  return product == null ? ProductLook.named(name) : ProductLook.of(product);
}

/// For whom something is kept aside, when that is known: the customer of the
/// sales order it belongs to.
String customerOfHold(BuildContext context, StockHoldModel hold) =>
    hold.sourceType == StockHoldSourceType.salesOrder
    ? context
              .watch<SalesOrderProvider>()
              .getOrderById(hold.sourceId)
              ?.customerName ??
          ''
    : '';

/// Whether the sales order of [hold] is gone for sure. While the orders load,
/// or when they could not be loaded, a live one looks the same, and its goods
/// were offered to be freed.
bool orderIsGone(BuildContext context, StockHoldModel hold) {
  if (hold.sourceType != StockHoldSourceType.salesOrder) return false;
  final orders = context.watch<SalesOrderProvider>();
  final loaded =
      orders.orders.isNotEmpty ||
      (!orders.isLoading && orders.errorMessage == null);
  return loaded && orders.getOrderById(hold.sourceId) == null;
}

/// "Today", "Yesterday", "Monday", and the date from a week ago.
String dayHeading(DateTime date) {
  final now = DateTime.now();
  // Counted in UTC, where every day has 24 hours.
  final days = DateTime.utc(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime.utc(date.year, date.month, date.day)).inDays;
  return switch (days) {
    0 => 'Today',
    1 => 'Yesterday',
    > 1 && < 7 => AppDates.of('EEEE').format(date),
    _ => AppDates.day.format(date),
  };
}

extension ProductPlaces on ProductModel {
  /// "28 pcs in Main Store, 2 pcs kept aside". With more than one place the sum
  /// comes first and the places last, because a card has room for two lines:
  /// "32 pcs in all, 2 pcs kept aside, 28 pcs in Main Store, 4 pcs in Warehouse".
  String get placesLine {
    final held = heldQuantity > 0
        ? '${formatQuantity(heldQuantity)} kept aside'
        : null;
    final places = {
      for (final MapEntry(key: place, value: count)
          in locationQuantities.entries)
        if (count > 0) place: count,
    };
    if (places.values.singleOrNull == quantity) {
      return [
        '${formatQuantity(quantity)} in ${places.keys.single}',
        ?held,
      ].join(', ');
    }
    return [
      '${formatQuantity(quantity)} in ${places.isEmpty ? 'stock' : 'all'}',
      ?held,
      for (final MapEntry(key: place, value: count) in places.entries)
        '${formatQuantity(count)} in $place',
    ].join(', ');
  }

  /// How many can leave [place].
  ///
  /// What is kept aside there stays, and so does what is kept aside without a
  /// place, which is how the app keeps things aside. The form used to promise
  /// all 28 of a shop where 28 were kept aside, and saving it then failed.
  ///
  /// The goods of a [hold] may leave. What is kept in [place] for somebody else
  /// still stays: it went out with them, and an order had nothing left to send.
  int freeAt(String place, [StockHoldModel? hold]) {
    if (hold == null) {
      return math.min(availableAtLocation(place), availableQuantity);
    }
    final others =
        (heldLocationQuantities[place] ?? 0) -
        (hold.location == place ? hold.remainingQuantity : 0);
    return math.max(0, (locationQuantities[place] ?? 0) - math.max(0, others));
  }

  /// "28 pcs there now, 26 pcs can leave", for a list of places.
  String thereNow(String place, [StockHoldModel? hold]) {
    final here = locationQuantities[place] ?? 0;
    final free = freeAt(place, hold);
    return free == here
        ? '${formatQuantity(here)} there now'
        : '${formatQuantity(here)} there now, ${formatQuantity(free)} can leave';
  }

  /// What is wrong when more is asked for than can leave [place].
  String onlyFrom(String place, [StockHoldModel? hold]) {
    final free = freeAt(place, hold);
    if (free > 0) return 'Only ${formatQuantity(free)} can leave $place.';
    if ((locationQuantities[place] ?? 0) <= 0) {
      return 'There is nothing in $place.';
    }
    return hold == null
        ? 'What is in $place is kept aside. Free it first.'
        : 'What is in $place is kept aside for others.';
  }

  /// Why there is no place to take it from.
  String get noPlaceLine => quantity > 0 && availableQuantity == 0
      ? 'All of it is kept aside. Free it first.'
      : 'There is no stock of this product in any place.';
}

final _billCode = RegExp(r'\b(?:INV|BILL)\s*#\s*');
final _salesOrderCode = RegExp(r'\bSO #\w+');
final _purchaseOrderCode = RegExp(r'\bPO #\w+');
final _returnCode = RegExp(r'\b([Rr]eturn) #\w+');
final _correctionPrefix = RegExp(r'^Correction:\s*');

/// One change of stock in plain words, the same in every list of them.
extension StockChangeWords on StockTransactionModel {
  String get productTitle => productName.isEmpty ? unknownProduct : productName;

  /// How many, with a sign only where stock really went up or down. Null for a
  /// change of unit, which [happened] tells in full.
  String? get figure {
    if (type == TransactionType.unitConversion) return null;
    return switch (signedEffect ?? 0) {
      > 0 => '+$quantity',
      < 0 => '−$quantity',
      _ => '$quantity',
    };
  }

  /// What happened, for under the [figure].
  String get happened => switch (type) {
    TransactionType.stockIn => 'came in',
    TransactionType.stockOut => 'went out',
    TransactionType.damage => 'damaged',
    TransactionType.transfer => 'moved',
    TransactionType.adjustment => 'corrected',
    TransactionType.hold => 'kept aside',
    TransactionType.holdRelease => 'put back',
    TransactionType.unitConversion =>
      conversionSummary.isEmpty ? 'counted in a new unit' : conversionSummary,
  };

  Color color(BuildContext context) => switch (type) {
    TransactionType.stockIn ||
    TransactionType.holdRelease => AppTheme.success(context),
    TransactionType.stockOut => AppTheme.primary(context),
    TransactionType.damage => AppTheme.danger(context),
    TransactionType.transfer => AppTheme.indigo(context),
    TransactionType.adjustment ||
    TransactionType.hold => AppTheme.warning(context),
    TransactionType.unitConversion => AppTheme.violet(context),
  };

  /// [reason] without the codes the app itself writes into it: "INV #INV-0006"
  /// is bill INV-0006, and "PO #a1b2c3" says nothing to anybody. What a person
  /// typed stays as it is.
  String get plainReason {
    final text = reason
        .trim()
        .replaceFirst(_correctionPrefix, '')
        .replaceAll(_billCode, 'bill ')
        .replaceAll(_salesOrderCode, 'sales order')
        .replaceAll(_purchaseOrderCode, 'purchase order')
        .replaceAllMapped(_returnCode, (match) => match[1]!)
        .replaceAll(' — ', ', ');
    // What a correction is called when nobody gave a reason.
    if (text.isEmpty || text == 'Stock correction') return '';
    return text[0].toUpperCase() + text.substring(1);
  }
}
