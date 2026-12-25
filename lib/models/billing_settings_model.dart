import '../utils/parse_helpers.dart';

class BillingSettings {
  final bool billingEnabled;
  final String businessName;
  final String businessAddress;
  final String businessPhone;
  final String businessEmail;
  final String taxId;
  final String businessState;
  final String taxLabel;
  final double defaultTaxRate;
  final bool taxInclusive;
  final bool enableRoundOff;

  /// At the foot of a bill what else the customer owes: "This bill 540, from
  /// before 1,650, in all 2,190".
  final bool showDuesOnBill;
  final String invoicePrefix;
  final int nextInvoiceNumber;
  final int defaultPaymentTermDays;
  final String invoiceFooter;
  final String currencySymbol;
  final String baseCurrencyCode;
  final bool enableTax;
  final bool enableDiscounts;
  final bool enablePaymentTracking;
  final String purchasePrefix;
  final int nextPurchaseNumber;
  final String challanPrefix;
  final int nextChallanNumber;
  final String proformaPrefix;
  final int nextProformaNumber;
  final String debitNotePrefix;
  final int nextDebitNoteNumber;
  final String defaultNotes;

  /// Shop UPI VPA printed on invoices and used for collect QR codes.
  ///
  /// Optional. Older company docs may omit this field or store null; both
  /// read as empty so existing workspaces keep loading.
  final String upiId;
  final String bankName;
  final String bankAccountNumber;
  final String bankIfsc;
  final String bankAccountHolder;
  final String signatoryLabel;
  final Map<String, double> accountOpeningBalances;

  /// When true, saving a non-draft standalone sales invoice creates a dispatched SO linked to it.
  final bool autoCreateSalesOrderForStandaloneSales;

  /// When true, saving a non-draft standalone purchase bill creates a received PO linked to it.
  final bool autoCreatePurchaseOrderForStandaloneBills;

  /// Lets the counter sell units the stock records do not show. The missing
  /// units are entered as a count correction, so stock never goes negative.
  final bool allowSaleBeyondStock;

  /// The most a non-admin may take off a price at the counter, in percent.
  /// Zero means no limit, and [noHelperDiscount] none at all.
  final double posMaxDiscountPercent;

  /// "The boy may not give any": so little that no discount fits in it. Zero was
  /// taken, for every shop that never said anything.
  static const double noHelperDiscount = 0.01;

  /// Whether helpers may not take anything off.
  bool get helpersMayNotDiscount =>
      posMaxDiscountPercent > 0 && posMaxDiscountPercent < 0.1;

  /// Whether the buying prices the shop writes down have GST inside. Null until
  /// somebody has said, and then profit is worked out as it always was.
  final bool? costIncludesTax;

  const BillingSettings({
    this.billingEnabled = true,
    this.businessName = '',
    this.businessAddress = '',
    this.businessPhone = '',
    this.businessEmail = '',
    this.taxId = '',
    this.businessState = '',
    this.taxLabel = 'GST',
    this.defaultTaxRate = 0,
    this.taxInclusive = false,
    this.enableRoundOff = false,
    this.showDuesOnBill = true,
    this.invoicePrefix = 'INV',
    this.nextInvoiceNumber = 1,
    this.defaultPaymentTermDays = 0,
    this.invoiceFooter = '',
    this.currencySymbol = '₹',
    this.baseCurrencyCode = 'INR',
    this.enableTax = true,
    this.enableDiscounts = true,
    this.enablePaymentTracking = true,
    this.purchasePrefix = 'BILL',
    this.nextPurchaseNumber = 1,
    this.challanPrefix = 'DC',
    this.nextChallanNumber = 1,
    this.proformaPrefix = 'PI',
    this.nextProformaNumber = 1,
    this.debitNotePrefix = 'DN',
    this.nextDebitNoteNumber = 1,
    this.defaultNotes = '',
    this.upiId = '',
    this.bankName = '',
    this.bankAccountNumber = '',
    this.bankIfsc = '',
    this.bankAccountHolder = '',
    this.signatoryLabel = 'Authorized Signatory',
    this.accountOpeningBalances = const {},
    this.autoCreateSalesOrderForStandaloneSales = true,
    this.autoCreatePurchaseOrderForStandaloneBills = true,
    this.allowSaleBeyondStock = false,
    this.posMaxDiscountPercent = 0,
    this.costIncludesTax,
  });

