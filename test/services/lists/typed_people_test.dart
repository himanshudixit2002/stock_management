import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/services/lists/list_reader.dart';
import 'package:stock_management/services/lists/typed_people.dart';
import 'package:stock_management/utils/product_look.dart';

void main() {
  /// 'they' owe, 'we' owe, or 'open': the usual way for whoever it is.
  String side(ListPerson p) => switch (p.theyOwe) {
    true => 'they',
    false => 'we',
    null => p.stillOpen ? 'open' : '',
  };

  test('a line of the khata, as people write it', () {
    for (final (line, name, phone, amount, who, minus) in [
      ('ramesh 450', 'Ramesh', '', 450.0, '', false),
      ('Ramesh Kumar - 450', 'Ramesh Kumar', '', 450.0, '', false),
      ('Ramesh -450', 'Ramesh', '', 450.0, '', true),
      ('gupta ji 1200 dena', 'Gupta Ji', '', 1200.0, 'we', false),
      ('Meena 300 baki', 'Meena', '', 300.0, 'open', false),
      (
        'Meena Stores Rs. 1,250/- udhar',
        'Meena Stores',
        '',
        1250.0,
        'open',
        false,
      ),
      ('suresh 98111 22233 300', 'Suresh', '9811122233', 300.0, '', false),
      (
        'Suresh +91 98111-22233 : 1,20,000',
        'Suresh',
        '9811122233',
        120000.0,
        '',
        false,
      ),
      ('Anil 9811122233', 'Anil', '9811122233', 0.0, '', false),
      ('3. Sunil 90.50 Dr', 'Sunil', '', 90.5, 'they', false),
      ('• Kamla devi: ₹80 advance', 'Kamla devi', '', 80.0, 'we', false),
      ('रमेश 450 बाकी', 'रमेश', '', 450.0, 'open', false),
      ('गुप्ता जी १२०० देना है', 'गुप्ता जी', '', 1200.0, 'we', false),
      ('[25/12, 10:31 am] Asha: Ramesh 450', 'Ramesh', '', 450.0, '', false),
      ('Ramesh 450 (12 Nov)', 'Ramesh', '', 450.0, '', false),
      ('ramesh se 450 lena hai', 'Ramesh', '', 450.0, 'they', false),
      ('Just a name', 'Just a name', '', 0.0, '', false),
      // The small words around it.
      ('Gupta Agency 5600 dene hain', 'Gupta Agency', '', 5600.0, 'we', false),
      ('gupta ko 500 dene he', 'Gupta', '', 500.0, 'we', false),
      ('ramesh 450 dena h', 'Ramesh', '', 450.0, 'we', false),
      ('ramesh se 450 lene the', 'Ramesh', '', 450.0, 'they', false),
      ('ramesh ka 450 tha', 'Ramesh', '', 450.0, '', false),
      ('sunil 90 rupay', 'Sunil', '', 90.0, '', false),
      ('sunil 90 rupaye only', 'Sunil', '', 90.0, '', false),
      ('sunil 90 rupiya baki hai', 'Sunil', '', 90.0, 'open', false),
      ('sunil 90 rupees only/-', 'Sunil', '', 90.0, '', false),
      ('Sunil Rs 90 abhi tak baki', 'Sunil', '', 90.0, 'open', false),
      ('Meena 300 abhi bhi baki hai', 'Meena', '', 300.0, 'open', false),
      ('Meena total 300', 'Meena', '', 300.0, '', false),
      ('purana baki Meena 300', 'Meena', '', 300.0, 'open', false),
      ('Meena old balance 300', 'Meena', '', 300.0, '', false),
      ('Meena 300 pichla', 'Meena', '', 300.0, '', false),
      ('sirf meena 300', 'Meena', '', 300.0, '', false),
      ('aur meena bhi 300', 'Meena', '', 300.0, '', false),
      ('mujhe gupta ko 500 dena hai', 'Gupta', '', 500.0, 'we', false),
      ('I owe Gupta 500', 'Gupta', '', 500.0, 'we', false),
      ('मीना से ३०० रुपये लेने हैं', 'मीना', '', 300.0, 'they', false),
      (
        'सुनील का कुल ९० रुपए अभी तक बाक़ी है',
        'सुनील',
        '',
        90.0,
        'open',
        false,
      ),
      ('सिर्फ मीना और ३००', 'मीना', '', 300.0, '', false),
      (
        'गुप्ता एजेंसी ५ हज़ार देने हैं',
        'गुप्ता एजेंसी',
        '',
        5000.0,
        'we',
        false,
      ),
      (
        'गुप्ता एजेंसी 5 हजार ६०० देने हैं',
        'गुप्ता एजेंसी',
        '',
        5600.0,
        'we',
        false,
      ),
      // Who has to give is said by one small word.
      ('Ramesh ne 500 dene hain', 'Ramesh', '', 500.0, 'they', false),
      ('Ramesh ko 500 dene hain', 'Ramesh', '', 500.0, 'we', false),
      ('Ramesh 500 dega', 'Ramesh', '', 500.0, 'they', false),
      // Small words inside a name stay.
      ('Ram and Sons 450', 'Ram and Sons', '', 450.0, '', false),
      ('Ramesh ke papa 450', 'Ramesh ke papa', '', 450.0, '', false),
      ('The Royal Cafe 450', 'The Royal Cafe', '', 450.0, '', false),
      ('Old Delhi Store 450', 'Old Delhi Store', '', 450.0, '', false),
      ('Chai wala 60', 'Chai wala', '', 60.0, '', false),
      ('I K Traders 450', 'I K Traders', '', 450.0, '', false),
      ('Suresh H 450', 'Suresh H', '', 450.0, '', false),
      ('Abhi 450', 'Abhi', '', 450.0, '', false),
      ('Grand Hotel 450', 'Grand Hotel', '', 450.0, '', false),
      ('Gupta party 450', 'Gupta party', '', 450.0, '', false),
      ('June Pereira 450', 'June Pereira', '', 450.0, '', false),
      ('Kirana Store 450', 'Kirana Store', '', 450.0, '', false),
      ('Fatima ज़ैदी 450', 'Fatima ज़ैदी', '', 450.0, '', false),
      // Numbers that are no money, and money in more than one number.
      ('Ramesh 2 no. gali 450', 'Ramesh 2 no. gali', '', 450.0, '', false),
      ('Ramesh 25/12 450', 'Ramesh', '', 450.0, '', false),
      ('Ramesh 450 on 25/12', 'Ramesh on', '', 450.0, '', false),
      ('Ramesh 450 Dec 2026 tak', 'Ramesh', '', 450.0, '', false),
      ('Ramesh 5 hazar 600', 'Ramesh', '', 5600.0, '', false),
      ('Ramesh 2.5k', 'Ramesh', '', 2500.0, '', false),
      ('Ramesh 1 lakh 20 hazar baki', 'Ramesh', '', 120000.0, 'open', false),
      ('Ramesh 450 rupaye 50 paise', 'Ramesh', '', 450.5, '', false),
      ('Ramesh 450+200', 'Ramesh', '', 650.0, '', false),
      ('Ramesh 450 + 200 = 650', 'Ramesh', '', 650.0, '', false),
      ('Ramesh 450 aur 200', 'Ramesh', '', 650.0, '', false),
      ('Ramesh 450 diya 200 baki 250', 'Ramesh', '', 250.0, 'open', false),
    ]) {
      final p = typedPeople(line).people.single;
      expect(
        (p.name, p.phone, p.balance, side(p), p.minus),
        (name, phone, amount, who, minus),
        reason: line,
      );
    }
    expect(typedPeople('---\n25/12/2026\n450\n').people, isEmpty);
  });

  test('what stands over a list is nobody', () {
    for (final heading in [
      'Udhaar khata 25 Dec',
      'UDHAR KHATA',
      'udhaar',
      'Hisab December 2026',
      'Hisaab 25/12/2026',
      'Khata 2026',
      'Khata 2025-26',
      'Customers list',
      'My customers',
      'Party list 25 Dec, 10:30 pm',
      'Baki list',
      'Party name, amount',
      'Thursday',
      '25 Dec 2026, Friday',
      'December',
      'Asha Kirana Store',
      'Asha Kirana khata',
      'Asha Kirana Store ka hisaab',
      'उधार खाता २५ दिसंबर',
      'हिसाब',
      'ग्राहकों की सूची',
      'बाक़ी की लिस्ट',
      'कुल उधार',
    ]) {
      final list = typedPeople(
        '$heading\nRamesh 450\nMeena 80',
        shopNames: const ['Asha Kirana Store'],
      );
      expect(
        [for (final p in list.people) p.name],
        ['Ramesh', 'Meena'],
        reason: heading,
      );
      expect(list.left, isEmpty, reason: heading);
    }
    // Without the money and a word about the khata these are people.
    for (final name in [
      'Ramesh',
      'Asha',
      'Gupta Agency',
      'Kirana wale chacha',
    ]) {
      expect(
        typedPeople(
          name,
          shopNames: const ['Asha Kirana Store'],
        ).people.single.name,
        name,
      );
    }
  });

  test('a line over the list says who owes whom', () {
    List<(String, String, bool?)> read(String text) => [
      for (final p in typedPeople(text).people) (p.name, side(p), p.supplier),
    ];
    expect(read('Udhaar khata\nRamesh 450\nMeena 80 dena\nAnil 9811122233'), [
      ('Ramesh', 'open', null),
      ('Meena', 'we', null),
      ('Anil', '', null),
    ]);
    // Each part has its own, and a line without a word about it changes nothing.
    expect(
      read(
        'Lena hai:\n25 December\nRamesh 450\nSunil -20\n\nDena hai\nGupta 1200',
      ),
      [('Ramesh', 'they', null), ('Sunil', 'we', null), ('Gupta', 'we', null)],
    );
    expect(read('Customers\nRamesh 450\nSuppliers ka baki\nGupta 1200'), [
      ('Ramesh', '', false),
      ('Gupta', 'open', true),
    ]);
  });

  test('each cell on a line of its own, as it comes out of a table', () {
    final list = typedPeople(
      'Udhaar\nRamesh\n450\nMeena\n98111 22233\n80\nAnil 9811122244\n'
      'Rs. 2,020\nTara\n\n25/12/2026\nSunil 60\n2610',
    );
    expect(
      [for (final p in list.people) (p.name, p.phone, p.balance, side(p))],
      [
        ('Ramesh', '', 450, 'open'),
        ('Meena', '9811122233', 80, 'open'),
        ('Anil', '9811122244', 2020, 'open'),
        ('Tara', '', 0, ''),
        ('Sunil', '', 60, 'open'),
      ],
    );
    // The last number is all of them together.
    expect([for (final l in list.left) l.why], [LeftWhy.note]);
  });

  test('the sum under a list is nobody, and a sum without a name is told', () {
    final list = typedPeople(
      'Ramesh 450\nMeena 80\nTotal 530\nKul baki 530/-\nGrand total: ₹530\n'
      'कुल जोड़ ५३०\nDecember total 530\nbaki 90\n9811122233 300',
    );
    expect([for (final p in list.people) p.name], ['Ramesh', 'Meena']);
    expect(
      [
        for (final l in list.left)
          if (l.why == LeftWhy.noName) l.text,
      ],
      ['baki 90', '9811122233 300'],
    );
  });

  test('is it about people, or about goods?', () {
    ListKind? kind(String text, {Set<String> known = const {}}) => typedKind(
      text,
      isThing: (name) => ProductLook.named(name).toy != null,
      isPerson: (name) => known.contains(name.toLowerCase()),
    );
    for (final (text, expected) in [
      ('ramesh 450\nsuresh 200\nmeena 80', null),
      ('ramesh 450 baki\nsuresh 200\nmeena 80 dena', ListKind.people),
      ('ramesh 9811122233 450\nsuresh 9811122234 90', ListKind.people),
      ('parle g 10rs 24 pcs\nlux 38 rs 12 pcs', ListKind.goods),
      ('Fortune oil 1L 142\nTata salt 1kg 22', ListKind.goods),
      ('sugar 45\nrice 60\ntea 250', ListKind.goods),
      ('Fortune oil 1L 142\nRates + GST extra', ListKind.goods),
      ('Udhaar khata 25 Dec\nramesh 450\nsuresh 200', ListKind.people),
      ('Hisab\nramesh 450\nsuresh 200', ListKind.people),
      ('Ramesh\n9811122233\n450\nSuresh\n9811122234\n90', ListKind.people),
      ('Rate list 25 Dec\nlux 38\nvim 10\ncolgate 95', ListKind.goods),
      ('', ListKind.goods),
    ]) {
      expect(kind(text), expected, reason: text);
    }
    // One of them is a customer already.
    expect(kind('ramesh 450', known: {'ramesh'}), ListKind.people);
  });
}
