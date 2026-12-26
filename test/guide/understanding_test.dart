import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/guide/guide.dart';
import 'package:stock_management/guide/guide_book.dart';
import 'package:stock_management/guide/more_phrases.dart';
import 'package:stock_management/guide/phrases.dart';
import 'package:stock_management/guide/understanding.dart';

/// Written after the sentences he knows, and none of them is one of those.
const _everyDay = [
  ('aaj 50 kilo chawal aaya hai supplier se', 'stockIn'),
  ('bhaiya naya stock aaya hai app mein kaise dalna hai', 'stockIn'),
  ('ek grahak ko bill dena hai', 'createInvoice'),
  ('mujhe bill banana hai sharma ji ke liye', 'createInvoice'),
  ('ramesh ne kal ka udhaar chuka diya', 'takeMoney'),
  ('raju ko 500 ka udhaar diya', 'sellOnCredit'),
  ('grahak shirt wapas karne aaya hai', 'returns'),
  ('a customer returned a shirt', 'returns'),
  ('do glass toot gaye', 'damage'),
  ('doodh kharab ho gaya', 'damage'),
  ('app mein 20 maggi hai par dukaan mein 15 hi hai', 'adjust'),
  ('maine galti se 100 ki jagah 1000 likh diya', 'adjust'),
  ('mere bhai ko bhi app chalana hai', 'userManagement'),
  ('I want to give my helper access', 'userManagement'),
  ('नया लड़का काम पर रखा है', 'userManagement'),
  ('staff ko munafa nahi dikhna chahiye', 'roles'),
  ('bill pe meri dukaan ka naam nahi aa raha', 'billing.businessProfile'),
  ('gst number kahan daalu', 'billing.taxId'),
  ('printer se bill nahi nikal raha', 'answer.printer'),
  ('internet nahi hai kya bill banega', 'answer.offline'),
  ('saare biscuit ka rate 10 percent badhana hai', 'changePrices'),
  ('parle g khatam ho raha hai', 'lowStock'),
  ('supplier ko whatsapp pe order bhejna hai', 'purchaseOrders'),
  ('godown se 10 peti dukaan lani hai', 'transfer'),
  ('aaj dukaan band karni hai hisaab karna hai', 'closeDay'),
  ('आज दुकान बंद करनी है', 'closeDay'),
  ('how can I add my products quickly', 'firstProducts'),
  ('मेरा सामान कैसे जोड़ूं', 'firstProducts'),
  ('print price stickers', 'labelPrint'),
  ('I bought a new phone will my data be there', 'answer.backup'),
  ('which medicine will expire next month', 'expiryAlerts'),
  ('expiry date kahan likhu', 'batchTracking'),
  ('how much profit did I make', 'profitLoss'),
  ('show me yesterday bills', 'invoices'),
  ('my letters are too small', 'appearance.textSize'),
  ('can you speak hindi', 'answer.language'),
  ('tally se data lana hai', 'excelImport'),
  ('ghar ke liye 2 packet le gaya', 'stockOut'),
  ('mobile ka imei number likhna hai', 'serials'),
  ('har mahine wala bill apne aap ban jaye', 'recurringInvoices'),
];

