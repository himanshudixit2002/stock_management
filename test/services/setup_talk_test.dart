import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/shop_options.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/services/setup_talk.dart';

import '../helpers/firebase_test_setup.dart';
import '../helpers/pretend_shop.dart';

void main() {
  setUpAll(setupFirebaseForTests);

  late PretendShop shop;
  setUp(() async => shop = await PretendShop.open(needs: {'billing', 'gst'}));

  SetupTalk talk() => SetupTalk(shop.now);
  Map<String, Object> changes(String text) => {
    for (final c in talk().changesIn(text)) c.option.id: c.value,
  };
  SetupHeard hear(String text, [String? asking]) => talk().hear(
    text,
    asking: asking == null ? null : ShopOptions.byId(asking)!,
  );

  group('asking for a change', () {
    test('turns things on and off, in English and Hinglish', () {
      const said = {
        'turn on expiry dates': {'expiry': true},
        'please switch off barcode': {'barcode': false},
        'barcode band karo': {'barcode': false},
        'udhaar chalu karo': {'credit': true},
        'we also repair phones, repairs chahiye': {'repairs': true},
        'we do not give quotations': {'quotes': false},
        'I want to see profit': {'profit': true},
        'turn on round off': {'sell.roundOff': true},
        'hide my sales': {'phone.hideAmounts': true},
        'turn on hide amounts': {'phone.hideAmounts': true},
        'turn off hide amounts': {'phone.hideAmounts': false},
        'उधार चालू करो': {'credit': true},
      };
      for (final MapEntry(key: text, value: expected) in said.entries) {
        expect(changes(text), expected, reason: text);
      }
    });

    test('sets numbers and choices', () async {
      const said = {
        'gst 18%': {'gst.rate': 18.0},
        'gst 5 kar do': {'gst.rate': 5.0},
        'set the gst rate to 12': {'gst.rate': 12.0},
        'low stock limit 5': {'stock.lowLimit': 5},
        'next bill number should be 241': {'numbers.bill.next': '241'},
        'dark mode': {'phone.theme': 'dark'},
        'make the text size very big': {'phone.textSize': 'bigger'},
        // The no in "no limit" is what is wanted, and not a no.
        'set helper discount to no limit': {
          'counter': true, 'sell.helperDiscount': 0.0, //
        },
        'helper discount no limit': {
          'counter': true, 'sell.helperDiscount': 0.0, //
        },
      };
      for (final MapEntry(key: text, value: expected) in said.entries) {
        expect(changes(text), expected, reason: text);
      }
    });

    test('takes what was typed as it was typed', () {
      expect(changes('change the shop name to Sharma & Sons'), {
        'shop.name': 'Sharma & Sons',
      });
      expect(changes('my upi id is sharma@okaxis'), {
        'pay.upi': 'sharma@okaxis',
      });
      expect(changes('gst number 27AAPFU0939F1ZV'), {
        'gst.number': '27AAPFU0939F1ZV',
      });
      expect(changes('phone number is 98200 12345'), {
        'shop.phone': '98200 12345',
      });
      expect(changes('bill footer should be Thank you, come again'), {
        'bill.lastLine': 'Thank you, come again',
      });
    });

    test('adds to a list', () {
      expect(changes('add category called Frozen'), {
        'stock.categories': ['Frozen'],
      });
      expect(changes('add units box, dozen and strip'), {
        'stock.units': ['box', 'dozen', 'strip'],
      });
      expect(changes('add a godown called Andheri'), {
        'stock.places': ['Andheri'],
      });
      expect(changes('add Amul to brands'), {
        'stock.brands': ['Amul'],
      });
    });

    test('does several things at once', () {
      expect(changes('turn on expiry and barcode'), {
        'expiry': true,
        'barcode': true,
      });
      expect(changes('turn on credit, turn off barcode and gst 12%'), {
        'credit': true,
        'barcode': false,
        'gst.rate': 12.0,
      });
    });

    test('what was not understood is said, not dropped', () {
      List<String> missed(String text) => (hear(text) as HeardChanges).missed;
      expect(missed('turn on expiry and gst 180%'), ['gst 180%']);
      expect(missed('turn on credit, turn on the fan'), ['turn on the fan']);
      expect(missed('gst 12% and round off'), ['round off']);
      for (final all in [
        'turn on expiry and barcode',
        'udhaar chalu karo aur words very big',
        'turn on credit, turn off barcode and gst 12%',
        'we sell medicine, turn on expiry, please',
        'haan, turn on barcode',
        'change the shop name to Sharma and Sons',
        'add units box, dozen and strip',
      ]) {
        expect(missed(all), isEmpty, reason: all);
      }
      expect(changes('udhaar chalu karo aur words very big'), {
        'credit': true,
        'phone.textSize': 'bigger',
      });
    });

    test('a setting of something that is off brings it along', () async {
      expect(changes('credit days 15'), {
        'credit': true,
        'sell.creditDays': 15,
      });
      await shop.now.needs.set('gst', false);
      expect(changes('gst 18%'), {'gst': true, 'gst.rate': 18.0});
    });

    test('what comes along is on the card too', () async {
      await shop.now.needs.save({'suppliers'});
      Map<String, Object> asked(String text) => changes(text);
      expect(asked('turn on cashier shifts'), {
        'billing': true, 'counter': true, 'till_shifts': true, //
      });
      expect(asked('gst 18%'), {
        'billing': true, 'gst': true, 'gst.rate': 18.0, //
      });
      await shop.now.needs.save({'billing', 'counter', 'till_shifts', 'gst'});
      expect(asked('turn off the counter'), {
        'till_shifts': false, 'counter': false, //
      });
    });

    test('a not in front turns it round', () {
      expect(changes('do not show prices'), {'money.prices': false});
      expect(changes("don't hide my sales"), {'phone.hideAmounts': false});
      expect(changes('do not turn on barcode'), {'barcode': false});
      expect(changes('no gst'), {'gst': false});
      expect(changes('barcode nahi'), {'barcode': false});
    });

    test('goods are not settings', () {
      expect(changes('we sell dark chocolate and gifts'), isEmpty);
      expect(changes('we sell light fittings'), isEmpty);
      expect(changes('dark'), {'phone.theme': 'dark'});
      expect(changes('make it dark'), {'phone.theme': 'dark'});
      expect(changes('Make the words very big'), {'phone.textSize': 'bigger'});
    });

    test('an account number keeps its zeros', () {
      expect(changes('bank account number 001234567890'), {
        'bank.account': '001234567890',
      });
    });

    test('says nothing when it is not sure', () {
      for (final text in [
        'we had 18 gst bills yesterday',
        'hello',
        'my shop is near the station',
        'gst 180%',
        'what is gst?',
        'my upi id is sharma',
        'not dark mode',
        'there is no limit',
      ]) {
        expect(changes(text), isEmpty, reason: text);
      }
    });
  });

  group('answering a question', () {
    test('yes and no, however they are said', () {
      for (final yes in ['yes', 'haan ji', 'ok kar do', 'हाँ']) {
        expect(
          hear(yes, 'credit'),
          isA<HeardAnswer>().having((a) => a.value, 'value', true),
        );
      }
      for (final no in ['no', 'nahi', 'nahi chahiye']) {
        expect(
          hear(no, 'credit'),
          isA<HeardAnswer>().having((a) => a.value, 'value', false),
        );
      }
    });

    test('a name is taken whole, commands are not', () {
      Object? answer(String text, String id) => switch (hear(text, id)) {
        HeardAnswer(:final value) => value,
        _ => null,
      };
      expect(answer('Sharma and Sons', 'shop.name'), 'Sharma and Sons');
      expect(answer('Start Mobile Repairs Point', 'shop.address'), isNull);
      expect(
        answer('Shop 5, Show Room Road, Pune', 'shop.address'),
        'Shop 5, Show Room Road, Pune',
      );
      expect(answer('box, dozen', 'stock.units'), ['box', 'dozen']);
      expect(hear('turn on barcode', 'shop.name'), isA<HeardChanges>());
      expect(hear('my upi id is a.b@okaxis', 'shop.name'), isA<HeardChanges>());
      expect(hear('no', 'shop.name'), isA<HeardSkip>());
    });

    test('a setting is a setting, whatever is being asked', () async {
      for (final id in [
        'pay.upi', 'shop.phone', 'shop.address', 'bill.lastLine', //
        'numbers.bill.next',
      ]) {
        final heard = hear('GST 18%', id);
        expect(heard, isA<HeardChanges>(), reason: id);
      }
      // Sentences and names that only have such a word in them are answers.
      for (final (id, line) in [
        ('shop.name', 'Light House'),
        ('shop.address', '12 GST Road, Chennai 600044'),
        ('bill.lastLine', 'We do not take goods back'),
        ('bill.lastLine', 'No exchange, no refund'),
      ]) {
        final heard = hear(line, id);
        expect(heard, isA<HeardAnswer>(), reason: line);
        expect((heard as HeardAnswer).value, line);
      }
    });

    test('having none of it is heard, in the ways it is said', () {
      for (final (id, line) in [
        ('pay.upi', "I don't have UPI"),
        ('pay.upi', 'no upi'),
        ('pay.upi', 'mere paas nahi hai'),
        ('pay.upi', 'UPI nahi hai'),
        ('pay.upi', 'I do not use UPI'),
        ('shop.phone', 'koi nahi'),
        ('shop.address', 'none'),
        ('bill.lastLine', 'nothing'),
        ('stock.brands', 'I do not need companies'),
        ('helpers.invite', 'no'),
        ('helpers.invite', 'I work alone'),
        ('helpers.invite', 'main akela hoon'),
      ]) {
        expect(hear(line, id), isA<HeardNone>(), reason: line);
      }
      // Not now is not never.
      for (final line in ['not now', 'abhi nahi', 'baad mein']) {
        expect(hear(line, 'pay.upi'), isA<HeardSkip>(), reason: line);
      }
      // There has to be a name.
      expect(hear('no', 'shop.name'), isA<HeardSkip>());
    });

    test('the last number is not the next one', () {
      for (final line in [
        'the last one was 240', '240 was the last', 'pichla 240 tha', //
        '240 tak ho gaya', 'last bill number 240',
      ]) {
        final heard = hear(line, 'numbers.bill.next');
        expect((heard as HeardAnswer).value, '241', reason: line);
      }
      for (final line in ['241', 'start from 241', 'number 241']) {
        final heard = hear(line, 'numbers.bill.next');
        expect((heard as HeardAnswer).value, '241', reason: line);
      }
      expect(talk().changesIn('last bill number was 240').single.value, '241');
    });

    test('0 for a helper is none at all, which is not "no limit"', () {
      const none = BillingSettings.noHelperDiscount;
      for (final line in [
        '0', '0%', 'only 0 percent', 'none', 'no', 'nahi', 'no discounts', //
        'bilkul nahi',
      ]) {
        expect(
          (hear(line, 'sell.helperDiscount') as HeardAnswer).value,
          none,
          reason: line,
        );
      }
      expect(
        (hear('no limit', 'sell.helperDiscount') as HeardAnswer).value,
        0.0,
      );
      expect(hear('abhi nahi', 'sell.helperDiscount'), isA<HeardSkip>());
      // Asked for out of the blue it is the discounts of the whole shop.
      expect(changes('no discounts'), {'sell.discounts': false});

      // From the assistant a 0 is what somebody said, and not what is saved for
      // "no limit". It once turned "the boy may give none" into just that.
      Object? sent(Object raw) => SetupTalk.changeOf(
        'sell.helperDiscount',
        raw,
        shop.now,
        same: true,
      )?.value;
      expect([sent(0), sent('0%'), sent('None')], [none, none, none]);
      expect([sent('No limit'), sent(5), sent('8%')], [0.0, 5.0, 8.0]);
    });

    test('a wrong one says what is wrong', () {
      expect(hear('123', 'shop.phone'), isA<HeardWrong>());
      expect(hear('27AAPFU0939F1ZA', 'gst.number'), isA<HeardWrong>());
      expect(hear('200%', 'gst.rate'), isA<HeardWrong>());
    });

    test('a question is never saved as the answer', () {
      final heard = hear('what is a UPI ID?', 'pay.upi');
      expect(
        heard,
        isA<HeardAbout>().having((a) => a.options.first.id, 'id', 'pay.upi'),
      );
      expect(
        hear('udhaar kya hai', 'shop.name'),
        isA<HeardAbout>().having((a) => a.options.first.id, 'id', 'credit'),
      );
      expect(
        hear('ye kya hai?', 'gst.inside'),
        isA<HeardAbout>().having((a) => a.options.first.id, 'id', 'gst.inside'),
      );
      for (final line in ['yeh kyu chahiye', 'kyon zaroori hai', 'यह क्यों']) {
        expect(
          hear(line, 'shop.address'),
          isA<HeardAbout>().having(
            (a) => a.options.first.id,
            'id',
            'shop.address',
          ),
          reason: line,
        );
      }
    });

    test('a long name does not name a second setting', () {
      List<String> about(String text) => [
        for (final o in (hear(text) as HeardAbout).options) o.id,
      ];
      // "The words" are the size of the words, too.
      expect(about('what are the words above the signature?'), [
        'bill.signature',
      ]);
      expect(about('what is a gst number?'), ['gst.number']);
      expect(about('what is credit and barcode?'), ['barcode', 'credit']);
    });

    test('a question with two answers takes yes and no', () {
      Object? answer(String text) =>
          (hear(text, 'gst.costInside') as HeardAnswer).value;
      expect(answer('yes'), true);
      expect(answer('nahi'), false);
    });

    test('a sentence is no name for a list', () {
      for (final (asking, said) in [
        ('stock.brands', 'sab local maal hai'),
        ('stock.units', 'kilo aur packet dono chalta hai, doodh litre me'),
        ('stock.places', 'main dukan bazar me, maal ghar ke neeche'),
        ('stock.categories', 'we sell mostly rice'),
      ]) {
        expect(hear(said, asking), isA<HeardNothing>(), reason: said);
      }
      // Four things without a comma, or one with a long name: not for the phone
      // to say.
      final doubtful = hear('atta chawal dal tel', 'stock.categories');
      expect((doubtful as HeardGuess).guess, isA<HeardAnswer>());
      for (final (asking, said, names) in [
        ('stock.categories', 'cold drinks, atta', ['Cold drinks', 'Atta']),
        ('stock.brands', 'Black & Decker', ['Black & Decker']),
        ('stock.places', 'upar wala kamra', ['Upar wala kamra']),
      ]) {
        expect((hear(said, asking) as HeardAnswer).value, names, reason: said);
      }
    });

    test('a unit by its other name is the one on the list', () {
      expect(
        (hear('kilo, packet and litre', 'stock.units') as HeardAnswer).value,
        ['kg', 'pack', 'ltr'],
      );
      // Said twice it is still one, and a new one stays as it is said.
      expect((hear('kg, kilo, bori', 'stock.units') as HeardAnswer).value, [
        'kg',
        'bori',
      ]);
      expect(changes('add units kilo and bori'), {
        'stock.units': ['kg', 'bori'],
      });
    });

    test('what is said to Nova around a name is no part of it', () {
      for (final said in [
        'haan likho Gupta General Store',
        'likh do Gupta General Store',
        'ok, write Gupta General Store',
        'Gupta General Store',
      ]) {
        expect(
          (hear(said, 'shop.name') as HeardAnswer).value,
          'Gupta General Store',
          reason: said,
        );
      }
      for (final said in [
        'kuch accha sa likh do aap hi', 'you choose', 'something nice', //
        'aap batao',
      ]) {
        expect(hear(said, 'bill.lastLine'), isA<HeardNothing>(), reason: said);
      }
      // This one is for the customer.
      expect(
        (hear('Write to us: 98200 12345', 'bill.lastLine') as HeardAnswer)
            .value,
        'Write to us: 98200 12345',
      );
    });

    test('an address is written the way it is, not the way it is said', () {
      for (final said in [
        'wo birhana road pe shiv mandir ke saamne hai',
        'birhana road pe shiv mandir ke saamne',
        'hamari dukaan birhana road pe shiv mandir ke saamne hai',
      ]) {
        expect(
          (hear(said, 'shop.address') as HeardAnswer).value,
          'birhana road pe shiv mandir ke saamne',
          reason: said,
        );
      }
    });

    test('a sentence is no number that went wrong', () {
      for (final (asking, said) in [
        ('gst.number', 'abhi file me hai ghar pe'),
        ('gst.number', 'GSTR-1 bana doge kya, tally me bhi chahiye'),
        ('shop.phone', 'mera number bhai ke paas hai'),
      ]) {
        expect(hear(said, asking), isA<HeardNothing>(), reason: said);
      }
      // These are, and stay on the phone. So does all that is private.
      for (final (asking, said) in [
        ('gst.number', '27 AAPFU 0939 F1Z'),
        ('shop.phone', 'call 98200 1234 please'),
        ('pay.upi', 'upi hai par id yaad nahi'),
      ]) {
        expect(hear(said, asking), isA<HeardWrong>(), reason: said);
      }
    });

    test('a bill number may be said in words', () {
      for (final (said, value) in [
        ('char sau bees se shuru karna hai', '420'),
        ('paanch sau ek', '501'),
        ('last wala do sau chalis tha', '241'),
      ]) {
        expect(
          (hear(said, 'numbers.bill.next') as HeardAnswer).value,
          value,
          reason: said,
        );
      }
    });

    test('later and stop', () {
      expect(hear('later', 'shop.name'), isA<HeardSkip>());
      expect(hear('bas', 'credit'), isA<HeardStop>());
    });
  });

  group('in a chat about the whole shop', () {
    test('a line only about settings is one', () {
      for (final (text, ids) in [
        ('GST 18%', ['gst.rate']),
        ('gst 18 kar do', ['gst.rate']),
        ('turn on expiry dates', ['expiry']),
        ('please turn on expiry and barcode', ['expiry', 'barcode']),
        ('hide my sales', ['phone.hideAmounts']),
        ('dark mode', ['phone.theme']),
        ('change the shop name to Sharma & Sons', ['shop.name']),
        ('make the text size very big', ['phone.textSize']),
      ]) {
        expect(
          [for (final c in talk().onlyChangesIn(text)) c.option.id],
          ids,
          reason: text,
        );
      }
    });

    test('anything about products, people or bills is not', () {
      for (final text in [
        'set gst of Tata Salt to 5%',
        'add category called Frozen',
        'increase dairy prices by 5%',
        'show me expiry',
        'show expenses of last week',
        'Sharma paid 5000 by UPI',
        'order 20 milk from Metro supplier',
        'gst report kholo',
        'stop selling to Ravi on credit',
        'turn on billing',
      ]) {
        expect(talk().onlyChangesIn(text), isEmpty, reason: text);
      }
    });
  });
}
