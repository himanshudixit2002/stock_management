import '../models/billing_settings_model.dart';
import '../models/invoice_model.dart';
import '../models/khata_model.dart';
import 'currency.dart';
import 'date_formats.dart';
import 'khata.dart';
import 'upi_payment_helper.dart';
import 'whatsapp_share.dart';

/// What a khata says, for a customer or, the other way round, for a supplier.
/// The sums do not know the difference; only the words do.
class KhataWords {
  const KhataWords(this.side, this.symbol);

  final KhataSide side;
  final String symbol;

  bool get _customer => side == KhataSide.customer;

  /// The same page for the one it is about: what we gave, they took. Under "You
  /// gave 800" a customer looks for 800 that they never gave.
  KhataWords get forThem =>
      KhataWords(_customer ? KhataSide.supplier : KhataSide.customer, symbol);

  /// The two columns, and the balance beside them.
  String get gave => _customer ? 'You gave' : 'You took';
  String get got => _customer ? 'You got' : 'You paid';
  String get left => 'Left';

  /// What the marigold button does.
  String get take => _customer ? 'Take money' : 'Pay';

  String money(int paise) => Money.short(symbol, fromPaise(paise));

  /// Without the sign, for the columns: `1,650`.
  String figure(int paise) => Money.number(
    fromPaise(paise).abs(),
    symbol: symbol,
    decimals: paise % 100 == 0 ? 0 : 2,
  );

  /// Over the amount when it is late: there "11 days late" has to fit beside it.
  String get lateLabel => _customer ? 'Left to pay' : 'You owe';

  /// Over the amount at the foot of the page.
  String balanceLabel(int paise) => paise > 0
      ? (_customer ? 'Left to pay' : 'You have to pay')
      : paise < 0
      ? (_customer ? 'You hold for them' : 'They hold for you')
      : 'All clear';

  String title(KhataLine line) => switch (line.kind) {
    KhataLineKind.forward => 'From before',
    KhataLineKind.old => 'Old balance',
    KhataLineKind.bill =>
      line.bill?.invoiceNumber.isEmpty ?? true
          ? 'Bill'
          : 'Bill ${line.bill!.invoiceNumber}',
    KhataLineKind.money => _paidBy(line),
    KhataLineKind.back => _customer ? 'Goods came back' : 'Goods went back',
    KhataLineKind.moneyBack => 'Money given back',
    KhataLineKind.letGo => 'Let go',
  };

  static String _paidBy(KhataLine line) {
    final slip = line.receipt;
    final names = waysOf(
      slip == null ? line.methods : [for (final w in slip.ways) w.method],
    );
    return names.isEmpty ? 'Paid' : names;
  }

  /// The small line under it: the day, and what was in it.
  String detail(KhataLine line, {KhataModel? khata, DateTime? now}) {
    final day = shortDay(line.at, now: now);
    final slip = line.receipt;
    if (line.struck) {
      if (slip == null) return '$day, cancelled';
      final by = slip.stateByName.isEmpty ? '' : ', by ${slip.stateByName}';
      return slip.state == ReceiptState.bounced
          ? '$day. The cheque came back'
          : '$day. Taken back$by';
    }
    return switch (line.kind) {
      KhataLineKind.forward => '',
      KhataLineKind.old => [
        if (khata?.oldDate != null) day,
        if (khata?.oldNote.trim() case final note? when note.isNotEmpty) note,
        if (khata?.oldDate == null && (khata?.oldNote.trim() ?? '').isEmpty)
          'From the paper book',
      ].join(', '),
      KhataLineKind.bill || KhataLineKind.back => [
        // Paid on the spot: how, beside the day.
        line.got > 0 && line.kind == KhataLineKind.bill
            ? '$day, ${line.methods.isEmpty ? 'paid' : waysOf(line.methods)}'
            : day,
        if (line.bill?.collectedBy case final who? when who.isNotEmpty)
          '$who took it',
        if (line.bill != null) whatWasIn(line.bill!),
        if (line.loose > 0) '${money(line.loose)}, on no bill, so not counted',
      ].where((s) => s.isNotEmpty).join('. '),
      KhataLineKind.money || KhataLineKind.moneyBack || KhataLineKind.letGo => [
        day,
        if (slip != null && slip.takenByName.isNotEmpty) slip.takenByName,
      ].join(', '),
    };
  }

