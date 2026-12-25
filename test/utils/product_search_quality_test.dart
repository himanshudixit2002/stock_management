/// What a shopkeeper types, and what they must be shown.
///
/// Six made-up shops. In each block `typed > Name` wants Name first,
/// `typed ~ Name` wants it in the first three (the words fit several), and
/// `typed ! ` wants nothing: the shop does not sell it.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/utils/product_search.dart';

/// `name|brand|category`, then a barcode or `-`, then stock.
const Map<String, String> _shops = {
  'kirana': '''
Maggi 2-Minute Noodles 70g|Nestle|Noodles|8901058000290
Maggi Masala-ae-Magic|Nestle|Masala
Yippee Noodles 60g|Sunfeast|Noodles
Parle-G Biscuit 800g|Parle|Biscuits|8901719100017
Parle Monaco 75g|Parle|Biscuits
Britannia Good Day Cashew|Britannia|Biscuits
Britannia Marie Gold|Britannia|Biscuits
Aashirvaad Atta 5kg|ITC|Staples
India Gate Basmati Rice 5kg|India Gate|Staples
Toor Dal 1kg||Staples
Moong Dal 1kg||Staples
Chana Dal 1kg||Staples
Sugar 1kg||Staples
Tata Salt 1kg|Tata|Staples|8904043901015
Fortune Sunflower Oil 1L|Fortune|Oils
Saffola Gold Oil 1L|Marico|Oils
Amul Ghee 500ml|Amul|Dairy
Amul Milk 1L|Amul|Dairy
Amul Butter 500g|Amul|Dairy
Mother Dairy Curd 400g|Mother Dairy|Dairy
Red Label Tea 500g|Brooke Bond|Beverages
Taj Mahal Tea 250g|Brooke Bond|Beverages
Nescafe Classic Coffee 50g|Nestle|Beverages
Thums Up 750ml|Coca Cola|Cold Drinks
Sprite 750ml|Coca Cola|Cold Drinks
Bisleri Water 1L|Bisleri|Cold Drinks
Surf Excel Detergent 1kg|HUL|Household
Ariel Matic 1kg|P&G|Household
Vim Bar 200g|HUL|Household
Colgate Strong Teeth 200g|Colgate|Personal Care
Dettol Soap 125g|Dettol|Personal Care
Lifebuoy Soap 100g|HUL|Personal Care
Clinic Plus Shampoo 175ml|HUL|Personal Care
Lays Magic Masala|PepsiCo|Snacks
Kurkure Masala Munch|PepsiCo|Snacks
Haldiram Aloo Bhujia 200g|Haldiram|Snacks
Cycle Agarbatti|Cycle|Pooja
Everest Garam Masala 100g|Everest|Masala
MDH Chana Masala 100g|MDH|Masala
Patanjali Honey 250g|Patanjali|Grocery
Kissan Mixed Fruit Jam 500g|Kissan|Grocery
Good Knight Refill|Godrej|Household
Catch Haldi Powder 200g|Catch|Masala
Everest Lal Mirch Powder 100g|Everest|Masala
Ship Matchbox|Ship|Household''',
  'medical': '''
Crocin Advance 500mg|GSK|Tablets
Dolo 650|Micro Labs|Tablets|8901234500017
Combiflam Tablet|Sanofi|Tablets
Digene Gel Mint 200ml|Abbott|Syrups
Digene Tablet Orange|Abbott|Tablets
Eno Lemon Sachet|GSK|Digestive
Vicks VapoRub 50ml|P&G|Balms
Moov Spray 80g|Reckitt|Pain Relief
Volini Gel 30g|Sun Pharma|Pain Relief
Volini Spray 40g|Sun Pharma|Pain Relief
Betadine Ointment 20g|Win Medicare|Ointments
Dettol Antiseptic Liquid 250ml|Reckitt|First Aid
Band Aid Strips|J&J|First Aid
Azithral 500 Tablet|Alembic|Tablets
Azithral 250 Tablet|Alembic|Tablets
Pan 40 Tablet|Alkem|Tablets
Pan D Capsule|Alkem|Capsules
Shelcal 500|Torrent|Supplements
Becosules Capsule|Pfizer|Capsules
Cetzine Tablet|GSK|Tablets
Himalaya Liv 52|Himalaya|Syrups
Dabur Chyawanprash 500g|Dabur|Ayurvedic
Revital H Capsule|Sun Pharma|Supplements
Accu Chek Test Strips|Roche|Devices
Hansaplast Cotton Roll|Beiersdorf|First Aid
Horlicks Classic Malt 500g|HUL|Nutrition
Benadryl Cough Syrup 100ml|J&J|Syrups
ORS Powder Lemon|FDC|Digestive
Digital Thermometer|Omron|Devices''',
  'mobile': '''
Samsung Galaxy A15 128GB|Samsung|Phones|8806095000016
Redmi Note 13 Pro|Xiaomi|Phones
Realme Narzo 60|Realme|Phones
Vivo Y28|Vivo|Phones
Oppo A78|Oppo|Phones
OnePlus Nord CE4|OnePlus|Phones
Boat Airdopes 141|boAt|Audio
Boat Rockerz 255|boAt|Audio
Noise ColorFit Pulse|Noise|Watches
Mi Power Bank 10000mAh|Xiaomi|Power
Ambrane Type C Cable 1m|Ambrane|Cables
Portronics Car Charger|Portronics|Chargers
Travel Charger 33W|Portronics|Chargers
Tempered Glass iPhone 13||Screen Guards
Tempered Glass iPhone 14||Screen Guards
Silicone Cover Redmi Note 13||Covers
Back Cover Samsung A14||Covers
JBL Go 3 Speaker|JBL|Audio
SanDisk Memory Card 64GB|SanDisk|Storage
SanDisk Memory Card 32GB|SanDisk|Storage
Zebronics Wired Mouse|Zebronics|Computer
Logitech Keyboard K120|Logitech|Computer
Syska LED Bulb 9W|Syska|Electrical
Duracell AA Battery|Duracell|Power
Selfie Stick||Accessories''',
  'clothes': '''
Raymond Formal Shirt White 40|Raymond|Shirts
Peter England Trouser Black 34|Peter England|Trousers
Levis Slim Jeans Blue 32|Levis|Jeans
Cotton Kurta Red L||Kurtas
Banarasi Silk Saree Maroon||Sarees
Chikankari Kurti Pink M||Kurtis
Jockey Vest White 95|Jockey|Innerwear
Lux Cozi Brief 90|Lux|Innerwear
Anarkali Suit Green XL||Suits
Rupa Thermal Set M|Rupa|Winter
Pashmina Shawl Beige||Winter
Khadi Nehru Jacket Navy|Khadi|Jackets
Leggings Black Free Size||Leggings
Dupatta Phulkari Yellow||Dupattas
Blue Cotton Shirt M||Shirts
Blue Cotton Shirt XL||Shirts
Black Denim Jeans 34||Jeans
Kids Frock Pink||Kids
Woolen Sweater Grey||Winter
Leather Belt Brown||Accessories
Sports Socks White||Accessories''',
  'hardware': '''
Asian Paints Apex White 20L|Asian Paints|Paints
Asian Paints Primer 1L|Asian Paints|Paints
Berger Weathercoat 10L|Berger|Paints
Fevicol SH 1kg|Pidilite|Adhesives|8901860010012
Fevicol SH 500g|Pidilite|Adhesives
Pidilite M Seal 100g|Pidilite|Adhesives
Ultratech Cement 50kg|Ultratech|Cement
Havells MCB 32A|Havells|Electrical
Anchor Switch 6A|Anchor|Electrical
Anchor Socket 16A|Anchor|Electrical
Finolex Wire 1.5mm|Finolex|Wires
Finolex Wire 2.5mm|Finolex|Wires
Supreme PVC Pipe 1 inch|Supreme|Pipes
Supreme PVC Elbow 1 inch|Supreme|Pipes
Hindware Tap Chrome|Hindware|Bathroom
Stanley Hammer 16oz|Stanley|Tools
Taparia Screwdriver Set|Taparia|Tools
Godrej Lock 7 Lever|Godrej|Locks
Philips Tube Light 20W|Philips|Electrical
Birla White Putty 40kg|Birla|Paints
Sandpaper 120 Grit||Tools
Wood Screw 2 inch||Fasteners
Iron Nails 3 inch||Fasteners
Measuring Tape 5m|Stanley|Tools
Hacksaw Blade||Tools''',
  'books': '''
The Power|Penguin|Fiction
Gone Girl|Orion|Fiction
One of Us Is Lying|Penguin|Fiction
The Midnight Library|Canongate|Fiction
It Ends with Us|Simon|Fiction
Rich Dad Poor Dad|Plata|Finance|9781612680194
Thinking, Fast and Slow|Penguin|Psychology
The Girl with the Dragon Tattoo|MacLehose|Fiction
Atomic Habits|Penguin|Self Help|9781847941831
The Hunger Games|Scholastic|Fiction
The Couple Next Door|Penguin|Fiction
Demon Slayer Vol. 1|Viz|Manga
Demon Slayer Vol. 2|Viz|Manga
Astrophysics for People in a Hurry|Norton|Science
Sapiens|Vintage|History
The Lean Startup|Crown|Business
Zero to One|Virgin|Business
Start with Why|Penguin|Business
Where the Crawdads Sing|Corsair|Fiction
Dot Grid Journal|Classmate|Stationery
Classmate Notebook 180 Pages|Classmate|Stationery
Natraj Pencil Box|Natraj|Stationery
Reynolds Ball Pen Blue|Reynolds|Stationery
Lamy Safari Fountain Pen|Lamy|Stationery
Apsara Eraser Pack|Apsara|Stationery''',
};