  factory BillingSettings.fromMap(Map<String, dynamic> map) {
    return BillingSettings(
      billingEnabled: safeBool(map['billingEnabled'], true),
      businessName: safeString(map['businessName']),
      businessAddress: safeString(map['businessAddress']),
      businessPhone: safeString(map['businessPhone']),
      businessEmail: safeString(map['businessEmail']),
      taxId: safeString(map['taxId']),
      businessState: safeString(map['businessState']),
      taxLabel: safeString(map['taxLabel'], 'GST'),
      defaultTaxRate: safeDouble(map['defaultTaxRate']),
      taxInclusive: safeBool(map['taxInclusive']),
      enableRoundOff: safeBool(map['enableRoundOff']),
      showDuesOnBill: safeBool(map['showDuesOnBill'], true),
      invoicePrefix: safeString(map['invoicePrefix'], 'INV'),
      nextInvoiceNumber: safeInt(map['nextInvoiceNumber'], 1),
      defaultPaymentTermDays: safeInt(map['defaultPaymentTermDays']),
      invoiceFooter: safeString(map['invoiceFooter']),
      currencySymbol: safeString(map['currencySymbol'], '₹'),
      baseCurrencyCode: safeString(map['baseCurrencyCode'], 'INR'),
      enableTax: safeBool(map['enableTax'], true),
      enableDiscounts: safeBool(map['enableDiscounts'], true),
      enablePaymentTracking: safeBool(map['enablePaymentTracking'], true),
      purchasePrefix: safeString(map['purchasePrefix'], 'BILL'),
      nextPurchaseNumber: safeInt(map['nextPurchaseNumber'], 1),
      challanPrefix: safeString(map['challanPrefix'], 'DC'),
      nextChallanNumber: safeInt(map['nextChallanNumber'], 1),
      proformaPrefix: safeString(map['proformaPrefix'], 'PI'),
      nextProformaNumber: safeInt(map['nextProformaNumber'], 1),
      debitNotePrefix: safeString(map['debitNotePrefix'], 'DN'),
      nextDebitNoteNumber: safeInt(map['nextDebitNoteNumber'], 1),
      defaultNotes: safeString(map['defaultNotes']),
      upiId: safeString(map['upiId']),
      bankName: safeString(map['bankName']),
      bankAccountNumber: safeString(map['bankAccountNumber']),
      bankIfsc: safeString(map['bankIfsc']),
      bankAccountHolder: safeString(map['bankAccountHolder']),
      signatoryLabel: safeString(map['signatoryLabel'], 'Authorized Signatory'),
      accountOpeningBalances: map['accountOpeningBalances'] is Map
          ? (map['accountOpeningBalances'] as Map).map(
              (k, v) => MapEntry(safeString(k), safeDouble(v)),
            )
          : const {},
      autoCreateSalesOrderForStandaloneSales: safeBool(
        map['autoCreateSalesOrderForStandaloneSales'],
        true,
      ),
      autoCreatePurchaseOrderForStandaloneBills: safeBool(
        map['autoCreatePurchaseOrderForStandaloneBills'],
        true,
      ),
      allowSaleBeyondStock: safeBool(map['allowSaleBeyondStock']),
      posMaxDiscountPercent: safeDouble(
        map['posMaxDiscountPercent'],
      ).clamp(0, 100).toDouble(),
      costIncludesTax: map['costIncludesTax'] is bool
          ? map['costIncludesTax'] as bool
          : null,
    );
  }

