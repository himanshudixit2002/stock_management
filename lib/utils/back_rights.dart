import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/feature_visibility.dart';
import '../config/permissions.dart';
import '../config/routes.dart';
import '../models/return_model.dart';
import '../models/user_model.dart';
import '../providers/auth_provider.dart';
import '../providers/billing_settings_provider.dart';
import '../providers/product_provider.dart';
import '../providers/vendor_provider.dart';
import '../services/buy_lists.dart';
import 'stock_rights.dart';

/// What somebody may do with goods that go back to a supplier. Asked in one place,
/// so that no page offers what the database refuses.
class BackRights {
  const BackRights._(this._user, {required this.hasBills});

  factory BackRights.of(BuildContext context, {bool listen = true}) =>
      BackRights._(
        Provider.of<AuthProvider>(context, listen: listen).currentUser,
        hasBills: Provider.of<BillingSettingsProvider>(
          context,
          listen: listen,
        ).billingEnabled,
      );

  final UserModel? _user;

  /// The shop keeps its bills in here. Without them there is no khata either, and
  /// nothing that money could come off.
  final bool hasBills;

  bool get seesCosts => _user?.seesCosts ?? false;

  /// Write down that they took it. Whoever is there when the van comes.
  bool get took => _user?.hasAnyPermission(pileRights) ?? false;

  /// Take something off its shelf for their next van, or put it back there.
  bool get lay => took && mayMoveStock(_user);

  /// Say that they gave money for it, or less to pay.
  bool get money =>
      seesCosts &&
      (_user?.hasAllPermissions([
            AppPermissions.processReturns,
            if (hasBills) ...[
              AppPermissions.viewInvoices,
              AppPermissions.createInvoices,
              AppPermissions.recordPayments,
            ],
          ]) ??
          false);

  /// Say that they gave nothing: then it is a loss.
  bool get loss =>
      lay && (_user?.hasPermission(AppPermissions.processReturns) ?? false);

  /// Take back what was written, with the money in it.
  bool mayUndo(ReturnModel visit) => switch (visit.gave) {
    Gave.open || Gave.goods => took,
    // It stands on a bill or on a slip of money. Crossing something out there is
    // more than writing it.
    Gave.less || Gave.money =>
      money && (_user?.hasPermission(AppPermissions.editInvoices) ?? false),
    Gave.nothing => false,
  };
}

/// Who takes back which of [productIds], for whoever may lay goods aside: broken
/// ones wait for the van of who brought them.
Map<String, ({String id, String name})> takersOf(
  BuildContext context,
  Iterable<String> productIds,
) {
  // The counter also stands in shops that keep no suppliers.
  final vendors = context.read<VendorProvider?>();
  if (vendors == null ||
      !BackRights.of(context, listen: false).lay ||
      !pageIsOpen(context, AppRoutes.returns, listen: false)) {
    return const {};
  }
  final suppliers = vendors.getVendorIdMap();
  final products = context.read<ProductProvider>();
  return {
    for (final id in productIds)
      if (products.productById(id) case final product?)
        if (suppliers[BuyLists.supplierOf(product, suppliers)]
            case final supplier?)
          id: (id: supplier.id, name: supplier.name),
  };
}

const _brokenGoesBack = 'broken_goes_back';

/// Whether broken goods of a customer went to their supplier the last time. Asked
/// once with a switch, and then it is how this shop does it.
Future<bool> brokenGoesBack() async =>
    (await SharedPreferences.getInstance()).getBool(_brokenGoesBack) ?? false;

Future<void> rememberBrokenGoesBack(bool goesBack) async =>
    (await SharedPreferences.getInstance()).setBool(_brokenGoesBack, goesBack);
