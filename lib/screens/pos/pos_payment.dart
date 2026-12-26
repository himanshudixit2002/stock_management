import '../../models/pos_cart.dart';

enum PosPayMode {
  cash('Cash'),
  upi('UPI'),
  card('Card'),
  bank('Bank'),
  cheque('Cheque'),
  split('Cash and UPI'),
  later('Later');

  const PosPayMode(this.label);

  final String label;

  /// As recorded on the payment. Empty for modes that are not one method.
  String get method => switch (this) {
    later || split => '',
    _ => name,
  };

  /// The methods a split can be made of.
  static const single = [cash, upi, card, bank, cheque];

  /// How money comes: everything but [later]. In the same order as on "New bill".
  static const ways = [...single, split];
}

/// One part of a split payment, as typed.
class PosSplitPart {
  const PosSplitPart(this.mode, this.amount);

  final PosPayMode mode;
  final double amount;
}

/// What the cashier has entered at the payment step, worked out.
///
/// Pure, so the money rules are tested apart from the screen: how much counts
/// towards the bill, how much goes back, and how much is still owed.
class PosPaymentPlan {
  const PosPaymentPlan({
    required this.total,
    required this.mode,
    this.held = 0,
    this.received,
    this.given,
    this.reference = '',
    this.parts = const [],
  });

  final double total;

  /// Money of the customer that lies here already and pays first.
  final double held;
  final PosPayMode mode;

  /// Cash handed over. Null means the exact amount.
  final double? received;

  /// What they give now when it is only a part, in whatever way. Null when they
  /// pay all of it.
  final double? given;
  final String reference;
  final List<PosSplitPart> parts;

  /// What of [held] this bill takes.
  double get usedHeld => held <= 0 ? 0 : (held < total ? held : total);

  /// What is left to pay after that, now or later.
  double get toPay => roundMoney(total - usedHeld);

  double get _entered => switch (mode) {
    PosPayMode.later => 0,
    PosPayMode.split => roundMoney(
      parts.fold(0, (sum, part) => sum + part.amount),
    ),
    _ when given != null => given!,
    PosPayMode.cash => received ?? toPay,
    _ => toPay,
  };

  /// How much of it is notes and coins.
  double get cash => tenders
      .where((t) => t.method == PosPayMode.cash.method)
      .fold(0, (sum, t) => sum + t.amount);

  double get _cashInSplit => parts
      .where((part) => part.mode == PosPayMode.cash)
      .fold(0, (sum, part) => sum + part.amount);

  double get _over => _entered > toPay ? roundMoney(_entered - toPay) : 0;

  /// Only cash can be given back.
  double get change => switch (mode) {
    PosPayMode.cash => given == null ? _over : 0,
    PosPayMode.split => _over <= _cashInSplit ? _over : 0,
    _ => 0,
  };

  double get due {
    final left = roundMoney(toPay - _entered);
    return left > 0.01 ? left : 0;
  }

  List<PosTender> get tenders {
    if (mode == PosPayMode.later) return const [];
    if (mode != PosPayMode.split) {
      final amount = _entered > toPay ? toPay : _entered;
      return [
        if (amount > 0)
          PosTender(
            method: mode.method,
            amount: amount,
            received: change > 0 ? _entered : 0,
            reference: reference,
          ),
      ];
    }
    // Change comes out of the cash; the other parts count in full.
    var giveBack = change;
    return [
      for (final part in parts)
        if (part.amount > 0)
          if (part.mode == PosPayMode.cash && giveBack > 0)
            () {
              final back = giveBack < part.amount ? giveBack : part.amount;
              giveBack = roundMoney(giveBack - back);
              return PosTender(
                method: part.mode.method,
                amount: roundMoney(part.amount - back),
                received: part.amount,
              );
            }()
          else
            PosTender(method: part.mode.method, amount: part.amount),
    ];
  }

  /// Why the sale cannot be finished yet, or null.
  String? problem({
    required bool hasCustomer,
    required String Function(double) money,
  }) {
    if (total <= 0) {
      return 'This bill is zero. Put a price to finish the sale.';
    }
    if (given case final part? when part <= 0 && mode != PosPayMode.later) {
      return 'Write how much they give now.';
    }
    if (_over > 0 && change == 0 && given != null) {
      return 'That is ${money(_over)} more than the bill.';
    }
    if (_over > 0 && change == 0) {
      return 'That is ${money(_over)} more than the bill. Only cash can be '
          'given back.';
    }
    if (due > 0 && !hasCustomer) {
      return mode == PosPayMode.later
          ? 'Choose who is paying later.'
          : '${money(due)} is still to pay. Choose a customer to take it later.';
    }
    return null;
  }
}