/// Kind of search, then `shop: typed > expected`.
const Map<String, String> _cases = {
  'full name': '''
kirana: Maggi 2-Minute Noodles 70g > Maggi 2-Minute Noodles 70g
kirana: parle-g biscuit 800g > Parle-G Biscuit 800g
kirana: tata salt 1kg > Tata Salt 1kg
kirana: amul butter 500g > Amul Butter 500g
kirana: thums up 750ml > Thums Up 750ml
kirana: kissan mixed fruit jam 500g > Kissan Mixed Fruit Jam 500g
medical: crocin advance 500mg > Crocin Advance 500mg
medical: azithral 250 tablet > Azithral 250 Tablet
medical: digene tablet orange > Digene Tablet Orange
mobile: boat rockerz 255 > Boat Rockerz 255
mobile: tempered glass iphone 14 > Tempered Glass iPhone 14
clothes: banarasi silk saree maroon > Banarasi Silk Saree Maroon
hardware: fevicol sh 500g > Fevicol SH 500g
hardware: finolex wire 2.5mm > Finolex Wire 2.5mm
books: thinking, fast and slow > Thinking, Fast and Slow
books: the power > The Power
books: demon slayer vol. 2 > Demon Slayer Vol. 2
books: one of us is lying > One of Us Is Lying''',
  'short name': '''
kirana: maggi noodles > Maggi 2-Minute Noodles 70g
kirana: good day > Britannia Good Day Cashew
kirana: marie gold > Britannia Marie Gold
kirana: basmati rice > India Gate Basmati Rice 5kg
kirana: surf excel > Surf Excel Detergent 1kg
kirana: aloo bhujia > Haldiram Aloo Bhujia 200g
kirana: red label > Red Label Tea 500g
kirana: taj mahal > Taj Mahal Tea 250g
kirana: toor dal > Toor Dal 1kg
medical: dolo > Dolo 650
medical: vaporub > Vicks VapoRub 50ml
medical: cough syrup > Benadryl Cough Syrup 100ml
medical: chyawanprash > Dabur Chyawanprash 500g
mobile: galaxy a15 > Samsung Galaxy A15 128GB
mobile: note 13 pro > Redmi Note 13 Pro
mobile: power bank > Mi Power Bank 10000mAh
mobile: memory card ~ SanDisk Memory Card 64GB
clothes: nehru jacket > Khadi Nehru Jacket Navy
clothes: formal shirt > Raymond Formal Shirt White 40
hardware: tube light > Philips Tube Light 20W
hardware: m seal > Pidilite M Seal 100g
books: rich dad > Rich Dad Poor Dad
books: midnight library > The Midnight Library
books: dragon tattoo > The Girl with the Dragon Tattoo''',
  'typing': '''
kirana: mag ~ Maggi 2-Minute Noodles 70g
kirana: aash > Aashirvaad Atta 5kg
kirana: brit ~ Britannia Good Day Cashew
kirana: amul but > Amul Butter 500g
kirana: ghe > Amul Ghee 500ml
kirana: tata sa > Tata Salt 1kg
kirana: col > Colgate Strong Teeth 200g
kirana: kurk > Kurkure Masala Munch
medical: cro > Crocin Advance 500mg
medical: beta > Betadine Ointment 20g
medical: azi ~ Azithral 500 Tablet
medical: thermo > Digital Thermometer
mobile: sams > Samsung Galaxy A15 128GB
mobile: oneplus no > OnePlus Nord CE4
mobile: logi > Logitech Keyboard K120
clothes: chik > Chikankari Kurti Pink M
clothes: pash > Pashmina Shawl Beige
hardware: ultra > Ultratech Cement 50kg
hardware: scre ~ Taparia Screwdriver Set
books: atom > Atomic Habits
books: sapi > Sapiens
books: hunger ga > The Hunger Games''',
  'slip': '''
kirana: magi noodles > Maggi 2-Minute Noodles 70g
kirana: britania marie > Britannia Marie Gold
kirana: colgte > Colgate Strong Teeth 200g
kirana: shampo > Clinic Plus Shampoo 175ml
kirana: detrgent > Surf Excel Detergent 1kg
kirana: nescfe coffee > Nescafe Classic Coffee 50g
kirana: biscit parle > Parle-G Biscuit 800g
medical: combiflem > Combiflam Tablet
medical: betadin > Betadine Ointment 20g
medical: thermomter > Digital Thermometer
medical: chyawanprsh > Dabur Chyawanprash 500g
mobile: samsng galxy > Samsung Galaxy A15 128GB
mobile: iphnoe 13 > Tempered Glass iPhone 13
mobile: keybaord > Logitech Keyboard K120
mobile: speker > JBL Go 3 Speaker
clothes: pashmna shawl > Pashmina Shawl Beige
clothes: trousr > Peter England Trouser Black 34
hardware: cemnt > Ultratech Cement 50kg
hardware: screwdrivr > Taparia Screwdriver Set
hardware: sandpapr > Sandpaper 120 Grit
books: astrophisics > Astrophysics for People in a Hurry
books: libary > The Midnight Library
books: atomic habbits > Atomic Habits''',
  'sound': '''
kirana: meggi ~ Maggi 2-Minute Noodles 70g
kirana: ashirwad > Aashirvaad Atta 5kg
kirana: ashirvad aata > Aashirvaad Atta 5kg
kirana: sirf excel > Surf Excel Detergent 1kg
kirana: kolgate > Colgate Strong Teeth 200g
kirana: detol sabun > Dettol Soap 125g
kirana: sprait > Sprite 750ml
kirana: lifeboy > Lifebuoy Soap 100g
kirana: kurkurey > Kurkure Masala Munch
kirana: bislery > Bisleri Water 1L
medical: krosin > Crocin Advance 500mg
medical: volinee gel > Volini Gel 30g
medical: viks > Vicks VapoRub 50ml
medical: azithrel 500 > Azithral 500 Tablet
mobile: samsang > Samsung Galaxy A15 128GB
mobile: lojitek > Logitech Keyboard K120
mobile: durasel > Duracell AA Battery
clothes: chikenkari > Chikankari Kurti Pink M
clothes: benarasi sari > Banarasi Silk Saree Maroon
hardware: fevikol ~ Fevicol SH 1kg
hardware: havels > Havells MCB 32A
hardware: filips > Philips Tube Light 20W
books: sapiyans > Sapiens''',
  'Hindi script': '''
kirana: मैगी ~ Maggi 2-Minute Noodles 70g
kirana: पारले जी > Parle-G Biscuit 800g
kirana: आशीर्वाद आटा > Aashirvaad Atta 5kg
kirana: चीनी > Sugar 1kg
kirana: नमक > Tata Salt 1kg
kirana: दूध > Amul Milk 1L
kirana: घी > Amul Ghee 500ml
kirana: मक्खन > Amul Butter 500g
kirana: अमूल बटर > Amul Butter 500g
kirana: तूर दाल > Toor Dal 1kg
kirana: हल्दी > Catch Haldi Powder 200g
kirana: कोलगेट > Colgate Strong Teeth 200g
kirana: डेटॉल साबुन > Dettol Soap 125g
kirana: चाय पत्ती ~ Red Label Tea 500g
medical: क्रोसिन > Crocin Advance 500mg
medical: डोलो > Dolo 650
mobile: सैमसंग > Samsung Galaxy A15 128GB
clothes: साड़ी > Banarasi Silk Saree Maroon
hardware: सीमेंट > Ultratech Cement 50kg
hardware: ताला > Godrej Lock 7 Lever
books: पेंसिल > Natraj Pencil Box''',
  'Hindi word': '''
kirana: cheeni > Sugar 1kg
kirana: chini 1kg > Sugar 1kg
kirana: namak > Tata Salt 1kg
kirana: doodh > Amul Milk 1L
kirana: chawal > India Gate Basmati Rice 5kg
kirana: tel ~ Fortune Sunflower Oil 1L
kirana: sabun ~ Dettol Soap 125g
kirana: dahi > Mother Dairy Curd 400g
kirana: makhan > Amul Butter 500g
kirana: shahad > Patanjali Honey 250g
kirana: chai patti ~ Red Label Tea 500g
kirana: paani > Bisleri Water 1L
kirana: machis > Ship Matchbox
kirana: agarbati > Cycle Agarbatti
medical: marham > Betadine Ointment 20g
medical: patti ~ Band Aid Strips
medical: rui > Hansaplast Cotton Roll
mobile: taar > Ambrane Type C Cable 1m
clothes: kameez ~ Raymond Formal Shirt White 40
clothes: moja > Sports Socks White
hardware: taala > Godrej Lock 7 Lever
hardware: hathoda > Stanley Hammer 16oz
hardware: keel > Iron Nails 3 inch
hardware: nal > Hindware Tap Chrome
books: kalam ~ Reynolds Ball Pen Blue
books: rabar > Apsara Eraser Pack''',
  'joined': '''
kirana: parleg > Parle-G Biscuit 800g
kirana: goodday > Britannia Good Day Cashew
kirana: thumsup > Thums Up 750ml
kirana: redlabel > Red Label Tea 500g
kirana: tajmahal > Taj Mahal Tea 250g
kirana: surfexcel > Surf Excel Detergent 1kg
kirana: goodknight > Good Knight Refill
medical: bandaid > Band Aid Strips
medical: vapo rub > Vicks VapoRub 50ml
medical: liv52 > Himalaya Liv 52
medical: dolo650 > Dolo 650
mobile: powerbank > Mi Power Bank 10000mAh
mobile: one plus > OnePlus Nord CE4
mobile: san disk 64gb > SanDisk Memory Card 64GB
clothes: nehrujacket > Khadi Nehru Jacket Navy
hardware: mseal > Pidilite M Seal 100g
hardware: tubelight > Philips Tube Light 20W
hardware: screw driver > Taparia Screwdriver Set
hardware: weather coat > Berger Weathercoat 10L
books: startup lean > The Lean Startup''',
  'size': '''
kirana: atta 5 kg > Aashirvaad Atta 5kg
kirana: salt 1 kg > Tata Salt 1kg
kirana: butter 500gm > Amul Butter 500g
kirana: ghee half litre > Amul Ghee 500ml
kirana: butter half kg > Amul Butter 500g
kirana: oil 1 litre ~ Fortune Sunflower Oil 1L
kirana: sprite 750 ml > Sprite 750ml
kirana: parle g 800 gram > Parle-G Biscuit 800g
medical: volini 30 gm > Volini Gel 30g
medical: azithral 250 > Azithral 250 Tablet
mobile: card 32 gb > SanDisk Memory Card 32GB
mobile: charger 33 watt > Travel Charger 33W
hardware: fevicol 1 kg > Fevicol SH 1kg
hardware: fevicol aadha kilo > Fevicol SH 500g
hardware: paint 20 ltr > Asian Paints Apex White 20L
hardware: wire 1.5 mm > Finolex Wire 1.5mm
hardware: cement 50 kilo > Ultratech Cement 50kg''',
  'brand only': '''
kirana: nestle ~ Maggi 2-Minute Noodles 70g
kirana: hul ~ Vim Bar 200g
kirana: pepsico ~ Lays Magic Masala
kirana: itc > Aashirvaad Atta 5kg
medical: sun pharma ~ Volini Gel 30g
medical: pfizer > Becosules Capsule
mobile: xiaomi ~ Redmi Note 13 Pro
mobile: ambrane > Ambrane Type C Cable 1m
clothes: jockey > Jockey Vest White 95
hardware: pidilite ~ Pidilite M Seal 100g
books: scholastic > The Hunger Games
books: lamy > Lamy Safari Fountain Pen''',
  'wrong order': '''
kirana: noodles maggi > Maggi 2-Minute Noodles 70g
kirana: 1kg sugar > Sugar 1kg
kirana: biscuit parle > Parle-G Biscuit 800g
kirana: masala garam > Everest Garam Masala 100g
medical: gel volini > Volini Gel 30g
medical: tablet combiflam > Combiflam Tablet
mobile: cable type c > Ambrane Type C Cable 1m
mobile: cover samsung > Back Cover Samsung A14
clothes: red kurta > Cotton Kurta Red L
clothes: white socks > Sports Socks White
hardware: pipe pvc > Supreme PVC Pipe 1 inch
hardware: white putty birla > Birla White Putty 40kg
books: games hunger > The Hunger Games''',
  'barcode': '''
kirana: 8901058000290 > Maggi 2-Minute Noodles 70g
kirana: 8904043901015 > Tata Salt 1kg
medical: 8901234500017 > Dolo 650
mobile: 8806095000016 > Samsung Galaxy A15 128GB
hardware: 890-186-0010012 > Fevicol SH 1kg
books: 9781612680194 > Rich Dad Poor Dad''',
};

