import 'dart:convert';

import 'package:intl/intl.dart';

import '../models/billing_settings_model.dart';
import '../models/invoice_model.dart';
import '../utils/gst_helpers.dart';
import '../utils/invoice_tax_split.dart';

/// Builds NIC-portal-ready JSON for E-Invoice (v1.1) and E-Way Bill uploads.
/// Zero external credentials required: export and upload on the IRP/EWB portal
/// or pass straight to a GSP connector later.
class GstComplianceService {
  GstComplianceService._();

  static final _nicDate = DateFormat('dd/MM/yyyy');

  /// Standard Indian E-Way Bill threshold (₹50,000 consignment value).
  static const double eWayBillThreshold = 50000;

  static bool suggestsEWayBill(InvoiceModel inv) =>
      inv.grandTotal >= eWayBillThreshold && !inv.isProforma;

  static List<String> validateForEinvoice(
    InvoiceModel inv,
    BillingSettings bs,
  ) {
    final issues = <String>[];
    if (bs.taxId.trim().isEmpty || !GstHelpers.isValidGstin(bs.taxId)) {
      issues.add('Seller GSTIN is missing or invalid.');
    }
    if (inv.partyGstin.trim().isEmpty ||
        !GstHelpers.isValidGstin(inv.partyGstin)) {
      issues.add('Buyer GSTIN is needed. It must have 15 letters and numbers.');
    }
    if (GstHelpers.stateCodeOf(
      inv.placeOfSupply.isNotEmpty ? inv.placeOfSupply : inv.partyGstin,
    ).isEmpty) {
      issues.add('Place of supply state code is missing.');
    }
    if (inv.items.any((i) => i.hsnCode.trim().isEmpty)) {
      issues.add('One or more items are missing an HSN/SAC code.');
    }
    return issues;
  }

  static Map<String, dynamic> buildEinvoicePayload(
    InvoiceModel inv,
    BillingSettings bs,
  ) {
    final sellerStcd = GstHelpers.stateCodeOf(
      bs.taxId.isNotEmpty ? bs.taxId : bs.businessState,
    );
    final posCode = GstHelpers.stateCodeOf(
      inv.placeOfSupply.isNotEmpty ? inv.placeOfSupply : inv.partyGstin,
    );
    final docType = switch (inv.invoiceType) {
      InvoiceType.creditNote => 'CRN',
      InvoiceType.debitNote => 'DBN',
      _ => 'INV',
    };
    final split = (inv.cgstTotal > 0 || inv.sgstTotal > 0 || inv.igstTotal > 0)
        ? GstSplit(
            cgst: inv.cgstTotal,
            sgst: inv.sgstTotal,
            igst: inv.igstTotal,
            isInterState: inv.isInterState,
          )
        : GstHelpers.splitTax(inv.totalTax, isInterState: inv.isInterState);

    final preDiscount = inv.items.fold(0.0, (s, i) => s + i.lineTaxable);
    final scale = preDiscount > 0
        ? ((preDiscount - inv.invoiceDiscount).clamp(0.0, preDiscount) /
              preDiscount)
        : 1.0;

    return {
      'Version': '1.1',
      'TranDtls': {
        'TaxSch': 'GST',
        'SupTyp': 'B2B',
        'RegRev': inv.reverseCharge ? 'Y' : 'N',
        'IgstOnIntra': 'N',
      },
      'DocDtls': {
        'Typ': docType,
        'No': inv.invoiceNumber,
        'Dt': _nicDate.format(inv.invoiceDate),
      },
      'SellerDtls': {
        'Gstin': bs.taxId.trim().toUpperCase(),
        'LglNm': bs.businessName,
        'Addr1': bs.businessAddress,
        'Stcd': sellerStcd,
        if (bs.businessPhone.isNotEmpty) 'Ph': bs.businessPhone,
        if (bs.businessEmail.isNotEmpty) 'Em': bs.businessEmail,
      },
      'BuyerDtls': {
        'Gstin': inv.partyGstin.trim().toUpperCase(),
        'LglNm': inv.partyName,
        'Pos': posCode,
        'Addr1': inv.customerAddress,
        'Stcd': GstHelpers.stateCodeOf(
          inv.partyGstin.isNotEmpty ? inv.partyGstin : posCode,
        ),
        if (inv.customerPhone.isNotEmpty) 'Ph': inv.customerPhone,
      },
      'ItemList': [
        for (var i = 0; i < inv.items.length; i++)
          () {
            final item = inv.items[i];
            final rate = inv.taxRateOf(item);
            final gross = inv.beforeTax(item, item.lineSubtotal);
            final assAmt = _r(inv.beforeTax(item, item.lineTaxable) * scale);
            final tax = _r(assAmt * rate / 100);
            final s = GstHelpers.splitTax(tax, isInterState: inv.isInterState);
            return {
              'SlNo': '${i + 1}',
              'PrdDesc': item.productName,
              'IsServc': 'N',
              'HsnCd': item.hsnCode,
              'Qty': item.quantity,
              'Unit': item.unit.toUpperCase(),
              // The schema allows three decimals here. A price with the tax
              // taken out needs them, or it no longer multiplies up to TotAmt.
              'UnitPrice': inv.taxInclusive
                  ? _r3(inv.beforeTax(item, item.unitPrice))
                  : _r(item.unitPrice),
              'TotAmt': _r(gross),
              'Discount': _r(gross - assAmt),
              'AssAmt': assAmt,
              'GstRt': rate,
              'IgstAmt': s.igst,
              'CgstAmt': s.cgst,
              'SgstAmt': s.sgst,
              'TotItemVal': _r(assAmt + tax),
            };
          }(),
      ],
      'ValDtls': {
        'AssVal': _r(inv.taxableTotal),
        'CgstVal': _r(split.cgst),
        'SgstVal': _r(split.sgst),
        'IgstVal': _r(split.igst),
        'RndOffAmt': _r(inv.roundOff),
        'TotInvVal': _r(inv.grandTotal),
      },
      if (inv.vehicleNumber.isNotEmpty || inv.transporterId.isNotEmpty)
        'EwbDtls': {
          if (inv.transporterId.isNotEmpty) 'TransId': inv.transporterId,
          if (inv.transporterName.isNotEmpty) 'TransName': inv.transporterName,
          if (inv.distanceKm > 0) 'Distance': inv.distanceKm,
          if (inv.vehicleNumber.isNotEmpty) 'VehNo': inv.vehicleNumber,
        },
    };
  }

