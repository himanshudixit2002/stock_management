import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../config/theme.dart';
import '../../../models/product_model.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/product_provider.dart';
import '../../../utils/currency.dart';
import '../../../utils/dialogs.dart';
import '../../../utils/price_change.dart';
import '../../pos/widgets/pos_ui.dart';
import 'price_sheet.dart';

/// Moves the price of all [products] at once. True when something was changed.
Future<bool> showChangePrices(
  BuildContext context,
  List<ProductModel> products,
) async {
  final field = ValueNotifier(PriceField.selling);
  final changed = await showPosPanel<Map<String, double>>(
    context,
    maxWidth: 480,
    builder: (_) => ChangePricesSheet(products: products, field: field),
  );
  final key = field.value.key;
  final by = field.value;
  field.dispose();
  if (changed == null || changed.isEmpty || !context.mounted) return false;
  final provider = context.read<ProductProvider>();
  final user = context.read<AuthProvider>().currentUser;
  final before = {
    for (final p in products)
      if (changed.containsKey(p.id)) p.id: <String, Object?>{key: by.of(p)},
  };
  final n = changed.length;
  showUndoSnackBar(
    context,
    n == 1 ? 'Changed 1 price' : 'Changed $n prices',
    () async {
      try {
        await provider.patchProducts(
          before,
          userId: user?.uid ?? '',
          userName: user?.name ?? '',
        );
        if (context.mounted) showInfoSnackBar(context, 'Old prices are back');
      } catch (_) {
        if (context.mounted) {
          showErrorSnackBar(
            context,
            provider.errorMessage ?? 'Could not undo. Check the prices.',
          );
        }
      }
    },
  );
  return true;
}

class ChangePricesSheet extends StatefulWidget {
  const ChangePricesSheet({
    super.key,
    required this.products,
    required this.field,
  });

  final List<ProductModel> products;
  final ValueNotifier<PriceField> field;

  @override
  State<ChangePricesSheet> createState() => _ChangePricesSheetState();
}

class _ChangePricesSheetState extends State<ChangePricesSheet> {
  final _amount = TextEditingController();
  bool _up = true;
  bool _percent = true;
  double _round = 1;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  PriceChange get _change => PriceChange(
    field: widget.field.value,
    amount: double.tryParse(_amount.text) ?? 0,
    up: _up,
    percent: _percent,
    roundTo: _round,
  );

  Future<void> _save(Map<String, double> plan) async {
    if (_saving || plan.isEmpty) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final provider = context.read<ProductProvider>();
    final user = context.read<AuthProvider>().currentUser;
    try {
      await provider.patchProducts(
        {
          for (final e in plan.entries)
            e.key: {widget.field.value.key: e.value},
        },
        userId: user?.uid ?? '',
        userName: user?.name ?? '',
      );
      HapticFeedback.mediumImpact();
      if (mounted) Navigator.pop(context, plan);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = provider.errorMessage ?? 'Could not save. Try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final symbol = Money.symbolOf(context);
    final field = widget.field.value;
    final plan = _change.plan(widget.products);
    final touched = [
      for (final p in widget.products)
        if (plan.containsKey(p.id)) p,
    ];
    ProductModel after(ProductModel p) => field == PriceField.selling
        ? p.copyWith(sellingPrice: plan[p.id])
        : p.copyWith(costPrice: plan[p.id]);
    final below = touched.where((p) => after(p).sellsBelowCost).length;
    final above = touched.where((p) => after(p).sellsAboveMrp).length;
    final without = widget.products.where((p) => field.of(p) <= 0).length;
    final n = widget.products.length;
    return PosPanel(
      title: n == 1 ? 'Change 1 price' : 'Change $n prices',
      footer: SizedBox(
        width: double.infinity,
        child: FilledButton(
          key: const Key('prices-save'),
          style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
          onPressed: _saving || plan.isEmpty ? null : () => _save(plan),
          child: _saving
              ? const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2.4),
                )
              : Text(
                  plan.isEmpty
                      ? 'Write how much'
                      : plan.length == 1
                      ? 'Change 1 price'
                      : 'Change ${plan.length} prices',
                ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          _choices([
            for (final f in PriceField.values)
              (f.label, field == f, () => widget.field.value = f),
          ]),
          const SizedBox(height: 10),
          _choices([
            ('Make higher', _up, () => _up = true),
            ('Make lower', !_up, () => _up = false),
          ]),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('prices-amount'),
                  controller: _amount,
                  autofocus: true,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [priceInput],
                  onChanged: (_) => setState(() => _error = null),
                  onSubmitted: (_) => _save(plan),
                  style: const TextStyle(
                    fontFamily: AppTheme.displayFamily,
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'By how much',
                    floatingLabelBehavior: FloatingLabelBehavior.always,
                    hintText: '5',
                  ),
                ),
              ),
              const SizedBox(width: 10),
              PosChoice(
                label: '%',
                selected: _percent,
                onTap: () => setState(() => _percent = true),
              ),
              const SizedBox(width: 6),
              PosChoice(
                label: symbol,
                selected: !_percent,
                onTap: () => setState(() => _percent = false),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            'Make the new price round',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppTheme.textSec(context),
            ),
          ),
          const SizedBox(height: 6),
          _choices([
            ('No', _round == 0, () => _round = 0),
            ('To ${symbol}1', _round == 1, () => _round = 1),
            ('To ${symbol}5', _round == 5, () => _round = 5),
          ]),
          if (touched.isNotEmpty) ...[
            const SizedBox(height: 16),
            for (final p in touched.take(3))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        p.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          color: AppTheme.textSec(context),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${Money.short(symbol, field.of(p))} → '
                      '${Money.short(symbol, plan[p.id]!)}',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        fontFeatures: AppTheme.tabular,
                        color: AppTheme.textPri(context),
                      ),
                    ),
                  ],
                ),
              ),
            if (touched.length > 3)
              Text(
                'and ${touched.length - 3} more',
                style: TextStyle(
                  fontSize: 13,
                  color: AppTheme.textTer(context),
                ),
              ),
          ],
          for (final (count, text) in [
            (above, 'will be above MRP, which is not allowed.'),
            (below, 'will sell for less than you paid.'),
          ])
            if (count > 0) ...[
              const SizedBox(height: 10),
              PosNotice(
                '${count == 1 ? '1 product' : '$count products'} $text',
                tone: PosTone.warning,
              ),
            ],
          if (without > 0 && _amount.text.isNotEmpty) ...[
            const SizedBox(height: 10),
            PosNotice(
              '${without == 1 ? '1 product has' : '$without products have'} '
              'no price yet and will stay as they are.',
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 10),
            PosNotice(_error!, tone: PosTone.danger),
          ],
        ],
      ),
    );
  }

  Widget _choices(List<(String, bool, VoidCallback)> options) => Row(
    children: [
      for (final (i, (label, on, choose)) in options.indexed) ...[
        if (i > 0) const SizedBox(width: 8),
        Expanded(
          child: PosChoice(
            label: label,
            selected: on,
            onTap: () {
              HapticFeedback.selectionClick();
              setState(choose);
            },
          ),
        ),
      ],
    ],
  );
}
