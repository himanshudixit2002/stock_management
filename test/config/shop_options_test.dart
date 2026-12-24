import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/business_needs.dart';
import 'package:stock_management/config/feature_map.dart';
import 'package:stock_management/config/need_guides.dart';
import 'package:stock_management/config/shop_options.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/providers/home_customization_provider.dart';
import 'package:stock_management/services/notification_engine.dart';

import '../helpers/firebase_test_setup.dart';
import '../helpers/pretend_shop.dart';

void main() {
  setUpAll(setupFirebaseForTests);

  group('nothing is forgotten', () {
    test('every bill setting can be set, or says why not', () {
      final keys = {
        ...const BillingSettings(costIncludesTax: true).toMap().keys,
      };
      final covered = [for (final o in ShopOptions.all) ...o.covers];
      expect(covered.toSet(), hasLength(covered.length), reason: 'twice');
      expect({...covered, ...ShopOptions.notChoices.keys}, keys);
    });

    test('every need, alert and Home section is in the list', () {
      final ids = {for (final o in ShopOptions.all) o.id};
      expect(ids, hasLength(ShopOptions.all.length));
      expect(ids, containsAll([for (final n in BusinessNeeds.all) n.id]));
      expect(ids, containsAll([for (final t in AlertType.all) 'alert.$t']));
      expect(
        ids,
        containsAll([
          for (final s in HomeCustomizationProvider.sectionInfo.keys)
            'home.${s.name}',
        ]),
      );
    });

    test('every need is explained and opens a screen of its own', () {
      expect(NeedGuide.all.keys.toSet(), {
        for (final n in BusinessNeeds.all) n.id,
      });
      for (final need in BusinessNeeds.all) {
        final guide = NeedGuide.of(need.id);
        expect(need.features, contains(guide.opens), reason: need.id);
        expect(guide.steps, hasLength(inInclusiveRange(2, 3)));
        for (final step in guide.steps) {
          expect(step.length, lessThanOrEqualTo(34), reason: step);
        }
      }
    });

    test('where a screen is names a real place', () {
      for (final feature in FeatureMap.all) {
        if (feature.id == 'aiAssistant') continue;
        final where = WhereItIs.of(feature.id);
        expect(where.path.last, feature.label);
        expect(where.path.length, inInclusiveRange(2, 3));
      }
      expect(WhereItIs.of('fastPos', onHome: {'fastPos'}).path, [
        'Home',
        'Fast POS',
      ]);
      expect(WhereItIs.of('expenses').path, ['Reports', 'Expenses']);
    });
  });

  test('every option saves what it is given and can be put back', () async {
    final shop = await PretendShop.open(
      needs: {for (final n in BusinessNeeds.all) n.id},
    );
    // One that a careful person would type, for each written answer.
    const typed = {
      'shop.phone': '98200 12345',
      'shop.email': 'verma@shop.in',
      'gst.number': '27AAPFU0939F1ZV',
      'pay.upi': 'verma@okaxis',
      'bank.account': '123456789012',
      'bank.ifsc': 'SBIN0001234',
    };
    for (final option in ShopOptions.all) {
      if (option is PageOption) continue;
      final s = shop.now;
      final before = option.value(s);
      final value = switch (option) {
        SwitchOption() => !(before! as bool),
        ChoiceOption() => option.choices.keys.firstWhere((k) => k != before),
        TextOption() =>
          option
              .read(
                typed[option.id] ??
                    (option.id.endsWith('.next') ? '77' : 'Verma'),
                s,
              )
              .value!,
        ListOption() => ['Extra one'],
        PageOption() => throw StateError('no value'),
      };
      expect(await option.save(s, value), isTrue, reason: option.id);
      final after = option.value(shop.now);
      if (option is ListOption) {
        expect(after, contains('Extra one'), reason: option.id);
        expect(await option.remove(shop.now, 'Extra one'), isTrue);
        expect(option.items(shop.now), isNot(contains('Extra one')));
      } else {
        expect('$after', '$value', reason: option.id);
        expect(option.shown(shop.now), isNotEmpty, reason: option.id);
        // Needs take others along, so they are put back too.
        if (option is SwitchOption) {
          await option.save(shop.now, before!);
          expect(option.value(shop.now), before, reason: option.id);
        }
      }
    }
    final bill = (await shop.saved())['billing'] as Map;
    expect(bill['nextInvoiceNumber'], 77);
    expect(bill['upiId'], 'verma@okaxis');
  });

  test('a bill number never goes back', () async {
    final shop = await PretendShop.open(
      settings: {
        'billing': {'nextInvoiceNumber': 241},
      },
    );
    final next = ShopOptions.byId('numbers.bill.next')!;
    expect(next.read('12', shop.now).problem, contains('241 already'));
    expect(next.read('300', shop.now).value, '300');
    // Somebody made bills while it was being typed.
    await shop.billing.change((b) => b.copyWith(nextInvoiceNumber: 310));
    await next.save(shop.now, '300');
    expect(shop.billing.settings.nextInvoiceNumber, 310);
  });

  test('answers are read the way people write them', () async {
    final shop = await PretendShop.open(needs: {'billing', 'gst', 'credit'});
    Object? read(String id, String text) =>
        ShopOptions.byId(id)!.read(text, shop.now).value;

    expect(read('gst.rate', '18%'), 18.0);
    expect(read('gst.rate', '3'), 3.0);
    expect(
      ShopOptions.byId('gst.rate')!.read('180', shop.now).problem,
      isNotNull,
    );
    expect(read('sell.creditDays', '15 days'), 15);
    expect(read('sell.creditDays', 'same day'), 0);
    expect(read('sell.creditDays', '20'), 20);
    expect(read('shop.name', 'My shop name is Verma Kirana'), 'Verma Kirana');
    expect(read('shop.name', 'Verma Kirana'), 'Verma Kirana');
    expect(read('pay.upi', 'it is verma@okaxis'), 'verma@okaxis');
    expect(
      ShopOptions.byId('pay.upi')!.read('verma', shop.now).problem,
      isNotNull,
    );
    expect(read('gst.number', '27 aapfu0939f1zv'), '27AAPFU0939F1ZV');
    expect(read('shop.state', 'maharashtra'), '27');
    expect(read('stock.units', 'box, dozen and strip'), [
      'box',
      'dozen',
      'strip',
    ]);
    expect(read('phone.textSize', 'very big'), 'bigger');
  });

  test('a number is read with what it is a number of', () async {
    final shop = await PretendShop.open(
      needs: {'billing', 'gst', 'credit', 'counter'},
    );
    OptionRead read(String id, String text) =>
        ShopOptions.byId(id)!.read(text, shop.now);
    for (final (id, text, value) in <(String, String, Object)>[
      ('sell.creditDays', '1 month', 30),
      ('sell.creditDays', '2 weeks', 14),
      ('sell.creditDays', '3 months', 90),
      ('sell.creditDays', 'ek mahina', 30),
      ('sell.creditDays', 'do hafte', 14),
      ('sell.creditDays', 'pandrah din', 15),
      ('sell.creditDays', '१५ दिन', 15),
      ('sell.creditDays', '15 din', 15),
      ('stock.lowLimit', '1 dozen', 12),
      ('stock.lowLimit', '15 pieces', 15),
      ('gst.rate', '18 percent', 18.0),
      // None at all, which is kept as next to nothing.
      ('sell.helperDiscount', '0', BillingSettings.noHelperDiscount),
      ('gst.rate', 'atharah percent', 18.0),
    ]) {
      expect(read(id, text).value, value, reason: '$id: $text');
    }
    // Asked again rather than taken for something else.
    for (final (id, text) in [
      ('sell.helperDiscount', '20 rupees'),
      ('sell.helperDiscount', '₹20'),
      ('sell.creditDays', '5%'),
      ('numbers.bill.next', '24-25/241'),
      ('numbers.bill.next', 'INV/24-25/0241'),
    ]) {
      expect(read(id, text).problem, isNotNull, reason: '$id: $text');
    }
    expect(read('numbers.bill.next', '2,410').value, '2410');
    final days = ShopOptions.byId('sell.creditDays')!;
    expect(
      [
        for (final n in [1, 2, 7]) days.say(n, shop.now),
      ],
      ['1 day', '2 days', '7 days'],
    );
    // Every digit of an account, the zeros in front too.
    expect(
      read('bank.account', 'my account number is 001234567890').value,
      '001234567890',
    );
  });

  test('something wrong that got in is still to be asked for', () async {
    final shop = await PretendShop.open(
      needs: {'billing', 'gst'},
      settings: {
        'billing': {'taxId': '27AAPFU0939F1ZA', 'upiId': '9820012345'},
      },
    );
    expect(ShopOptions.byId('gst.number')!.isSet(shop.now), isFalse);
    expect(ShopOptions.byId('pay.upi')!.isSet(shop.now), isFalse);
  });
}
