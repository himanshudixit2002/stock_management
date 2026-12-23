import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/services/shop_scan/spoken_value.dart';

void main() {
  double? price(String said) =>
      readSpoken(said, asking: SpokenField.price).price;
  int? count(String said) => readSpoken(said, asking: SpokenField.count).count;

  group('a price', () {
    const prices = <String, double>{
      '10': 10,
      '₹10': 10,
      'das': 10,
      'das rupaye': 10,
      'das ka hai': 10,
      'दस रुपये': 10,
      '१० रुपये': 10,
      '10rs': 10,
      'pachaas': 50,
      'sau': 100,
      'ek sau pachees': 125,
      'ek sau bees rupaye': 120,
      'dhai sau': 250,
      'ढाई सौ रुपये': 250,
      'dedh sau': 150,
      'डेढ़ सौ': 150,
      'sava sau': 125,
      'paune do sau': 175,
      'saadhe teen sau': 350,
      'साढ़े तीन सौ': 350,
      'saadhe baarah rupaye': 12.5,
      'dedh hazaar': 1500,
      'do hazaar paanch sau': 2500,
      'one fifty': 150,
      'two hundred and': 200,
      'ninety nine rupees': 99,
      'निन्यानवे': 99,
      'pachpan': 55,
      '1,250': 1250,
      '12.50': 12.5,
      'do': 2,
      'price is 45': 45,
      'iska daam 45 hai': 45,
    };
    prices.forEach((said, expected) {
      test('"$said" is $expected', () => expect(price(said), expected));
    });
  });

  group('a count', () {
    const counts = <String, int>{
      '24': 24,
      'do darjan': 24,
      'दो दर्जन': 24,
      'ek darjan': 12,
      'darjan': 12,
      'dhai darjan': 30,
      'aadha darjan': 6,
      'bees packet': 20,
      '२० पैकेट': 20,
      'pachaas hai': 50,
      'sau piece': 100,
      '24pcs': 24,
      'zero': 0,
      'pachees kilo': 25,
    };
    counts.forEach((said, expected) {
      test('"$said" is $expected', () => expect(count(said), expected));
    });

    test('part units are not a count', () {
      expect(count('dhai kilo'), isNull);
    });
  });

  group('two answers in one breath', () {
    for (final said in [
      'das rupaye do darjan',
      'das rupaye, do darjan',
      'दस रुपये दो दर्जन',
      '₹10 24 pieces',
      'do darjan hai, das rupaye ka',
    ]) {
      test('"$said"', () {
        final reply = readSpoken(said, asking: SpokenField.price);
        expect((reply.price, reply.count), (10, 24));
      });
    }

    test('buying and selling are told apart', () {
      final reply = readSpoken(
        'kharid aath rupaye, bechte das rupaye',
        asking: SpokenField.price,
      );
      expect((reply.cost, reply.price), (8, 10));
    });

    test('a count while the price was asked is still a count', () {
      final reply = readSpoken('bees packet', asking: SpokenField.price);
      expect((reply.price, reply.count), (null, 20));
    });
  });

  group('what is not a number', () {
    for (final said in ['theek kar do', 'rehne do', 'haan', '', 'parle g']) {
      test('"$said" has none', () {
        expect(readSpoken(said, asking: SpokenField.price).price, isNull);
        expect(readSpoken(said, asking: SpokenField.count).count, isNull);
      });
    }

    for (final said in ['pata nahi', 'पता नहीं', 'baad mein', "don't know"]) {
      test('"$said" leaves it for later', () {
        expect(readSpoken(said, asking: SpokenField.count).dontKnow, isTrue);
      });
    }

    test('a price of nothing is no price', () {
      expect(price('zero rupaye'), isNull);
    });
  });

  test('the server knows the same number words', () {
    final server =
        jsonDecode(File('rag_backend/number_words.json').readAsStringSync())
            as Map<String, dynamic>;
    expect(server, hasLength(100));
    server.forEach((number, words) {
      for (final word in '$words'.split(' ')) {
        final said = word == 'do' ? 'do packet' : '$word packet';
        expect(count(said), int.parse(number), reason: word);
      }
    });
  });

  test('digits of other Indian scripts', () {
    expect(latinDigits('૧૦ ௧௦ ౧౦ ১০ ੧੦ ೧೦ ൧൦ ୧୦'), '10 10 10 10 10 10 10 10');
  });
}
