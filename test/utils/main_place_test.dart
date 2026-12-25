import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/utils/main_place.dart';

final _now = DateTime(2026, 12, 25);

StockTransactionModel _left(
  String place, {
  int daysAgo = 1,
  int pieces = 1,
  TransactionType type = TransactionType.stockOut,
}) => StockTransactionModel(
  id: '',
  productId: 'p',
  productName: 'Soap',
  type: type,
  quantity: pieces,
  location: place,
  reason: '',
  userId: '',
  userName: '',
  date: _now.subtract(Duration(days: daysAgo)),
);

void main() {
  ({String place, bool sure}) guess(
    List<String> places, [
    List<StockTransactionModel> history = const [],
  ]) => guessMainPlace(places, history, now: _now);

  group('before there are sales', () {
    test('the only place is the main one', () {
      expect(guess(['Dispensary']), (place: 'Dispensary', sure: true));
      expect(guess([]), (place: '', sure: false));
    });

    test('a counter goes before a store room, whatever the alphabet says', () {
      for (final (places, main) in const [
        (['Godown', 'Shop'], 'Shop'),
        (['Shop Floor', 'Godown'], 'Shop Floor'),
        (['Main Godown', 'Showroom'], 'Showroom'),
        (['Andheri Dukan', 'Back room'], 'Andheri Dukan'),
        (['Godown', 'Main Store'], 'Main Store'),
        (['Home', 'Kitchen'], 'Kitchen'),
        (['गोदाम', 'दुकान'], 'दुकान'),
        // A shop's godown is no shop.
        (['Shop godown', 'Front'], 'Front'),
        (['Godown 1', 'Godown 2'], 'Godown 1'),
      ]) {
        expect(guess(places).place, main, reason: '$places');
        expect(guess(places).sure, isFalse);
      }
    });
  });

  group('from what was sold', () {
    test('the place most sales left from', () {
      final history = [
        for (var i = 0; i < 6; i++) _left('Godown'),
        for (var i = 0; i < 2; i++) _left('Shop'),
      ];
      expect(guess(['Shop', 'Godown'], history).place, 'Godown');
    });

    test('counts sales, not pieces', () {
      final history = [
        _left('Godown', pieces: 900),
        _left('Shop'),
        _left('Shop'),
      ];
      expect(guess(['Godown', 'Shop'], history).place, 'Shop');
    });

    test('is sure only when they say it clearly', () {
      List<StockTransactionModel> sold(int shop, int godown) => [
        for (var i = 0; i < shop; i++) _left('Shop'),
        for (var i = 0; i < godown; i++) _left('Godown'),
      ];
      expect(guess(['Godown', 'Shop'], sold(18, 6)).sure, isTrue);
      expect(guess(['Godown', 'Shop'], sold(17, 7)).sure, isFalse);
      expect(guess(['Godown', 'Shop'], sold(19, 0)).sure, isFalse);
    });

    test('leaves out what says nothing about bills', () {
      final history = [
        _left('Godown', daysAgo: 31),
        _left('Godown', type: TransactionType.stockIn),
        _left('Godown', type: TransactionType.damage),
        _left('Shop → Godown', type: TransactionType.transfer),
        _left('In transit'),
        _left('Old shed'),
      ];
      expect(guess(['Godown', 'Shop'], history).place, 'Shop');
    });
  });

  test('a name is written the way the shop writes it', () {
    const places = ['Shop Floor', 'Godown'];
    expect(placeAsWritten('godown', places), 'Godown');
    expect(placeAsWritten('  SHOP   floor ', places), 'Shop Floor');
    expect(placeAsWritten(' New shed ', places), 'New shed');
  });
}