/// A page with several jobs on it. Written after the sentences he knows, too: the
/// job counts, and not only its page.
const _whichJob = [
  ('mera ek ladka chhod ke chala gaya usko app se hatao', 'takeKeyBack'),
  ('helper ko hatana hai', 'takeKeyBack'),
  ('Remove the worker', 'takeKeyBack'),
  ('raju is not working with me now, close his app', 'takeKeyBack'),
  ('नौकर को निकाल दिया, उसका ऐप बंद करो', 'takeKeyBack'),
  ('ravi ne kaam chhod diya', 'takeKeyBack'),
  ('sunita quit yesterday', 'takeKeyBack'),
  ('naye ladke ko app dena hai', 'userManagement'),
  ('supplier ko maal wapas karna hai', 'giveBack'),
  ('gupta traders ko kharab biscuit wapas bhejne hain', 'giveBack'),
  ('I want to send broken bottles back to the company', 'giveBack'),
  ('expire hua dahi distributor ko lautana hai', 'giveBack'),
  ('सप्लायर को खराब माल लौटाना है', 'giveBack'),
  ('customer ne biscuit wapas kiya', 'returns'),
  ('sharma ji ne pura udhaar de diya', 'takeMoney'),
  ('meena paid me 500 of her old udhaar', 'takeMoney'),
  ('मीना ने उधार का पैसा दिया', 'takeMoney'),
  ('remind them to pay', 'askMoney'),
  ('sabse paisa maangna hai whatsapp par', 'askMoney'),
  ('send everybody a message to pay me', 'askMoney'),
  ('show the khata', 'aging'),
  ('kaun kaun mera paisa dega', 'aging'),
  ('udhaar dena hai', 'sellOnCredit'),
  ('gopal took rice and pays next month', 'sellOnCredit'),
  ('aaj le ja raha hai, paisa agle hafte dega', 'sellOnCredit'),
  ('raju ko 2000 se zyada udhaar nahi dena', 'creditControl'),
  ('supplier ko 5000 de diye', 'paySupplier'),
  ('I paid the milk supplier', 'paySupplier'),
  ('bill par dukaan ka address galat aa raha hai', 'billAddress'),
  ('my shop is at a new place, change it on the bill', 'billAddress'),
  ('bill par purana mobile number aa raha hai', 'billPhone'),
];

