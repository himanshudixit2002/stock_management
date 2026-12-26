import '../utils/helper_discount.dart' as reductions;
import '../utils/invoice_totals.dart';
import '../utils/parse_helpers.dart';
import '../utils/place_names.dart';
import '../utils/unit_conversion.dart';
import 'billing_settings_model.dart';
import 'customer_model.dart';
import 'pos_slip.dart';
import 'product_model.dart';

/// Money off, as a share of the price or as an amount.
class PosDiscount {
  const PosDiscount.percent(this.value) : isPercent = true;
  const PosDiscount.amount(this.value) : isPercent = false;

  static const none = PosDiscount.percent(0);

  final bool isPercent;
  final double value;

  bool get isNone => value <= 0;

  /// This discount as a percentage of [base], never above 100.
  double percentOf(double base) {
    if (isNone) return 0;
    if (isPercent) return value > 100 ? 100 : value;
    if (base <= 0) return 0;
    return value >= base ? 100 : value / base * 100;
  }

  factory PosDiscount.fromMap(Object? raw) {
    final map = safeMap(raw);
    final value = safeDouble(map['value']);
    return safeBool(map['percent'], true)
        ? PosDiscount.percent(value)
        : PosDiscount.amount(value);
  }

  Map<String, dynamic> toMap() => {'percent': isPercent, 'value': value};

  @override
  bool operator ==(Object other) =>
      other is PosDiscount &&
      other.isPercent == isPercent &&
      other.value == value;

  @override
  int get hashCode => Object.hash(isPercent, value);
}

/// One line of a counter bill.
///
/// Carries what it needs from the product rather than pointing at it, so a
/// held bill can be reopened after a restart, before the catalogue has loaded
/// and even if the product has gone.
class PosLine {
  const PosLine({
    required this.id,
    required this.name,
    required this.quantity,
    required this.unitPrice,
    this.productId = '',
    this.listPrice = 0,
    this.priceEdited = false,
    this.discount = PosDiscount.none,
    String location = '',
    this.taxRate,
    this.hsnCode = '',
    this.costPrice = 0,
    this.baseUnit = 'pcs',
    this.packUnit = '',
    this.unitsPerPack = 1,
    this.fromSlip = false,
  }) : _location = location;

  factory PosLine.forProduct(
    ProductModel product, {
    required String id,
    required int quantity,
    required double unitPrice,
    required String location,
    bool fromSlip = false,
  }) => PosLine(
    id: id,
    productId: product.id,
    name: product.name,
    quantity: quantity,
    unitPrice: unitPrice,
    listPrice: unitPrice,
    location: location,
    taxRate: product.taxRate,
    hsnCode: product.hsnCode,
    costPrice: product.costPrice,
    baseUnit: product.baseUnit,
    packUnit: product.packUnit,
    unitsPerPack: product.unitsPerPack,
    fromSlip: fromSlip,
  );

  final String id;

  /// Empty for something sold that is not in the product list.
  final String productId;
  final String name;
  final int quantity;
  final double unitPrice;

  /// The price before the cashier changed it.
  final double listPrice;
  final bool priceEdited;
  final PosDiscount discount;
  final String _location;

  /// The shelf it is taken from, under the name that has today.
  String get location => PlaceNames.now.of(_location);

  /// Null follows the workspace's default rate.
  final double? taxRate;
  final String hsnCode;
  final double costPrice;
  final String baseUnit;
  final String packUnit;
  final int unitsPerPack;

  /// Tied up for the person of this bill. The price was agreed on that day and
  /// stays, whatever the shop asks today.
  final bool fromSlip;

  bool get isCustom => productId.isEmpty;
  bool get hasPack => unitsPerPack > 1;
  double get gross => quantity * unitPrice;
  double get discountPercent => discount.percentOf(gross);
  double get net => gross * (1 - discountPercent / 100);

  /// How far below the list price this line is sold, counting a changed price
  /// and a discount together, so neither can be used to get around a limit.
  double get reductionPercent =>
      reductions.reductionPercent(usual: quantity * listPrice, asked: net);

  double rateFor(BillingSettings settings) =>
      settings.enableTax ? (taxRate ?? settings.defaultTaxRate) : 0;

  String get quantityLabel => formatQuantityWithUnits(
    baseQuantity: quantity,
    baseUnit: baseUnit,
    packUnit: packUnit,
    unitsPerPack: unitsPerPack,
  );

