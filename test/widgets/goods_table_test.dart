import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/widgets/goods_table.dart';

import '../helpers/firebase_test_setup.dart';
import '../screens/inside/people_test_app.dart';

final _soap = goods('1111111111', 'Soap');
final _tea = goods('2222222222', 'Tea');

/// A bill, as small as it can be: the goods, how many of each, and the search.
class _Bill extends StatefulWidget {
  const _Bill({this.takesNew = false});

  /// A name that is in no list may be written on it as well.
  final bool takesNew;

  @override
  State<_Bill> createState() => _BillState();
}

class _BillState extends State<_Bill> {
  final search = FocusNode(debugLabel: 'search');
  final lines = <(ProductModel, TextEditingController, FocusNode)>[];
  final names = <String>[];

  void _add(ProductModel product) {
    final line = (
      product,
      TextEditingController(text: '1'),
      FocusNode(debugLabel: product.name),
    );
    setState(() => lines.add(line));
    WidgetsBinding.instance.addPostFrameCallback((_) => line.$3.requestFocus());
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: GoodsTable(
      columns: const [
        GoodsColumn('Product'),
        GoodsColumn('How many', width: 100, end: true),
      ],
      count: lines.length,
      cells: (_, i) => [
        GoodsName(lines[i].$1.name),
        GoodsField(
          controller: lines[i].$2,
          focusNode: lines[i].$3,
          label: 'How many',
          onChanged: (_) => setState(() {}),
          onDone: search.requestFocus,
        ),
      ],
      note: (_, i) => (int.tryParse(lines[i].$2.text) ?? 0) > 99
          ? const Text('Only 99 left.')
          : null,
      foot: GoodsSearch(
        products: [_soap, _tea],
        focusNode: search,
        onPicked: _add,
        autofocus: true,
        onNew: widget.takesNew ? names.add : null,
        newWords: widget.takesNew
            ? (name) => ('Write "$name" on the bill', 'Next, its price')
            : null,
      ),
    ),
  );
}

Future<_BillState> _show(WidgetTester tester, {bool takesNew = false}) async {
  await PeopleShop().show(tester, _Bill(takesNew: takesNew), width: 900);
  return tester.state<_BillState>(find.byType(_Bill));
}

Future<void> _type(WidgetTester tester, String text) async {
  tester.testTextInput.enterText(text);
  await tester.pumpAndSettle();
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(setupFirebaseForTests);

  testWidgets('a name, Enter, how many, Enter, and back for the next', (
    tester,
  ) async {
    final bill = await _show(tester);
    await _type(tester, 'soa');
    expect(bill.lines.single.$1.name, 'Soap');
    expect(bill.lines.single.$3.hasFocus, isTrue);
    await _type(tester, '12');
    expect(bill.lines.single.$2.text, '12');
    expect(bill.search.hasFocus, isTrue);
  });

  testWidgets('a note that comes while one types does not take the cursor', (
    tester,
  ) async {
    final bill = await _show(tester);
    await _type(tester, 'soap');
    final field = tester.state(find.byType(GoodsField));
    tester.testTextInput.enterText('300');
    await tester.pumpAndSettle();
    expect(find.text('Only 99 left.'), findsOneWidget);
    expect(tester.state(find.byType(GoodsField)), same(field));
    expect(bill.lines.single.$3.hasFocus, isTrue);
    await _type(tester, '30');
    expect(find.text('Only 99 left.'), findsNothing);
    expect(bill.lines.single.$2.text, '30');
    expect(bill.search.hasFocus, isTrue);
  });

  testWidgets('a name in no list: Enter hands it over, a code it does not', (
    tester,
  ) async {
    final bill = await _show(tester, takesNew: true);
    tester.testTextInput.enterText('Rin 500g');
    await tester.pumpAndSettle();
    expect(find.text('Write "Rin 500g" on the bill'), findsOneWidget);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(bill.names, ['Rin 500g']);
    expect(find.text('Rin 500g'), findsNothing, reason: 'the box is free');
    // What is in the list is found, and a strange code is no name.
    bill.search.requestFocus();
    await tester.pumpAndSettle();
    await _type(tester, 'soap');
    expect(bill.lines.single.$1.name, 'Soap');
    bill.search.requestFocus();
    await tester.pumpAndSettle();
    await _type(tester, '9999999999');
    expect(bill.names, hasLength(1));
    expect(find.text('9999999999'), findsOneWidget);
  });

  testWidgets('nowhere else is a name taken that is in no list', (
    tester,
  ) async {
    final bill = await _show(tester);
    await _type(tester, 'Rin 500g');
    expect(find.text('Rin 500g'), findsOneWidget, reason: 'the words stay');
    expect(bill.lines, isEmpty);
  });

  testWidgets('one scan after the other puts each on the bill', (tester) async {
    final bill = await _show(tester);
    await _type(tester, _soap.barcode);
    expect(bill.search.hasFocus, isTrue);
    await _type(tester, _tea.barcode);
    expect([for (final l in bill.lines) l.$1.name], ['Soap', 'Tea']);
    expect([for (final l in bill.lines) l.$2.text], ['1', '1']);
  });

  testWidgets('a code that lands in "how many" goes on the bill instead', (
    tester,
  ) async {
    final bill = await _show(tester);
    await _type(tester, 'soap');
    expect(bill.lines.single.$3.hasFocus, isTrue);
    await _type(tester, _tea.barcode);
    expect([for (final l in bill.lines) l.$1.name], ['Soap', 'Tea']);
    expect(bill.lines.first.$2.text, '1');
    expect(bill.search.hasFocus, isTrue);
  });

  testWidgets('a code nobody knows is not a number either', (tester) async {
    final bill = await _show(tester);
    await _type(tester, 'soap');
    await _type(tester, '8909999999999');
    expect(bill.lines.single.$2.text, '1');
    expect(find.textContaining('That was a barcode'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  group('ScanCatcher', () {
    TextEditingValue value(String text) => TextEditingValue(text: text);

    /// As a browser does it: with [knows] it takes over what the field was set
    /// back to, and without it goes on with its own text.
    (String, String?) type(String code, {required bool knows}) {
      final scan = ScanCatcher()..begin('3');
      var field = '3', own = '';
      for (final figure in code.split('')) {
        own = knows && scan.caught != null ? field + figure : own + figure;
        field = scan.formatEditUpdate(value(field), value(own)).text;
      }
      return (field, scan.caught);
    }

    test('gives the number back and keeps the code', () {
      const code = '8901234567890';
      expect(type(code, knows: true), ('3', code));
      expect(type(code, knows: false), ('3', code));
    });

    test('lets every real number through', () {
      expect(type('1250', knows: true), ('1250', null));
      expect(type('9999999', knows: true), ('9999999', null));
      expect(type('12345.75', knows: true), ('12345.75', null));
    });
  });
}