void main() {
  List<String> ids(String said) => [
    for (final t in Understanding.of(said).topics) t.id,
  ];

  test('sentences are only kept for topics that are there', () {
    for (final id in [...phrases.keys, ...morePhrases.keys]) {
      expect(GuideBook.byId(id), isNotNull, reason: id);
    }
  });

  test('no sentence stands under two topics', () {
    final under = <String, String>{};
    for (final (id, said) in [
      for (final MapEntry(:key, :value) in phrases.entries)
        for (final said in value) (key, said),
      for (final MapEntry(:key, :value) in morePhrases.entries)
        for (final said in value.split('|')) (key, said),
    ]) {
      final plain = said.toLowerCase().trim();
      expect(plain, isNotEmpty, reason: 'an empty one under $id');
      final other = under.putIfAbsent(plain, () => id);
      expect(other, id, reason: said);
    }
  });

  test('a small shop, in its own words', () {
    var first = 0, sure = 0;
    final wrong = <String>[];
    for (final (said, id) in _everyDay) {
      final got = Understanding.of(said);
      if (got.sure) sure++;
      if (ids(said).firstOrNull == id) {
        first++;
      } else {
        wrong.add('$said: ${ids(said)}');
        expect(got.sure, isFalse, reason: '$said -> ${ids(said).first}');
      }
      expect(ids(said), contains(id), reason: said);
    }
    expect(first / _everyDay.length, greaterThan(.9), reason: '$wrong');
    expect(sure / _everyDay.length, greaterThan(.5));
  });

  test('one page, several jobs: he goes to the right one', () {
    var first = 0;
    final wrong = <String>[];
    for (final (said, id) in _whichJob) {
      final got = Understanding.of(said);
      if (ids(said).firstOrNull == id) {
        first++;
      } else {
        wrong.add('$said: ${ids(said)}${got.sure ? ' SURE' : ''}');
      }
    }
    // ignore: avoid_print
    print('the right job $first of ${_whichJob.length}; not: $wrong');
    expect(wrong.where((w) => w.endsWith('SURE')), isEmpty);
    for (final (said, id) in _whichJob) {
      expect(ids(said), contains(id), reason: said);
    }
    expect(first / _whichJob.length, greaterThan(.85), reason: '$wrong');
  });

  /// How well he does with [said], and what he was sure of and was wrong about.
  ({int there, int first, int three, int sure, int right, List<String> wrong})
  measure(List<(String, Set<String>)> said) {
    var first = 0, three = 0, sure = 0, sureRight = 0, there = 0;
    final wrong = <String>[];
    for (final (words, means) in said) {
      final got = Understanding.of(words);
      final found = [for (final t in got.topics) t.id];
      if (got.sure) {
        sure++;
        means.contains(found.first)
            ? sureRight++
            : wrong.add('$words -> ${found.first}');
      }
      if (means.isEmpty) continue;
      there++;
      if (found.isNotEmpty && means.contains(found.first)) first++;
      if (found.take(3).any(means.contains)) three++;
    }
    // ignore: avoid_print
    print(
      'the app has a page for $there: first $first, among three $three; '
      'sure $sure times, right $sureRight; wrong: $wrong',
    );
    return (
      there: there,
      first: first,
      three: three,
      sure: sure,
      right: sureRight,
      wrong: wrong,
    );
  }

  List<(String, Set<String>)> kept(String name) => [
    for (final s
        in jsonDecode(File('test/fixtures/$name').readAsStringSync()) as List)
      (
        (s as Map)['say'] as String,
        {for (final id in s['means'] as List) id as String},
      ),
  ];

  test('100 sentences from somebody who has never seen the app', () {
    final he = measure(kept('guide_sentences.json'));
    expect(he.first, greaterThanOrEqualTo(62));
    expect(he.three, greaterThanOrEqualTo(78));
    expect(he.sure, greaterThanOrEqualTo(22));
    expect(he.right / he.sure, greaterThanOrEqualTo(.9));
  });

  test('200 more, short and badly typed as in a chat', () {
    final said = kept('guide_sentences_2.json');
    expect(said, hasLength(200));
    for (final (words, means) in said) {
      for (final id in means) {
        expect(GuideBook.byId(id), isNotNull, reason: words);
      }
    }
    // With the first half he was taught, the second half he had never heard.
    final taught = measure(said.sublist(0, 100));
    expect(taught.first / taught.there, greaterThan(.8));
    final fresh = measure(said.sublist(100));
    expect(fresh.first / fresh.there, greaterThan(.7));
    expect(fresh.three / fresh.there, greaterThan(.84));
    expect(fresh.sure / fresh.there, greaterThan(.4));
    expect(fresh.right / fresh.sure, greaterThan(.92));
  });

  test('the names in the shop: who buys, who brings, what is sold', () {
    final names = ShopNames(
      customers: ['Cafe Aroma', 'Green Leaf Supermarket', 'Dinesh & Sons'],
      suppliers: ['Konkan Foods Wholesale', 'Metrix Agency', 'Dinesh Traders'],
      goods: ['Rin 250g', 'Dettol Soap', 'Masala Chai 250g', 'Kurkure'],
    );
    for (final (said, id) in const [
      ('cafe aroma ne paisa diya', 'takeMoney'),
      ('konkan foods ko paisa de diya', 'paySupplier'),
      ('metrix ko maal wapas karna hai', 'giveBack'),
      ('kurkure khatam ho gaya', 'lowStock'),
      ('dettol toot gaya', 'damage'),
      ('green leaf ne maal wapas kiya', 'returns'),
      ('20 kurkure aaya', 'stockIn'),
      ('aroma ka bill banana hai', 'createInvoice'),
    ]) {
      final got = Understanding.of(said, names: names);
      expect(got.topics.first.id, id, reason: said);
      expect(got.sure, isTrue, reason: said);
    }
    // Without them he would have to ask.
    expect(Understanding.of('cafe aroma ne paisa diya').sure, isFalse);
    // A name alone is no wish. Nor does one change what he knows already.
    expect(Understanding.of('kurkure', names: names).sure, isFalse);
    expect(Understanding.of('cafe aroma', names: names).sure, isFalse);
    for (final (said, id) in _everyDay) {
      final (alone, here) = (
        Understanding.of(said),
        Understanding.of(said, names: names),
      );
      expect(here.topics.first.id, alone.topics.first.id, reason: said);
      expect(ids(said), contains(id));
    }
  });

  test('one word he knows makes no wish: he asks', () {
    for (final said in [
      'stop',
      'mujhe bhook lagi hai',
      'chai pilao',
      'next',
      'band karo',
      'light kab aayegi',
      'raju kahan hai',
      'paani lao',
      'bank kab khulega',
      'mujhe neend aa rahi hai',
    ]) {
      expect(Understanding.of(said).sure, isFalse, reason: said);
    }
    // But the name of a page, or a sentence he was taught, is enough.
    for (final said in ['units', 'maal aaya', 'home', 'udhaar kiska hai']) {
      expect(Understanding.of(said).sure, isTrue, reason: said);
    }
  });

  test('a soap powder is no list from a computer', () {
    expect(ids('Surf Excel 1 kg add karna hai').first, isNot('excelImport'));
    expect(ids('excel se list lana hai').first, 'excelImport');
  });

  test('what people say every day', () {
    for (final (said, id) in const [
      ('aaj naya maal aaya hai', 'stockIn'),
      ('new stock came today', 'stockIn'),
      ('grahak ne saman wapas kiya', 'returns'),
      ('kuch ande toot gaye', 'damage'),
      ('app mein 12 hai par shelf par 9', 'adjust'),
      ('कुछ अंडे टूट गए हैं', 'damage'),
      ('bill par dukaan ka naam chahiye', 'billing.businessProfile'),
      ('GST number daalna hai', 'billing.taxId'),
      ('naya ladka rakha hai, usko app dena hai', 'userManagement'),
      ('akshar chhote hain', 'appearance.textSize'),
      ('daam badhane hain', 'changePrices'),
      ('dukaan band kar raha hoon', 'closeDay'),
      ('galti ho gayi, wapas karna hai', 'answer.undo'),
      ('main naya hoon, kahan se shuru karun', 'features.setup'),
      ('UPI QR on the bill', 'billing.upi'),
    ]) {
      expect(ids(said).take(3), contains(id), reason: said);
    }
  });

  test('the name of a page is enough, also its old one', () {
    for (final (said, id) in const [
      ('Goods came in', 'stockIn'),
      ('stock in', 'stockIn'),
      ('Bulk Stock In', 'stockIn'),
      ('purchase order', 'purchaseOrders'),
      ('credit control', 'aging'),
      ('day book', 'dayBook'),
      ('units', 'catalog.units'),
      ('quotation', 'quotations'),
      ('Hold stock', 'hold'),
    ]) {
      final got = Understanding.of(said);
      expect(got.topics.first.id, id, reason: said);
      expect(got.sure, isTrue, reason: said);
    }
  });

  test('what has nothing to do with a shop leads nowhere', () {
    for (final said in [
      'my cycle has a flat tyre',
      'meri cycle puncture ho gayi',
      'sing me a song',
      'the moon is round',
      'kahani sunao',
      '',
      ' ',
      'x',
      '???',
      '12345',
    ]) {
      final got = Understanding.of(said);
      expect(got.sure, isFalse, reason: said);
      expect(got.topics, isEmpty, reason: '$said -> ${ids(said)}');
    }
  });

  test('words between friends', () {
    for (final (said, id) in const [
      ('Hello', 'answer.hello'),
      ('namaste chiku!', 'answer.hello'),
      ('kaise ho?', 'answer.fine'),
      ('How are you', 'answer.fine'),
      ('Thank you so much', 'answer.thanks'),
      ('I love you', 'answer.thanks'),
      ('शुक्रिया', 'answer.thanks'),
    ]) {
      final got = Understanding.of(said);
      expect((got.topics.first.id, got.sure), (id, true), reason: said);
    }
    // Only as they are. In a wish the wish counts.
    expect(ids('hello, naya maal aaya hai').first, 'stockIn');
    expect(ids('thank you, now I want to make a bill').first, 'createInvoice');
  });

  test('the language somebody speaks', () {
    for (final (said, tongue) in const [
      ('naya maal aaya hai kaise daalu', GuideTongue.hindi),
      ('stock kaise add kare', GuideTongue.hindi),
      ('ravi ne kaam chhod diya', GuideTongue.hindi),
      ('GST on karna hai', GuideTongue.hindi),
      ('कुछ अंडे टूट गए हैं', GuideTongue.hindi),
      ('how do I add stock', GuideTongue.english),
      ('my printer does not print', GuideTongue.english),
      ('where is the main store', GuideTongue.english),
      ('stock report', null),
      ('GST', null),
      ('', null),
    ]) {
      expect(Understanding.tongueOf(said), tongue, reason: said);
    }
  });

  test('a question about the numbers is for Nova', () {
    for (final said in [
      'aaj kitni bikri hui',
      'how much did I sell yesterday',
      'kaun sa saaman khatam ho raha hai',
      'आज कितनी बिक्री हुई',
      'how many Maggi are left',
    ]) {
      expect(Understanding.of(said).wants, Wants.tell, reason: said);
    }
    for (final said in [
      'how do I make a bill',
      'bill kaise banaye',
      'maal aaya hai',
      'GST kitna lagana hai kaise set karu',
    ]) {
      expect(Understanding.of(said).wants, Wants.way, reason: said);
    }
  });

  test('beside her he offers pages with numbers, and no switch', () {
    final got = Understanding.of('aaj kitni bikri hui');
    expect(got.topics, isNotEmpty);
    for (final topic in got.topics) {
      expect(topic.setting, isNull, reason: topic.id);
    }
  });

  test('everything the old help page answered', () {
    // Its questions, word for word, and the page or the words that answer them.
    for (final (asked, id) in const [
      ('How do I add a product?', 'addProduct'),
      ('How do I add many products fast?', 'firstProducts'),
      ('What can I ask Nova?', 'answer.nova'),
      ('Can I bring my list from Excel, Tally or WhatsApp?', 'excelImport'),
      ('A supplier brought goods. What do I do?', 'stockIn'),
      ('How do I ask my suppliers for goods?', 'purchaseOrders'),
      ('Who owes me money?', 'aging'),
      ('How do I keep something for a customer?', 'hold'),
      ('How do I send goods to my godown or my other shop?', 'transfer'),
      ('How do I close the day?', 'closeDay'),
      ('I made a mistake. Can I put it back?', 'answer.undo'),
      ('How do I add my staff?', 'userManagement'),
      ('How do batches work?', 'batchTracking'),
      ('How do I make a bill?', 'createInvoice'),
      (
        'What is the difference between scanning to find a product and '
            'scanning to save a barcode?',
        'answer.scan',
      ),
      ('How does search work?', 'search'),
      ('Can I change the Home screen?', 'appearance.quickActions'),
      ('Why can I not find a menu?', 'answer.menu'),
    ]) {
      expect(ids(asked).take(3), contains(id), reason: asked);
    }
  });

  test('he is ready in a moment', () {
    final watch = Stopwatch()..start();
    var turns = 1;
    while (Understanding.getReady()) {
      turns++;
      // Nobody notices it while they type.
      expect(watch.elapsedMilliseconds / turns, lessThan(30));
    }
    Understanding.of('maal aaya');
    // ignore: avoid_print
    print('ready after ${watch.elapsedMilliseconds} ms');
    expect(watch.elapsedMilliseconds, lessThan(1500));
  });

  test('strange things do no harm', () {
    for (final said in [
      'a' * 2000,
      'maal ' * 400,
      '😀😀😀',
      'ก็ไม่รู้',
      "'; DROP TABLE",
      'NaN null undefined',
    ]) {
      final watch = Stopwatch()..start();
      Understanding.of(said);
      expect(watch.elapsedMilliseconds, lessThan(400), reason: said);
    }
  });
}