  PosLine copyWith({
    String? name,
    int? quantity,
    double? unitPrice,
    double? listPrice,
    bool? priceEdited,
    PosDiscount? discount,
    String? location,
  }) => PosLine(
    id: id,
    productId: productId,
    name: name ?? this.name,
    quantity: quantity ?? this.quantity,
    unitPrice: unitPrice ?? this.unitPrice,
    listPrice: listPrice ?? this.listPrice,
    priceEdited: priceEdited ?? this.priceEdited,
    discount: discount ?? this.discount,
    location: location ?? this.location,
    taxRate: taxRate,
    hsnCode: hsnCode,
    costPrice: costPrice,
    baseUnit: baseUnit,
    packUnit: packUnit,
    unitsPerPack: unitsPerPack,
    fromSlip: fromSlip,
  );

  factory PosLine.fromMap(Map<String, dynamic> map) => PosLine(
    id: safeString(map['id']),
    productId: safeString(map['productId']),
    name: safeString(map['name']),
    quantity: safeInt(map['quantity'], 1),
    unitPrice: safeDouble(map['unitPrice']),
    listPrice: safeDouble(map['listPrice']),
    priceEdited: safeBool(map['priceEdited']),
    discount: PosDiscount.fromMap(map['discount']),
    location: safeString(map['location']),
    taxRate: safeNullableDouble(map['taxRate']),
    hsnCode: safeString(map['hsnCode']),
    costPrice: safeDouble(map['costPrice']),
    baseUnit: safeString(map['baseUnit'], 'pcs'),
    packUnit: safeString(map['packUnit']),
    unitsPerPack: safeInt(map['unitsPerPack'], 1),
    fromSlip: safeBool(map['fromSlip']),
  );

  Map<String, dynamic> toMap() => {
    'id': id,
    'productId': productId,
    'name': name,
    'quantity': quantity,
    'unitPrice': unitPrice,
    'listPrice': listPrice,
    'priceEdited': priceEdited,
    'discount': discount.toMap(),
    'location': location,
    'taxRate': taxRate,
    'hsnCode': hsnCode,
    'costPrice': costPrice,
    'baseUnit': baseUnit,
    'packUnit': packUnit,
    'unitsPerPack': unitsPerPack,
    if (fromSlip) 'fromSlip': true,
  };
}

/// A counter bill: open, on hold, or being paid.
class PosCart {
  const PosCart({
    required this.id,
    required this.createdAt,
    this.lines = const [],
    this.customerId = '',
    this.customerName = '',
    this.customerPhone = '',
    this.discount = PosDiscount.none,
    this.note = '',
    this.label = '',
    this.collectedBy = '',
    this.slip,
    this.lent = const [],
  });

  /// Becomes the invoice's id, which is what stops one bill being saved twice.
  final String id;
  final DateTime createdAt;
  final List<PosLine> lines;
  final String customerId;
  final String customerName;
  final String customerPhone;

  /// Off the whole bill, after any line discounts.
  final PosDiscount discount;
  final String note;

  /// What the cashier calls a held bill, when they name it.
  final String label;

  /// Who takes the goods, when the customer sent somebody.
  final String collectedBy;

  /// The name slip of this customer, when their goods are on the bill.
  final PosSlip? slip;

  /// What may go with this bill although it is kept for somebody else.
  final List<PosLent> lent;

  bool get isEmpty => lines.isEmpty;
  bool get isNotEmpty => lines.isNotEmpty;
  bool get hasCustomer => customerId.isNotEmpty;
  int get unitCount => lines.fold(0, (total, line) => total + line.quantity);

  /// Units of a product already on the bill from one location.
  int quantityOf(String productId, [String? location]) => lines
      .where(
        (l) =>
            l.productId == productId &&
            (location == null || l.location == location),
      )
      .fold(0, (total, line) => total + line.quantity);

  /// How many of the goods tied up for this customer are on the bill, of one
  /// product and from one place.
  int fromSlipOf(String productId, String location) => lines
      .where(
        (l) => l.fromSlip && l.productId == productId && l.location == location,
      )
      .fold(0, (total, line) => total + line.quantity);

  PosLine? lineById(String lineId) {
    for (final line in lines) {
      if (line.id == lineId) return line;
    }
    return null;
  }

  InvoiceTotals totals(BillingSettings settings) => calculateInvoiceTotals(
    lines: [
      for (final line in lines)
        InvoiceTotalsLineInput(
          quantity: line.quantity,
          unitPrice: line.unitPrice,
          lineDiscountPercent: line.discountPercent,
          lineTaxRate: line.rateFor(settings),
        ),
    ],
    invoiceDiscountPercent: discount.isPercent ? discount.value : 0,
    invoiceDiscountAmount: discount.isPercent ? 0 : discount.value,
    taxEnabled: settings.enableTax,
    discountEnabled: settings.enableDiscounts,
    taxInclusive: settings.taxInclusive,
    enableRoundOff: settings.enableRoundOff,
  );

