import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/workspace_setup_plan.dart';
import 'package:stock_management/services/business_description_reader.dart';

void main() {
  test('recognises the kind of business', () {
    const said = {
      'I run a medical store in Pune': 'pharmacy',
      'kirana shop hai meri': 'kirana',
      'मेरी किराना दुकान है': 'kirana',
      'We sell sarees and readymade clothes': 'garments',
      'Mobile phone shop with accessories': 'electronics',
      'We are a distributor supplying FMCG to shops': 'wholesale',
      'Small factory, we make plastic buckets': 'manufacturing',
      'Two wheeler spare parts': 'auto_parts',
      'Fertilizer and seeds': 'agri',
      'I have a small shop': 'general_retail',
      'We rent out tents': 'other',
    };
    said.forEach((text, type) {
      expect(readBusinessDescription(text).preset.id, type, reason: text);
    });
  });

  test('picks up what they say they do', () {
    final plan = readBusinessDescription(
      'Mobile shop. We repair phones and some customers take udhaar.',
    );
    expect(plan.source, SetupSource.words);
    expect(plan.needs, containsAll(['repairs', 'credit', 'billing']));
    expect(plan.ask, isNot(contains('repairs')));
  });

  test('takes no for an answer, in English and Hinglish', () {
    for (final text in [
      'Kirana shop. We do not give credit.',
      "Kirana shop, I don't sell on credit",
      'Kirana hai, udhaar nahi dete',
    ]) {
      final plan = readBusinessDescription(text);
      expect(plan.needs, isNot(contains('credit')), reason: text);
      // Asking again would show it was not listening.
      expect(plan.ask, isNot(contains('credit')), reason: text);
    }
  });

  test('a card machine is not credit', () {
    final plan = readBusinessDescription('Toy shop, we take credit cards');
    expect(plan.needs, isNot(contains('credit')));
  });

  test('reads the details exactly as written', () {
    final details = readBusinessDescription(
      'My shop is called Sharma Medical in Pune. Call 98765 43210, '
      'gst 27abcde1234f1z5, mail sharma@gmail.com, upi sharma.med@okaxis',
    ).details;
    expect(details.businessName, 'Sharma Medical');
    expect(details.phone, '9876543210');
    expect(details.gstin, '27ABCDE1234F1Z5');
    expect(details.state, 'Maharashtra');
    expect(details.email, 'sharma@gmail.com');
    expect(details.upiId, 'sharma.med@okaxis');
  });

  test('ends a name where the sentence ends', () {
    String nameIn(String text) =>
        readBusinessDescription(text).details.businessName;
    expect(
      nameIn('Shop called Sharma Medical. We give udhaar.'),
      'Sharma Medical',
    );
    expect(
      nameIn('It is named A.K. Traders, near the station'),
      'A.K. Traders',
    );
    expect(nameIn('Meri dukaan ka naam Gupta Store hai'), 'Gupta Store');
    expect(nameIn('I sell shoes'), isEmpty);
  });

  test('an email address is not a UPI id', () {
    final details = readBusinessDescription(
      'Gift shop, write to hello@giftshop.in',
    ).details;
    expect(details.email, 'hello@giftshop.in');
    expect(details.upiId, isEmpty);
  });

  test('a name given at signup wins over one worked out', () {
    final plan = readBusinessDescription(
      'shop called New Look',
      businessName: 'Style Point',
    );
    expect(plan.details.businessName, 'Style Point');
  });

  test('several places to keep stock become places, and transfers', () {
    final plan = readBusinessDescription('Hardware business with 3 godowns');
    expect(plan.locations, ['Godown 1', 'Godown 2', 'Godown 3']);
    expect(plan.needs, contains('locations'));
  });

  test('still gives a usable setup when it understands nothing', () {
    final plan = readBusinessDescription('xyz');
    expect(plan.preset.id, 'other');
    expect(plan.needs, contains('billing'));
    expect(plan.locations, isNotEmpty);
    expect(plan.categories, isNotEmpty);
  });
}
