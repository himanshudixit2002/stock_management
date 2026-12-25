import '../models/billing_settings_model.dart';

/// How far [asked] is below the [usual] price, in percent. A changed price and a
/// discount count alike, so that neither gets around a limit.
double reductionPercent({required double usual, required double asked}) =>
    usual <= 0 || asked >= usual ? 0 : (usual - asked) / usual * 100;

/// Why somebody may not take [reduction] percent off, or null. [askOwner] says
/// who may: "Ask Ramesh".
///
/// The owner sets the most a helper may give. It held at the counter only: on a
/// bill from the billing page the same helper could sell at half the price.
String? discountProblem(
  double reduction,
  BillingSettings shop, {
  required bool isAdmin,
  required String askOwner,
}) {
  final limit = shop.posMaxDiscountPercent;
  if (isAdmin || limit <= 0 || reduction <= limit + 0.01) return null;
  if (shop.helpersMayNotDiscount) {
    return 'You cannot give a discount. $askOwner.';
  }
  final shown = limit == limit.roundToDouble()
      ? limit.toStringAsFixed(0)
      : limit.toStringAsFixed(1);
  return 'You can give up to $shown% off. $askOwner for more.';
}
