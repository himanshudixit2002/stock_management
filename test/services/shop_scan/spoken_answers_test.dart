import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/shop_scan_item.dart';
import 'package:stock_management/screens/shop_scan/scan_orders.dart';
import 'package:stock_management/services/shop_scan/scan_merge.dart';
import 'package:stock_management/services/shop_scan/spoken_name.dart';
import 'package:stock_management/services/shop_scan/spoken_value.dart';

/// Answers the way shopkeepers give them: what was said, the question it
/// answers, then the price, the count and the buying price that should be
/// taken from it.
///
/// `-` is nothing, `5?` is taken but said back first, and `10/12` is offered as
/// a choice. Add a line here for every answer that goes wrong in a real shop.
const _answers = '''
# sizes are not prices or counts
tata chai dhai sau gram ek sau bees rupaye|price|120|-|-
पारले जी सौ ग्राम दस रुपये|price|10|-|-
100 gram wala 10 rupaye ka|price|10|-|-
ek litre wala ek sau pachaas ka|price|150|-|-
1 litre 150 rupees|price|150|-|-
पांच किलो वाला तीन सौ का|price|300|-|-
half litre pachees rupaye|price|25|-|-
aadha kilo tees rupaye|price|30|-|-
200 ml bees rupaye bees piece|price|20|20|-
# rate for loose goods
40 rupaye kilo|price|40|-|-
chalis rupaye kilo hai, pachees kilo hai|price|40|25|-
140 रुपये किलो|price|140|-|-
sau rupaye ka ek kilo|price|100|-|-
60 rupaye per kg|price|60|-|-
ek kilo saath rupaye|price|60|-|-
# several for one price
das ke do|price|5?|-|-
10 ke 2|price|5?|-|-
बीस के चार|price|5?|-|-
das rupaye ke teen|price|3.33?|-|-
ek rupaye ka ek|price|1|-|-
teen ka ek|price|3|-|-
do rupaye ka ek|price|2|-|-
paanch ka ek packet|price|5|-|-
sau rupaye darjan|price|8.33?|-|-
# corrections
bees nahi tees|price|30|-|-
बीस नहीं तीस रुपये|price|30|-|-
20 no 30|price|30|-|-
das rupaye, sorry, pandrah rupaye|price|15|-|-
pachaas, nahi nahi, saath rupaye|price|60|-|-
das packet nahi bees packet|count|-|20|-
# repeated words
das das rupaye|price|10|-|-
das rupaye das rupaye|price|10|-|-
paanch paanch wala|price|5|-|-
bees bees|count|-|20|-
# around a number
karib bees|count|-|20|-
lagbhag pachaas packet|count|-|50|-
das barah honge|count|-|10/12|-
bees pachees packet|count|-|20/25|-
do teen hai|count|-|2/3|-
# none left
khatam|count|-|0|-
khatam ho gaya|count|-|0|-
stock nahi hai|count|-|0|-
खत्म हो गया|count|-|0|-
abhi nahi hai|count|-|0|-
ek bhi nahi|count|-|0|-
out of stock|count|-|0|-
none left|count|-|0|-
koi nahi hai|count|-|0|-
nil|count|-|0|-
# english at a counter
one twenty|price|120|-|-
one ten|price|110|-|-
two fifteen|price|215|-|-
two fifty rupees|price|250|-|-
a hundred|price|100|-|-
a hundred and twenty|price|120|-|-
one hundred and five|price|105|-|-
a dozen|count|-|12|-
half dozen|count|-|6|-
half a dozen|count|-|6|-
two and a half dozen|count|-|30|-
five rupees fifty paise|price|5.5|-|-
paanch rupaye pachaas paise|price|5.5|-|-
पांच रुपये पचास पैसे|price|5.5|-|-
fifty paise|price|0.5|-|-
aath aane|price|0.5|-|-
its ten|price|10|-|-
around ten rupees|price|10|-|-
thirty five|price|35|-|-
three fifty|price|350|-|-
one thousand two hundred|price|1200|-|-
twelve hundred|price|1200|-|-
# packs in packs
do peti|count|-|2|-
do peti chaubees chaubees ki|count|-|48|-
paanch box baarah baarah piece ke|count|-|60|-
do carton, ek mein 24|count|-|48|-
2 box of 12|count|-|24|-
3 box 10 piece each|count|-|30|-
do darjan aur paanch|count|-|29|-
do darjan paanch|count|-|29|-
do packet aur bees packet|count|-|22|-
das upar bees neeche|count|-|30|-
das yahan paanch andar|count|-|15|-
# price, count, cost together
kharid aath, bech das|price|10|-|8
aath mein aata hai das mein bechte hain|price|10|-|8
8 ka kharida 10 ka bechta hu|price|10|-|8
आठ में आता है दस में बेचते हैं|price|10|-|8
MRP 20 hai hum 18 mein dete hain|price|18|-|-
MRP bees, bechte atharah|price|18|-|-
cost 80 selling 100 stock 20|price|100|20|80
rate 45 stock 12|price|45|12|-
das wala bees piece|price|10|20|-
दस वाला बीस पीस|price|10|20|-
das ka hai bees pade hain|price|10|20|-
daam das ginti bees|price|10|20|-
bees packet, das rupaye|price|10|20|-
पचास का है, तीन दर्जन|price|50|36|-
price ten quantity twenty|price|10|20|-
ten rupees each, twenty left|price|10|20|-
# single words the recogniser writes oddly
दस रु|price|10|-|-
दस रुपैया|price|10|-|-
Rs.10|price|10|-|-
Rs. 10/-|price|10|-|-
10/-|price|10|-|-
₹ 1,250.00|price|1250|-|-
10 rupay|price|10|-|-
10 rupiah|price|10|-|-
10 rupee|price|10|-|-
दस का|price|10|-|-
दस वाली|price|10|-|-
बारह पीस|count|-|12|-
बारा|count|-|12|-
पच्चीस|count|-|25|-
पचीस|count|-|25|-
उन्तीस|count|-|29|-
इकत्तीस|count|-|31|-
पैंतालिस|price|45|-|-
चालिस|price|40|-|-
छत्तीस|price|36|-|-
पन्द्रह रुपए|price|15|-|-
तीस रूपए|price|30|-|-
सौ रुपया|price|100|-|-
एक सौ दस|price|110|-|-
दो सौ पचास|price|250|-|-
साढ़े चार सौ|price|450|-|-
पौने दो सौ|price|175|-|-
सवा सौ|price|125|-|-
डेढ़ सौ रुपये|price|150|-|-
साढ़े पांच रुपये|price|5.5|-|-
डेढ़ दर्जन|count|-|18|-
हज़ार|price|1000|-|-
saade saat|price|7.5|-|-
sadhe saat sau|price|750|-|-
pauna sau|price|75|-|-
# more of the same
10 to 12 rupees|price|10/12|-|-
das ya barah|price|10/12|-|-
5-6 packet|count|-|5/6|-
three for ten rupees|price|3.33?|-|-
do for das|price|5?|-|-
do into chaubees|count|-|48|-
2 x 24|count|-|48|-
do box das packet|count|-|20?|-
do bori pachaas kilo ki|count|-|100|-
aashirvaad atta paanch kilo do sau assi rupaye das packet|price|280|10|-
dhai kilo|count|-|2/3|-
aata das kilo hai|count|-|10|-
das rupaye stock nahi hai|price|10|0|-
das rupaye khatam ho gaya|price|10|0|-
das nahi|price|-|-|-
bees|price|20|-|-
das bees|price|10|20|-
das, chaubees|price|10|24|-
pata nahi hai|count|-|-|-
nahi pata|count|-|-|-
nahi|count|-|-|-
1/2 dozen|count|-|6|-
stock 0|count|-|0|-
bees paanch|count|-|20|-
do sau gram wala, das ka|price|10|-|-
500 ml wali 40 ki|price|40|-|-
number 8 size, 250 rupaye|price|250|-|-
price 10|price|10|-|-
saat rupaye pachaas paisa|price|7.5|-|-
ek packet|count|-|1|-
sirf ek|count|-|1|-
ek hi bacha hai|count|-|1|-
paanch bache hain|count|-|5|-
total sau|count|-|100|-
# spelling
chaalees rupay|price|40|-|-
ट्वेंटी फाइव रुपीस|price|25|-|-
वन फिफ्टी|price|150|-|-
फिफ्टी रुपये|price|50|-|-
pachchees packet|count|-|25|-
पचासी|price|85|-|-
maloom nahi|count|-|-|-
baad me ginenge|count|-|-|-
# not numbers
i do not know|price|-|-|-
you can do it|price|-|-|-
how many do you have|count|-|-|-
do rupaye|price|2|-|-
do na|price|-|-|-
de do bhai|price|-|-|-
theek hai chalo|price|-|-|-
aur batao|price|-|-|-
chhodo ise|count|-|-|-
''';

