import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../models/vendor_model.dart';
import '../../../services/goods_sums.dart';
import '../../../services/lists/list_plan.dart';
import '../../../services/lists/list_reader.dart';
import '../../../services/lists/list_words.dart';
import '../../../services/lists/sheet_file.dart' show SheetRow;
import '../../../services/lists/typed_list.dart';
import '../../../utils/product_look.dart';
import '../../../widgets/brand/toy_block.dart';
import '../../../widgets/product_visuals.dart';
import '../../../widgets/show_sheet.dart';
import '../bring_list_controller.dart';
import 'list_answers.dart';

/// The question for each thing a column can be. Nobody has to know what a column
/// is: they are shown the numbers of one of their own goods.
const Map<ListField, String> columnQuestions = {
  ListField.name: 'Which one is the name?',
  ListField.sell: 'Which one is the price you sell at?',
  ListField.cost: 'Which one is what you pay for it?',
  ListField.mrp: 'Which one is the MRP on the pack?',
  ListField.stock: 'Which one is how many you have?',
  ListField.gst: 'Which one is the GST rate?',
  ListField.hsn: 'Which one is the HSN code?',
  ListField.barcode: 'Which one is the barcode?',
  ListField.category: 'Which one says what kind it is?',
  ListField.company: 'Which one says who makes it?',
  ListField.size: 'Which one is the size?',
  ListField.phone: 'Which one is the phone number?',
  ListField.balance: 'Which one is the open amount?',
};

/// One question about the list, with one of its goods as the example.
class ListAskStep extends StatelessWidget {
  const ListAskStep({
    super.key,
    required this.controller,
    required this.money,
    this.suppliers = const [],
    this.onSomebodyElse,
    this.onOwnGst,
    this.askOwner = 'Ask the owner',
  });

  final BringListController controller;
  final String Function(double) money;

  /// Whom the shop buys from.
  final List<VendorModel> suppliers;

  /// Opens all of them, with a field for a new name.
  final VoidCallback? onSomebodyElse;

  /// Whether GST is in the shop's own buying prices was said.
  final ValueChanged<bool>? onOwnGst;

