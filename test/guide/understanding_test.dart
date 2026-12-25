import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/guide/guide_book.dart';
import 'package:stock_management/guide/phrases.dart';
import 'package:stock_management/guide/understanding.dart';

void main() {
  List<String> ids(String said) => [
    for (final t in Understanding.of(said).topics) t.id,
  ];

  test('sentences are only kept for topics that are there', () {
    for (final id in phrases.keys) {
      expect(GuideBook.byId(id), isNotNull, reason: id);
    }
  });

  test('100 sentences from somebody who has never seen the app', () {
    final said = [
      for (final s
          in jsonDecode(
                File('test/fixtures/guide_sentences.json').readAsStringSync(),
              )
              as List)
        (
          (s as Map)['say'] as String,
          {for (final id in s['means'] as List) id as String},
        ),
    ];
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
    expect(first, greaterThanOrEqualTo(53));
    expect(three, greaterThanOrEqualTo(71));
    expect(sureRight / sure, greaterThanOrEqualTo(.9));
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
      'I love you',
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
    Understanding.warm();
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
