/// Which few features Home shows below the shortcuts.
///
/// Home used to list every feature the user could open, in four sections: a
/// workspace with everything on scrolled past more than thirty tiles. It now
/// shows a handful, and the All features screen holds the rest.
library;

import 'feature_map.dart';
import 'feature_visibility.dart';

/// Useful to nearly any shop.
const List<String> _everyday = [
  'customers',
  'shopScan',
  'purchaseOrders',
  'returns',
  'reorder',
  'profitLoss',
  'billingReports',
  'expiryAlerts',
  'barcodeScanner',
  'stockTake',
  'dashboard',
  'taxSummary',
  'damage',
];

/// Useful only to some, and central to those.
const List<String> _particular = [
  'serviceJobs',
  'boms',
  'jobWork',
  'salesOrders',
  'quotations',
  'batchTracking',
  'creditControl',
  'serials',
  'transfer',
  'priceLists',
  'expenses',
  'shipments',
  'registerSessions',
  'recurringInvoices',
];

/// The [limit] features to show, leaving out any whose route is in
/// [alreadyShown].
///
/// What this device opens most comes first. After that, a workspace that has
/// said what it does gets the particular tools it asked for ahead of the ones
/// everybody has; one that has not said gets the everyday ones, because the
/// particular ones are only on there by default.
List<FeatureEntry> pickHomeTools(
  FeatureVisibility vis, {
  required List<String> mostUsed,
  required Set<String> alreadyShown,
  required int limit,
}) {
  final candidates = [
    for (final e in FeatureMap.all)
      if (e.id != 'aiAssistant' &&
          e.placement != FeaturePlacement.settingsOnly &&
          e.placement != FeaturePlacement.searchOnly &&
          !alreadyShown.contains(e.route) &&
          vis.allows(e))
        e,
  ];
  final order = [
    ...mostUsed,
    ...vis.tailored ? _particular : _everyday,
    ...vis.tailored ? _everyday : _particular,
  ];
  int rank(FeatureEntry e) {
    final at = order.indexOf(e.id);
    // Anything in neither list keeps the catalog's own order, at the end.
    return at >= 0 ? at : order.length + candidates.indexOf(e);
  }

  final ranked = {for (final e in candidates) e: rank(e)};
  final sorted = ranked.keys.toList()
    ..sort((a, b) => ranked[a]!.compareTo(ranked[b]!));
  return sorted.take(limit).toList();
}
