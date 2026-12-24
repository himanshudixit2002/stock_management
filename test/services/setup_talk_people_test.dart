import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/shop_options.dart';
import 'package:stock_management/services/setup_talk.dart';

import '../helpers/firebase_test_setup.dart';
import '../helpers/pretend_shop.dart';

/// What shop owners really type and say, and what they mean by it.
///
/// The one thing that must never happen is the opposite of what was meant: "we
/// have no GST number" once turned GST on. Not being sure is fine. Then it is
/// asked again, or the assistant is.
const _yesOrNo = <String, Map<String, bool>>{
  'counter': {
    'we have a counter': true,
    'we have no counter, only online': false,
    'counter nahi hai': false,
    'yes people come to shop': true,
    'we dont have counter, only delivery': false,
    'haan dukaan pe aate hain': true,
  },
  'credit': {
    'yes we do': true,
    'haan dete hain': true,
    'udhaar chalu hai': true,
    'we give credit but not to all': true,
    'credit band mat karo': true,
    'udhaar band nahi hai': true,
    'na ji': false,
    'no we dont': false,
    'we sell only cash, not on credit': false,
    'we take only cash, no udhaar': false,
    'we give no credit': false,
    'we have stopped credit': false,
    'udhaar shuru nahi karna': false,
    'udhaar chahiye nahi': false,
    'udhaar nahi dete': false,
    'उधार चालू नहीं है': false,
    'we sell on credit, no problem': true,
    'we have khata for 50 people': true,
    'we have no khata': false,
    'only cash, we have no udhaar': false,
    'we use only cash not credit': false,
    'udhaar shuru nahi kiya abhi': false,
    'no we take cash only, credit not allowed': false,
    'credit not allowed': false,
    'no we dont give credit': false,
    'we do not sell on credit': false,
    'no credit': false,
    'udhaar bilkul nahi': false,
    'hum udhaar nahi dete': false,
    'yes some customers take udhaar': true,
    'udhaar dete hain': true,
    'we have many credit customers': true,
    'yes we give credit': true,
  },
  'gst': {
    'yes we charge gst': true,
    'we have gst': true,
    'nhi': false,
    'we have no GST number': false,
    'we have not registered for gst': false,
    'gst chalu nahi hai': false,
    'abhi gst shuru nahi kiya': false,
    "don't turn on gst": false,
    'जीएसटी चालू नहीं है': false,
    'ना जी': false,
    "we don't charge gst": false,
    'we dont want gst on bill': false,
    'gst number nahi hai': false,
    'we have gst number': true,
    'yes we have GST number': true,
    'no we have not GST': false,
    'gst registration nahi hai': false,
    'we use composition, no gst on bill': false,
    'we have applied for gst, not yet got': false,
    'gst lagana shuru nahi kiya': false,
    'i want bill without gst': false,
    'we need bills without gst': false,
    'gst chahiye': true,
    'mujhe gst nahi chahiye': false,
    'we do not charge gst': false,
    'we are not in gst': false,
    'gst nahi hai': false,
    'gst ki zaroorat nahi': false,
    'no we dont charge gst': false,
    'no we do not have gst': false,
    'nahi gst nahi hai': false,
    'yes we have gst number': true,
    'we are registered for gst': true,
  },
  'orders': {
    'we do home delivery': true,
    'we do not have shop, only home delivery': true,
    'we do no home delivery': false,
    'delivery start nahi ki': false,
    'home delivery chalu hai': true,
    'home delivery band hai': false,
    'we do not deliver': false,
    'we do not take orders': false,
    'no delivery': false,
  },
  'quotes': {
    'we give no quotation': false,
    'we give quotation': true,
    'we give estimate on paper': true,
    'quotation dene ki zaroorat nahi': false,
    'we do not give quotations': false,
  },
  'suppliers': {
    'we have no fixed supplier': false,
    'we have 5 suppliers': true,
    'we buy from market, we have no supplier': false,
    'we dont order, supplier comes himself': false,
    'we do not order from suppliers': false,
    'we do not have suppliers': false,
    'we have 3 suppliers': true,
  },
  'expiry': {
    'we have no expiry items': false,
    'we sell hardware, no expiry': false,
    'we have no expiry, we sell hardware': false,
    'we sell clothes so no expiry date': false,
    'expiry chalu mat karo': false,
    'our products do not expire': false,
    'no expiry': false,
    'yes we sell medicines with expiry date': true,
  },
  'barcode': {
    'we have no barcode': false,
    'we sell loose items, no barcode': false,
    'barcode chahiye nahi': false,
    'we have barcode on some': true,
    'we have no scanner': false,
    'we do not use, we have no scanner': false,
    'barcode machine nahi hai': false,
    'we want barcode but no machine': true,
    'we do not scan': false,
    'we do not use barcode': false,
    'no barcodes on my products': false,
    'most items have barcode': true,
    'we want to scan barcodes': true,
    'some have barcode, some do not': true,
  },
  'locations': {
    'we have only one shop, no godown': false,
    'we have only one godown': false,
    'we have 2 godown': true,
    'we have no godown': false,
    'we have only shop no warehouse': false,
    'we sell from one shop, godown nahi hai': false,
    'i want only one place, no branch': false,
    'only one place': false,
    'we have one shop only': false,
    'we have shop and godown': true,
    'we have two shops and one godown': true,
  },
  'wastage': {
    'we have no damage': false,
    'we sell iron items, no wastage': false,
    'we have little damage': true,
  },
  'repairs': {
    'we repair phones, we do not sell': true,
    'we sell only, no repair': false,
    'we only do repair, we dont sell anything': true,
    'we do no repairing': false,
    'we also repair': true,
    'we do not repair': false,
    'we dont repair': false,
    'hum repair nahi karte': false,
    'no repairing': false,
    'yes we repair mobiles': true,
    'we do repair': true,
    'haan repair karte hain': true,
  },
  'variants': {
    'we have no sizes': false,
    'we sell shirts in all sizes': true,
    'we have one size only': false,
    'we sell grocery so no sizes': false,
    'we do not have sizes': false,
  },
  'serials': {
    'we give no warranty': false,
    'we sell only covers, no warranty': false,
    'we give 1 year warranty': true,
    'we give no guarantee': false,
    'we do not track serial numbers': false,
    'we give warranty on mobiles': true,
  },
  'profit': {
    'i want to see profit': true,
    'yes but dont show profit to staff': true,
    'show profit': true,
    'we want profit but hide from staff': true,
    'i do not want to see profit': false,
    'yes show me profit': true,
  },
  'expenses': {
    'we have own shop so no rent': false,
    'we have no rent, own shop': false,
    'yes rent and salary': true,
    'i want to write rent': true,
    'i do not want to write expenses': false,
    'we do not pay rent': false,
  },
  'commission': {
    'we give no commission': false,
    'we have no salesman': false,
    'we give 2% commission': true,
    'we have salesman but no commission': false,
    'we do not pay commission': false,
    'no commission': false,
    'we give commission to salesman': true,
  },
  'till_shifts': {
    'we have no cashier': false,
    'we have one cashier no shift': false,
    'we do not have shifts': false,
    'we have two shifts': true,
  },
  'price_lists': {
    'we give same price to all, no special price': false,
    'we give special price to regular customers': true,
    'we have no wholesale price': false,
    'no special prices': false,
  },
  'sell.roundOff': {
    'i want exact amount, no round off': false,
    'i want round off': true,
    'we use round off': true,
    'we use no round off': false,
    'do not round off': false,
    'yes round off': true,
  },
  'phone.hideAmounts': {
    'hide my sales': true,
    "don't hide my sales": false,
    'dont hide my sales': false,
    'no need to hide sales': false,
    'i want to hide sales': true,
    'dont hide profit': false,
    'hide sales mat karo': false,
    'yes hide my profit': true,
  },
  'manufacturing': {
    'we have no production': false,
    'we do manufacturing': true,
    'we sell ready items, no manufacturing': false,
    'we do not manufacture': false,
  },
  'approvals': {'we have no staff so no approval': false},
  'reserve': {
    'we do not hold': false,
    'we do no booking': false,
    'we take advance booking': true,
    'we do not hold stock': false,
  },
  'recurring': {
    'we have no monthly bill': false,
    'we send every month': true,
    'no monthly bills': false,
  },
  'counting': {
    'we do stock taking every month': true,
    'we have no time for stock count': false,
    'we do not count stock': false,
  },
  'gst.inside': {
    'we have no gst inside': false,
    'we sell on mrp, gst inclusive': true,
    'we sell without gst inside': false,
    'price does not have gst inside': false,
  },
  'sell.discounts': {
    'we give no discount': false,
    'we sell on fixed price, no discount': false,
  },
};