  /// How far below list price the whole bill is, everything counted.
  double get reductionPercent {
    final full = lines.fold(0.0, (t, l) => t + l.quantity * l.listPrice);
    final afterLines = lines.fold(0.0, (t, l) => t + l.net);
    final net = afterLines * (1 - discount.percentOf(afterLines) / 100);
    return reductions.reductionPercent(usual: full, asked: net);
  }

  PosCart copyWith({
    List<PosLine>? lines,
    PosDiscount? discount,
    String? note,
    String? label,
    String? collectedBy,
    PosSlip? slip,
    List<PosLent>? lent,
  }) => PosCart(
    id: id,
    createdAt: createdAt,
    lines: lines ?? this.lines,
    customerId: customerId,
    customerName: customerName,
    customerPhone: customerPhone,
    discount: discount ?? this.discount,
    note: note ?? this.note,
    label: label ?? this.label,
    collectedBy: collectedBy ?? this.collectedBy,
    slip: slip ?? this.slip,
    lent: lent ?? this.lent,
  );

  /// The same bill under another [id].
  PosCart renumbered(String id) => PosCart(
    id: id,
    createdAt: createdAt,
    lines: lines,
    customerId: customerId,
    customerName: customerName,
    customerPhone: customerPhone,
    discount: discount,
    note: note,
    label: label,
    collectedBy: collectedBy,
    slip: slip,
    lent: lent,
  );

  /// Without the goods of the slip. They stay tied up.
  PosCart withoutSlip() => PosCart(
    id: id,
    createdAt: createdAt,
    lines: [
      for (final line in lines)
        if (!line.fromSlip) line,
    ],
    customerId: customerId,
    customerName: customerName,
    customerPhone: customerPhone,
    discount: discount,
    note: note,
    label: label,
    collectedBy: collectedBy,
    lent: lent,
  );

  PosCart withCustomer(CustomerModel? customer) => PosCart(
    id: id,
    createdAt: createdAt,
    lines: lines,
    customerId: customer?.id ?? '',
    customerName: customer?.name ?? '',
    customerPhone: customer?.phone ?? '',
    discount: discount,
    note: note,
    label: label,
    slip: slip,
    lent: lent,
  );

  factory PosCart.fromMap(Map<String, dynamic> map) => PosCart(
    id: safeString(map['id']),
    createdAt:
        DateTime.tryParse(safeString(map['createdAt'])) ?? DateTime.now(),
    lines: [
      if (map['lines'] is List)
        for (final line in map['lines'] as List)
          if (line is Map) PosLine.fromMap(safeMap(line)),
    ],
    customerId: safeString(map['customerId']),
    customerName: safeString(map['customerName']),
    customerPhone: safeString(map['customerPhone']),
    discount: PosDiscount.fromMap(map['discount']),
    note: safeString(map['note']),
    label: safeString(map['label']),
    collectedBy: safeString(map['collectedBy']),
    slip: map['slip'] is Map ? PosSlip.fromMap(safeMap(map['slip'])) : null,
    lent: [
      if (map['lent'] is List)
        for (final some in map['lent'] as List)
          if (some is Map) PosLent.fromMap(safeMap(some)),
    ],
  );

  Map<String, dynamic> toMap() => {
    'id': id,
    'createdAt': createdAt.toIso8601String(),
    'lines': [for (final line in lines) line.toMap()],
    'customerId': customerId,
    'customerName': customerName,
    'customerPhone': customerPhone,
    'discount': discount.toMap(),
    'note': note,
    'label': label,
    if (collectedBy.isNotEmpty) 'collectedBy': collectedBy,
    if (slip case final slip?) 'slip': slip.toMap(),
    if (lent.isNotEmpty) 'lent': [for (final some in lent) some.toMap()],
  };
}

/// Money taken by one method towards a bill.
class PosTender {
  const PosTender({
    required this.method,
    required this.amount,
    this.received = 0,
    this.reference = '',
  });

  /// `cash`, `upi`, `card`, `bank` or `cheque`.
  final String method;

  /// What counts towards the bill.
  final double amount;

  /// Cash handed over, when it was more than [amount].
  final double received;
  final String reference;

  double get change => received > amount ? roundMoney(received - amount) : 0;
}

double roundMoney(double value) => (value * 100).roundToDouble() / 100;

/// Notes a customer is likely to hand over for [total], smallest first.
///
/// The exact amount is offered separately, so it is never in this list.
List<double> quickCashAmounts(double total) {
  if (total <= 0) return const [];
  final amounts = <double>{};
  for (final step in const [10, 50, 100, 200, 500, 1000, 2000]) {
    final rounded = (total / step).ceil() * step.toDouble();
    if (rounded - total > 0.004) amounts.add(rounded);
  }
  return (amounts.toList()..sort()).take(4).toList();
}
