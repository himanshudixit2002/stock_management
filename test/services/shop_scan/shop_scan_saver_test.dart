import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/category_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/shop_scan_item.dart';
import 'package:stock_management/providers/category_provider.dart';
import 'package:stock_management/providers/product_provider.dart';
import 'package:stock_management/providers/settings_provider.dart';
import 'package:stock_management/providers/stock_provider.dart';
import 'package:stock_management/services/shop_scan/shop_scan_saver.dart';

import '../../helpers/firebase_test_setup.dart';

class _Products extends ProductProvider {
  final added = <ProductModel>[];

  /// What to answer for each product in turn; true once these run out.
  final answers = <Future<bool>>[];

  @override
  String? get errorMessage => 'Products limit reached.';

  @override
  Future<bool> addProduct(ProductModel product) {
    added.add(product);
    return answers.isEmpty ? Future.value(true) : answers.removeAt(0);
  }
}

class _Categories extends CategoryProvider {
  final made = <String>[];

  @override
  List<CategoryModel> get categories => [
    CategoryModel(id: 'snacks', name: 'Snacks', createdAt: DateTime(2026)),
  ];

  @override
  Future<CategoryModel?> addCategory(
    String name, {
    String description = '',
    String userId = '',
    String userName = '',
  }) async {
    made.add(name);
    return CategoryModel(
      id: 'new-${name.toLowerCase()}',
      name: name,
      createdAt: DateTime(2026),
    );
  }
}

class _Settings extends SettingsProvider {
  List<String> brands = const [];
  @override
  List<String> get locations => ['Shop Floor', 'Godown'];
  @override
  Future<bool> addCompaniesFromImport(List<String> names) async {
    brands = names;
    return true;
  }

  @override
  Future<bool> addSizesFromImport(List<String> names) async => true;
}

class _Stock extends StockProvider {
  final moves = <(String, int, String)>[];

  @override
  Future<bool> addStock({
    required String productId,
    required String productName,
    required int quantity,
    required String location,
    required String userId,
    required String userName,
    String reason = '',
    String vendorId = '',
    String vendorName = '',
    String? expectedBaseUnit,
  }) async {
    moves.add((productId, quantity, location));
    return true;
  }
}

ShopScanItem item(
  String name, {
  double price = 10,
  int stock = 24,
  String category = 'snacks',
  String existing = '',
  ScanGst? gst,
}) => ShopScanItem(
  id: name,
  name: name,
  brand: 'Parle',
  size: '100 g',
  category: category,
  price: ScanValue(price, ScanSource.owner),
  stock: ScanValue(stock, ScanSource.owner),
  existingId: existing,
  gst: gst,
);

void main() {
  late _Products products;
  late _Categories categories;
  late _Settings settings;
  late _Stock stock;
  late List<String> saved;
  late ShopScanSaver saver;

  setUpAll(setupFirebaseForTests);
  setUp(() {
    products = _Products();
    categories = _Categories();
    settings = _Settings();
    stock = _Stock();
    saved = [];
    saver = ShopScanSaver(
      products: products,
      categories: categories,
      settings: settings,
      stock: stock,
      user: testOwner(),
    );
  });

  Future<ShopScanSaveResult> save(
    List<ShopScanItem> items, {
    bool gst = false,
    String location = 'Godown',
  }) => saver.save(
    items,
    location: location,
    useGst: gst,
    onSaved: (i) => saved.add(i.id),
  );

  test('a product is listed with everything that was confirmed', () async {
    final result = await save([item('Parle-G')]);
    expect(result.isComplete, isTrue);
    final p = products.added.single;
    expect((p.name, p.company, p.size), ('Parle-G 100 g', 'Parle', '100 g'));
    expect((p.sellingPrice, p.quantity, p.costPrice), (10, 24, 0));
    expect(p.locationQuantities, {'Godown': 24});
    // The shop's own "Snacks", found whatever the capitals.
    expect(p.categoryId, 'snacks');
    expect(categories.made, isEmpty);
    expect(p.createdBy, 'u1');
    expect(settings.brands, ['Parle']);
  });

  test('a new kind of product gets one new category', () async {
    await save([
      item('Lux', category: 'Soap'),
      item('Dove', category: 'soap'),
      item('Chair', category: ''),
    ]);
    expect(categories.made, ['Soap', 'General']);
    expect(products.added[1].categoryId, 'new-soap');
  });

  test('nothing in stock is stock of zero, nowhere', () async {
    await save([item('Parle-G', stock: 0)]);
    expect(products.added.single.locationQuantities, isEmpty);
  });

  test('GST only when it was switched on', () async {
    const gst = ScanGst(hsn: '1905', label: 'Biscuits', rate: 5);
    await save([item('Parle-G', gst: gst)]);
    expect(products.added.single.taxRate, isNull);
    expect(products.added.single.hsnCode, isEmpty);
    await save([item('Parle-G', gst: gst)], gst: true);
    expect(products.added.last.taxRate, 5);
    expect(products.added.last.hsnCode, '1905');
  });

  test('a product already listed gets stock, not a twin', () async {
    await save([
      item('Parle-G', existing: 'p1'),
      item('Maggi', existing: 'p2', stock: 0),
    ]);
    expect(products.added, isEmpty);
    expect(stock.moves, [('p1', 24, 'Godown')]);
    expect(saved, ['Parle-G', 'Maggi']);
  });

  test('it stops at the first refusal and says why', () async {
    products.answers.addAll([Future.value(true), Future.value(false)]);
    final result = await save([item('A'), item('B'), item('C')]);
    expect(result.error, 'Products limit reached.');
    expect(saved, ['A']);
    expect(products.added, hasLength(2));
  });

  test('offline, the one in hand is not asked for again', () {
    fakeAsync((async) {
      products.answers.addAll([
        Future.value(true),
        Completer<bool>().future, // waits for a connection
      ]);
      ShopScanSaveResult? result;
      save([item('A'), item('B'), item('C')]).then((r) => result = r);
      async.elapse(const Duration(seconds: 30));
      expect(result!.offline, isTrue);
      // B is queued on the device and will go through; only C is left to do.
      expect(saved, ['A', 'B']);
      expect(products.added, hasLength(2));
    });
  });
}
