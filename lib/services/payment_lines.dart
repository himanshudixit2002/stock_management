import '../models/khata_model.dart';
import '../utils/khata.dart';
import '../utils/khata_words.dart';
import 'day_book_service.dart';
import 'shop_money.dart';

/// One time that money came or went: one line of the payments.
///
/// A slip of the khata is one line, however many bills it paid and in however many
/// ways. The bills say how it was spread; whoever looks for "2,000 from Sharma ji"
/// found 800, 650 and 550 instead.
class PaymentLine {
  PaymentLine(this.parts, {this.slip})
    : paise = parts.fold(0, (all, part) => all + toPaise(part.amount));

  /// The money of it by way of paying. Never empty.
  final List<MoneyMove> parts;

  /// The slip of the khata, when it is one.
  final ReceiptModel? slip;

  /// Above nought came in, below nought went out.
  final int paise;

  MoneyMove get move => parts.first;
  String get id => slip?.id ?? move.id;
  DateTime get at => move.at;
  DateTime get day => DateTime(at.year, at.month, at.day);
  double get amount => fromPaise(paise);
  bool get isIn => paise > 0;

  /// `Cash and UPI`.
  String get ways => waysOf([for (final part in parts) part.way]);

  String get reference => {
    for (final part in parts)
      if (part.reference.isNotEmpty) part.reference,
  }.join(', ');

  /// Whose money it is, or what it was for when it is nobody's.
  String get name {
    final who = move.who.trim();
    return who.isEmpty ? _what : who;
  }

  /// What it was for, where [name] has not said it.
  String whatFor(String symbol) {
    if (slip case final slip?) return whatSlipPaid(slip, symbol);
    return move.who.trim().isEmpty ? '' : _what;
  }

  String get _what => DayBookEntry(move).title;

  /// The words it is found by.
  List<String> get words => [
    name,
    _what,
    move.note,
    reference,
    amount.abs().toStringAsFixed(2),
    if (slip case final slip?)
      for (final part in slip.spread) part.isOld ? 'old balance' : part.number,
  ];
}

/// [money], the list of [shopMoney], as payments, in the order it has.
///
/// What was only carried home, to the bank or into the drawer is no payment. The
/// rest is all there, so the sums of a day are those of the Day book.
List<PaymentLine> paymentLines(
  Iterable<MoneyMove> money, {
  Iterable<ReceiptModel> slips = const [],
}) {
  final byId = {for (final slip in slips) slip.id: slip};
  final onSlip = <String, List<MoneyMove>>{};
  final all = <(List<MoneyMove>, ReceiptModel?)>[];
  for (final move in money) {
    if (move.isMoved) continue;
    final slip = byId[move.slipId];
    if (slip == null) {
      all.add(([move], null));
    } else if (onSlip[slip.id] case final parts?) {
      parts.add(move);
    } else {
      all.add((onSlip[slip.id] = [move], slip));
    }
  }
  return [for (final (parts, slip) in all) PaymentLine(parts, slip: slip)];
}

/// What came in and what went out, in paise.
(int, int) inAndOut(Iterable<PaymentLine> lines) {
  var came = 0, went = 0;
  for (final line in lines) {
    line.isIn ? came += line.paise : went -= line.paise;
  }
  return (came, went);
}
