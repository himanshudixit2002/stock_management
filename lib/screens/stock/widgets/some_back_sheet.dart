import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/theme.dart';
import '../../../models/name_slip.dart';
import '../../../models/stock_hold_model.dart';
import '../../../providers/product_provider.dart';
import '../../../utils/product_look.dart';
import '../../../widgets/animations.dart';
import '../../../widgets/product_visuals.dart';
import '../../pos/widgets/pos_ui.dart';

/// Asks how much of [slip] goes back on the shelf while the rest stays tied up:
/// they want one less, or one of them is broken. By line; null for nothing.
Future<Map<String, int>?> askSomeBack(BuildContext context, NameSlip slip) =>
    showPosPanel<Map<String, int>>(
      context,
      maxWidth: 460,
      builder: (_) => _SomeBack(slip),
    );

class _SomeBack extends StatefulWidget {
  const _SomeBack(this.slip);

  final NameSlip slip;

  @override
  State<_SomeBack> createState() => _SomeBackState();
}

class _SomeBackState extends State<_SomeBack> {
  /// What goes back, by line.
  final Map<String, int> _back = {};

  int _stays(StockHoldModel line) =>
      line.remainingQuantity - (_back[line.id] ?? 0);

  void _change(StockHoldModel line, int by) => setState(() {
    final stays = (_stays(line) + by).clamp(0, line.remainingQuantity);
    final back = line.remainingQuantity - stays;
    back > 0 ? _back[line.id] = back : _back.remove(line.id);
  });

  @override
  Widget build(BuildContext context) {
    final byId = context.read<ProductProvider>().productById;
    final back = _back.values.fold(0, (all, n) => all + n);
    final all = back == widget.slip.pieces;
    return PosPanel(
      title: 'How many stay on the slip?',
      footer: ShimmerButton(
        key: const Key('some-back'),
        label: back == 0
            ? 'Put some back'
            : all
            ? 'Put all of it back'
            : 'Put $back back',
        onPressed: back == 0 ? null : () => Navigator.pop(context, _back),
      ),
      child: Column(
        spacing: 14,
        children: [
          for (final line in widget.slip.lines)
            Row(
              spacing: 12,
              children: [
                ProductAvatar(
                  look: switch (byId(line.productId)) {
                    null => ProductLook.named(line.productName),
                    final product => ProductLook.of(product),
                  },
                  size: 40,
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        line.productName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          height: 1.25,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.textPri(context),
                        ),
                      ),
                      Text(
                        switch (_back[line.id]) {
                          null when line.hasLocation => 'in ${line.location}',
                          null => 'stays on the slip',
                          1 => '1 goes back on the shelf',
                          final many => '$many go back on the shelf',
                        },
                        style: TextStyle(
                          fontSize: 13,
                          color: AppTheme.textSec(context),
                        ),
                      ),
                    ],
                  ),
                ),
                PosStepper(
                  label: '${_stays(line)}',
                  itemName: line.productName,
                  quantity: _stays(line),
                  onChange: (by) => _change(line, by),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
