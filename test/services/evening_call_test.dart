import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/services/evening_call.dart';

/// "₹19,776 today. Close the day?": one message at closing time, and no more than
/// that.
void main() {
  // A Saturday.
  final now = DateTime(2026, 12, 26, 17);
  const nine = 21 * 60;

  InvoiceModel bill(DateTime at, {double total = 100, InvoiceStatus? status}) =>
      InvoiceModel(
        id: '$at$total',
        invoiceNumber: '$at',
        customerId: '',
        items: const [],
        status: status ?? InvoiceStatus.paid,
        grandTotal: total,
        invoiceDate: at,
        dueDate: at,
        createdAt: at,
        updatedAt: at,
      );

  /// Open for six weeks, and closed on Sundays.
  final weeks = [
    for (var i = 1; i <= 42; i++)
      if (DateTime(2026, 12, 26 - i).weekday != DateTime.sunday)
        bill(DateTime(2026, 12, 26 - i, 18)),
  ];

  List<EveningMessage> planned(
    List<InvoiceModel> bills, {
    bool isClosed = false,
    bool hides = false,
    int minute = nine,
    DateTime? at,
  }) => EveningCall.messagesFor(
    EveningFacts(
      bills: bills,
      isClosed: isClosed,
      symbol: '₹',
      mayClose: true,
      hidesAmounts: hides,
    ),
    minute: minute,
    now: at ?? now,
  );

  test('today with what came in, and the next evenings without', () {
    final bills = [
      ...weeks,
      bill(DateTime(2026, 12, 26, 11), total: 19000),
      bill(DateTime(2026, 12, 26, 12), total: 776),
      bill(now, total: 5000, status: InvoiceStatus.draft),
    ];
    final all = planned(bills);
    expect(all.first.at, DateTime(2026, 12, 26, 21));
    // Written at five, read at nine: another counter may have sold since.
    expect(all.first.title, '₹19,776 until 5:00 PM. Close the day?');
    expect(
      planned(bills, at: DateTime(2026, 12, 26, 20, 15)).first.title,
      '₹19,776 today. Close the day?',
    );
    // Who covers the amounts in the app does not want them on a locked phone.
    expect(planned(bills, hides: true).first.title, 'Close the day?');
    // Six more evenings, and none on the Sunday on which this shop rests.
    expect(all.skip(1).map((m) => m.at.weekday), isNot(contains(7)));
    expect(all, hasLength(7));
    expect(all[1].title, 'Close the day?');
    expect(all.map((m) => m.at.hour).toSet(), {21});
  });

  test('not when the day is closed, over, or a day of rest', () {
    expect(planned(weeks, isClosed: true).first.at.day, 28);
    final late = planned(weeks, at: DateTime(2026, 12, 26, 21, 5));
    expect(late.first.at.day, 28);
    // On a Sunday nobody asks, unless something was sold after all.
    final sunday = DateTime(2026, 12, 27, 10);
    expect(planned(weeks, at: sunday).first.at.day, 28);
    expect(planned([...weeks, bill(sunday)], at: sunday).first.at.day, 27);
  });

  test('a shop that closes at midnight is asked about the day that ends', () {
    const midnight = 0;
    final late = DateTime(2026, 12, 25, 23, 50);
    final bills = [...weeks, bill(DateTime(2026, 12, 25, 22), total: 900)];
    final open = planned(bills, minute: midnight, at: late).first;
    // The Friday has the hundred of every day, too.
    expect((open.at.day, open.title), (26, '₹1,000 today. Close the day?'));
    // Closed at ten to twelve: not once more ten minutes later.
    expect(
      planned(bills, minute: midnight, at: late, isClosed: true).first.at.day,
      27,
    );
    // The night to Monday is about the Sunday, on which this shop rests.
    expect(
      planned(weeks, minute: midnight).map((m) => m.at.weekday),
      isNot(contains(DateTime.monday)),
    );
    // Closed at twenty past twelve, for the day before. This evening comes too.
    final night = DateTime(2026, 12, 25, 0, 20);
    expect(planned(weeks, at: night, isClosed: true).first.at.day, 25);
  });

  test('a new shop has no habits yet', () {
    expect(
      EveningCall.restDays([
        for (final day in [23, 24, 25]) bill(DateTime(2026, 12, day, 18)),
      ], now: now),
      isEmpty,
    );
    expect(planned(const []), hasLength(7));
    expect(planned(const []).first.title, 'Close the day?');
  });

  test('it is off until somebody says yes, and a no is remembered', () async {
    SharedPreferences.setMockInitialValues({});
    final call = EveningCall.instance;
    await call.load();
    expect((call.minute, call.wasAsked), (null, false));
    await call.set(nine);
    expect((call.minute, call.wasAsked), (nine, true));
    await call.set(null);
    expect((call.minute, call.wasAsked), (null, true));
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt('evening_call_minute'), -1);
  });
}
