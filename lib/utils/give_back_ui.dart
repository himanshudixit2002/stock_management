import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config/routes.dart';
import '../models/khata_model.dart';
import '../models/return_model.dart';
import '../providers/product_provider.dart';
import '../providers/return_provider.dart';
import '../providers/vendor_provider.dart';
import '../widgets/brand/toy_block.dart';
import '../widgets/khata/khata_data.dart';
import '../widgets/searchable_picker.dart';
import '../widgets/show_sheet.dart';
import 'dialogs.dart';
import 'give_back.dart';
import 'supplier_list_ui.dart';
import 'supplier_message.dart';

/// What goods that go back to [supplierId] are worth, from their bills.
BackWorth worthAt(
  BuildContext context,
  String supplierId, {
  bool listen = true,
}) {
  final products = Provider.of<ProductProvider>(context, listen: listen);
  return BackWorth(
    bills: khataView(
      context,
      supplierId,
      side: KhataSide.supplier,
      listen: listen,
    ).bills,
    costOf: (id) {
      final product = products.productById(id);
      return product?.vendorPrices[supplierId] ?? product?.costPrice ?? 0;
    },
  );
}

/// The stock as the last step left it, in every list at once.
void showStockAfter(BuildContext context) => context
    .read<ProductProvider>()
    .applyStock(context.read<ReturnProvider>().stockAfter);

Future<void> openPile(BuildContext context, String supplierId) =>
    Navigator.of(context).pushNamed(AppRoutes.giveBack, arguments: supplierId);

/// Asks whose van it is for, those with something waiting first, and opens their
/// pile.
Future<void> chooseWhoseVan(BuildContext context) async {
  final piles = {
    for (final pile in context.read<ReturnProvider>().piles)
      pile.vendorId: pile,
  };
  final suppliers = context.read<VendorProvider>().activeVendors;
  final chosen = await showSearchablePicker(
    context: context,
    title: 'Who takes it back?',
    items: [
      for (final waits in const [true, false])
        for (final v in suppliers)
          if (piles.containsKey(v.id) == waits)
            PickerItem(
              value: v.id,
              label: v.name,
              subtitle: waits
                  ? '${pileThings(piles[v.id]!.items)} for their next van'
                  : null,
              leading: LetterBlock(v.name, size: 40),
            ),
    ],
  );
  if (chosen != null && context.mounted) await openPile(context, chosen);
}

/// Writes to them what waits here, in the language of their lists.
Future<void> tellWhatWaits(
  BuildContext context,
  String supplierId, {
  required List<ReturnItem> items,
}) async {
  final supplier = context.read<VendorProvider>().getVendorById(supplierId);
  final products = context.read<ProductProvider>();
  final shop = shopNameOf(context);
  String textIn(ListLanguage language) => giveBackText(
    supplier: nameToGreet(supplier, supplier?.name ?? ''),
    shop: shop,
    language: language,
    lines: [
      for (final item in items)
        (
          ListLine(
            name: item.productName,
            quantity: item.quantity,
            unit: products.productById(item.productId)?.baseUnit ?? 'pcs',
            packUnit: products.productById(item.productId)?.packUnit ?? '',
            unitsPerPack:
                products.productById(item.productId)?.unitsPerPack ?? 1,
          ),
          BackWhy.of(item.condition),
        ),
    ],
  );
  final language =
      await languageOfSupplier(context, supplierId) ??
      (context.mounted ? await _askLanguage(context, textIn) : null);
  if (language == null || !context.mounted) return;
  final opened = await openChatWith(
    context,
    phone: supplier?.phone ?? '',
    text: textIn(language),
  );
  if (!opened && context.mounted) {
    showErrorSnackBar(context, 'Could not open WhatsApp.');
  }
}

Future<ListLanguage?> _askLanguage(
  BuildContext context,
  String Function(ListLanguage language) textIn,
) => showSheet<ListLanguage>(
  context: context,
  isScrollControlled: true,
  builder: (_) => LanguageChoice(textIn: textIn),
);
