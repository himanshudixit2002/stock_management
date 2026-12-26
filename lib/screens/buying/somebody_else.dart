import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/product_model.dart';
import '../../models/vendor_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/purchase_order_provider.dart';
import '../../providers/vendor_provider.dart';
import '../../services/buy_list_service.dart';
import '../../services/buy_lists.dart';
import '../../services/who_sells.dart';
import '../../utils/dialogs.dart';
import '../../utils/needs_internet.dart';
import '../../utils/shop_plan.dart';
import '../../utils/supplier_list_ui.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/buying/slip_paper.dart';
import '../../widgets/searchable_picker.dart';

/// Under a thing that one supplier does not have: "Ask Verma Agency". One tap puts
/// it on their list. Afterwards it says where it stands.
class AskSomebodyElse extends StatelessWidget {
  const AskSomebodyElse({
    super.key,
    required this.product,
    required this.quantity,
    required this.notFrom,
  });

  final ProductModel product;

  /// How many are missing, in the smallest unit.
  final int quantity;

  /// Who has none.
  final String notFrom;

  @override
  Widget build(BuildContext context) {
    final lists = shopBuyLists(context);
    for (final list in lists.toBuy) {
      if (list.supplierId.isEmpty || list.supplierId == notFrom) continue;
      if (list.lines.any((line) => line.product.id == product.id)) {
        return _button(
          'On the list of ${list.supplierName}',
          () => Navigator.of(
            context,
          ).pushNamed(AppRoutes.buySlip, arguments: list.supplierId),
          color: SlipPaint.came,
        );
      }
    }
    for (final order in lists.onTheWay) {
      if (order.vendorId == notFrom) continue;
      if (order.items.any(
        (line) => line.productId == product.id && line.stillToCome > 0,
      )) {
        return _button(
          'Asked from ${order.vendorName}',
          () => Navigator.of(
            context,
          ).pushNamed(AppRoutes.purchaseOrderDetail, arguments: order.id),
          color: SlipPaint.came,
        );
      }
    }
    if (!BuyRights.of(context).write) return const SizedBox.shrink();
    final known = otherSellers(
      product,
      context.watch<VendorProvider>().getVendorIdMap(),
      notFrom: notFrom,
    ).firstOrNull;
    return Wrap(
      spacing: 14,
      children: [
        if (known != null)
          _button('Ask ${known.name}', () => _ask(context, known)),
        _button(
          known == null ? 'Ask somebody else' : 'Somebody else',
          () => _choose(context),
        ),
      ],
    );
  }

  static Widget _button(
    String words,
    VoidCallback onPressed, {
    Color color = SlipPaint.pen,
  }) => TextButton(
    style: TextButton.styleFrom(
      padding: EdgeInsets.zero,
      minimumSize: const Size(0, 44),
      foregroundColor: color,
      textStyle: const TextStyle(
        fontFamily: AppTheme.fontFamily,
        fontSize: 14,
        fontWeight: FontWeight.w600,
      ),
    ),
    onPressed: onPressed,
    child: Text(words),
  );

  Future<void> _choose(BuildContext context) async {
    final suppliers = context.read<VendorProvider>();
    final id = await showSearchablePicker(
      context: context,
      title: 'Who else sells ${product.name}?',
      searchHint: 'Name of the supplier',
      items: [
        for (final supplier in suppliers.activeVendors)
          if (supplier.id != notFrom)
            PickerItem(
              value: supplier.id,
              label: supplier.name,
              leading: LetterBlock(supplier.name, size: 32),
            ),
      ],
    );
    final supplier = id == null ? null : suppliers.getVendorById(id);
    if (supplier != null && context.mounted) await _ask(context, supplier);
  }

  Future<void> _ask(BuildContext context, VendorModel supplier) async {
    final orders = context.read<PurchaseOrderProvider>();
    final user = context.read<AuthProvider>().currentUser;
    if (user == null || isWithoutInternet(context)) return;
    BuyLists lists() => shopBuyLists(context, listen: false);
    Future<bool> write(int? quantity) => orders.writeOnList(
      supplierId: supplier.id,
      supplierName: supplier.name,
      notes: [
        BuyNote(
          productId: product.id,
          name: product.name,
          quantity: quantity,
          price: product.vendorPrices[supplier.id] ?? product.costPrice,
        ),
      ],
      papers: lists().papersOf(supplier.id),
      expected: dayTheyCome(supplier),
      userId: user.uid,
      userName: user.name,
    );
    final written = await write(quantity);
    if (!context.mounted) return;
    if (!written) {
      showErrorSnackBar(
        context,
        orders.errorMessage ?? 'Could not write this down.',
      );
      return;
    }
    showUndoSnackBar(
      context,
      '${product.formatQuantity(quantity)} ${product.name} is on the list of '
      '${supplier.name}',
      () {
        if (context.mounted) write(null);
      },
    );
  }
}