  static String buildEinvoiceJson(InvoiceModel inv, BillingSettings bs) =>
      const JsonEncoder.withIndent('  ').convert(buildEinvoicePayload(inv, bs));

  static Map<String, dynamic> buildEWayBillPayload(
    InvoiceModel inv,
    BillingSettings bs,
  ) {
    final fromStcd = GstHelpers.stateCodeOf(
      bs.taxId.isNotEmpty ? bs.taxId : bs.businessState,
    );
    final toStcd = GstHelpers.stateCodeOf(
      inv.placeOfSupply.isNotEmpty ? inv.placeOfSupply : inv.partyGstin,
    );
    final split = (inv.cgstTotal > 0 || inv.sgstTotal > 0 || inv.igstTotal > 0)
        ? GstSplit(
            cgst: inv.cgstTotal,
            sgst: inv.sgstTotal,
            igst: inv.igstTotal,
            isInterState: inv.isInterState,
          )
        : GstHelpers.splitTax(inv.totalTax, isInterState: inv.isInterState);

    return {
      'version': '1.0.0621',
      'billLists': [
        {
          'supplyType': inv.isPurchase ? 'I' : 'O',
          'subSupplyType': inv.isDeliveryChallan ? 5 : 1,
          'docType': inv.isDeliveryChallan ? 'CHL' : 'INV',
          'docNo': inv.invoiceNumber,
          'docDate': _nicDate.format(inv.invoiceDate),
          'fromGstin': bs.taxId.trim().toUpperCase(),
          'fromTrdName': bs.businessName,
          'fromAddr1': bs.businessAddress,
          'fromStateCode': int.tryParse(fromStcd) ?? 0,
          'toGstin': inv.partyGstin.trim().isEmpty
              ? 'URP'
              : inv.partyGstin.trim().toUpperCase(),
          'toTrdName': inv.partyName,
          'toAddr1': inv.customerAddress,
          'toStateCode': int.tryParse(toStcd) ?? 0,
          'totalValue': _r(inv.taxableTotal),
          'cgstValue': _r(split.cgst),
          'sgstValue': _r(split.sgst),
          'igstValue': _r(split.igst),
          'totInvValue': _r(inv.grandTotal),
          'transporterId': inv.transporterId,
          'transporterName': inv.transporterName,
          'transDistance': inv.distanceKm,
          'vehicleNo': inv.vehicleNumber,
          'itemList': [
            for (final item in inv.items)
              {
                'productName': item.productName,
                'hsnCode': int.tryParse(item.hsnCode) ?? 0,
                'quantity': item.quantity,
                'qtyUnit': item.unit.toUpperCase(),
                'taxableAmount': _r(inv.beforeTax(item, item.lineTaxable)),
                'sgstRate': inv.isInterState ? 0 : inv.taxRateOf(item) / 2,
                'cgstRate': inv.isInterState ? 0 : inv.taxRateOf(item) / 2,
                'igstRate': inv.isInterState ? inv.taxRateOf(item) : 0,
              },
          ],
        },
      ],
    };
  }

  static String buildEWayBillJson(InvoiceModel inv, BillingSettings bs) =>
      const JsonEncoder.withIndent('  ').convert(buildEWayBillPayload(inv, bs));

  static double _r(double v) => (v * 100).roundToDouble() / 100;

  static double _r3(double v) => (v * 1000).roundToDouble() / 1000;
}
