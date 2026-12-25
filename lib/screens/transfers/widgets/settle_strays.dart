import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/theme.dart';
import '../../../models/product_model.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/product_provider.dart';
import '../../../providers/settings_provider.dart';
import '../../../providers/transfer_order_provider.dart';
import '../../../utils/dialogs.dart';
import '../../../utils/parcel_words.dart';
import '../../../widgets/animations.dart';
import '../../orders/widgets/order_kit.dart';
import '../../pos/widgets/pos_ui.dart' hide plainNumber;
import 'parcel_goods.dart';

/// Asks what became of pieces that never came with their parcel: they stand
/// somewhere after all, or they are gone.
Future<void> showSettleStrays(
  BuildContext context, {
  required String productId,
  required int many,
}) => showPosPanel<void>(
  context,
  maxWidth: 440,
  builder: (_) => _SettleStrays(productId: productId, many: many),
);

class _SettleStrays extends StatefulWidget {
  const _SettleStrays({required this.productId, required this.many});

  final String productId;
  final int many;

  @override
  State<_SettleStrays> createState() => _SettleStraysState();
}

class _SettleStraysState extends State<_SettleStrays> {
  late int _many = widget.many;

  /// Empty is gone. Null while nothing is chosen.
  String? _where;
  String? _problem;

  Future<void> _save(ProductModel product) async {
    final where = _where;
    if (where == null) {
      setState(
        () => _problem = 'Choose where they are, or that they are gone.',
      );
      return;
    }
    final parcels = context.read<TransferOrderProvider>();
    final products = context.read<ProductProvider>();
    final user = context.read<AuthProvider>().currentUser;
    if (user == null) return;
    final stock = await parcels.settleStrays(
      productId: product.id,
      quantity: _many,
      place: where.isEmpty ? null : where,
      userId: user.uid,
      userName: user.name,
    );
    if (!mounted) return;
    if (stock == null) {
      setState(() => _problem = parcels.errorMessage ?? 'It did not work.');
      return;
    }
    products.applyStock(stock);
    Navigator.pop(context);
    showSuccessSnackBar(
      context,
      where.isEmpty
          ? '${product.formatQuantity(_many)} written off.'
          : '${product.formatQuantity(_many)} are in $where now.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final product = context.watch<ProductProvider>().productById(
      widget.productId,
    );
    final busy = context.watch<TransferOrderProvider>().isBusy;
    if (product == null) {
      return const PosPanel(
        title: 'Not in your products now',
        child: OrderSmallPrint('There is nothing left to settle.'),
      );
    }
    final amount = parcelAmount(_many, '', product);
    final where = _where;
    return PosPanel(
      title: product.name,
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_problem case final problem?) ...[
            PosNotice(problem, tone: PosTone.warning),
            const SizedBox(height: 10),
          ],
          ShimmerButton(
            label: busy
                ? 'One moment…'
                : where == null || where.isEmpty
                ? 'Save it'
                : 'Put them in $where',
            onPressed: busy ? null : () => _save(product),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Where ${_many == 1 ? 'is it' : 'are they'}?',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textPri(context),
                  ),
                ),
              ),
              if (widget.many > 1)
                TextButton(
                  onPressed: () async {
                    final typed = await askHowMany(
                      context,
                      name: product.name,
                      words: '${product.formatQuantity(widget.many)} in all',
                      quantity: _many,
                      product: product,
                    );
                    if (typed == null || !mounted) return;
                    setState(() => _many = typed.clamp(1, widget.many));
                  },
                  child: Text(amount),
                )
              else
                Text(amount),
            ],
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final place in context.watch<SettingsProvider>().locations)
                PosChoice(
                  label: place,
                  selected: where == place,
                  onTap: () => setState(() => _where = place),
                ),
              PosChoice(
                label: 'Gone',
                selected: where == '',
                onTap: () => setState(() => _where = ''),
              ),
            ],
          ),
          if (where == '')
            const OrderSmallPrint(
              'They leave your stock, and what they cost counts as a loss.',
            ),
        ],
      ),
    );
  }
}