  /// Under [forward], what is brought forward to the page after both agreed. A bill
  /// of an earlier day that was written later makes it differ from what was agreed,
  /// and then the page says both.
  String agreed(KhataModel? khata, int forward, {DateTime? now}) {
    final on = khata?.matchedOn;
    if (on == null) return '';
    final paise = toPaise(khata!.matchedAmount);
    return 'Both agreed on ${paise == forward ? 'this' : money(paise.abs())}, '
        '${shortDay(on, now: now)}';
  }

  /// One line read aloud: "3 Nov. Bill 101. You gave 800. Left 1,700".
  String spoken(KhataLine line, {KhataModel? khata}) => [
    title(line),
    detail(line, khata: khata),
    if (line.gave > 0) '$gave ${money(line.gave)}',
    if (line.got > 0) '$got ${money(line.got)}',
    if (line.struck) 'Does not count' else '$left ${money(line.left)}',
  ].where((s) => s.isNotEmpty).join('. ');
}

/// `Rice ×10, Oil ×2 +3`: what was in a bill, in the room of a small line. It
/// answers the question every quarrel starts with: what was that for?
String whatWasIn(InvoiceModel bill, {int most = 2}) {
  final goods = [
    for (final i in bill.items)
      if (i.productName.trim().isNotEmpty && i.quantity > 0) i,
  ];
  if (goods.isEmpty) return '';
  final names = [
    for (final i in goods.take(most))
      i.quantity == 1
          ? i.productName.trim()
          : '${i.productName.trim()} ×${i.quantity}',
  ];
  final more = goods.length - names.length;
  return '${names.join(', ')}${more > 0 ? ' +$more' : ''}';
}

/// `3 Nov`, and `3 Nov 2025` once that is another year.
String shortDay(DateTime day, {DateTime? now}) => AppDates.of(
  day.year == (now ?? DateTime.now()).year ? 'd MMM' : 'd MMM y',
).format(day);

/// `today`, `yesterday`, `on Friday`, `on 3 Jan`.
String dayWord(DateTime day, {DateTime? now}) {
  final away = AppDates.daysUntil(day, now: now);
  return switch (away) {
    0 => 'today',
    1 => 'tomorrow',
    -1 => 'yesterday',
    > 1 && < 7 => 'on ${AppDates.of('EEEE').format(day)}',
    < -1 && > -7 => 'on ${AppDates.of('EEEE').format(day)}',
    _ => 'on ${shortDay(day, now: now)}',
  };
}

/// What came of a day they named: `They said they pay tomorrow`, and once it is
/// over `They said they would pay yesterday`.
String promiseWords(DateTime day, {String who = 'They', DateTime? now}) =>
    '$who said they ${AppDates.daysUntil(day, now: now) < 0 ? 'would pay' : 'pay'} '
    '${dayWord(day, now: now)}';

/// `Cash and UPI`.
String waysOf(Iterable<String> methods) {
  final names = <String>{for (final m in methods) wayName(m)}.toList();
  return switch (names) {
    [] => '',
    [final one] => one,
    _ => '${names.take(names.length - 1).join(', ')} and ${names.last}',
  };
}

/// `Old balance and 2 bills`: what the money of [slip] was for, in the room of a
/// small line.
String whatSlipPaid(ReceiptModel slip, String symbol) {
  if (slip.kind == ReceiptKind.givenBack) {
    return slip.side == KhataSide.customer
        ? 'Their money, given back'
        : 'Your money, given back';
  }
  final bills = [
    for (final part in slip.spread)
      if (!part.isOld) part.number,
  ];
  final paid = [
    if (slip.spread.any((part) => part.isOld)) 'old balance',
    if (bills.length == 1)
      'bill ${bills.single}'
    else if (bills.length > 1)
      '${bills.length} bills',
  ].join(' and ');
  final kept = slip.kept < 0.005
      ? ''
      : slip.keepFor.isNotEmpty
      ? 'kept for what is aside'
      : paid.isEmpty
      ? 'kept for later'
      : '${Money.short(symbol, slip.kept)} kept for later';
  final words = [
    if (paid.isNotEmpty) paid,
    if (kept.isNotEmpty) kept,
  ].join(', ');
  return words.isEmpty ? '' : words[0].toUpperCase() + words.substring(1);
}

