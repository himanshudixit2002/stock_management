import '../models/goods_in.dart';
import '../models/invoice_model.dart';
import '../utils/gst_helpers.dart';
import '../utils/invoice_totals.dart';
import '../utils/unit_conversion.dart';

/// What a price on a supplier's paper is for.
enum PriceFor {
  /// One piece.
  piece,

  /// A whole box.
  box,

  /// All of that line together.
  all,
}

/// What the lines of a paper come to, before anybody looks at its foot.
class GoodsFoot {
  const GoodsFoot({
    required this.goods,
    required this.tax,
    required this.withoutPrice,
  });

  /// The prices on the lines, added up.
  final double goods;

  /// GST that the paper adds at its foot. 0 when it is inside of the prices.
  final double tax;

  /// Lines with pieces to pay for and no price.
  final int withoutPrice;

  double get total => GoodsSums.paise(goods + tax);
}

/// The money side of a delivery. Nothing here reads or writes anything, so
/// every case can stand in a table of tests.
class GoodsSums {
  GoodsSums._();

  /// To the paisa, which is the smallest thing anybody pays.
  static double paise(double value) =>
      (value * 100 + (value < 0 ? -1e-6 : 1e-6)).round() / 100;

  /// One of [pieces]. Six places, not two: ₹96 a box of 144 is 0.67 to the paisa,
  /// and 144 of those are ₹96.48.
  static double each(double amount, int pieces) =>
      pieces <= 0 ? 0 : (amount / pieces * 1e6).round() / 1e6;

  /// What a line comes to when [price] is for a piece, a box or all of it.
  static double amountOf({
    required double price,
    required PriceFor per,
    required int pieces,
    int unitsPerBox = 1,
  }) => paise(switch (per) {
    PriceFor.piece => price * pieces,
    PriceFor.box => price * pieces / normalizeUnitsPerPack(unitsPerBox),
    PriceFor.all => price,
  });

  /// [amount] from the paper, the way this shop writes its buying prices.
  static double inShop(double amount, double rate, GoodsTax tax) {
    // Who puts no GST on bills cannot get it back either: all that was paid is
    // what the goods cost.
    final inside = tax.onBills ? tax.inCosts ?? tax.onPaper : true;
    if (rate <= 0 || inside == tax.onPaper) return amount;
    final whole = 1 + rate / 100;
    return tax.onPaper ? amount / whole : amount * whole;
  }

  /// The other way round: a buying price of the shop, the way this paper would
  /// write it.
  static double onPaper(double price, double rate, GoodsTax tax) {
    final factor = inShop(1, rate, tax);
    return factor <= 0 ? price : price / factor;
  }

  /// What one piece of a product cost, and what the supplier charges for one.
  ///
  /// They differ when some were free: 10 paid at ₹45 and 1 free cost the shop
  /// 450 ÷ 11 each, and the next ten will be ₹45 again. Pieces that are missing or
  /// broken change neither. They are owed back, they were not dearer.
  ///
  /// Null when nobody wrote what was paid. A gift is no price either: it must not
  /// make the goods on the shelf cost nothing.
  static ({double cost, double charged})? priceOf(
    Iterable<GoodsLine> lines,
    GoodsTax tax,
  ) {
    var money = 0.0;
    var paid = 0;
    var all = 0;
    for (final line in lines) {
      final amount = line.amount;
      if (amount != null && line.paid > 0) {
        money += inShop(amount, tax.rateOf(line), tax);
        paid += line.paid;
        all += line.onPaper;
      } else if (line.paid <= 0) {
        // Many papers give the free ones a line of their own.
        all += line.free;
      }
    }
    if (money < 0.005 || paid <= 0) return null;
    return (cost: each(money, all), charged: each(money, paid));
  }

  /// What the lines come to on the paper.
  static GoodsFoot footOf(Iterable<GoodsLine> lines, GoodsTax tax) {
    var goods = 0.0;
    var added = 0.0;
    var withoutPrice = 0;
    for (final line in lines) {
      if (line.paid <= 0) continue;
      final amount = line.amount;
      if (amount == null) {
        withoutPrice++;
        continue;
      }
      goods += amount;
      if (!tax.onPaper) added += amount * tax.rateOf(line) / 100;
    }
    return GoodsFoot(
      goods: paise(goods),
      tax: paise(added),
      withoutPrice: withoutPrice,
    );
  }

