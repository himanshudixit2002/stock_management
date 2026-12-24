import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/providers/billing_settings_provider.dart';

void main() {
  late FakeFirebaseFirestore db;
  late BillingSettingsProvider billing;
  late DocumentReference<Map<String, dynamic>> shop;

  Future<Map<String, dynamic>> saved() async {
    final data = (await shop.get()).data()!;
    return (data['settings'] as Map)['billing'] as Map<String, dynamic>;
  }

  Future<int> counter() async =>
      (await shop.collection('billingSequences').doc('default').get())
              .data()!['nextInvoiceNumber']
          as int;

  setUp(() async {
    db = FakeFirebaseFirestore();
    shop = db.collection('companies').doc('c1');
    await shop.set({
      'settings': {
        'billing': {'businessName': 'Verma', 'nextInvoiceNumber': 685},
        'locations': ['Shop'],
      },
    });
    await shop.collection('billingSequences').doc('default').set({
      'nextInvoiceNumber': 685,
      'nextPurchaseNumber': 3,
    });
    billing = BillingSettingsProvider(firestore: db);
    await billing.initialize('c1');
  });

  tearDown(() => billing.dispose());

  test('changing the address never gives a bill number out twice', () async {
    final opened = billing.settings;
    expect(opened.nextInvoiceNumber, 685);
    // A helper makes five bills while the owner has the page open.
    await shop.collection('billingSequences').doc('default').update({
      'nextInvoiceNumber': 690,
    });
    await Future<void>.delayed(Duration.zero);

    expect(
      await billing.change((now) => now.copyWith(businessAddress: 'Pune')),
      isTrue,
    );
    expect(await counter(), 690);
    final now = await saved();
    expect(now['businessAddress'], 'Pune');
    expect(now['businessName'], 'Verma');
    // Not even written, let alone turned back.
    expect(now['nextInvoiceNumber'], 685);
    expect(now.containsKey('upiId'), isFalse);
  });

  test(
    'the next number is written when it is the thing that changed',
    () async {
      await billing.change((now) => now.copyWith(nextInvoiceNumber: 1000));
      expect(await counter(), 1000);
      expect((await saved())['nextInvoiceNumber'], 1000);
    },
  );

  Future<Map<String, dynamic>> counters() async =>
      (await shop.collection('billingSequences').doc('default').get()).data()!;

  test('delivery slips and the others are numbered from what is set', () async {
    await billing.change((now) => now.copyWith(nextChallanNumber: 51));
    final now = await counters();
    expect(now['nextChallanNumber'], 51);
    // The bill numbers have nothing to do with it.
    expect(now['nextInvoiceNumber'], 685);
    expect(now['nextPurchaseNumber'], 3);

    // A slip is made: Settings and the talk follow the real counter.
    await shop.collection('billingSequences').doc('default').update({
      'nextChallanNumber': 52,
    });
    await Future<void>.delayed(Duration.zero);
    expect(billing.settings.nextChallanNumber, 52);
  });

  test('a number nobody counts from is not shown', () async {
    // Typed when it was only saved with the settings. Slips are numbered from
    // the counters, and there is none for them: the next one is number 1.
    await shop.update({'settings.billing.nextChallanNumber': 50});
    final again = BillingSettingsProvider(firestore: db);
    addTearDown(again.dispose);
    await again.initialize('c1');
    expect(again.settings.nextChallanNumber, 1);
    expect(again.settings.nextInvoiceNumber, 685);
    final data = (await shop.get()).data()!['settings'] as Map;
    again.refresh(Map<String, dynamic>.from(data['billing'] as Map));
    expect(again.settings.nextChallanNumber, 1);

    // Typed once more, it is the number that is used.
    await again.change((now) => now.copyWith(nextChallanNumber: 50));
    expect((await counters())['nextChallanNumber'], 50);
  });

  test('the first number that is set does not start the bills again', () async {
    // Nothing has been numbered here yet. The next bill is 685, and is found in
    // the shop's settings for as long as there are no counters.
    final other = db.collection('companies').doc('c2');
    await other.set({
      'settings': {
        'billing': {'nextInvoiceNumber': 685},
      },
    });
    final fresh = BillingSettingsProvider(firestore: db);
    addTearDown(fresh.dispose);
    await fresh.initialize('c2');
    await fresh.change((now) => now.copyWith(nextProformaNumber: 9));
    final made =
        (await other.collection('billingSequences').doc('default').get())
            .data()!;
    expect(made['nextProformaNumber'], 9);
    expect(made['nextInvoiceNumber'], 685);
    expect(made['nextPurchaseNumber'], 1);
  });

  test('leaves the shop\'s other settings alone', () async {
    await billing.change((now) => now.copyWith(costIncludesTax: true));
    final data = (await shop.get()).data()!['settings'] as Map;
    expect(data['locations'], ['Shop']);
    expect((data['billing'] as Map)['costIncludesTax'], isTrue);
    expect(billing.settings.costIncludesTax, isTrue);
  });

  test('nothing changed is nothing written', () async {
    final before = await saved();
    expect(await billing.change((now) => now.copyWith()), isTrue);
    expect(await saved(), before);
  });

  test('nobody has said whether GST is in the buying prices', () {
    expect(billing.settings.costIncludesTax, isNull);
  });
}
