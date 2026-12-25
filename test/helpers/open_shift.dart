import 'package:stock_management/models/register_session_model.dart';
import 'package:stock_management/providers/shop_day_provider.dart';
import 'package:stock_management/services/drawer_service.dart';

/// The shift that is open in a pretended shop, as Home knows it.
class OneShift extends ShopDayProvider {
  OneShift(this.shift);

  final RegisterSessionModel? Function() shift;

  @override
  List<OpenShift> get openShifts => [
    if (shift() case final s?)
      (id: s.id, counter: s.registerName, opened: s.openedAt, by: s.openedBy),
  ];
}