const String _nothing = '''
kirana: pepsi
kirana: nutella
kirana: kelloggs
kirana: oreo
kirana: pampers
kirana: sensodyne
kirana: harpic
kirana: odonil
kirana: bournvita
kirana: maaza
kirana: frooti
kirana: limca
kirana: ketchup
kirana: vinegar
kirana: पेप्सी
kirana: 8901058000291
medical: disprin
medical: saridon
medical: burnol
medical: strepsils
medical: otrivin
medical: allegra
medical: nebulizer
mobile: nokia
mobile: motorola
mobile: playstation
mobile: printer
mobile: router
mobile: tripod
mobile: 8806095999999
clothes: blazer
clothes: tuxedo
clothes: lehenga
clothes: sherwani
clothes: gloves
clothes: raincoat
hardware: drill
hardware: grinder
hardware: ladder
hardware: bucket
hardware: plywood
hardware: varnish
books: harry potter
books: stapler
books: calculator''';

final _t = DateTime(2026, 1, 1);

final Map<String, List<ProductModel>> _catalogues = {
  for (final MapEntry(key: shop, value: rows) in _shops.entries)
    shop: [
      for (final (i, row) in rows.split('\n').indexed)
        ProductModel(
          id: '$shop-$i',
          name: row.split('|')[0],
          company: row.split('|')[1],
          categoryId: row.split('|')[2],
          categoryName: row.split('|')[2],
          barcode: row.split('|').length > 3 ? row.split('|')[3] : '',
          quantity: 5 + i % 20,
          createdAt: _t,
          updatedAt: _t,
        ),
    ],
};

