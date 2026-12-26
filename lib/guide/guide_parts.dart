import 'package:flutter/widgets.dart';

/// Parts of the pages that have no words of their own, by which a guide of Chiku
/// finds them. Everything else he finds by the words on it.
abstract final class GuidePart {
  /// The blocks with the names of the suppliers.
  static const whoCame = ValueKey('guide-who-came');

  /// The rows with what this supplier usually brings.
  static const usuallyBrings = ValueKey('guide-usually-brings');

  /// The rows with what was found for the words that were typed.
  static const found = ValueKey('guide-found');

  /// The keys with the ten figures, and where the number appears.
  static const pad = ValueKey('guide-pad');
  static const count = ValueKey('guide-count');

  /// The same keys, while they write a price, and where that appears.
  static const padPrice = ValueKey('guide-pad-price');
  static const price = ValueKey('guide-price');

  /// Every way to get products in: a video, a photo, a list, typing.
  static const waysToAdd = ValueKey('guide-ways-to-add');

  /// The rows on a sheet to choose from.
  static const picker = ValueKey('guide-picker');

  /// The places as buttons, on a computer.
  static const places = ValueKey('guide-places');

  /// Where one types how many, with its buttons.
  static const howMany = ValueKey('guide-how-many');

  /// The blocks with the customers, and with what they mostly take.
  static const whoBuys = ValueKey('guide-who-buys');
  static const oftenTaken = ValueKey('guide-often-taken');

  /// "Paid, later, a part." And "Later" alone, until it is chosen.
  static const isItPaid = ValueKey('guide-is-it-paid');
  static const payLater = ValueKey('guide-pay-later');

  /// Everybody who owes something, and everybody the shop owes.
  static const whoOwes = ValueKey('guide-who-owes');
  static const whomYouOwe = ValueKey('guide-whom-you-owe');

  /// "They owe you" and "You owe", whichever is not chosen.
  static const theirSide = ValueKey('guide-their-side');
  static const yourSide = ValueKey('guide-your-side');

  /// The people who work here, when there is somebody besides the owner.
  static const people = ValueKey('guide-people');

  /// The lines of a parcel, each with how many.
  static const packed = ValueKey('guide-packed');

  /// The pictures of what a helper can do.
  static const jobs = ValueKey('guide-jobs');

  /// "I charge GST", while that is off.
  static const chargesTax = ValueKey('guide-charges-tax');

  /// Whether what came back is good or broken.
  static const condition = ValueKey('guide-condition');

  /// The reasons to tap.
  static const reasons = ValueKey('guide-reasons');
}

/// Marks [child] as a [part] of the page, but only [when] there is something left
/// to do there: he does not ask for a place that is chosen already.
class GuideMark extends StatelessWidget {
  const GuideMark({
    super.key,
    required this.part,
    this.when = true,
    required this.child,
  });

  final Key part;
  final bool when;
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}
