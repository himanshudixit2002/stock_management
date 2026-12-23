import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/shop_scan_item.dart';
import 'package:stock_management/services/shop_scan/scan_merge.dart';

var _next = 0;

ShopScanItem seen(
  String name, {
  String brand = '',
  String size = '',
  double? mrp,
  double? said,
  bool sure = true,
  int? stock,
  String barcode = '',
  bool clear = true,
  String photo = 'p1',
  int visible = 1,
  ScanStatus status = ScanStatus.waiting,
}) => ShopScanItem(
  id: 'i${_next++}',
  name: name,
  brand: brand,
  size: size,
  mrp: mrp,
  price: said != null
      ? ScanValue(said, ScanSource.said, sure: sure)
      : mrp != null
      ? ScanValue(mrp, ScanSource.pack)
      : null,
  stock: stock == null ? null : ScanValue(stock, ScanSource.said),
  barcode: barcode,
  nameSure: clear,
  photoId: photo,
  box: photo.isEmpty ? null : const Rect.fromLTRB(0, 0, 0.5, 0.5),
  visible: visible,
  status: status,
);

ShopScanItem heard(String name, {double? price, int? stock}) =>
    seen(name, said: price, stock: stock, photo: '');

ProductModel product(
  String id,
  String name, {
  String company = '',
  String size = '',
  String barcode = '',
}) => ProductModel(
  id: id,
  name: name,
  categoryId: 'c',
  company: company,
  size: size,
  barcode: barcode,
  quantity: 0,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

void main() {
  group('sizes', () {
    test('the same amount written differently', () {
      for (final (a, b) in [
        ('100 g', '100gm'),
        ('1 kg', '1000 g'),
        ('0.5 L', '500ml'),
        ('10 pcs', '10 N'),
        ('Net wt. 70 g', '70g'),
      ]) {
        expect(PackSize.find(a)!.matches(PackSize.find(b)!), isTrue);
      }
    });

    test('different amounts', () {
      expect(PackSize.find('500 g')!.matches(PackSize.find('1 kg')!), isFalse);
      expect(
        PackSize.find('100 g')!.matches(PackSize.find('100 ml')!),
        isFalse,
      );
      expect(PackSize.find('Large'), isNull);
      expect(PackSize.find('2-Minute Noodles'), isNull);
    });
  });

  group('one product seen twice', () {
    void same(ShopScanItem a, ShopScanItem b) =>
        expect(mergeSightings([a], [b]), hasLength(1), reason: b.name);

    test('spelling, brand and filler words do not matter', () {
      same(
        seen('Parle-G', brand: 'Parle', size: '100 g', mrp: 10),
        seen('Parle G Biscuits', size: '100gm', mrp: 10, photo: 'p2'),
      );
      same(
        seen('Lux Soap', brand: 'Lux', size: '100 g'),
        seen('Lux', brand: 'Lux', photo: 'p2'),
      );
      same(
        seen('Surf Excel Easy Wash', size: '1 kg'),
        seen('Surf Exel Easy Wash', size: '1kg', photo: 'p2'),
      );
    });

    test('a barcode settles it', () {
      same(
        seen('Biscuits', barcode: '8901719134845'),
        seen('Parle-G', barcode: '8901719134845', photo: 'p2'),
      );
    });

    test('it keeps the most packs in view and the clearer name', () {
      final one = mergeSightings(
        [seen('Lux Soap', clear: false, visible: 2)],
        [seen('Lux Soap', photo: 'p2', visible: 5, size: '100 g', mrp: 38)],
      ).single;
      expect((one.visible, one.nameSure, one.photoId), (5, true, 'p2'));
      expect((one.size, one.mrp, one.price!.value), ('100 g', 38, 38));
    });
  });

  group('two products that look alike', () {
    void apart(ShopScanItem a, ShopScanItem b) =>
        expect(mergeSightings([a], [b]), hasLength(2), reason: b.name);

    test('another size', () {
      apart(
        seen('Surf Excel', size: '500 g'),
        seen('Surf Excel', size: '1 kg'),
      );
    });
    test('another MRP, when the sizes could not be read', () {
      apart(seen('Parle-G', mrp: 5), seen('Parle-G', mrp: 10));
    });
    test('another flavour', () {
      apart(seen('Lays Magic Masala'), seen('Lays Classic Salted'));
      apart(seen('Lux Velvet Touch Soap'), seen('Lux Jasmine Soap'));
      apart(seen('Maggi Masala Noodles'), seen('Maggi Atta Noodles'));
      apart(seen('Britannia Cake'), seen('Britannia Coke'));
    });
    test('another barcode', () {
      apart(
        seen('Parle-G', barcode: '8901719134845'),
        seen('Parle-G', barcode: '8901063010031'),
      );
    });
    test('another brand of the same thing', () {
      apart(
        seen('Salt', brand: 'Tata', size: '1 kg'),
        seen('Salt', brand: 'Aashirvaad', size: '1 kg'),
      );
    });
  });

  group('what was said joins what was seen', () {
    test('by the part of the name people use', () {
      final one = mergeSightings(
        [seen('Maggi Masala Noodles', size: '70 g', mrp: 14)],
        [heard('Maggi', price: 13, stock: 20)],
      ).single;
      // What the shop sells it at, not what the pack allows.
      expect((one.price!.value, one.stock!.value, one.mrp), (13, 20, 14));
      expect(one.photoId, 'p1');
    });

    test('also when the words came first', () {
      final one = mergeSightings(
        [heard('Maggi', stock: 20)],
        [seen('Maggi Masala Noodles', size: '70 g', mrp: 14)],
      ).single;
      expect((one.photoId, one.stock!.value), ('p1', 20));
      expect(one.name, 'Maggi');
    });

    test('two that fit stay a question', () {
      final all = mergeSightings(
        [seen('Surf Excel', size: '500 g'), seen('Surf Excel', size: '1 kg')],
        [heard('Surf Excel', price: 70)],
      );
      expect(all.where((i) => i.price?.value == 70), hasLength(1));
      expect(all.length, lessThanOrEqualTo(3));
    });
  });

  group('answers that disagree', () {
    test('are both offered', () {
      final one = mergeSightings(
        [seen('Lux Soap', size: '100 g', said: 35)],
        [seen('Lux Soap', size: '100 g', said: 38, photo: 'p2')],
      ).single;
      expect(one.priceChoices, [35, 38]);
      expect(one.asks, contains(ScanAsk.price));
    });

    test('a checked number beats an unchecked one', () {
      final one = mergeSightings(
        [seen('Lux Soap', said: 35, sure: false)],
        [seen('Lux Soap', said: 38, photo: 'p2')],
      ).single;
      expect(one.price!.value, 38);
      expect(one.priceChoices, isEmpty);
    });

    test('never reopen what the owner settled', () {
      final done = seen('Lux Soap', said: 35, status: ScanStatus.confirmed);
      final one = mergeSightings(
        [done],
        [seen('Lux Soap', said: 38, photo: 'p2')],
      ).single;
      expect(identical(one, done), isTrue);

      final typed = seen(
        'Lux Soap',
      ).copyWith(price: const ScanValue(35, ScanSource.owner));
      expect(
        mergeSightings(
          [typed],
          [seen('Lux Soap', said: 38)],
        ).single.price!.value,
        35,
      );
    });
  });

  group('products already in the catalogue', () {
    final matcher = CatalogueMatcher([
      product('1', 'Parle-G 100g', company: 'Parle'),
      product('2', 'Surf Excel', size: '1 kg'),
      product('3', 'Tata Salt', barcode: '8904043901015'),
      product('4', 'Lays Magic Masala'),
    ]);
    String? find(ShopScanItem item) => matcher.find(item)?.id;

    test('are recognised', () {
      expect(find(seen('Parle-G', brand: 'Parle', size: '100 g')), '1');
      expect(find(seen('Surf Excel', size: '1000 g')), '2');
      expect(find(seen('Namak', barcode: '8904043901015')), '3');
    });

    test('and others are not', () {
      expect(find(seen('Parle-G', brand: 'Parle', size: '250 g')), isNull);
      expect(find(seen('Lays Classic Salted')), isNull);
      expect(find(seen('Colgate')), isNull);
    });
  });

  test('a price above the MRP is pointed out', () {
    expect(seen('Lux Soap', mrp: 38, said: 40).warnings, [
      ScanWarning.aboveMrp,
    ]);
    expect(
      seen(
        'Lux Soap',
        said: 40,
      ).copyWith(cost: const ScanValue(45, ScanSource.said)).warnings,
      [ScanWarning.belowCost],
    );
  });

  test('a draft survives being saved, without its photo', () {
    final item = seen('Lux Soap', size: '100 g', mrp: 38, said: 35, stock: 12)
        .copyWith(
          status: ScanStatus.confirmed,
          gst: const ScanGst(hsn: '3401', label: 'Soap', rate: 5),
        );
    final back = ShopScanItem.fromJson(item.toJson())!;
    expect(back.toJson(), item.toJson());
    expect(back.photoId, isEmpty);
    expect(ShopScanItem.fromJson({'id': 'x'}), isNull);
    expect(ShopScanItem.fromJson('nonsense'), isNull);
  });
}
