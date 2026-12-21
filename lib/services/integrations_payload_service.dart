import 'dart:convert';

import 'package:intl/intl.dart';

import '../models/billing_settings_model.dart';
import '../models/invoice_model.dart';
import '../models/product_model.dart';

/// Pure JSON payload builders for external channels (Shiprocket, Razorpay,
/// Shopify, WooCommerce). Exported directly or sent by a configured webhook
/// relay — keeps zero merchant secrets in client code.
class IntegrationsPayloadService {
  IntegrationsPayloadService._();

  static final _isoDate = DateFormat('yyyy-MM-dd HH:mm');

  static Map<String, dynamic> buildRazorpayPaymentLinkPayload(
    InvoiceModel invoice,
    BillingSettings bs,
  ) {
    final amountPaise = (invoice.outstanding * 100).round();
    return {
      'amount': amountPaise,
      'currency': invoice.currencyCode.isNotEmpty
          ? invoice.currencyCode
          : bs.baseCurrencyCode,
      'reference_id': invoice.invoiceNumber,
      'description': '${invoice.typeLabel} ${invoice.invoiceNumber}',
      'customer': {
        'name': invoice.customerName,
        if (invoice.customerPhone.isNotEmpty) 'contact': invoice.customerPhone,
      },
      'notify': {
        'sms': invoice.customerPhone.isNotEmpty,
        'email': false,
      },
      'reminder_enable': true,
    };
  }

  static Map<String, dynamic> buildShiprocketOrderPayload(
    InvoiceModel invoice, {
    double weightKg = 0.5,
    int lengthCm = 10,
    int breadthCm = 10,
    int heightCm = 10,
  }) {
    return {
      'order_id': invoice.invoiceNumber,
      'order_date': _isoDate.format(invoice.invoiceDate),
      'billing_customer_name': invoice.customerName,
      'billing_address': invoice.customerAddress,
      'billing_phone': invoice.customerPhone,
      'shipping_is_billing': true,
      'payment_method': invoice.outstanding > 0 ? 'COD' : 'Prepaid',
      'sub_total': invoice.grandTotal,
      'length': lengthCm,
      'breadth': breadthCm,
      'height': heightCm,
      'weight': weightKg,
      'order_items': [
        for (final item in invoice.items)
          {
            'name': item.productName,
            'sku': item.productId,
            'units': item.quantity,
            'selling_price': item.unitPrice,
            'discount': item.lineDiscount,
            'tax': item.taxRate,
            'hsn': item.hsnCode,
          },
      ],
    };
  }

  static List<Map<String, dynamic>> buildMarketplaceStockFeed(
    List<ProductModel> products,
  ) {
    return [
      for (final p in products)
        {
          'sku': p.barcode.isNotEmpty ? p.barcode : p.id,
          'title': p.name,
          'available_quantity': p.availableQuantity,
          'price': p.sellingPrice,
          'cost_price': p.costPrice,
          'hsn_code': p.hsnCode,
          'item_group_id': p.itemGroupId,
          'attributes': p.variantAttributes,
          'category': p.categoryName,
        },
    ];
  }

  static String toPrettyJson(Object payload) =>
      const JsonEncoder.withIndent('  ').convert(payload);
}
