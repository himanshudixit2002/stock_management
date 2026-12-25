import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/shop_type_presets.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/purchase_order_model.dart';
import 'package:stock_management/utils/supplier_message.dart';

void main() {
  final day = DateTime(2026, 12, 25);

  String text(
    List<ListLine> lines, {
    ListLanguage language = ListLanguage.english,
    String supplier = 'Gupta ji',
    String shop = 'Sharma Store',
    String note = '',
  }) => supplierListText(
    supplier: supplier,
    shop: shop,
    lines: lines,
    language: language,
    day: day,
    note: note,
  );

  const goods = [
    ListLine(name: 'Oil 1 L', quantity: 24, packUnit: 'box', unitsPerPack: 12),
    ListLine(name: 'नमक 1 kg', quantity: 20, unit: 'packet'),
    ListLine(name: 'Sugar', quantity: 10, unit: 'kg'),
  ];

  group('the list a supplier gets', () {
    test('in English', () {
      expect(
        text(goods),
        'Namaste Gupta ji, this is Sharma Store. Our list, 25 Dec:\n'
        '1. Oil 1 L - 2 box (24 pcs)\n'
        '2. नमक 1 kg - 20 packet\n'
        '3. Sugar - 10 kg\n'
        '\n'
        'If something is not there, write back its number.',
      );
    });

    test('in Hinglish', () {
      expect(
        text(goods, language: ListLanguage.hinglish),
        'Namaste Gupta ji, Sharma Store se. Hamari list, 25 Dec:\n'
        '1. Oil 1 L - 2 box (24 pcs)\n'
        '2. नमक 1 kg - 20 packet\n'
        '3. Sugar - 10 kg\n'
        '\n'
        'Jo nahi hai, uska number likh dena.',
      );
    });

    test('in Hindi letters', () {
      expect(
        text(goods, language: ListLanguage.hindi),
        'नमस्ते Gupta ji, Sharma Store से। हमारी लिस्ट, 25 दिसंबर:\n'
        '1. Oil 1 L - 2 बॉक्स (24 पीस)\n'
        '2. नमक 1 kg - 20 पैकेट\n'
        '3. Sugar - 10 किलो\n'
        '\n'
        'जो नहीं है, उसका नंबर लिख देना।',
      );
    });

    test('has every line, and numbers that stay', () {
      for (final count in [1, 15, 40]) {
        final lines = [
          for (var i = 1; i <= count; i++)
            ListLine(name: 'Thing $i', quantity: i),
        ];
        final rows = text(lines).split('\n').where((r) => r.contains('Thing'));
        expect(rows, hasLength(count));
        expect(rows.last, '$count. Thing $count - $count pcs');
      }
    });

    test('says nothing about money or our own stock', () {
      for (final language in ListLanguage.values) {
        final words = text(goods, language: language);
        expect(words, isNot(contains('₹')));
        expect(words, isNot(contains('left')));
        expect(words, isNot(contains('smartshelf')));
      }
    });

    test('reads well without a name of the shop or the supplier', () {
      expect(
        text(goods, shop: '', supplier: ' ').split('\n').first,
        'Namaste. Our list, 25 Dec:',
      );
    });

    test('ends with what a person wrote', () {
      expect(text(goods, note: 'Kal subah.'), contains('\n\nKal subah.\n\n'));
    });
  });

  group('how much', () {
    String much(int n, {int each = 12, String pack = 'box'}) => ListLine(
      name: '',
      quantity: n,
      packUnit: pack,
      unitsPerPack: each,
    ).howMuch();

    test('counts in what the supplier sells, and says the pieces', () {
      expect(much(12), '1 box (12 pcs)');
      expect(much(30), '2 box + 6 pcs (30 pcs)');
      expect(much(11), '11 pcs');
      expect(much(12, each: 1), '12 pcs');
      expect(much(12, pack: ''), '12 pcs');
    });

    test('knows every unit of the shop kinds in Hindi', () {
      for (final unit in {for (final p in kShopTypePresets) ...p.units}) {
        final words = ListLine(
          name: '',
          quantity: 3,
          unit: unit,
        ).howMuch(ListLanguage.hindi);
        expect(words, isNot(contains(unit)), reason: unit);
      }
    });

    test('takes a line of an order as it was asked', () {
      final oil = ProductModel(
        id: 'oil',
        name: 'Oil 1 L',
        categoryId: '',
        quantity: 0,
        unitsPerPack: 12,
        createdAt: day,
        updatedAt: day,
      );
      // Eight came since. The number they wrote back is about the first list.
      final line = POItem(productId: 'oil', quantity: 8, askedQuantity: 24);
      expect(ListLine.of(line, oil).name, 'Oil 1 L');
      expect(ListLine.of(line, oil).howMuch(), '2 box (24 pcs)');
      expect(ListLine.of(line, null).howMuch(), '24 pcs');
    });
  });

  test('a stored language that nobody knows is none', () {
    expect(ListLanguage.of('hindi'), ListLanguage.hindi);
    expect(ListLanguage.of(''), isNull);
    expect(ListLanguage.of('tamil'), isNull);
  });
}