  Map<String, dynamic> toMap() => {
    'billingEnabled': billingEnabled,
    'businessName': businessName,
    'businessAddress': businessAddress,
    'businessPhone': businessPhone,
    'businessEmail': businessEmail,
    'taxId': taxId,
    'businessState': businessState,
    'taxLabel': taxLabel,
    'defaultTaxRate': defaultTaxRate,
    'taxInclusive': taxInclusive,
    'enableRoundOff': enableRoundOff,
    'showDuesOnBill': showDuesOnBill,
    'invoicePrefix': invoicePrefix,
    'nextInvoiceNumber': nextInvoiceNumber,
    'defaultPaymentTermDays': defaultPaymentTermDays,
    'invoiceFooter': invoiceFooter,
    'currencySymbol': currencySymbol,
    'baseCurrencyCode': baseCurrencyCode,
    'enableTax': enableTax,
    'enableDiscounts': enableDiscounts,
    'enablePaymentTracking': enablePaymentTracking,
    'purchasePrefix': purchasePrefix,
    'nextPurchaseNumber': nextPurchaseNumber,
    'challanPrefix': challanPrefix,
    'nextChallanNumber': nextChallanNumber,
    'proformaPrefix': proformaPrefix,
    'nextProformaNumber': nextProformaNumber,
    'debitNotePrefix': debitNotePrefix,
    'nextDebitNoteNumber': nextDebitNoteNumber,
    'defaultNotes': defaultNotes,
    'upiId': upiId,
    'bankName': bankName,
    'bankAccountNumber': bankAccountNumber,
    'bankIfsc': bankIfsc,
    'bankAccountHolder': bankAccountHolder,
    'signatoryLabel': signatoryLabel,
    'accountOpeningBalances': accountOpeningBalances,
    'autoCreateSalesOrderForStandaloneSales':
        autoCreateSalesOrderForStandaloneSales,
    'autoCreatePurchaseOrderForStandaloneBills':
        autoCreatePurchaseOrderForStandaloneBills,
    'allowSaleBeyondStock': allowSaleBeyondStock,
    'posMaxDiscountPercent': posMaxDiscountPercent,
    if (costIncludesTax != null) 'costIncludesTax': costIncludesTax,
  };