String wayName(String method) => switch (method.trim().toLowerCase()) {
  'cash' || '' => 'Cash',
  'upi' => 'UPI',
  'card' => 'Card',
  'bank' || 'bank_transfer' => 'Bank',
  'cheque' => 'Cheque',
  MoneyWay.advance => 'Given before',
  _ => method,
};

// --- On WhatsApp ---------------------------------------------------------------

/// The slip for money that was taken: how much, what it was before, what is left.
String slipMessage(
  ReceiptModel slip,
  BillingSettings bs, {
  WhatsAppShareLanguage language = WhatsAppShareLanguage.english,
}) {
  final hinglish = language == WhatsAppShareLanguage.hinglish;
  final sym = Money.symbolOrFallback(bs.currencySymbol);
  String money(double v) => Money.short(sym, v);
  final day = AppDates.of('d MMM').format(slip.date);
  final ways = {for (final w in slip.ways) wayName(w.method)}.join(', ');
  final after = slip.owedAfter;
  return [
    WhatsAppShare.greeting(slip.partyName, bs, language),
    if (slip.amount > 0)
      hinglish
          ? '${money(slip.amount)} mil gaye ($ways, $day).'
          : 'We got ${money(slip.amount)} ($ways, $day).',
    if (slip.letGo >= 1)
      hinglish
          ? '${money(slip.letGo)} hamari taraf se maaf.'
          : 'We let ${money(slip.letGo)} go.',
    if (after > 0)
      hinglish
          ? 'Pehle ${money(slip.owedBefore)} the, ab ${money(after)} baaki hain.'
          : 'It was ${money(slip.owedBefore)}, now ${money(after)} is left.'
    else if (after < 0)
      hinglish
          ? 'Khata saaf hai, aur aapke ${money(-after)} hamare paas jama hain.'
          : 'Your khata is clear, and we hold ${money(-after)} for you.'
    else
      hinglish ? 'Aapka khata saaf hai.' : 'Your khata is clear.',
    hinglish ? 'Dhanyavaad!' : 'Thank you!',
  ].join('\n');
}

/// The last lines of a khata as text, for the chat of somebody who gets no
/// picture.
String khataMessage({
  required String name,
  required List<KhataLine> lines,
  required BillingSettings bs,
  KhataModel? khata,
  int most = 12,
  WhatsAppShareLanguage language = WhatsAppShareLanguage.english,
}) {
  final hinglish = language == WhatsAppShareLanguage.hinglish;
  final sym = Money.symbolOrFallback(bs.currencySymbol);
  final words = KhataWords(KhataSide.customer, sym);
  final standing = [
    for (final l in lines)
      if (!l.struck) l,
  ];
  final shown = standing.length > most
      ? standing.sublist(standing.length - most)
      : standing;
  final from = shown.length < standing.length
      ? standing[standing.length - most - 1].left
      : null;
  final left = lines.lastOrNull?.left ?? 0;
  return [
    WhatsAppShare.greeting(name, bs, language),
    hinglish ? 'Aapka khata:' : 'Your khata:',
    if (from != null)
      '${hinglish ? 'Pehle ka baaki' : 'From before'}: ${words.money(from)}',
    for (final l in shown)
      '${l.isUndated ? '' : '${shortDay(l.at)}  '}'
          '${words.title(l)}  '
          '${switch (l) {
            KhataLine(:final gave, got: 0) => words.money(gave),
            KhataLine(gave: 0, :final got) => '- ${words.money(got)}',
            _ => '${words.money(l.gave)} - ${words.money(l.got)}',
          }}',
    if (left > 0)
      '${hinglish ? 'Baaki' : 'Left to pay'}: ${words.money(left)}'
    else if (left < 0)
      hinglish
          ? 'Aapke ${words.money(-left)} hamare paas jama hain.'
          : 'We hold ${words.money(-left)} for you.'
    else
      hinglish ? 'Khata saaf hai.' : 'All clear.',
    if (left > 0 && UpiPaymentHelper.isValidVpa(bs.upiId))
      'UPI: ${bs.upiId.trim()}',
  ].join('\n');
}