/// Words that mean "not now", which must not be kept as a no.
const _wait = [
  'ruko bhai', 'abhi rehne do', 'galat', 'cancel', 'pakka nahi', //
  'abhi mat karo', 'baad me bataunga', 'kal dekhte hain', 'not decided yet',
];

/// By the open question: what is typed, and what is saved. Null is nothing.
const _typed = <String, Map<String, Object?>>{
  'shop.name': {
    'later please': null,
    'i will tell you later': null,
    'abhi nahi pata': null,
    'not decided yet': null,
    'I want to turn off barcode': null,
    'Change Boutique': 'Change Boutique',
    'OK Store': 'OK Store',
    'Haan Ji Dhaba': 'Haan Ji Dhaba',
    'Yes Mart': 'Yes Mart',
    'Later Cafe': 'Later Cafe',
    'Skip The Line': 'Skip The Line',
    'Next Level Gym': 'Next Level Gym',
    'Sab Sasta Hai': 'Sab Sasta Hai',
    'No Name Store': 'No Name Store',
    'Remove Stain Dry Clean': 'Remove Stain Dry Clean',
    'Make My Cake': 'Make My Cake',
    'Undo Salon': 'Undo Salon',
    'Sharma Kirana Store': 'Sharma Kirana Store',
    'My shop name is Sharma Store': 'Sharma Store',
    'dukaan ka naam Sharma Store hai': 'Sharma Store',
    'meri dukaan ka naam Sharma Store hai': 'Sharma Store',
    'my shop is Sharma Store': 'Sharma Store',
    'मेरी दुकान का नाम शर्मा स्टोर है': 'शर्मा स्टोर',
    'Phone Zone': 'Phone Zone',
    'Stop and Shop': 'Stop and Shop',
    'Ask me later': null,
    'skip karo': null,
    'next question': null,
    'baad me bataunga': null,
    'nahi pata': null,
    'yes': null,
    'ok': null,
    'nhi': null,
    'go back': null,
    'free hai kya': null,
    'ye kyu chahiye': null,
    'hindi me bolo': null,
    "I don't understand": null,
    'gst 18%': null,
    'turn on expiry': null,
  },
  'shop.address': {
    'address is same as before': null,
    'address is wrong': null,
    'shop address is not showing on bill': null,
    'Address - MG Road Pune': 'MG Road Pune',
    'Near Skip Tower, Pune': 'Near Skip Tower, Pune',
    'Shop 4, Market Road, Pune 411001': 'Shop 4, Market Road, Pune 411001',
    'My shop is in Karol Bagh, Delhi': 'Karol Bagh, Delhi',
    'Opposite State Bank - MG Road, Indore':
        'Opposite State Bank - MG Road, Indore',
    'Shop 12, Mobile Phone Market, Karol Bagh 110005':
        'Shop 12, Mobile Phone Market, Karol Bagh 110005',
    'phone number galat hai': null,
    'change my shop name': null,
    'shop name is wrong': null,
    'ask me later': null,
  },
  'shop.phone': {
    'call 98200 12345 or 98765 43210': '98200 12345, 98765 43210',
    '9820012345 (Ramesh) 9876543210 (Suresh)': '9820012345, 9876543210',
    'Shop 4 98200 12345': '98200 12345',
    '98200 123': null,
    '2345678': '2345678',
    '98200 12345': '98200 12345',
    '+91 98200 12345': '+91 98200 12345',
    'mera number 9820012345 hai': '9820012345',
    '9820012345 10am to 9pm': '9820012345',
    'Shop 4, 9820012345': '9820012345',
    '022-2345678': '022-2345678',
    'ask me later': null,
  },
  'gst.number': {
    'mera gst number 27AAPFU0939F1ZV hai': '27AAPFU0939F1ZV',
    '27AAPFU0939F1Z': null,
  },
  'pay.upi': {
    'sharma@okaxis': 'sharma@okaxis',
    '9820012345@ybl': '9820012345@ybl',
    'my upi is sharma@okaxis.': 'sharma@okaxis',
    'sharma.store@gmail.com': null,
    'my upi is sharma@gmail.com': null,
    '9820012345': null,
  },
  'numbers.bill.next': {
    '241': '241',
    'INV-0241': '0241',
    '2026-27/101': null,
    '26-27/0101': null,
    'last was 240 so 241': null,
    '1 se 100': null,
  },
  'bill.lastLine': {
    'Change within 7 days': 'Change within 7 days',
    'No change after 7 days': 'No change after 7 days',
    'Buy now pay later': 'Buy now pay later',
    'Goods once sold can not be changed': 'Goods once sold can not be changed',
    'Thank you ji': 'Thank you ji',
    'We change goods in 3 days': 'We change goods in 3 days',
    'Do not remove the tag': 'Do not remove the tag',
    'See you later': 'See you later',
    'Change only with bill': 'Change only with bill',
    'Same day delivery': 'Same day delivery',
    'No exchange, no return': 'No exchange, no return',
    'Wrong item? Call us in 2 days': 'Wrong item? Call us in 2 days',
    'Dhanyavaad, phir aaiye': 'Dhanyavaad, phir aaiye',
    'Thank you, visit again': 'Thank you, visit again',
    'Udhaar band hai': 'Udhaar band hai',
    'yes': null,
    'ok': null,
    'theek hai': null,
    'same': null,
    'keep it': null,
    'no change': null,
  },
  'stock.brands': {
    'Amul, Parle': ['Amul', 'Parle'],
    'Amul and Parle': ['Amul', 'Parle'],
    'Black & Decker': ['Black & Decker'],
    'Johnson & Johnson': ['Johnson & Johnson'],
    'Johnson and Johnson': ['Johnson & Johnson'],
    'add Amul': ['Amul'],
    'remove Amul': null,
    'ask me later': null,
  },
  'stock.categories': {
    'Change purse': ['Change purse'],
    'Stain remover': ['Stain remover'],
    'remove snacks': null,
    'Snacks hatao': null,
    'ok': null,
  },
  'sell.creditDays': {
    '1 month': 30,
    'ek mahina': 30,
    '2 hafte': 14,
    '30 days month end': 30,
    'maine 15 din diye hain': 15,
    'agle mahine ki 5 tarikh tak': null,
    '20 rupees': null,
  },
  'bank.account': {
    '1234 5678 90': '1234567890',
    'SBI 1234567890 branch 0456': '1234567890',
  },
  'phone.theme': {
    'dark': 'dark',
    'not dark': null,
    "I don't like dark": null,
    'dark nahi': null,
  },
  'phone.textSize': {'make it very big': 'bigger', 'very big': 'bigger'},
  'stock.expiryDays': {
    'ek mahina': 30,
    '1 month': 30,
    '7 din pehle': 7,
    'pandrah din': null,
  },
  'stock.lowLimit': {
    'when 5 left': 5,
    '2 dozen': 24,
    'do dozen': 24,
    'ek darjan': 12,
    '2 days before it finishes': null,
  },
  'gst.costInside': {
    'haan': true,
    'nahi': false,
    'with gst': true,
    'without gst': false,
    'without': false,
  },
  'sell.beyondStock': {'yes sell it': true, 'no stop me': false},
  'gst.inside': {'yes it is inside': true, 'no it is added': false},
};

