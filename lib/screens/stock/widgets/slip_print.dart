import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../models/name_slip.dart';
import '../../../providers/product_provider.dart';
import '../../../services/slip_tag_pdf.dart';
import '../../../utils/currency.dart';
import '../../../utils/dialogs.dart';
import '../../../utils/invoice_print_format.dart';
import '../../../utils/parcel_words.dart' show parcelAmount;
import '../../../utils/slip_money.dart';
import '../../../utils/supplier_list_ui.dart' show shopNameOf;

/// Prints the tag for the bundle on the printer of the receipts.
Future<void> printSlipTag(BuildContext context, NameSlip slip) async {
  final money = SlipMoney.of(context, listen: false);
  final symbol = Money.symbolOf(context, listen: false);
  final byId = context.read<ProductProvider>().productById;
  final shop = shopNameOf(context);
  final format = await InvoicePrintPrefs.loadFastPosFormat();
  try {
    await SlipTagPdf.print(
      slip,
      shop: shop,
      symbol: symbol,
      amountOf: (id, many) =>
          parcelAmount(many, byId(id)?.baseUnit ?? '', byId(id)),
      total: money.totalToPay(slip),
      given: money.givenFor(slip),
      widthMm: format.widthMm ?? 80,
    );
  } catch (_) {
    if (context.mounted) {
      showErrorSnackBar(
        context,
        'The tag did not print. Look at the printer, or write the name on a '
        'paper.',
      );
    }
  }
}