/// What was said, what the photo showed, and the name to keep.
const _spokenNames = '''
इसका नाम मैगी है||Maggi
पारले जी||Parle-G
Parle G||Parle-G
यह पारले जी है दस रुपये||Parle-G
सर्फ एक्सेल||Surf Excel
कोलगेट||Colgate
लक्स साबुन||Lux Sabun
डेटॉल सोप||Dettol Soap
टाटा नमक||Tata Namak
क्लिनिक प्लस शैंपू||Clinic Plus Shampoo
हल्दीराम भुजिया||Haldiram Bhujia
कुरकुरे||Kurkure
थम्स अप||Thums Up
कोका कोला||Coca Cola
बिसलेरी||Bisleri
गुड डे बिस्कुट||Good Day Biscuit
अमूल बटर||Amul Butter
आशीर्वाद आटा||Aashirvaad Atta
फॉर्च्यून तेल||Fortune Tel
डेरी मिल्क||Dairy Milk
लाइफबॉय||Lifebuoy
विम बार||Vim Bar
हार्पिक||Harpic
पतंजलि शहद||Patanjali Shahad
क्लासमेट कॉपी||Classmate Copy
मैगी मसाला, चौदह रुपये, बीस पैकेट||Maggi Masala
iska naam Maggi hai||Maggi
yeh Good Day hai||Good Day
this is Surf Excel||Surf Excel
its called Lux soap||Lux Soap
name is Ghadi detergent||Ghadi Detergent
Maggi masala das rupaye do darjan||Maggi Masala
Colgate 100 gram||Colgate 100 gram
Fevikwik paanch rupaye ka||Fevikwik
मैगी|Maggi Masala Noodles|Maggi Masala Noodles
हाँ मैगी मसाला|Maggi Masala Noodles|Maggi Masala Noodles
नहीं यह यिप्पी है|Maggi Noodles|Yippee
चना दाल||Chana Dal
तूर दाल||Toor Dal
दो मिनट मैगी||Do Minute Maggi
तीन रोज़ चाय||Tin Rose Chai
गोरा साबुन||Gora Sabun
रामू अगरबत्ती||Ramu Agarbatti
''';