/// "pepsi" is the start of PepsiCo, whose chips the kirana does sell, and a
/// brand is found while it is typed. They are listed as that company's.
const Set<String> _startOfABrand = {'pepsi', 'पेप्सी'};

List<RankedProductSearchItem> _search(String shop, String typed) =>
    searchProductsRanked(_catalogues[shop]!, typed);

void main() {
  test('finds what was meant', () {
    var total = 0, right = 0;
    final report = <String>[];
    final wrong = <String>[];
    for (final MapEntry(key: kind, value: lines) in _cases.entries) {
      var n = 0, ok = 0;
      for (final line in lines.split('\n')) {
        final m = RegExp(r'^(\w+): (.+) ([>~]) (.+)$').firstMatch(line)!;
        final [shop, typed, how, want] = [m[1]!, m[2]!, m[3]!, m[4]!];
        expect(
          _catalogues[shop]!.any((p) => p.name == want),
          isTrue,
          reason: 'no such product: $want',
        );
        final got = [for (final r in _search(shop, typed)) r.product.name];
        n++;
        if (got.take(how == '>' ? 1 : 3).contains(want)) {
          ok++;
        } else {
          wrong.add('$shop: $typed $how $want  got ${got.take(3).toList()}');
        }
      }
      total += n;
      right += ok;
      report.add('$kind: $ok/$n');
    }
    // ignore: avoid_print
    print('${report.join('\n')}\nTOTAL $right/$total\n${wrong.join('\n')}');
    expect(total, greaterThanOrEqualTo(200));
    expect(right / total, greaterThanOrEqualTo(0.95));
  });

  test('invents nothing for what the shop does not sell', () {
    final guessed = <String>[];
    final lines = _nothing.split('\n');
    for (final line in lines) {
      final [shop, typed] = line.split(': ');
      final got = _search(shop, typed);
      // A list that says it holds only some of the words is not a claim.
      if (got.isNotEmpty &&
          got.first.matchHint != 'Some words' &&
          !(_startOfABrand.contains(typed) &&
              got.every((r) => r.matchHint == 'Company'))) {
        guessed.add('$typed -> ${got.first.product.name}');
      }
    }
    // ignore: avoid_print
    print(
      'NOTHING ${lines.length - guessed.length}/${lines.length}\n'
      '${guessed.join('\n')}',
    );
    expect(lines.length, greaterThanOrEqualTo(30));
    expect(guessed, isEmpty);
  });
}