  /// The supplier's bill for [goods]: what the shop owes and what it paid.
  ///
  /// It owes what the paper says, to the paisa, whatever the lines add up to. The
  /// difference is written where a person would look for it: a few paise as
  /// rounding, less as a discount, more as a line of its own.
  ///
  /// It moves no stock. The delivery did that, with the broken ones left out and
  /// the free ones in, which a bill cannot say.
  static InvoiceModel billOf(
    GoodsIn goods, {
    required String number,
    required DateTime now,
    required String userId,
    required String userName,
    bool isLater = false,
  }) {
    // Written with the goods it is of who counted them, also when another phone
    // sent them. Written later it is of who had the paper in the hand.
    final byThem = !isLater && goods.byId.isNotEmpty;
    final bill = goods.bill!;
    final tax = goods.tax;
    final total = paise(bill.total);
    final inside = tax.onBills && tax.onPaper;
    var items = [
      for (final line in goods.lines)
        if (line.paid > 0)
          InvoiceItem(
            productId: line.productId,
            productName: line.name,
            quantity: line.paid,
            unit: line.unit,
            unitPrice: line.amount == null
                ? 0
                : each(
                    tax.onBills
                        ? line.amount!
                        : inShop(line.amount!, tax.rateOf(line), tax),
                    line.paid,
                  ),
            taxRate: tax.onBills ? tax.rateOf(line) : 0,
            location: line.place.isEmpty ? goods.place : line.place,
            hsnCode: line.hsnCode,
          ),
    ];
    InvoiceTotals sum({double off = 0}) => calculateInvoiceTotals(
      lines: [
        for (final item in items)
          InvoiceTotalsLineInput(
            quantity: item.quantity,
            unitPrice: item.unitPrice,
            lineTaxRate: item.taxRate,
          ),
      ],
      invoiceDiscountAmount: off,
      taxEnabled: tax.onBills,
      taxInclusive: inside,
    );

    var totals = sum();
    final more = paise(total - totals.grandTotal);
    if (more > 1 || (more > 0 && _withoutPrice(goods.lines))) {
      items = [
        ...items,
        InvoiceItem(
          productId: '',
          productName: _withoutPrice(goods.lines)
              ? 'Things without a price'
              : 'Other charges',
          quantity: 1,
          unit: '',
          unitPrice: more,
        ),
      ];
      totals = sum();
    } else if (more < -1) {
      // A discount on the bill comes off before GST is worked out, so without
      // GST it is the smaller number.
      final share = inside || totals.taxableAmount <= 0
          ? 0.0
          : totals.totalTax / totals.taxableAmount;
      totals = sum(off: -more / (1 + share));
    }
    final rounded = paise(total - totals.grandTotal);
    final split = GstHelpers.splitTax(
      totals.totalTax,
      isInterState: bill.otherState,
    );
    final paid = paise(bill.paid.clamp(0, total).toDouble());
    final due = paise(total - paid);
    final day = bill.date ?? goods.at;
    return InvoiceModel(
      id: goods.id,
      invoiceType: InvoiceType.purchase,
      invoiceNumber: number,
      customerId: '',
      vendorId: goods.vendorId,
      vendorName: goods.vendorName,
      vendorGstin: bill.vendorGstin,
      supplierBillNumber: bill.number,
      supplierBillDate: bill.date,
      status: due <= 0
          ? InvoiceStatus.paid
          : paid > 0
          ? InvoiceStatus.partiallyPaid
          : InvoiceStatus.sent,
      items: items,
      discountAmount: totals.invoiceDiscount,
      taxLabel: bill.taxLabel,
      subtotal: totals.subtotal,
      totalDiscount: totals.totalDiscount,
      invoiceDiscount: totals.invoiceDiscount,
      totalTax: totals.totalTax,
      roundOff: rounded,
      grandTotal: total,
      placeOfSupply: bill.placeOfSupply,
      isInterState: bill.otherState,
      cgstTotal: split.cgst,
      sgstTotal: split.sgst,
      igstTotal: split.igst,
      taxEnabled: tax.onBills,
      taxInclusive: inside,
      currencyCode: bill.currencyCode,
      amountPaid: paid,
      amountDue: due,
      payments: [
        if (paid > 0)
          PaymentRecord(
            id: 'pay_${goods.id}',
            amount: paid,
            date: goods.at,
            method: bill.method,
          ),
      ],
      invoiceDate: day,
      // Late only when a later day was agreed, and nobody has said one.
      dueDate: day,
      linkedPurchaseOrderId: goods.orderId,
      createdBy: byThem ? goods.byId : userId,
      createdByName: byThem && goods.byName.isNotEmpty
          ? goods.byName
          : userName,
      createdAt: now,
      updatedAt: now,
    );
  }

  static bool _withoutPrice(List<GoodsLine> lines) =>
      lines.any((line) => line.paid > 0 && line.amount == null);
}