/// Orders with no question open, and what stands on the card. Nothing is as good
/// as asking again.
const _orders = <String, String>{
  'I want to turn off barcode': '[barcode = false]',
  'we want to stop credit': '[credit = false]',
  'we have stopped credit': '[credit = false]',
  'i want to remove gst': '[gst = false]',
  'i want to hide my sales': '[phone.hideAmounts = true]',
  'please stop udhaar': '[credit = false]',
  'I do not want barcode': '[barcode = false]',
  'stop discount on bill': '[sell.discounts = false]',
  'stop expiry alert': '[alert.batch_expiring = false]',
  'we sell medicine so turn on expiry': '[expiry = true]',
  'turn off gst on credit bills': '[]',
  'we have applied for gst': '[]',
  'not dark': '[]',
  'bank is closed today': '[]',
  'gst off on this bill': '[]',
};

/// Said to Nova about the shop's day, and none of it about its settings.
const _notSettings = [
  'GST of Tata Salt 5%', 'Tata Salt GST 5%', 'stop bill 24', //
  'remove bill 24', 'remove invoice 24', 'hide bill 24', 'bill 24 hatao',
  'delete bill 24', 'cancel bill 24', 'remove order 12', 'remove quotation 7',
  'remove expense 500', 'remove rent 5000', 'remove salary 8000',
  'remove credit 500', 'remove batch 12', 'remove size 8', 'remove supplier',
  'show me light bill expense', 'light bill 1200', 'turn off fan sale',
  'dark chocolate', 'bill number 24', 'show bill number 60',
  'signature is missing on the bill', 'footer is not printing',
  'shop address is not showing on bill', 'address is wrong',
  'shop name is wrong', 'currency is wrong', 'bank is closed today',
  'stop credit to Ravi', 'credit 500', 'phone case', 'big size shirts',
  'low stock items', 'new stock 20',
];

