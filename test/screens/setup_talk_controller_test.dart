import 'dart:async';
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:stock_management/config/shop_options.dart';
import 'package:stock_management/screens/setup/setup_talk_controller.dart';
import 'package:stock_management/services/setup_chat_service.dart';
import 'package:stock_management/services/setup_guide.dart';
import 'package:stock_management/services/setup_talk.dart';
import 'package:stock_management/services/unsent_changes.dart';

import '../helpers/firebase_test_setup.dart';
import '../helpers/pretend_shop.dart';

SetupChatService _server(
  Map<String, Object?>? reply, {
  void Function(Map<String, dynamic> sent)? onAsk,
}) => SetupChatService(
  client: MockClient((request) async {
    onAsk?.call(jsonDecode(request.body) as Map<String, dynamic>);
    return reply == null
        ? http.Response('{}', 503)
        : http.Response.bytes(utf8.encode(jsonEncode(reply)), 200);
  }),
  headers: () async => {'x-company-id': 'c1'},
);

void main() {
  setUpAll(setupFirebaseForTests);

  late PretendShop shop;

  Future<SetupTalkController> open(
    SetupPart? part, {
    Set<String> needs = const {'billing'},
    SetupChatService? service,
    Map<String, Object?> settings = const {},
  }) async {
    shop = await PretendShop.open(needs: needs, settings: settings);
    final talk = SetupTalkController(
      shop: () => shop.now,
      part: part,
      service: service ?? _server(null),
    );
    addTearDown(talk.dispose);
    talk.start();
    return talk;
  }

  test(
    'asks one thing at a time, and a yes brings up what goes with it',
    () async {
      final talk = await open(SetupPart.selling);
      // Bills are on already, so they are shown and not asked.
      expect(
        talk.turns.whereType<NovaHas>().single.options.single.id,
        'billing',
      );
      expect(talk.asking!.id, 'counter');

      await talk.answer(false);
      expect(talk.asking!.id, 'sell.roundOff');
      await talk.answer(true);
      expect(shop.billing.settings.enableRoundOff, isTrue);

      expect(talk.asking!.id, 'credit');
      await talk.hear('haan ji');
      expect(shop.now.hasNeed('credit'), isTrue);
      expect(talk.turns.whereType<NovaPlaced>().single.option.id, 'credit');
      // Only now does it matter how long they get.
      expect(talk.asking!.id, 'sell.creditDays');
      await talk.hear('20 days');
      expect(shop.billing.settings.defaultPaymentTermDays, 20);

      final saved = await shop.saved();
      expect((saved['setupGuide'] as Map)['answered'], [
        'counter',
        'sell.roundOff',
        'credit',
        'sell.creditDays',
      ]);
    },
  );

  test('goes on where it was left, from what is saved', () async {
    final talk = await open(
      SetupPart.selling,
      settings: {
        'setupGuide': {
          'answered': ['counter', 'sell.roundOff'],
        },
      },
    );
    expect(talk.asking!.id, 'credit');
    final guide = SetupGuide(shop.now);
    expect(guide.progressOf(SetupPart.selling).done, 3);
    expect(guide.nextPart, SetupPart.shop);
    expect(guide.after(SetupPart.selling), SetupPart.bills);
  });

  test('later is not an answer, and the part can still end', () async {
    final talk = await open(SetupPart.shop);
    expect(talk.asking!.id, 'shop.name');
    talk.skip();
    await talk.hear('98200 12345');
    await talk.hear('baad mein');
    expect(talk.asking, isNull);
    expect(talk.turns.last, isA<PartFinished>());
    final progress = SetupGuide(shop.now).progressOf(SetupPart.shop);
    expect((progress.done, progress.total), (1, 3));
  });

  test(
    'a card that came with an answer is last, and a yes is for the card',
    () async {
      final talk = await open(
        SetupPart.money,
        service: _server({
          'reply': '',
          'answer': true,
          'changes': [
            {'id': 'money.prices', 'value': false},
          ],
          'show': <String>[],
        }),
      );
      expect(talk.asking!.id, 'profit');
      await talk.hear('we want profit but hide from staff');
      expect(shop.now.hasNeed('profit'), isTrue);
      expect(talk.asking!.id, 'expenses');
      expect(talk.turns.last, isA<NovaOffers>());

      await talk.hear('yes');
      final prices = ShopOptions.byId('money.prices')!;
      expect(prices.value(shop.now), isFalse);
      // The yes was not taken for an answer to the next question.
      expect(shop.now.hasNeed('expenses'), isFalse);
      expect(talk.asking!.id, 'expenses');
    },
  );

  test('an answer above can be changed', () async {
    final talk = await open(SetupPart.shop);
    await talk.hear('Verma Kirana');
    expect(shop.auth.companyName, 'Verma Kirana');
    final mine = talk.turns.whereType<YouSaid>().first;
    expect(mine.about!.id, 'shop.name');
    talk.change(mine.about!);
    await talk.hear('Verma Kirana Store');
    expect(shop.billing.settings.businessName, 'Verma Kirana Store');
    expect(talk.asking!.id, 'shop.phone');
  });

  group('something else said in between', () {
    test('is shown first, then done, then can be undone', () async {
      final talk = await open(SetupPart.shop);
      await talk.hear('turn on expiry and gst 12%');
      final offer = talk.turns.whereType<NovaOffers>().single;
      expect(offer.changes.map((c) => c.option.id), [
        'expiry',
        'gst',
        'gst.rate',
      ]);
      expect(shop.now.hasNeed('expiry'), isFalse);

      await talk.accept(offer);
      expect(offer.state, OfferState.done);
      expect(shop.now.hasNeed('expiry'), isTrue);
      expect(shop.billing.settings.defaultTaxRate, 12);
      // The question that was open is still open.
      expect(talk.asking!.id, 'shop.name');

      await talk.undo(offer);
      expect(shop.now.hasNeed('expiry'), isFalse);
      expect(shop.now.hasNeed('gst'), isFalse);
      expect(shop.billing.settings.defaultTaxRate, 0);
    });

    test('a no changes nothing', () async {
      final talk = await open(SetupPart.shop);
      await talk.hear('turn on expiry');
      talk.refuse(talk.turns.whereType<NovaOffers>().single);
      expect(shop.now.hasNeed('expiry'), isFalse);
      expect(talk.asking!.id, 'shop.name');
    });

    test('a question is explained, and offered when it is off', () async {
      final talk = await open(SetupPart.shop);
      await talk.hear('udhaar kya hai?');
      expect(
        talk.turns.whereType<NovaSays>().map((t) => t.text),
        contains(contains('remembers who has to pay you')),
      );
      expect(talk.turns.whereType<NovaShows>().last.option.id, 'credit');
      expect(
        talk.turns.whereType<NovaOffers>().single.changes.single.option.id,
        'credit',
      );
      // It was not taken for the name of the shop.
      expect(shop.billing.settings.businessName, isEmpty);
    });

    test('what was not understood stands on the card', () async {
      final talk = await open(null);
      await talk.hear('turn on expiry and gst 180%');
      final card = talk.turns.last as NovaOffers;
      expect(card.changes.single.option.id, 'expiry');
      expect(card.missed, ['gst 180%']);
      await talk.accept(card);
      await talk.hear('turn on expiry and gst 180%');
      final said = talk.turns.last as NovaSays;
      expect(said.text, contains('already'));
      expect(said.more, contains('I did not get "gst 180%"'));
    });

    test('what is so already is said, not offered', () async {
      final talk = await open(null);
      await talk.hear('turn on billing');
      expect(talk.turns.whereType<NovaOffers>(), isEmpty);
      expect((talk.turns.last as NovaSays).text, contains('already'));
    });
  });

  group('the assistant', () {
    test('is asked only when the phone cannot tell', () async {
      final sent = <Map<String, dynamic>>[];
      final talk = await open(
        SetupPart.selling,
        service: _server({
          'reply': 'You sell to other shops, so give them their own prices.',
          'changes': [
            {'id': 'price_lists', 'value': true},
            {'id': 'gst.rate', 'value': 180},
            {'id': 'made_up', 'value': true},
          ],
          'show': ['price_lists', 'nothing'],
        }, onAsk: sent.add),
        settings: {
          'billing': {
            'upiId': 'a@okaxis',
            'bankAccountNumber': '1234567890',
            'businessPhone': '9820012345',
          },
        },
      );
      await talk.hear('no');
      expect(sent, isEmpty);

      await talk.hear('mostly retailers come to me for bulk');
      expect(sent.single['asking'], 'sell.roundOff');
      final body = jsonEncode(sent.single);
      // What somebody wrote down stays on the phone.
      expect(body, isNot(contains('okaxis')));
      expect(body, isNot(contains('1234567890')));
      expect(body, isNot(contains('9820012345')));
      expect(sent.single['settings'], containsPair('shop.phone', 'filled in'));

      // What it made up, or could not be, is dropped.
      final offer = talk.turns.whereType<NovaOffers>().single;
      expect(offer.changes.map((c) => c.option.id), ['price_lists']);
      expect(shop.now.hasNeed('price_lists'), isFalse);
    });

    test('can answer the open question', () async {
      final talk = await open(
        SetupPart.selling,
        service: _server({'reply': '', 'answer': true}),
      );
      await talk.hear('people walk in all day long');
      expect(shop.now.hasNeed('counter'), isTrue);
      expect(talk.asking!.id, isNot('counter'));
    });

    test('what it understood is said back, and can be changed', () async {
      final talk = await open(
        SetupPart.selling,
        needs: {'billing', 'counter'},
        service: _server({'reply': '', 'answer': false}),
      );
      expect(talk.asking!.id, 'sell.helperDiscount');
      talk.skip();
      talk.skip();
      expect(talk.asking!.id, 'sell.roundOff');
      await talk.hear('ek ek paisa ka hisab chahiye');
      final mine = talk.turns.whereType<YouSaid>().last;
      expect(mine.about!.id, 'sell.roundOff');
      final back = talk.turns[talk.turns.indexOf(mine) + 1] as NovaSays;
      expect(back.text, 'Round the bill to a full rupee: No, keep 99.60.');
      expect(back.more, contains('pencil'));
    });

    test('a number it could not find in the words waits for a yes', () async {
      final talk = await open(
        SetupPart.selling,
        needs: {'billing', 'credit'},
        service: _server({
          'reply': '',
          'answer': null,
          'maybe': [
            {'id': 'sell.creditDays', 'value': '30 days'},
          ],
        }),
      );
      while (talk.asking!.id != 'sell.creditDays') {
        talk.skip();
      }
      await talk.hear('ஒரு மாதம்');
      expect(shop.billing.settings.defaultPaymentTermDays, isNot(30));
      expect(talk.turns.last, isA<NovaOffers>());
      await talk.hear('yes');
      expect(shop.billing.settings.defaultPaymentTermDays, 30);
      expect(talk.asking?.id, isNot('sell.creditDays'));
    });

    test('names out of a line are ticked, not saved', () async {
      final talk = await open(
        SetupPart.stock,
        service: _server({
          'reply': '',
          'answer': ['Kilo', 'Bori'],
        }),
      );
      while (talk.asking!.id != 'stock.units') {
        talk.skip();
      }
      final before = [...shop.settings.units];
      await talk.hear('kilo bhi chalta hai aur bori me bhi dete hain');
      expect(talk.takeNames(), ['kg', 'Bori']);
      expect(talk.takeNames(), isEmpty);
      expect(shop.settings.units, before);
      expect(talk.asking!.id, 'stock.units');
      expect((talk.turns.last as NovaSays).text, contains('kg, Bori'));
    });

    test('a page is opened with its button, and none is none', () async {
      final yes = await open(
        SetupPart.helpers,
        service: _server({'reply': '', 'answer': true}),
      );
      expect(yes.asking!.id, 'helpers.invite');
      await yes.hear('ek ladka aata hai dukan pe');
      final button = (yes.asking! as PageOption).button;
      expect((yes.turns.last as NovaSays).text, contains('"$button"'));
      expect(yes.asking!.id, 'helpers.invite');

      final no = await open(
        SetupPart.helpers,
        service: _server({'reply': '', 'answer': false}),
      );
      await no.hear('sab kuch khud hi sambhalta hu');
      expect(no.asking?.id, isNot('helpers.invite'));
    });

    test('having none of it is an answer in any words', () async {
      final none = _server({'reply': '', 'answer': null, 'none': true});
      final talk = await open(SetupPart.stock, service: none);
      while (talk.asking!.id != 'stock.brands') {
        talk.skip();
      }
      await talk.hear('sab apna hi banwaya hua hai koi company nahi');
      expect(talk.asking?.id, isNot('stock.brands'));
      expect(
        SetupGuide(shop.now).isSettled(ShopOptions.byId('stock.brands')!),
        isTrue,
      );
      final back = talk.turns.whereType<NovaSays>().firstWhere(
        (t) => t.more.contains('pencil'),
      );
      expect(back.text, 'Companies you sell: None.');

      // Without a GST number there is no GST: asked first, on a card.
      final bills = await open(
        SetupPart.bills,
        needs: {'billing', 'gst'},
        service: none,
      );
      expect(bills.asking!.id, 'gst.number');
      await bills.hear('wo to liya hi nahi kabhi humne');
      expect(bills.turns.last, isA<NovaOffers>());
      expect(shop.now.hasNeed('gst'), isTrue);

      // A phone number that is there stays there.
      final phone = await open(
        SetupPart.shop,
        settings: {
          'billing': {'businessPhone': '98250 11223'},
        },
        service: none,
      );
      phone.change(ShopOptions.byId('shop.phone')!);
      await phone.hear('abhi to koi bhi nahi uthata bhai');
      expect(shop.billing.settings.businessPhone, '98250 11223');
    });

    test('what is so already is said, unless there is more to say', () async {
      Future<SetupTalkController> told(String reply) async {
        final talk = await open(
          null,
          needs: {'billing', 'credit'},
          service: _server({
            'reply': reply,
            'changes': [
              {'id': 'credit', 'value': true},
            ],
          }),
        );
        await talk.hear('meherbani karke udhaar mat rokna kabhi');
        expect(talk.turns.whereType<NovaOffers>(), isEmpty);
        return talk;
      }

      final said = (await told('')).turns.last as NovaSays;
      expect(said.text, 'It is like that already.');
      expect(said.more, 'Sell on credit (udhaar): On');
      final more = (await told('Old bills stay.')).turns.last as NovaSays;
      expect(more.text, 'Old bills stay.');
    });

    test('an answer that cannot be is told what can', () async {
      final talk = await open(
        SetupPart.stock,
        needs: {'billing', 'expiry'},
        service: _server({'reply': '', 'answer': '3 days before'}),
      );
      while (talk.asking!.id != 'stock.expiryDays') {
        talk.skip();
      }
      await talk.hear('teen din pehle bata dena bhai');
      final said = talk.turns.last as NovaSays;
      expect(said.text, 'Choose 7, 14, 30, 60 or 90.');
      expect(said.wrong, isTrue);
      expect(talk.asking!.id, 'stock.expiryDays');
    });

    test('a card for a list shows only what is new on it', () async {
      final talk = await open(
        null,
        service: _server({
          'reply': '',
          'changes': [
            {
              'id': 'stock.units',
              'value': ['Kilo', 'pcs', 'Bori'],
            },
          ],
        }),
      );
      await talk.hear('kilo, pcs aur bori me bikta hai mere yahan');
      final card = talk.turns.last as NovaOffers;
      expect(card.made.describe(0), 'add Bori');
    });

    test('is asked first when there is more in a line than was read', () async {
      const line = 'padosi bol raha tha gst band ho gaya sarkar ne';
      final asked = <Map<String, dynamic>>[];
      final talk = await open(
        null,
        needs: {'billing', 'gst'},
        service: _server({
          'reply': 'No, GST is still there.',
        }, onAsk: asked.add),
      );
      await talk.hear(line);
      expect(asked.single['message'], line);
      expect(talk.turns.whereType<NovaOffers>(), isEmpty);
      expect((talk.turns.last as NovaSays).text, 'No, GST is still there.');

      // With nobody to ask, what the phone made of it is shown, and not done.
      final alone = await open(SetupPart.bills, needs: {'billing', 'gst'});
      await alone.hear(line);
      expect(alone.turns.last, isA<NovaOffers>());
      expect(shop.now.hasNeed('gst'), isTrue);
      await alone.hear('no');
      expect(shop.now.hasNeed('gst'), isTrue);
    });

    test('alone, a no that changes nothing is an answer', () async {
      final talk = await open(SetupPart.bills);
      expect(talk.asking!.id, 'gst');
      await talk.hear('gst band hai hamari dukan me sarkar wala pehle se');
      expect(talk.turns.whereType<NovaOffers>(), isEmpty);
      expect(shop.now.hasNeed('gst'), isFalse);
      expect(talk.asking!.id, isNot('gst'));
    });

    test('being away does not stop the talk', () async {
      final talk = await open(SetupPart.selling);
      await talk.hear('people walk in all day long');
      expect((talk.turns.last as NovaSays).text, 'I did not get that.');
      expect(talk.asking!.id, 'counter');
      await talk.answer(true);
      expect(shop.now.hasNeed('counter'), isTrue);
    });
  });

  group('with no internet', () {
    setUp(UnsentChanges.instance.reset);

    /// Runs [body] with the line cut, on a clock that can be turned.
    void away(void Function(FakeAsync time) body) => fakeAsync((time) {
      shop.line.cut();
      body(time);
    });

    test('the talk goes on, and says nothing is wrong', () async {
      final talk = await open(SetupPart.shop);
      away((time) {
        unawaited(talk.hear('Verma Kirana'));
        time.elapse(const Duration(seconds: 1));
        expect(talk.asking!.id, 'shop.name', reason: 'gives it a moment');
        time.elapse(const Duration(seconds: 4));
        expect(talk.asking!.id, 'shop.phone');
        expect(talk.saving, isFalse);
        expect(UnsentChanges.instance.value, 1);
        expect(shop.billing.settings.businessName, 'Verma Kirana');

        // Knowing that the line is away, the next one hardly waits.
        unawaited(talk.hear('98200 12345'));
        time.elapse(const Duration(seconds: 1));
        expect(talk.asking!.id, 'shop.address');
        expect(talk.turns.whereType<NovaSays>().any((t) => t.wrong), isFalse);

        shop.line.back();
        time.flushMicrotasks();
        expect(UnsentChanges.instance.value, 0);
      });
    });

    test('a need with two halves is on at once, not half on', () async {
      final talk = await open(SetupPart.bills);
      expect(talk.asking!.id, 'gst');
      away((time) {
        unawaited(talk.answer(true));
        time.elapse(const Duration(seconds: 5));
        expect(shop.now.hasNeed('gst'), isTrue);
        expect(talk.asking!.id, 'gst.number');
        shop.line.back();
        time.flushMicrotasks();
      });
    });

    test('several changes on a card are all made', () async {
      final talk = await open(null);
      await talk.hear('GST 18%');
      final card = talk.turns.whereType<NovaOffers>().single;
      away((time) {
        unawaited(talk.accept(card));
        time.elapse(const Duration(seconds: 6));
        expect(card.state, OfferState.done);
        expect(shop.now.hasNeed('gst'), isTrue);
        expect(shop.billing.settings.defaultTaxRate, 18);
        shop.line.back();
        time.flushMicrotasks();
      });
    });

    test('one the server refuses later is said, and asked again', () async {
      final talk = await open(SetupPart.shop);
      away((time) {
        unawaited(talk.hear('Verma Kirana'));
        time.elapse(const Duration(seconds: 5));
        expect(shop.settings.guideAnswered, contains('shop.name'));
        shop.line.back(taken: false);
        time.flushMicrotasks();
        final last = talk.turns.last as NovaSays;
        expect(last.wrong, isTrue);
        expect(last.text, contains('Shop name'));
        expect(shop.settings.guideAnswered, isNot(contains('shop.name')));
      });
    });
  });

  group('having none', () {
    test('is an answer, so that setup can come to its end', () async {
      final talk = await open(SetupPart.shop);
      await talk.hear('Verma Kirana');
      await talk.none();
      expect((talk.turns.whereType<YouSaid>().last).text, 'Leave it out');
      await talk.hear('no address');
      expect(talk.asking, isNull);
      expect(SetupGuide(shop.now).progressOf(SetupPart.shop).isDone, isTrue);
      expect(shop.billing.settings.businessPhone, isEmpty);
      expect(shop.billing.settings.businessAddress, isEmpty);
    });

    test('takes away what there was', () async {
      final talk = await open(SetupPart.shop);
      await talk.hear('Verma Kirana');
      await talk.hear('98200 12345');
      talk.change(ShopOptions.byId('shop.phone')!);
      await talk.none();
      expect(shop.billing.settings.businessPhone, isEmpty);
    });

    test('a shop of one person is done with the helpers', () async {
      final talk = await open(SetupPart.helpers);
      await talk.hear('no');
      expect(SetupGuide(shop.now).progressOf(SetupPart.helpers).isDone, isTrue);
    });

    test('no GST number means no GST, if they want', () async {
      final talk = await open(SetupPart.bills, needs: {'billing', 'gst'});
      expect(talk.asking!.id, 'gst.number');
      await talk.hear('I do not have a GST number');
      final card = talk.turns.whereType<NovaOffers>().single;
      expect(card.changes.single, SetupChange(ShopOptions.byId('gst')!, false));
      await talk.accept(card);
      expect(shop.now.hasNeed('gst'), isFalse);
      // None of the other GST questions is left.
      expect(talk.asking!.id, 'pay.upi');
    });
  });

  group('a card that is waiting', () {
    test('takes yes and no, however they are said', () async {
      final talk = await open(SetupPart.shop);
      expect(talk.asking!.id, 'shop.name');
      await talk.hear('udhaar kya hai?');
      final card = talk.turns.last as NovaOffers;
      await talk.hear('haan ji');
      expect(card.state, OfferState.done);
      expect(shop.now.hasNeed('credit'), isTrue);
      expect(shop.billing.settings.businessName, isEmpty);
      expect(talk.asking!.id, 'shop.name');

      await talk.hear('turn on barcode');
      final second = talk.turns.last as NovaOffers;
      await talk.hear('no');
      expect(second.state, OfferState.refused);
      expect(shop.now.hasNeed('barcode'), isFalse);
      expect(shop.settings.guideAnswered, isNot(contains('shop.name')));
    });

    test('takes the words on its own button', () async {
      final talk = await open(null);
      await talk.hear('turn on barcode');
      final card = talk.turns.last as NovaOffers;
      expect(talk.hasOpenOffer, isTrue);
      await talk.hear('Change it');
      expect(card.state, OfferState.done);
      expect(shop.now.hasNeed('barcode'), isTrue);
    });

    test('still waits when it did not save', () async {
      final talk = await open(SetupPart.shop);
      await talk.hear('turn on barcode');
      final card = talk.turns.last as NovaOffers;
      fakeAsync((time) {
        shop.line.cut();
        unawaited(talk.hear('yes'));
        time.elapse(const Duration(seconds: 1));
        shop.line.back(taken: false);
        time.flushMicrotasks();
      });
      expect(card.state, OfferState.open);
      expect(talk.turns.last, card);
      expect((talk.turns[talk.turns.length - 2] as NovaSays).wrong, isTrue);
      expect(talk.hasOpenOffer, isTrue);

      // The next yes is for the card again, and not the name of the shop.
      shop.line.back();
      await talk.hear('yes');
      expect(card.state, OfferState.done);
      expect(shop.billing.settings.businessName, isEmpty);
      expect(talk.asking!.id, 'shop.name');
    });

    test('says all that comes along, wherever it came from', () async {
      final talk = await open(SetupPart.shop, needs: {'suppliers'});
      await talk.hear('udhaar kya hai?');
      final card = talk.turns.last as NovaOffers;
      expect(card.changes.map((c) => c.option.id), ['billing', 'credit']);
    });

    test('comes before a number that has no way back', () async {
      final talk = await open(
        SetupPart.bills,
        settings: {
          'billing': {'enableTax': false},
          'setupGuide': {
            'answered': ['gst', 'pay.upi', 'bill.lastLine'],
          },
        },
      );
      expect(talk.asking!.id, 'numbers.bill.next');
      await talk.hear('2410');
      expect(shop.billing.settings.nextInvoiceNumber, 1);
      await talk.hear('no');
      expect(talk.asking!.id, 'numbers.bill.next');
      await talk.hear('241');
      await talk.hear('yes');
      expect(shop.billing.settings.nextInvoiceNumber, 241);
      expect(talk.asking, isNull);
    });
  });

  test('undo takes back what came along', () async {
    final talk = await open(null, needs: {'suppliers'});
    await talk.hear('gst 18%');
    final card = talk.turns.last as NovaOffers;
    await talk.accept(card);
    expect(shop.now.needs.active, containsAll(['billing', 'gst']));
    await talk.undo(card);
    expect(shop.now.needs.active, {'suppliers'});
    expect(
      (await shop.saved())['billing'],
      containsPair('billingEnabled', false),
    );
  });

  test('undo of a choice nobody had made leaves it unmade', () async {
    final talk = await open(null, needs: {'billing', 'gst'});
    await talk.hear('change my buying prices to without gst');
    final card = talk.turns.last as NovaOffers;
    await talk.accept(card);
    expect(shop.billing.settings.costIncludesTax, isFalse);
    await talk.undo(card);
    expect(shop.billing.settings.costIncludesTax, isNull);
    expect((await shop.saved())['billing'], isNot(contains('costIncludesTax')));
  });

  test('after a no to bills nobody is asked what needs them', () async {
    final talk = await open(SetupPart.selling, needs: {'suppliers'});
    expect(talk.asking!.id, 'billing');
    await talk.answer(false);
    final asked = [
      for (final o in SetupGuide(shop.now).asksIn(SetupPart.selling)) o.id,
    ];
    expect(asked, isNot(contains('counter')));
    expect(asked, isNot(contains('credit')));
    expect(talk.asking?.id, isNot('counter'));
  });

  test('"next" at the end of a part goes on', () async {
    final talk = await open(SetupPart.helpers);
    await talk.hear('no');
    expect(await talk.hear('next'), TalkWish.next);
    expect(await talk.hear('stop'), TalkWish.leave);
  });

  test('the assistant is not told what the phone has understood', () async {
    late Map<String, dynamic> sent;
    final talk = await open(
      SetupPart.shop,
      service: _server({'reply': 'Hm.'}, onAsk: (s) => sent = s),
    );
    await talk.hear('Verma Kirana');
    // Too short for a phone number, and still nobody else's business.
    await talk.hear('98200');
    expect((talk.turns.last as NovaSays).wrong, isTrue);
    await talk.hear('98200 12345');
    await talk.hear('my upi is verma@okaxis');
    await talk.hear('no');
    talk.change(ShopOptions.byId('sell.creditDays')!);
    await talk.hear('same as my brother has it in his shop');
    final told = jsonEncode(sent['history']);
    expect(told, isNot(contains('98200')));
    expect(told, isNot(contains('verma@okaxis')));
    expect(told, isNot(contains('Verma Kirana')));
  });

  test('what another phone answered is not asked again', () async {
    final talk = await open(SetupPart.shop);
    expect(talk.asking!.id, 'shop.name');
    await shop.db.collection('companies').doc(PretendShop.companyId).update({
      'settings.billing.businessName': 'Verma Kirana',
      'settings.hiddenFeatures': <String>[],
      'settings.setupGuide.answered': ['shop.name', 'credit'],
    });
    await shop.now.refresh();
    talk.catchUp();
    expect(talk.asking!.id, 'shop.phone');
    expect(shop.billing.settings.businessName, 'Verma Kirana');
    expect(shop.settings.guideAnswered, contains('credit'));
  });

  test('more than one place asks for the places, again if need be', () async {
    final talk = await open(
      SetupPart.stock,
      settings: {
        'locations': ['Shop'],
        'setupGuide': {
          'answered': [
            'stock.categories', 'stock.units', 'stock.places', //
            'stock.brands', 'stock.lowLimit', 'barcode', 'expiry',
          ],
        },
      },
    );
    expect(talk.asking!.id, 'locations');
    await talk.answer(true);
    expect(talk.asking!.id, 'stock.places');
    // One place after all: that is for them to know, and is not asked in a
    // circle.
    await talk.answerList(const [], const []);
    expect(talk.asking?.id, isNot('stock.places'));
  });

  test('looking at the ways to add products adds none', () async {
    final talk = await open(SetupPart.products);
    final add = talk.asking! as PageOption;
    talk.visited(add);
    expect(talk.asking, add);
    expect(SetupGuide(shop.now).progressOf(SetupPart.products).isDone, isFalse);

    // Typed in on a page of its own, after the list of ways had closed.
    shop.products.put('Salt');
    talk.lookAgain();
    expect(talk.asking, isNull);
  });

  group('after a change that was typed', () {
    test('the questions it brings up are asked at once', () async {
      final talk = await open(
        SetupPart.bills,
        settings: {
          'billing': {'enableTax': false, 'nextInvoiceNumber': 5},
          'setupGuide': {
            'answered': ['gst', 'pay.upi', 'bill.lastLine'],
          },
        },
      );
      expect(talk.asking, isNull);
      await talk.hear('GST 18%');
      await talk.accept(talk.turns.whereType<NovaOffers>().single);
      expect(talk.asking!.id, 'gst.number');
    });

    test('undo opens its question again', () async {
      final talk = await open(null);
      await talk.hear('low stock limit 5');
      final card = talk.turns.whereType<NovaOffers>().single;
      await talk.accept(card);
      expect(shop.settings.guideAnswered, contains('stock.lowLimit'));
      await talk.undo(card);
      expect(shop.settings.lowStockDefault, 10);
      expect(shop.settings.guideAnswered, isNot(contains('stock.lowLimit')));
      final saved = (await shop.saved())['setupGuide'] as Map;
      expect(saved['answered'], isNot(contains('stock.lowLimit')));
    });

    test('a bill number is not said to be put back', () async {
      final talk = await open(null);
      await talk.hear('last bill number was 240, low stock limit 5');
      final card = talk.turns.whereType<NovaOffers>().single;
      await talk.accept(card);
      expect(shop.billing.settings.nextInvoiceNumber, 241);
      await talk.undo(card);
      expect(shop.settings.lowStockDefault, 10);
      expect(shop.billing.settings.nextInvoiceNumber, 241);
      expect((talk.turns.last as NovaSays).text, contains('stays 241'));
    });

    test('what was so already is named, not passed over', () async {
      final talk = await open(null, needs: {'billing', 'barcode'});
      await talk.hear('turn on expiry and barcode');
      final card = talk.turns.whereType<NovaOffers>().single;
      expect(card.changes.single.option.id, 'expiry');
      expect(card.already.single.option.id, 'barcode');
    });
  });

  test('a switch in the list at the end can bring up questions', () async {
    final talk = await open(
      SetupPart.bills,
      settings: {
        'billing': {'enableTax': false, 'nextInvoiceNumber': 5},
        'setupGuide': {
          'answered': ['gst', 'pay.upi', 'bill.lastLine'],
        },
      },
    );
    expect(talk.waiting, 0);
    await talk.flip(ShopOptions.byId('gst')! as SwitchOption, true);
    expect(talk.waiting, greaterThan(2));
    talk.goOn();
    expect(talk.asking!.id, 'gst.number');
    // The list is there once, at the end.
    await talk.none();
    expect(talk.turns.whereType<PartFinished>(), hasLength(1));
  });

  test('a list keeps what is added and loses what is taken off', () async {
    final talk = await open(
      SetupPart.stock,
      settings: {
        'locations': ['Main', 'Old shed'],
      },
    );
    talk.change(ShopOptions.byId('stock.places')!);
    await talk.answerList(['Godown'], ['Old shed']);
    expect(shop.settings.locations, ['Main', 'Godown']);
    expect(
      (await shop.saved())['locations'],
      unorderedEquals(['Main', 'Godown']),
    );
  });

  test('every part can be talked through to its end', () async {
    for (final part in SetupPart.values) {
      final talk = await open(part, needs: {'billing', 'counter', 'gst'});
      var steps = 0;
      while (talk.asking != null && steps++ < 60) {
        final asking = talk.asking!;
        switch (asking) {
          case SwitchOption():
            await talk.answer(true);
          case ChoiceOption():
            await talk.answer(asking.choices.keys.last);
          case ListOption():
            await talk.answerList(
              asking.suggest(shop.now).take(1).toList(),
              [],
            );
          case TextOption():
            talk.skip();
          case PageOption():
            // Products are asked for until there are some.
            (asking.isOpenStill?.call(shop.now) ?? false)
                ? talk.skip()
                : talk.visited(asking);
        }
      }
      expect(talk.turns.last, isA<PartFinished>(), reason: part.name);
      expect(steps, lessThan(40), reason: part.name);
    }
  });
}
