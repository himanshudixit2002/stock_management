import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../models/billing_settings_model.dart';
import '../../../models/product_model.dart';
import '../../../utils/currency.dart';
import '../../../utils/dialogs.dart';
import '../../../widgets/goods_table.dart';
import '../../../widgets/records.dart' show FigureCell;
import '../bill_form.dart';

/// Takes [line] off the bill, and says how to have it back.
void takeOffBill(BuildContext context, BillForm form, BillLine line) {
  final undo = form.remove(line);
  showUndoSnackBar(context, '${line.name} is off the bill', undo);
}

/// The goods of a bill on a computer: a table to type in. A name or a code, how
/// many, Enter, and the next one, without leaving the keys.
class BillGoodsTable extends StatelessWidget {
  const BillGoodsTable({
    super.key,
    required this.form,
    required this.settings,
    required this.products,
    required this.search,
    required this.onScan,
    this.onNew,
    required this.places,
  });

  final BillForm form;
  final BillingSettings settings;
  final List<ProductModel> products;

  /// The cursor of the search under the table.
  final FocusNode search;
  final VoidCallback onScan;

  /// A name that is in no list, to be written on the bill with its price. Null while
  /// the list is not whole.
  final ValueChanged<String>? onNew;
  final List<String> places;

  @override
  Widget build(BuildContext context) {
    final symbol = Money.symbolOrFallback(settings.currencySymbol);
    final lines = form.lines;
    final packed = lines.any((line) => line.hasPacks);
    final shorts = form.shorts;
    GoodsField field(
      TextEditingController controller,
      String label, {
      bool decimal = false,
      String? unit,
      String hint = '0',
      FocusNode? focus,
      VoidCallback? onChanged,
    }) => GoodsField(
      controller: controller,
      label: label,
      decimal: decimal,
      unit: unit,
      hint: hint,
      focusNode: focus,
      onChanged: (_) => (onChanged ?? form.changed)(),
      onDone: search.requestFocus,
    );
    return GoodsTable(
      columns: [
        const GoodsColumn('What they take'),
        const GoodsColumn('How many', width: 100, end: true),
        if (packed) const GoodsColumn('Loose', width: 80, end: true),
        const GoodsColumn('Price', width: 118, end: true),
        if (settings.enableDiscounts)
          const GoodsColumn('Off %', width: 58, end: true),
        if (settings.enableTax)
          const GoodsColumn('GST %', width: 58, end: true),
        const GoodsColumn('Comes to', width: 104, end: true),
      ],
      count: lines.length,
      empty: 'Nothing on it yet. Type a name, or scan it.',
      keyOf: (i) => ObjectKey(lines[i]),
      onRemove: (i) => takeOffBill(context, form, lines[i]),
      cells: (context, i) {
        final line = lines[i];
        void many() => form.manyChanged(line);
        return [
          GoodsName(line.name, line: _facts(line, symbol)),
          field(
            line.packs,
            'How many',
            unit: line.hasPacks ? line.packUnit : line.baseUnit,
            focus: line.manyFocus,
            onChanged: many,
          ),
          if (packed)
            line.hasPacks
                ? field(
                    line.loose,
                    'Loose',
                    unit: line.baseUnit,
                    hint: '–',
                    onChanged: many,
                  )
                : const SizedBox.shrink(),
          line.hasPacks
              ? _PriceField(
                  form: form,
                  line: line,
                  field: field(line.price, 'Price', decimal: true),
                )
              : field(line.price, 'Price', decimal: true),
          if (settings.enableDiscounts)
            field(line.discount, 'Off %', decimal: true, hint: '–'),
          if (settings.enableTax) field(line.tax, 'GST %', decimal: true),
          FigureCell(Money.withSymbol(symbol, line.amount)),
        ];
      },
      note: (context, i) => switch (shorts[lines[i]]) {
        null => null,
        final short => BillShortNote(
          form: form,
          line: lines[i],
          short: short,
          severalPlaces: places.length > 1,
          isAllowed: settings.allowSaleBeyondStock,
        ),
      },
      foot: GoodsSearch(
        focusNode: search,
        onScan: onScan,
        hint: 'What do they take? Type its name, or scan it',
        products: products,
        onNew: onNew,
        // The same words as on a phone.
        newWords: onNew == null
            ? null
            : (name) => (
                'Write "$name" on the bill',
                'It is not in your list. Next, its price',
              ),
        onPicked: (product) {
          final (line, _) = form.add(product);
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => line.manyFocus.requestFocus(),
          );
        },
      ),
    );
  }

  /// Small under the name: where it leaves from, and another price than usual.
  String? _facts(BillLine line, String symbol) {
    String price(double each) => Money.short(
      symbol,
      double.parse(
        (each * (line.perBox ? line.unitsPerPack : 1)).toStringAsFixed(2),
      ),
    );
    final last = line.last;
    final facts = [
      if (line.place.isNotEmpty) 'from ${line.place}',
      if (last != null && (last.net - line.net).abs() >= 0.005)
        'last time ${price(last.net)}'
      else if (!line.isAgreed &&
          line.usual > 0 &&
          (line.usual - line.net).abs() >= 0.005)
        'usual ${price(line.usual)}',
    ];
    return facts.isEmpty ? null : facts.join(', ');
  }
}

/// The price of something that comes in boxes says for what it is: one tap turns
/// the price of a piece into that of a box.
class _PriceField extends StatelessWidget {
  const _PriceField({
    required this.form,
    required this.line,
    required this.field,
  });

  final BillForm form;
  final BillLine line;
  final Widget field;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      field,
      ExcludeFocus(
        child: InkWell(
          onTap: () {
            line.pricePer(box: !line.perBox);
            form.changed();
          },
          borderRadius: BorderRadius.circular(AppTheme.radiusXS),
          child: Tooltip(
            message: line.perBox
                ? 'Write the price of a single one'
                : 'Write the price of a whole ${line.packUnit}',
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Flexible(
                    child: Text(
                      line.priceWords,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.primaryText(context),
                      ),
                    ),
                  ),
                  Icon(
                    Icons.swap_vert_rounded,
                    size: 18,
                    color: AppTheme.primaryText(context),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ],
  );
}

/// "Only 2 in Shop. 40 in Godown." and what can be done about it.
class BillShortNote extends StatelessWidget {
  const BillShortNote({
    super.key,
    required this.form,
    required this.line,
    required this.short,
    required this.severalPlaces,
    this.isAllowed = false,
    this.onPaper = false,
  });

  final BillForm form;
  final BillLine line;
  final LineShort short;
  final bool severalPlaces;

  /// This shop sells what the book does not know of. Then it is only said.
  final bool isAllowed;

  /// It stands on the bill, which is white at night too.
  final bool onPaper;

  @override
  Widget build(BuildContext context) {
    final color = onPaper
        ? (isAllowed ? AppTheme.textSecondary : AppTheme.dangerColor)
        : (isAllowed ? AppTheme.textSec(context) : AppTheme.danger(context));
    return Semantics(
      liveRegion: true,
      child: Wrap(
        spacing: 10,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            short.words(line.wordsOf, severalPlaces: severalPlaces),
            style: TextStyle(
              fontSize: 14,
              height: 1.35,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
          for (final fix in short.fixes)
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 44),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                foregroundColor: onPaper ? AppTheme.primaryColor : null,
                side: onPaper
                    ? const BorderSide(color: AppTheme.dividerStrong)
                    : null,
              ),
              onPressed: () => form.mend(line, short, fix),
              child: Text(short.button(fix, line.wordsOf)),
            ),
        ],
      ),
    );
  }
}