void main() {
  setUpAll(setupFirebaseForTests);

  Future<PretendShop> grocer(Set<String> needs) =>
      PretendShop.open(needs: needs, settings: {'shopType': 'kirana'});

  test('never the opposite of what was meant, and mostly understood', () async {
    var understood = 0;
    var all = 0;
    for (final MapEntry(key: id, value: said) in _yesOrNo.entries) {
      final shop = await grocer({
        'billing',
        if (id == 'till_shifts') 'counter',
      });
      for (final MapEntry(key: line, value: want) in said.entries) {
        all++;
        final heard = SetupTalk(
          shop.now,
        ).hear(line, asking: ShopOptions.byId(id));
        if (heard case HeardAnswer(:final value)) {
          expect(value, want, reason: '$id: $line');
          understood++;
        }
        expect(heard, isNot(isA<HeardStop>()), reason: line);
        if (heard case HeardChanges(:final changes)) {
          for (final change in changes) {
            if (change.option.id == id) {
              expect(change.value, want, reason: '$id: $line');
            }
          }
        }
      }
    }
    expect(understood / all, greaterThan(.85), reason: '$understood of $all');
  });

  // Each of these was once taken for an order, or for an answer. There is more in
  // them than the phone can read, so the assistant is asked, and without one it is
  // only shown.
  test('more in the line than it can read is only a guess', () async {
    final shop = await grocer({
      'billing', 'counter', 'credit', 'gst', 'variants', //
    });
    for (final (asking, line) in [
      ('', 'padosi bol raha tha gst band ho gaya sarkar ne'),
      ('gst', 'padosi bol raha tha gst band ho gaya sarkar ne'),
      ('', 'stop GST on medicines under 5 slab, they are now nil'),
      ('', 'size wala band, color hi aata hai'),
      ('', 'mujhe kuch nahi chahiye bas bill banana hai'),
      ('', 'gst 12 karo aur rate me shamil rakho'),
      ('', 'turn off gst for Sharma Traders'),
      ('', 'dont charge gst on exports'),
      ('sell.creditDays', 'salary ke agle din matlab 1 tarikh ko'),
      ('', 'udhaar band karo lekin purane logo ka hisab rehna chahiye'),
      ('', 'umm woh bill ka number na paanch sau ek se chalu karna hai'),
      ('sell.creditDays', 'pehle 300 tha ab kam kar rahe hain dekho'),
    ]) {
      final heard = SetupTalk(
        shop.now,
      ).hear(line, asking: asking.isEmpty ? null : ShopOptions.byId(asking));
      expect(
        heard,
        anyOf(isA<HeardGuess>(), isA<HeardNothing>()),
        reason: '$asking: $line',
      );
    }
    // A UPI ID or an address is never handed on, however long the line.
    for (final line in [
      'my upi is verma@okaxis please print it on every bill from now on',
      'change the address to 12 Nehru Road opposite State Bank Pune',
    ]) {
      expect(SetupTalk(shop.now).hear(line), isA<HeardChanges>(), reason: line);
    }
  });

  test('an order is an order, however it is put', () async {
    final shop = await grocer({'billing', 'counter', 'credit', 'gst'});
    for (final MapEntry(key: line, value: want) in _orders.entries) {
      expect('${SetupTalk(shop.now).changesIn(line)}', want, reason: line);
    }
  });

  test('"wait" is no "no"', () async {
    final shop = await grocer({'billing'});
    for (final line in _wait) {
      expect(
        SetupTalk(shop.now).hear(line, asking: ShopOptions.byId('gst')),
        isA<HeardSkip>(),
        reason: line,
      );
    }
  });

  test('only what is meant for it is saved', () async {
    final shop = await grocer({'billing', 'counter', 'credit', 'gst'});
    for (final MapEntry(key: id, value: said) in _typed.entries) {
      for (final MapEntry(key: line, value: want) in said.entries) {
        final heard = SetupTalk(
          shop.now,
        ).hear(line, asking: ShopOptions.byId(id));
        final saved = heard is HeardAnswer ? heard.value : null;
        expect(saved, want, reason: '$id: $line');
      }
    }
  });

  test('a line about a bill, a product or a person is not for here', () async {
    final shop = await PretendShop.open(
      needs: {
        'billing', 'counter', 'credit', 'gst', 'suppliers', 'expiry', //
        'expenses', 'orders', 'quotes', 'variants',
      },
      settings: {
        'billing': {
          'billingEnabled': true,
          'enableTax': true,
          'nextInvoiceNumber': 57,
          'defaultTaxRate': 18,
          'businessName': 'Sharma Store',
          'businessPhone': '98000 00000',
          'businessAddress': 'Shop 4, Market Road',
        },
      },
    );
    for (final line in _notSettings) {
      expect(SetupTalk(shop.now).onlyChangesIn(line), isEmpty, reason: line);
    }
    // These are.
    for (final line in [
      'stop credit',
      'hide my sales',
      'gst 5%',
      'dark mode',
    ]) {
      expect(SetupTalk(shop.now).onlyChangesIn(line), isNotEmpty, reason: line);
    }
  });

  test('"remove GST from the bill" leaves the bills alone', () async {
    final shop = await grocer({'billing', 'counter', 'credit', 'gst'});
    for (final line in [
      'remove gst from bill', 'turn off gst on bill', 'bill se gst hatao', //
    ]) {
      expect(
        '${SetupTalk(shop.now).changesIn(line)}',
        '[gst = false]',
        reason: line,
      );
    }
  });
}