/// What was said, and what it asks to be done. `null` is an answer, or nothing.
const _spokenOrders = '''
haan|yes
haan sahi hai|yes
हाँ सही है|yes
yes correct|yes
ok|yes
theek hai|yes
हां जी|yes
bilkul sahi|yes
nahi|no
galat hai|no
no wrong|no
नहीं गलत है|no
nahi yeh galat hai|no
hatao|skip
hata do isko|skip
यह हटा दो|skip
skip|skip
agla|skip
nahi chahiye|skip
rehne do|skip
wapas|undo
peeche jao|undo
undo|undo
go back|undo
phir se bolo|repeat
kya bola|repeat
क्या कहा|repeat
say it again|repeat
ruko|stop
band karo|stop
बस|stop
stop|stop
pata nahi|later
baad mein|later
पता नहीं|later
i don't know|later
naam galat hai|fixName
name is wrong|fixName
नाम गलत है|fixName
daam galat hai|fixPrice
price wrong|fixPrice
दाम बदलो|fixPrice
daam|fixPrice
ginti galat hai|fixStock
stock wrong|fixStock
गिनती|fixStock
kharid daam galat|fixCost
das rupaye|null
nahi bees rupaye|null
do darjan|null
theek kar do|yes
khatam ho gaya|null
stock nahi hai|null
hello|null
|null
''';

