import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../models/billing_settings_model.dart';
import '../models/khata_model.dart';
import '../models/name_slip.dart';
import '../models/product_model.dart';
import '../models/stock_hold_model.dart';
import '../providers/billing_settings_provider.dart';
import '../providers/khata_provider.dart';
import '../providers/product_provider.dart';
import 'invoice_totals.dart';

/// One thing at the price that was agreed on for it.
typedef PricedGoods = ({String productId, int many, double price});

/// What the bill of [goods] will come to: with the tax where the shop adds it on
/// top, and rounded as its bills are.
///
/// A tag that says "₹1,340 to pay" is a promise. Added up from the prices alone it
/// was less than the bill in a shop whose prices are without GST.
double billTotalOf(
  Iterable<PricedGoods> goods, {
  required BillingSettings settings,
  required ProductModel? Function(String id) productById,
}) => calculateInvoiceTotals(
  lines: [
    for (final (:productId, :many, :price) in goods)
      InvoiceTotalsLineInput(
        quantity: many,
        unitPrice: price,
        lineTaxRate: settings.enableTax
            ? productById(productId)?.taxRate ?? settings.defaultTaxRate
            : 0,
      ),
  ],
  taxEnabled: settings.enableTax,
  discountEnabled: false,
  taxInclusive: settings.taxInclusive,
  enableRoundOff: settings.enableRoundOff,
).grandTotal;

/// What the bill of [slip] will come to. Null when a price is missing: half a sum
/// is a wrong one.
double? slipTotal(
  NameSlip slip, {
  required BillingSettings settings,
  required ProductModel? Function(String id) productById,
}) => slip.worth == null
    ? null
    : billTotalOf(
        [
          for (final line in slip.lines)
            (
              productId: line.productId,
              many: line.remainingQuantity,
              price: line.price!,
            ),
        ],
        settings: settings,
        productById: productById,
      );

/// Money that was given for a slip of which nothing is tied up any more.
typedef LooseMoney = ({KhataModel khata, String slipId, double amount});

/// Its goods were sold to somebody else, or the app was closed before anybody said
/// what becomes of the money. Meant for a slip that is not there, no bill could
/// ever use it.
///
/// The lists of the goods and of the money come one after the other, so what
/// changed in the last minute is left alone.
List<LooseMoney> looseMoney(
  Iterable<KhataModel> khatas,
  Iterable<StockHoldModel> holds, {
  DateTime? now,
}) {
  final tied = {
    for (final line in holds)
      if (line.isOpen) line.sourceId,
  };
  final lately = (now ?? DateTime.now()).subtract(const Duration(minutes: 1));
  return [
    for (final khata in khatas)
      if (khata.changedAt?.isBefore(lately) ?? true)
        for (final MapEntry(key: id, value: amount) in khata.keptFor.entries)
          if (amount >= .01 && !tied.contains(id))
            (khata: khata, slipId: id, amount: amount),
  ];
}

/// The money of a slip as this shop counts it.
class SlipMoney {
  const SlipMoney._(this._settings, this._byId, this._khata);

  factory SlipMoney.of(BuildContext context, {bool listen = true}) {
    final billing = Provider.of<BillingSettingsProvider>(
      context,
      listen: listen,
    );
    return SlipMoney._(
      // Without bills there is no tax to add and nothing to round.
      billing.billingEnabled
          ? billing.settings
          : const BillingSettings(enableTax: false),
      Provider.of<ProductProvider>(context, listen: listen).productById,
      Provider.of<KhataProvider>(context, listen: listen),
    );
  }

  final BillingSettings _settings;
  final ProductModel? Function(String id) _byId;
  final KhataProvider _khata;

  double? totalOf(NameSlip slip) =>
      slipTotal(slip, settings: _settings, productById: _byId);

  double totalOfGoods(Iterable<PricedGoods> goods) =>
      billTotalOf(goods, settings: _settings, productById: _byId);

  /// The money that lies here for [slip], with what was taken without internet and
  /// waits on this phone: it was written down twice when nobody could see it.
  double givenFor(NameSlip slip) {
    var given = _khata.khataOf(slip.customerId)?.keptFor[slip.id] ?? 0;
    for (final WaitingMoney(:ask) in _khata.waiting) {
      if (ask.keepFor != slip.id) continue;
      if (_khata.receiptById(ask.receiptId) != null) continue;
      for (final way in ask.ways) {
        given += way.amount;
      }
    }
    return given;
  }

  /// Whether one can say what they gave. Not before the khatas have come, and never
  /// for whoever may not see them. Without a customer there is no money.
  bool _knows(NameSlip slip) => slip.customerId.isEmpty || _khata.knowsKhatas;

  /// Whether surely nobody gave anything for it.
  bool isWithoutMoney(NameSlip slip) => _knows(slip) && givenFor(slip) <= 0;

  /// What it comes to, for words that go on with what is left to pay. Null when
  /// nobody can say that.
  double? totalToPay(NameSlip slip) => _knows(slip) ? totalOf(slip) : null;

  /// What is still to pay, never below nought. Null when nobody can say.
  double? leftOf(NameSlip slip) => switch (totalToPay(slip)) {
    null => null,
    final total when total <= givenFor(slip) => 0,
    final total => total - givenFor(slip),
  };
}
