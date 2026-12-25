import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/khata_model.dart';
import 'package:stock_management/models/name_slip.dart';
import 'package:stock_management/models/pos_cart.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/stock_hold_model.dart';
import 'package:stock_management/services/slip_tag_pdf.dart';
import 'package:stock_management/utils/slip_money.dart';
import 'package:stock_management/utils/slip_words.dart';
import 'package:stock_management/utils/whatsapp_share.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// Friday.
  final now = DateTime(2026, 12, 25, 12);
  StockHoldModel line(
    String id,
    int many, {
    String slip = 's1',
    double? price = 920,
    String name = 'Sharma ji',
    DateTime? until,
    DateTime? since,
  }) => StockHoldModel(
    id: '$slip-$id',
    productId: id,
    productName: id[0].toUpperCase() + id.substring(1),
    quantity: many,
    sourceType: StockHoldSourceType.slip,
    sourceId: slip,
    customerId: 'sharma',
    customerName: name,
    price: price,
    expiresAt: until,
    createdAt: since ?? now,
    updatedAt: now,
  );
  NameSlip slip(List<StockHoldModel> lines) => NameSlip.of(lines).single;
  ProductModel product(String id, {double? tax}) => ProductModel(
    id: id,
    name: id,
    categoryId: '',
    quantity: 9,
    taxRate: tax,
    createdAt: now,
    updatedAt: now,
  );

  group('what it comes to is what the bill will say', () {
    final goods = {'saree': product('saree', tax: 5), 'tea': product('tea')};
    final both = slip([line('saree', 2), line('tea', 3, price: 33.35)]);
    double? total(BillingSettings settings) =>
        slipTotal(both, settings: settings, productById: (id) => goods[id]);

    /// The same goods on a bill of the counter.
    double onBill(BillingSettings settings) => PosCart(
      id: 'b',
      createdAt: now,
      lines: [
        for (final l in both.lines)
          PosLine(
            id: l.id,
            productId: l.productId,
            name: l.productName,
            quantity: l.remainingQuantity,
            unitPrice: l.price!,
            taxRate: goods[l.productId]!.taxRate,
          ),
      ],
    ).totals(settings).grandTotal;

    for (final (name, settings, sum) in const [
      ('with GST on top', BillingSettings(defaultTaxRate: 12), 2044.06),
      (
        'with GST inside',
        BillingSettings(defaultTaxRate: 12, taxInclusive: true),
        1940.05,
      ),
      ('without GST', BillingSettings(enableTax: false), 1940.05),
      (
        'rounded to the rupee',
        BillingSettings(defaultTaxRate: 12, enableRoundOff: true),
        2044.0,
      ),
    ]) {
      test(name, () {
        expect(total(settings), closeTo(sum, .001));
        expect(total(settings), onBill(settings));
      });
    }

    test('nobody can say it while a price is missing', () {
      expect(
        slipTotal(
          slip([line('saree', 2), line('tea', 1, price: null)]),
          settings: const BillingSettings(),
          productById: (id) => goods[id],
        ),
        isNull,
      );
    });
  });

  group('money for goods that are gone', () {
    KhataModel khata(Map<String, double> keptFor, {DateTime? at}) => KhataModel(
      partyId: 'sharma',
      partyName: 'Sharma ji',
      kept: 900,
      keptFor: keptFor,
      changedAt: at ?? now.subtract(const Duration(hours: 1)),
    );

    test('only when nothing is tied up for it any more', () {
      final found = looseMoney(
        [
          khata({'s1': 500, 's2': 300}),
        ],
        [line('saree', 1)],
        now: now,
      );
      expect((found.single.slipId, found.single.amount), ('s2', 300));
      // Its last piece was handed out or sold.
      final gone = line(
        'saree',
        1,
      ).copyWith(releasedQuantity: 1, status: StockHoldStatus.released);
      expect(
        looseMoney(
          [
            khata({'s1': 500}),
          ],
          [gone],
          now: now,
        ),
        hasLength(1),
      );
    });

    test('not while the lists are still coming in', () {
      expect(
        looseMoney(
          [
            khata({'s1': 500}, at: now.subtract(const Duration(seconds: 20))),
          ],
          const [],
          now: now,
        ),
        isEmpty,
      );
    });
  });

  group('the message', () {
    String said(
      NameSlip slip, {
      double given = 0,
      bool wanted = false,
      bool hinglish = false,
      DateTime? at,
    }) => slip.message(
      shop: 'Gupta Vastra',
      symbol: '₹',
      amountOf: (_, many) => '$many pcs',
      total: 1840,
      given: given,
      wanted: wanted,
      language: hinglish
          ? WhatsAppShareLanguage.hinglish
          : WhatsAppShareLanguage.english,
      now: at ?? now,
    );
    final sunday = slip([line('saree', 2, until: DateTime(2026, 12, 27))]);

    test('says what, till when, and what is left to pay', () {
      expect(
        said(sunday, given: 500),
        'Hello Sharma ji, this is kept for you at Gupta Vastra:\n\n'
        '- Saree: 2 pcs\n\n'
        'We keep it for you till Sunday, 27 Dec.\n'
        'You gave ₹500.\n'
        '₹1,340 is left to pay.\n'
        'Slip number: ${sunday.code}',
      );
      expect(
        said(sunday, given: 500, hinglish: true),
        'Namaste Sharma ji, aapka saamaan Gupta Vastra mein alag rakha hai:\n\n'
        '- Saree: 2 pcs\n\n'
        'Sunday, 27 Dec tak aapke liye rakha rahega.\n'
        'Aapne ₹500 diye hain.\n'
        '₹1,340 dena baaki hai.\n'
        'Parchi number: ${sunday.code}',
      );
    });

    test('after the last day it asks', () {
      final late = DateTime(2026, 12, 29);
      expect(
        said(sunday, at: late),
        contains('We waited till Sunday, 27 Dec. Do you still want it?'),
      );
      expect(
        said(sunday, at: late, hinglish: true),
        contains('Kya aapko abhi bhi chahiye?'),
      );
    });

    test('and when somebody else wants the same thing', () {
      expect(
        said(sunday, wanted: true),
        contains('Somebody else is asking for it. Do you still want it?'),
      );
      expect(
        said(sunday, wanted: true, hinglish: true),
        contains('Koi aur bhi yeh maang raha hai'),
      );
    });

    // Nobody told the app whether it is a man or a woman.
    test('neither "he" nor "she", and no "karenge" of one of them', () {
      for (final hinglish in [false, true]) {
        for (final wanted in [false, true]) {
          for (final at in [now, DateTime(2027)]) {
            final words = said(
              sunday,
              given: 500,
              hinglish: hinglish,
              wanted: wanted,
              at: at,
            ).toLowerCase();
            expect(
              RegExp(
                r"\b(he|she|his|her|him|sir|madam|bhaiya|lenge|lengi|aayenge)\b",
              ).hasMatch(words),
              isFalse,
              reason: words,
            );
          }
        }
      }
    });
  });

  test('the days one says', () {
    String on(int day, [int month = 12]) =>
        dayWords(DateTime(2026, month, day), now: now);
    expect(on(25), 'Till today');
    expect(on(26), 'Till tomorrow');
    expect(on(27), 'Till Sunday');
    expect(on(24), 'Over since yesterday');
    expect(on(20), '5 days over');
    expect(dayWords(DateTime(2027, 1, 1), now: now), 'Till 01 Jan');
    String stays(DateTime? day) => SlipWords.staysWords(day, now: now);
    expect(stays(DateTime(2026, 12, 27)), 'It stays till Sunday.');
    expect(stays(now), 'It stays till today.');
    expect(stays(null), 'It stays, without a day.');
  });

  test('the code on the tag is no product', () {
    expect(slipIdIn(slipCodeOf('AbC123')), 'AbC123');
    expect(slipIdIn(' kept-AbC123\n'), 'AbC123');
    for (final other in ['8901000000011', 'KEPT-', 'kept', '', 'SLIP-1']) {
      expect(slipIdIn(other), isNull, reason: other);
    }
  });

  group('for the morning', () {
    test('who comes today, who did not come, and money nobody spoke of', () {
      final waiting = waitingSlips(
        [
          slip([line('saree', 2, slip: 'a', until: now)]),
          slip([
            line(
              'tea',
              1,
              slip: 'b',
              name: 'Meena',
              until: DateTime(2026, 12, 23),
            ),
          ]),
        ],
        symbol: '₹',
        leftOf: (_) => 1340,
        loose: const [
          (
            khata: KhataModel(partyId: 'x', partyName: 'Asha'),
            slipId: 'gone',
            amount: 200,
          ),
        ],
        now: now,
      );
      expect(
        [for (final one in waiting) (one.words, one.route, one.arguments)],
        [
          (
            'Today is the last day for Sharma ji: Saree, ₹1,340 to take',
            AppRoutes.nameSlip,
            'a',
          ),
          ('Meena did not come for Tea.', AppRoutes.nameSlip, 'b'),
          (
            '₹200 of Asha lies here for goods that are gone. What happens with '
                'it?',
            AppRoutes.stockHolds,
            null,
          ),
        ],
      );
    });
  });

  test('the tag is printed on both widths of paper', () async {
    for (final (width, name) in const [
      (80.0, 'Sharma ji'),
      (58.0, 'Shree Ganesh Wholesale Traders & Distributors Private Limited'),
      (80.0, 'शर्मा जी'),
    ]) {
      final tag = await SlipTagPdf.build(
        slip([
          line('saree', 2, name: name, until: DateTime(2026, 12, 27)),
          line('tea', 1, name: name),
        ]),
        shop: 'Gupta Vastra',
        symbol: '₹',
        amountOf: (_, many) => '$many pcs',
        total: 1840,
        given: 500,
        widthMm: width,
      );
      expect(String.fromCharCodes(tag.take(5)), '%PDF-');
      const folder = String.fromEnvironment('SHOTS');
      if (folder.isNotEmpty) {
        File('$folder/tag_${width.round()}_${name.length}.pdf')
          ..createSync(recursive: true)
          ..writeAsBytesSync(tag);
      }
    }
  });
}
