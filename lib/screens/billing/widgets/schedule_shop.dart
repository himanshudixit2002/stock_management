import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../../providers/billing_settings_provider.dart';
import '../../../providers/customer_provider.dart';
import '../../../providers/product_provider.dart';
import '../../../providers/recurring_invoice_provider.dart';
import '../../../providers/settings_provider.dart';
import '../../../utils/default_location.dart';

/// What the bills of a schedule need to know of the shop as it is today.
ScheduleShop scheduleShopOf(BuildContext context, {bool listen = true}) {
  T of<T>() => listen ? context.watch<T>() : context.read<T>();
  final customers = of<CustomerProvider>().customers;
  final products = {
    for (final p in of<ProductProvider>().analyticsProducts) p.id: p,
  };
  return ScheduleShop(
    settings: of<BillingSettingsProvider>().settings,
    customer: (id) => customers.where((c) => c.id == id).firstOrNull,
    product: (id) => products[id],
    place: defaultStockLocation(of<SettingsProvider>()),
  );
}
