import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../utils/price_change.dart';
import 'price_sheet.dart' show priceInput;

/// What is to happen to all the prices, as a sentence to fill in: "Make the
/// selling price higher by 5 %. Round to ₹1."
///
/// It was a sheet with five rows of buttons. Said like this it is read once, and
/// on a small phone the products stay in view.
class PriceRule extends StatelessWidget {
  const PriceRule({
    super.key,
    required this.fields,
    required this.field,
    required this.up,
    required this.percent,
    required this.rounding,
    required this.stopsAtMrp,
    required this.followsMrp,
    required this.hasMrp,
    required this.amount,
    required this.amountFocus,
    required this.symbol,
    required this.onField,
    required this.onUp,
    required this.onPercent,
    required this.onRounding,
    required this.onStopsAtMrp,
    required this.onFollowsMrp,
    required this.onAmount,
    this.onDone,
  });

  /// The prices this person may change.
  final List<PriceField> fields;
  final PriceField field;
  final bool up;
  final bool percent;
  final PriceRounding rounding;
  final bool stopsAtMrp;
  final bool followsMrp;

  /// One of the products has an MRP, so there is something to stop at.
  final bool hasMrp;
  final TextEditingController amount;
  final FocusNode amountFocus;
  final String symbol;
  final ValueChanged<PriceField> onField;
  final ValueChanged<bool> onUp;
  final ValueChanged<bool> onPercent;
  final ValueChanged<PriceRounding> onRounding;
  final ValueChanged<bool> onStopsAtMrp;
  final ValueChanged<bool> onFollowsMrp;
  final VoidCallback onAmount;
  final VoidCallback? onDone;

  static String roundingWords(PriceRounding rounding, String symbol) =>
      switch (rounding) {
        PriceRounding.none => 'as it comes',
        PriceRounding.half => '50 paise',
        PriceRounding.one => '${symbol}1',
        PriceRounding.five => '${symbol}5',
        PriceRounding.ten => '${symbol}10',
        PriceRounding.nine => 'end in 9',
      };

  @override
  Widget build(BuildContext context) {
    final words = TextStyle(
      fontSize: 15,
      height: 1.3,
      color: AppTheme.textPri(context),
    );
    final mrp = field == PriceField.mrp;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(mrp ? 'Write the new' : 'Make the', style: words),
            _Choice<PriceField>(
              key: const Key('prices-field'),
              value: field,
              options: {
                for (final f in fields)
                  f: f == PriceField.mrp ? f.label : f.label.toLowerCase(),
              },
              tooltip: 'Which price',
              onChanged: onField,
            ),
            if (mrp)
              Text('of each one.', style: words)
            else ...[
              _Choice<bool>(
                key: const Key('prices-way'),
                value: up,
                options: const {true: 'higher', false: 'lower'},
                tooltip: 'Higher or lower',
                onChanged: onUp,
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  Text('by', style: words),
                  SizedBox(
                    width: 92,
                    child: TextField(
                      key: const Key('prices-amount'),
                      controller: amount,
                      focusNode: amountFocus,
                      textAlign: TextAlign.center,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      textInputAction: TextInputAction.done,
                      inputFormatters: [priceInput],
                      onChanged: (_) => onAmount(),
                      onSubmitted: (_) => onDone?.call(),
                      style: AppTheme.display(
                        20,
                        weight: FontWeight.w700,
                        color: AppTheme.textPri(context),
                      ),
                      decoration: const InputDecoration(
                        isDense: true,
                        hintText: '…',
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 10,
                        ),
                      ),
                    ),
                  ),
                  _PercentOrMoney(
                    percent: percent,
                    symbol: symbol,
                    onChanged: onPercent,
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  Text('Round to', style: words),
                  _Choice<PriceRounding>(
                    key: const Key('prices-round'),
                    value: rounding,
                    options: {
                      for (final r in PriceRounding.values)
                        r: roundingWords(r, symbol),
                    },
                    tooltip: 'Make the new price round',
                    onChanged: onRounding,
                  ),
                ],
              ),
            ],
          ],
        ),
        if (field == PriceField.selling && hasMrp)
          _Tick(
            key: const Key('prices-stop'),
            label: 'Never above the MRP',
            value: stopsAtMrp,
            onChanged: onStopsAtMrp,
          )
        else if (mrp)
          _Tick(
            key: const Key('prices-follow'),
            label: 'What sells at the MRP sells at the new one too',
            value: followsMrp,
            onChanged: onFollowsMrp,
          )
        else
          const SizedBox(height: 4),
      ],
    );
  }
}

/// A word of the sentence that can be another one.
class _Choice<T> extends StatelessWidget {
  const _Choice({
    super.key,
    required this.value,
    required this.options,
    required this.tooltip,
    required this.onChanged,
  });

  final T value;
  final Map<T, String> options;
  final String tooltip;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => PopupMenuButton<T>(
    tooltip: tooltip,
    enabled: options.length > 1,
    initialValue: value,
    onSelected: onChanged,
    itemBuilder: (context) => [
      for (final MapEntry(:key, value: words) in options.entries)
        PopupMenuItem(value: key, child: Text(words)),
    ],
    child: Container(
      constraints: const BoxConstraints(minHeight: 44),
      padding: EdgeInsets.fromLTRB(14, 6, options.length > 1 ? 8 : 14, 6),
      decoration: BoxDecoration(
        color: AppTheme.card(context),
        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
        border: Border.all(color: AppTheme.inputBorder(context)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              options[value] ?? '',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppTheme.primaryText(context),
              ),
            ),
          ),
          if (options.length > 1) ...[
            const SizedBox(width: 2),
            Icon(
              Icons.expand_more_rounded,
              size: 20,
              color: AppTheme.iconMute(context),
            ),
          ],
        ],
      ),
    ),
  );
}

class _PercentOrMoney extends StatelessWidget {
  const _PercentOrMoney({
    required this.percent,
    required this.symbol,
    required this.onChanged,
  });

  final bool percent;
  final String symbol;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: AppTheme.well(context),
      borderRadius: BorderRadius.circular(AppTheme.radiusMD),
    ),
    padding: const EdgeInsets.all(3),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (words, is_, says) in [
          ('%', true, 'By percent'),
          (symbol, false, 'By an amount'),
        ])
          Semantics(
            button: true,
            selected: percent == is_,
            label: says,
            excludeSemantics: true,
            child: InkWell(
              onTap: () => onChanged(is_),
              borderRadius: BorderRadius.circular(AppTheme.radiusSM),
              child: Container(
                constraints: const BoxConstraints(minWidth: 40, minHeight: 38),
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                decoration: BoxDecoration(
                  color: percent == is_ ? AppTheme.card(context) : null,
                  borderRadius: BorderRadius.circular(AppTheme.radiusSM),
                ),
                child: Text(
                  words,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: percent == is_
                        ? FontWeight.w700
                        : FontWeight.w500,
                    color: percent == is_
                        ? AppTheme.primaryText(context)
                        : AppTheme.textSec(context),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

class _Tick extends StatelessWidget {
  const _Tick({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: InkWell(
      onTap: () => onChanged(!value),
      borderRadius: BorderRadius.circular(AppTheme.radiusSM),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(
          children: [
            // In line with the words above it, not a finger's width further in.
            Align(
              widthFactor: .7,
              heightFactor: 1,
              alignment: Alignment.centerRight,
              child: Checkbox(
                value: value,
                onChanged: (on) => onChanged(on ?? false),
              ),
            ),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.3,
                  color: AppTheme.textPri(context),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