  BillingSettings copyWith({
    bool? billingEnabled,
    String? businessName,
    String? businessAddress,
    String? businessPhone,
    String? businessEmail,
    String? taxId,
    String? businessState,
    String? taxLabel,
    double? defaultTaxRate,
    bool? taxInclusive,
    bool? enableRoundOff,
    bool? showDuesOnBill,
    String? invoicePrefix,
    int? nextInvoiceNumber,
    int? defaultPaymentTermDays,
    String? invoiceFooter,
    String? currencySymbol,
    String? baseCurrencyCode,
    bool? enableTax,
    bool? enableDiscounts,
    bool? enablePaymentTracking,
    String? purchasePrefix,
    int? nextPurchaseNumber,
    String? challanPrefix,
    int? nextChallanNumber,
    String? proformaPrefix,
    int? nextProformaNumber,
    String? debitNotePrefix,
    int? nextDebitNoteNumber,
    String? defaultNotes,
    String? upiId,
    String? bankName,
    String? bankAccountNumber,
    String? bankIfsc,
    String? bankAccountHolder,
    String? signatoryLabel,
    Map<String, double>? accountOpeningBalances,
    bool? autoCreateSalesOrderForStandaloneSales,
    bool? autoCreatePurchaseOrderForStandaloneBills,
    bool? allowSaleBeyondStock,
    double? posMaxDiscountPercent,
    bool? costIncludesTax,
  }) {
    return BillingSettings(
      billingEnabled: billingEnabled ?? this.billingEnabled,
      businessName: businessName ?? this.businessName,
      businessAddress: businessAddress ?? this.businessAddress,
      businessPhone: businessPhone ?? this.businessPhone,
      businessEmail: businessEmail ?? this.businessEmail,
      taxId: taxId ?? this.taxId,
      businessState: businessState ?? this.businessState,
      taxLabel: taxLabel ?? this.taxLabel,
      defaultTaxRate: defaultTaxRate ?? this.defaultTaxRate,
      taxInclusive: taxInclusive ?? this.taxInclusive,
      enableRoundOff: enableRoundOff ?? this.enableRoundOff,
      showDuesOnBill: showDuesOnBill ?? this.showDuesOnBill,
      invoicePrefix: invoicePrefix ?? this.invoicePrefix,
      nextInvoiceNumber: nextInvoiceNumber ?? this.nextInvoiceNumber,
      defaultPaymentTermDays:
          defaultPaymentTermDays ?? this.defaultPaymentTermDays,
      invoiceFooter: invoiceFooter ?? this.invoiceFooter,
      currencySymbol: currencySymbol ?? this.currencySymbol,
      baseCurrencyCode: baseCurrencyCode ?? this.baseCurrencyCode,
      enableTax: enableTax ?? this.enableTax,
      enableDiscounts: enableDiscounts ?? this.enableDiscounts,
      enablePaymentTracking:
          enablePaymentTracking ?? this.enablePaymentTracking,
      purchasePrefix: purchasePrefix ?? this.purchasePrefix,
      nextPurchaseNumber: nextPurchaseNumber ?? this.nextPurchaseNumber,
      challanPrefix: challanPrefix ?? this.challanPrefix,
      nextChallanNumber: nextChallanNumber ?? this.nextChallanNumber,
      proformaPrefix: proformaPrefix ?? this.proformaPrefix,
      nextProformaNumber: nextProformaNumber ?? this.nextProformaNumber,
      debitNotePrefix: debitNotePrefix ?? this.debitNotePrefix,
      nextDebitNoteNumber: nextDebitNoteNumber ?? this.nextDebitNoteNumber,
      defaultNotes: defaultNotes ?? this.defaultNotes,
      upiId: upiId ?? this.upiId,
      bankName: bankName ?? this.bankName,
      bankAccountNumber: bankAccountNumber ?? this.bankAccountNumber,
      bankIfsc: bankIfsc ?? this.bankIfsc,
      bankAccountHolder: bankAccountHolder ?? this.bankAccountHolder,
      signatoryLabel: signatoryLabel ?? this.signatoryLabel,
      accountOpeningBalances:
          accountOpeningBalances ?? this.accountOpeningBalances,
      autoCreateSalesOrderForStandaloneSales:
          autoCreateSalesOrderForStandaloneSales ??
          this.autoCreateSalesOrderForStandaloneSales,
      autoCreatePurchaseOrderForStandaloneBills:
          autoCreatePurchaseOrderForStandaloneBills ??
          this.autoCreatePurchaseOrderForStandaloneBills,
      allowSaleBeyondStock: allowSaleBeyondStock ?? this.allowSaleBeyondStock,
      posMaxDiscountPercent:
          posMaxDiscountPercent ?? this.posMaxDiscountPercent,
      costIncludesTax: costIncludesTax ?? this.costIncludesTax,
    );
  }

  String formatInvoiceNumber(int number) =>
      documentNumber(invoicePrefix, number);

  String formatPurchaseNumber(int number) =>
      documentNumber(purchasePrefix, number);

  /// `INV-0042`: the prefix, a dash, and the number padded to four digits.
  ///
  /// No dash is added when the prefix already ends in a separator, so a prefix
  /// typed as "INV-" gives "INV-0042" rather than "INV--0042", and an empty
  /// prefix gives just the number instead of "-0042".
  static String documentNumber(String prefix, int number) {
    final digits = number.toString().padLeft(4, '0');
    if (prefix.isEmpty) return digits;
    final last = prefix[prefix.length - 1];
    return ' -/_.#'.contains(last) ? '$prefix$digits' : '$prefix-$digits';
  }
}