  /// Whom to turn to for what one may not do: "Ask Ramesh".
  final String askOwner;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    if (c.asksStock) return _stock(context);
    return switch (c.ask) {
      BringAsk.kind => _Question(
        question: 'What is in this list?',
        note: _names(),
        answers: [
          BigAnswer(
            title: 'Goods I sell',
            picture: const _Toy('atta'),
            onTap: () => c.answerKind(ListKind.goods),
          ),
          BigAnswer(
            title: 'People',
            sub: 'Customers or suppliers',
            picture: const LetterBlock('R', size: 48),
            onTap: () => c.answerKind(ListKind.people),
          ),
        ],
      ),
      BringAsk.owner => _Question(
        question: 'Whose list is this?',
        note: c.example?.sell == null
            ? null
            : 'It says ${money(c.example!.sell!)} for it.',
        example: c.example,
        answers: [
          BigAnswer(
            title: 'My own',
            sub: 'What I sell, with my prices',
            picture: const _Toy('racks'),
            onTap: () => c.answerOwner(supplier: false),
          ),
          if (c.mayBringRates)
            BigAnswer(
              title: "My supplier's",
              sub: 'What I can buy, with their prices',
              picture: const _Toy('cartons'),
              onTap: () => c.answerOwner(supplier: true),
            )
          else
            Text(
              'Is it the list of a supplier? It says what the shop pays, and '
              'your key does not open that. $askOwner to bring it.',
              style: TextStyle(
                fontSize: 15,
                height: 1.45,
                color: AppTheme.textSec(context),
              ),
            ),
        ],
      ),
      BringAsk.side => _side(),
      BringAsk.supplier => _senders(),
      BringAsk.gst => _gst(),
      BringAsk.sellGst => _sellGst(),
      BringAsk.ownGst => _ownGst(),
      BringAsk.who => _Question(
        question: 'Who are these people?',
        note: _names(),
        answers: [
          BigAnswer(
            title: 'My customers',
            sub: 'They buy from me',
            picture: const _Toy('bag'),
            onTap: () => c.answerWho(suppliers: false),
          ),
          BigAnswer(
            title: 'My suppliers',
            sub: 'I buy from them',
            picture: const _Toy('cartons'),
            onTap: () => c.answerWho(suppliers: true),
          ),
        ],
      ),
      BringAsk.bare => _bare(),
      BringAsk.column => _Question(
        question: columnQuestions[c.askField]!,
        example: c.example,
        answers: [
          ColumnTags(
            list: c.list!,
            row: c.example!.source,
            field: c.askField!,
            onPick: (column) => c.answerColumn(c.askField!, column),
          ),
        ],
      ),
      _ => const SizedBox.shrink(),
    };
  }

  /// "Balance 450" does not say who owes whom. It is asked with one name, and
  /// holds for all of the list.
  Widget _side() {
    final line = controller.person!;
    final row = line.rows.firstWhere(
      (r) => r.balance > 0 && r.theyOwe == null && !r.stillOpen,
      orElse: () => line.rows.first,
    );
    final (name, sum) = (line.name, money(row.balance));
    // Below nought it is the other way round than the others.
    BigAnswer says(bool theyOwe) => BigAnswer(
      title: theyOwe ? '$name has to pay me $sum' : 'I have to pay $name $sum',
      picture: LetterBlock(name, size: 48),
      onTap: () => controller.answerSide(
        usual: (theyOwe != line.isSupplier) != row.minus,
      ),
    );
    return _Question(
      question: 'Who owes whom?',
      note:
          '$name: the list says ${row.minus ? '-' : ''}$sum. The answer holds '
          'for all of the list.',
      answers: [says(!line.isSupplier), says(line.isSupplier)],
    );
  }

  /// Who sent it: whoever brings most of these things is first.
  Widget _senders() {
    final likely = controller.likelySenders;
    int place(VendorModel v) {
      final at = likely.indexOf(v.id);
      return at < 0 ? likely.length : at;
    }

    final sorted = [...suppliers]
      ..sort((a, b) {
        final by = place(a) - place(b);
        return by != 0
            ? by
            : a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    return _Question(
      question: 'Who sent it?',
      note: _names(),
      answers: [
        for (final vendor in sorted.take(5))
          BigAnswer(
            title: vendor.name,
            picture: LetterBlock(vendor.name, size: 48),
            onTap: () => controller.answerSender((
              id: vendor.id,
              name: vendor.name,
              isNew: false,
            )),
          ),
        if (onSomebodyElse case final open?)
          BigAnswer(
            title: suppliers.isEmpty ? 'Write their name' : 'Somebody else',
            picture: const ToyBlock(
              icon: Icons.person_add_alt_1_rounded,
              color: AppTheme.primaryColor,
              size: 48,
            ),
            onTap: open,
          ),
      ],
    );
  }

  /// Told with the money of one thing: whoever pays the bill knows which of the
  /// two sums it was.
  Widget _gst() {
    final line = controller.rates!.example;
    final price = line?.row.cost ?? 0;
    final whole = GoodsSums.paise(price * (1 + (line?.rate ?? 0) / 100));
    final told = line != null && price > 0 && line.rate > 0;
    return _Question(
      question: 'Is GST in these prices?',
      note: told
          ? '${line.product.name}: the list says ${money(price)}.'
          : 'Look at the last bill of ${controller.sender!.name}.',
      answers: [
        BigAnswer(
          title: 'Yes, it is in them',
          sub: told ? 'I pay ${money(price)} for it' : null,
          onTap: () => controller.answerGst(inside: true),
        ),
        BigAnswer(
          title: 'No, it comes on top',
          sub: told ? 'I pay ${money(whole)} for it' : null,
          onTap: () => controller.answerGst(inside: false),
        ),
      ],
    );
  }

  Widget _sellGst() {
    final line = controller.gstDiffers!;
    final price = money(line.goods.sell!);
    final (:asWritten, :asMeant) = line.billPrices;
    final onTop = !(controller.shop!.gstInPrices!);
    return _Question(
      question: 'What does the customer pay?',
      note: onTop
          ? '${line.goods.name}: in the list it is $price with the GST in it. In '
                'your shop the GST comes on top of a price.'
          : '${line.goods.name}: in the list it is $price without GST. In your '
                'shop the GST is in the price.',
      answers: [
        BigAnswer(
          title: money(asMeant),
          sub: onTop
              ? 'As the list says. The GST is in it.'
              : 'The price of the list, and the GST with it',
          onTap: () => controller.answerSellGst(keeps: true),
        ),
        BigAnswer(
          title: money(asWritten),
          sub: onTop
              ? '$price, and the GST on top'
              : 'Just the number in the list',
          onTap: () => controller.answerSellGst(keeps: false),
        ),
      ],
    );
  }

  Widget _ownGst() {
    final product = controller.rates!.exampleOfCosts!.product;
    void answer(bool inside) {
      onOwnGst?.call(inside);
      controller.answerOwnGst(inside: inside);
    }

    return _Question(
      question: 'And in your own buying prices?',
      note:
          'You wrote that ${product.name} costs you '
          '${money(product.costPrice)}. Is GST in that?',
      answers: [
        BigAnswer(
          title: 'Yes, it is in it',
          sub: 'I write what I pay in the end',
          onTap: () => answer(true),
        ),
        BigAnswer(
          title: 'No, without GST',
          sub: 'I write the price before GST',
          onTap: () => answer(false),
        ),
      ],
    );
  }

  /// The first names of the list, for who cannot remember what the file was.
  String _names() {
    final list = controller.list!;
    final names = [
      for (final g in list.goods.take(3)) g.name,
      for (final p in list.people.take(3)) p.name,
    ].take(3).join(', ');
    return names.isEmpty ? controller.title : '$names …';
  }

  Widget _bare() {
    final line = controller.typedExample!;
    final [a, b, ...] = line.loose;
    String n(double v) => v == v.roundToDouble() ? '${v.toInt()}' : '$v';
    BigAnswer says(String title, String sub, BareNumbers bare) => BigAnswer(
      title: title,
      sub: sub,
      onTap: () => controller.answerBare(bare),
    );
    return _Question(
      question: 'What do the two numbers mean?',
      note: '“${line.text}”',
      answers: controller.isFromSupplier
          ? [
              says(
                'I pay ${money(a)}, the MRP is ${money(b)}',
                'First what it costs me, then the MRP',
                BareNumbers.priceThenMrp,
              ),
              says(
                'The MRP is ${money(a)}, I pay ${money(b)}',
                'First the MRP, then what it costs me',
                BareNumbers.mrpThenPrice,
              ),
              says(
                'Only ${money(a)} matters',
                'I do not want the other number',
                BareNumbers.priceOnly,
              ),
            ]
          : [
              says(
                '${money(a)}, and ${n(b)} of them',
                'First the price, then how many',
                BareNumbers.priceThenCount,
              ),
              says(
                '${n(a)} of them, ${money(b)} each',
                'First how many, then the price',
                BareNumbers.countThenPrice,
              ),
              says(
                'Only ${money(a)} matters',
                'I do not want the other number',
                BareNumbers.priceOnly,
              ),
            ],
    );
  }

  Widget _stock(BuildContext context) {
    final line = controller.plan!.example!;
    final now = line.stockNow;
    final says = line.stockSum!;
    final unit = line.unit;
    final before = controller.before;
    return _Question(
      question: 'What does $says mean?',
      note: before == null || before.isBack
          ? '${line.known!.name}: you have $now $unit, the list says $says.'
          : 'This same list went into your shop before. '
                '${line.known!.name}: you have $now $unit, the list says '
                '$says.',
      product: line,
      answers: [
        BigAnswer(
          title: 'They came in now',
          sub: '$now and $says make ${now + says}',
          result: '${now + says}',
          onTap: () => controller.answerStock(StockWay.cameIn),
        ),
        BigAnswer(
          title: 'This is all I have',
          sub: 'The number in the app becomes $says',
          result: '$says',
          onTap: () => controller.answerStock(StockWay.allIHave),
        ),
      ],
    );
  }
}

class _Toy extends StatelessWidget {
  const _Toy(this.id);

  final String id;

  @override
  Widget build(BuildContext context) =>
      ProductAvatar(look: ProductLook(null, id, '', 0), size: 52);
}

class _Question extends StatelessWidget {
  const _Question({
    required this.question,
    this.note,
    this.example,
    this.product,
    required this.answers,
  });

  final String question;
  final String? note;
  final ListGoods? example;
  final ListLine? product;
  final List<Widget> answers;

  @override
  Widget build(BuildContext context) {
    final look = product != null
        ? ProductLook.of(product!.asProduct)
        : example == null
        ? null
        : ProductLook.named(example!.name, category: example!.category);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (look != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Row(
              children: [
                ProductAvatar(look: look, size: 60),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    product?.known?.name ?? example?.name ?? '',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.display(
                      19,
                      weight: FontWeight.w700,
                      height: 1.2,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                ),
              ],
            ),
          ),
        BigQuestion(question, note: note),
        const SizedBox(height: 18),
        ...answers,
      ],
    );
  }
}

