import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/routes.dart';
import '../../models/product_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/purchase_order_provider.dart';
import '../../providers/vendor_provider.dart';
import '../../services/buy_list_service.dart';
import '../../services/buy_lists.dart';
import '../../utils/dialogs.dart';
import '../../utils/shop_plan.dart';
import '../../utils/supplier_list_ui.dart';
import '../../widgets/product_picker.dart';
import 'who_sells_sheet.dart';

/// Lets somebody choose a product and puts it on the list of whoever sells it.
Future<void> addSomething(BuildContext context) async {
  final product = await showProductPicker(
    context: context,
    products: context.read<ProductProvider>().analyticsProducts,
    title: 'What do you need?',
  );
  if (product != null && context.mounted) await putOnList(context, [product]);
}

/// Puts [things] on the lists of whoever sells them, and opens the list.
///
/// Every "order more" in the app ends here: on a product, under a low shelf, after
/// goods went out. What stands on a list already keeps its number.
Future<void> putOnList(BuildContext context, List<ProductModel> things) async {
  if (things.isEmpty) return;
  final rights = BuyRights.of(context, listen: false);
  if (!rights.write) {
    showInfoSnackBar(
      context,
      '${context.read<AuthProvider>().askOwner} to put this on the list.',
    );
    return;
  }
  final products = context.read<ProductProvider>();
  final vendors = context.read<VendorProvider>();
  final orders = context.read<PurchaseOrderProvider>();
  final user = context.read<AuthProvider>().currentUser!;
  String supplierOf(ProductModel thing) => BuyLists.supplierOf(
    products.productById(thing.id) ?? thing,
    vendors.getVendorIdMap(),
  );

  final nobodys = [
    for (final thing in things)
      if (supplierOf(thing).isEmpty) thing,
  ];
  if (nobodys.isNotEmpty && rights.chooseSupplier) {
    await showWhoSells(context, only: nobodys);
    if (!context.mounted) return;
  }

  final lists = shopBuyLists(context, listen: false);
  final bySupplier = <String, List<ProductModel>>{};
  for (final thing in things) {
    (bySupplier[supplierOf(thing)] ??= []).add(thing);
  }
  for (final MapEntry(key: id, value: wanted) in bySupplier.entries) {
    final there = {
      for (final line in lists.of(id)?.lines ?? const <BuyLine>[])
        line.product.id,
    };
    final notes = [
      for (final thing in wanted)
        if (!there.contains(thing.id))
          noteFor(
            BuyLine(
              plan: productPlan(context, thing, listen: false),
              quantity: lists.quantityToStartWith(
                productPlan(context, thing, listen: false),
              ),
              reason: BuyReason.added,
            ),
            id,
          ),
    ];
    if (notes.isEmpty) continue;
    final supplier = vendors.getVendorById(id);
    final written = await orders.writeOnList(
      supplierId: id,
      supplierName: supplier?.name ?? '',
      notes: notes,
      papers: lists.papersOf(id),
      expected: dayTheyCome(supplier),
      userId: user.uid,
      userName: user.name,
    );
    if (!context.mounted) return;
    if (!written) {
      showErrorSnackBar(
        context,
        orders.errorMessage ?? 'Could not write this down.',
      );
      return;
    }
  }
  if (!context.mounted) return;
  final one = bySupplier.length == 1 ? bySupplier.keys.single : '';
  if (one.isEmpty) {
    if (ModalRoute.of(context)?.settings.name == AppRoutes.purchaseOrders) {
      return;
    }
    await Navigator.of(context).pushNamed(AppRoutes.purchaseOrders);
  } else {
    await Navigator.of(context).pushNamed(AppRoutes.buySlip, arguments: one);
  }
}

/// What is written down of [line] for [supplierId].
BuyNote noteFor(BuyLine line, String supplierId) => BuyNote(
  productId: line.product.id,
  name: line.product.name,
  quantity: line.quantity,
  price: line.priceFrom(supplierId),
);
