import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../config/theme.dart';
import '../../../models/next_price.dart';
import '../../../models/product_model.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/product_provider.dart';
import '../../../services/change_book.dart';
import '../../../utils/currency.dart';
import '../../../widgets/animations.dart';

/// The price of the new packs begins now, for [product].
Future<bool> startNextPrice(BuildContext context, ProductModel product) =>
    _write(context, product, '${product.name}, the price of the new packs', {
      'sellingPrice': product.nextPrice!.selling,
      'mrp': product.nextPrice!.mrp,
      NextPrice.field: null,
    });

/// Somebody looked, and [left] old packs are still there.
Future<bool> waitLonger(BuildContext context, ProductModel product, int left) {
  final next = product.nextPrice!;
  return _write(context, product, '${product.name}, $left old packs left', {
    NextPrice.field: NextPrice(
      selling: next.selling,
      mrp: next.mrp,
      old: left,
      since: DateTime.now(),
    ).toMap(),
  });
}

Future<bool> _write(
  BuildContext context,
  ProductModel product,
  String title,
  Map<String, Object?> fields,
) async {
  final user = context.read<AuthProvider>().currentUser;
  final done = await context.read<ProductProvider>().changeMany(
    kind: ChangeKind.prices,
    title: title,
    productIds: [product.id],
    // Another phone may have answered already.
    next: (id, now) =>
        NextPrice.from(now[NextPrice.field]) == null ? null : fields,
    userId: user?.uid ?? '',
    userName: user?.name ?? '',
  );
  return done != null && done.interrupted == null;
}

/// "₹12 from now?" with yes, or how many old ones are still there.
class OldPacksAnswer extends StatefulWidget {
  const OldPacksAnswer({
    super.key,
    required this.product,
    required this.saving,
    required this.onStart,
    required this.onLeft,
  });

  final ProductModel product;
  final bool saving;
  final VoidCallback onStart;
  final ValueChanged<int> onLeft;

  @override
  State<OldPacksAnswer> createState() => _OldPacksAnswerState();
}

class _OldPacksAnswerState extends State<OldPacksAnswer> {
  final _left = TextEditingController();
  bool _some = false;

  @override
  void dispose() {
    _left.dispose();
    super.dispose();
  }

  void _take() {
    final left = int.tryParse(_left.text) ?? 0;
    // None left after all.
    left > 0 ? widget.onLeft(left) : widget.onStart();
  }

  @override
  Widget build(BuildContext context) {
    final symbol = Money.symbolOf(context);
    final next = Money.short(symbol, widget.product.nextPrice!.selling);
    if (_some) {
      return Row(
        spacing: 10,
        children: [
          Expanded(
            child: TextField(
              key: const Key('old-left'),
              controller: _left,
              autofocus: true,
              textAlign: TextAlign.center,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.done,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(6),
              ],
              onSubmitted: (_) => _take(),
              style: AppTheme.display(22, color: AppTheme.textPri(context)),
              decoration: const InputDecoration(
                labelText: 'How many old ones?',
              ),
            ),
          ),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(96, 52)),
            onPressed: widget.saving ? null : _take,
            child: const Text('Save'),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ShimmerButton(
          key: const Key('old-gone'),
          label: widget.saving ? 'Saving…' : 'Yes, $next from now',
          onPressed: widget.saving ? null : widget.onStart,
        ),
        const SizedBox(height: 10),
        OutlinedButton(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(double.infinity, 50),
          ),
          onPressed: widget.saving ? null : () => setState(() => _some = true),
          child: const Text('Some old ones are left'),
        ),
      ],
    );
  }
}