/// The values of one row as price tags: which one is it?
class ColumnTags extends StatelessWidget {
  const ColumnTags({
    super.key,
    required this.list,
    required this.row,
    required this.field,
    required this.onPick,
  });

  final ReadList list;
  final SheetRow? row;
  final ListField field;

  /// The column that was picked, or null for "none of them".
  final ValueChanged<int?> onPick;

  static const _words = {
    ListField.name,
    ListField.category,
    ListField.company,
    ListField.size,
    ListField.supplier,
    ListField.note,
  };

  @override
  Widget build(BuildContext context) {
    final letters = RegExp(r'\p{L}', unicode: true);
    final figures = RegExp(r'\p{N}', unicode: true);
    final asksWords = _words.contains(field);
    final nameAt = list.column(ListField.name)?.index;
    final tags = [
      for (final column in list.columns)
        if (row?[column.index] case final cell?)
          // Letters are no price, and a bare number is no name.
          if ((asksWords ? letters : figures).hasMatch(cell.text) &&
              (field == ListField.name || column.index != nameAt))
            ValueTag(
              value: cell.text,
              heading: column.heading,
              chosen: column.field == field,
              onTap: () => onPick(column.index),
            ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(spacing: 10, runSpacing: 10, children: tags),
        if (field != ListField.name)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                style: AppTheme.flushText,
                onPressed: () => onPick(null),
                child: Text(tags.isEmpty ? 'It is not there' : 'None of them'),
              ),
            ),
          ),
      ],
    );
  }
}

/// Asks which value of the example is [field]. Null when nothing was picked.
Future<({int? column})?> askColumn(
  BuildContext context, {
  required ReadList list,
  required String name,
  required SheetRow? row,
  required ListField field,
}) => showSheet<({int? column})>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (context) => SingleChildScrollView(
    padding: EdgeInsets.fromLTRB(
      20,
      SheetInMiddle.isHere(context) ? 24 : 4,
      20,
      24,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        BigQuestion(columnQuestions[field]!, note: name),
        const SizedBox(height: 18),
        ColumnTags(
          list: list,
          row: row,
          field: field,
          onPick: (column) => Navigator.pop(context, (column: column)),
        ),
      ],
    ),
  ),
);