Iterable<List<String>> _rows(String table) => table
    .split('\n')
    .where((line) => line.isNotEmpty && !line.startsWith('#'))
    .map((line) => line.split('|'));

String _figure(num? n) => n == null
    ? '-'
    : n == n.roundToDouble()
    ? '${n.round()}'
    : '$n';

void main() {
  group('an answer:', () {
    for (final [said, asked, price, count, cost] in _rows(_answers)) {
      test('"$said"', () {
        final got = readSpoken(said, asking: SpokenField.values.byName(asked));
        expect(
          [
            got.prices.isEmpty
                ? '${_figure(got.price)}${got.priceSure ? '' : '?'}'
                : got.prices.map(_figure).join('/'),
            got.counts.isEmpty
                ? '${_figure(got.count)}${got.countSure ? '' : '?'}'
                : got.counts.join('/'),
            _figure(got.cost),
          ],
          [price, count, cost],
        );
      });
    }
  });

  group('a name:', () {
    for (final [said, read, name] in _rows(_spokenNames)) {
      test('"$said"', () => expect(nameFrom(said, read: read), name));
    }
  });

  test('the server spells the same brands', () {
    final server = jsonDecode(
      File('rag_backend/known_brands.json').readAsStringSync(),
    );
    expect(knownBrands.toSet(), (server as List).toSet());
  });

  group('an order:', () {
    for (final [said, order] in _rows(_spokenOrders)) {
      test('"$said"', () => expect(readOrder(said)?.name ?? 'null', order));
    }
  });

  group('what the model heard is checked against the words', () {
    ShopScanItem heard(
      String said, {
      double? price,
      int? stock,
      double? mrp,
      bool sure = false,
    }) => checkedAgainstWords(
      ShopScanItem(
        id: '1',
        name: 'Tata Tea',
        said: said,
        mrp: mrp,
        price: price != null
            ? ScanValue(price, ScanSource.said, sure: sure)
            : mrp != null
            ? ScanValue(mrp, ScanSource.pack)
            : null,
        stock: stock == null
            ? null
            : ScanValue(stock, ScanSource.said, sure: sure),
      ),
    );

    test('both agree, so it need not be asked', () {
      final item = heard('दस रुपये, दो दर्जन', price: 10, stock: 24);
      expect(item.asks, isEmpty);
    });

    test('the size of the pack is not the stock', () {
      final item = heard(
        'ढाई सौ ग्राम, एक सौ बीस रुपये, दस पैकेट',
        price: 120,
        stock: 250,
        sure: true,
      );
      expect(item.price!.sure, isTrue);
      expect(item.stockChoices, [250, 10]);
      expect(item.asks, [ScanAsk.stock]);
    });

    test('boxes are counted by what is in them', () {
      final item = heard('do peti, ek mein chaubees', stock: 2, price: 5);
      expect(item.stockChoices, [2, 48]);
    });

    test('a number the model left out is filled in', () {
      final item = heard('das rupaye, bees packet');
      expect((item.price!.value, item.stock!.value), (10, 20));
      expect(item.asks, isEmpty);
    });

    test('what is said beats what is printed', () {
      final item = heard('MRP bees hai, atharah mein dete hain', mrp: 20);
      expect((item.price!.value, item.mrp), (18, 20));
    });

    test('none left is a count of nothing', () {
      expect(heard('das rupaye, khatam ho gaya').stock!.value, 0);
    });

    test('words without numbers change nothing', () {
      final item = heard('yeh wala accha hai', price: 10, sure: true);
      expect((item.price!.value, item.price!.sure), (10, true));
    });
  });
}
