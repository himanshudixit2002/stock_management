import 'package:flutter/material.dart';

import '../../config/feature_map.dart';
import '../../config/feature_visibility.dart';
import '../../utils/desk.dart';
import '../../utils/responsive.dart';
import '../app_list_row.dart';
import '../show_sheet.dart';

/// Until this day the pages had other names.
final namesChanged = DateTime(2026, 12, 26);

/// Whether somebody may still look for an old name, whose first product is from
/// [since]. Who came later never knew them, and after two months nobody asks.
bool looksForOldNames(DateTime? since, {DateTime? now}) =>
    since != null &&
    since.isBefore(namesChanged) &&
    (now ?? DateTime.now()).isBefore(
      namesChanged.add(const Duration(days: 60)),
    );

/// What stood on the pages before [namesChanged], word for word, by the page that
/// does the same now. The daily jobs first. It is about that day alone, so a name
/// that changes later does not go in here.
const _before = [
  ('stockIn', 'Stock In, Bulk Stock In'),
  ('stockOut', 'Stock Out'),
  ('transfer', 'Transfer'),
  ('hold', 'Keep stock aside'),
  ('purchaseOrders', 'Purchase Orders, Buy again'),
  ('salesOrders', 'Sales Orders'),
  ('aging', 'Late payments'),
  ('closeDay', 'Register Shifts'),
  ('categories', 'Categories, Companies, Locations'),
  ('changePrices', 'Bulk Edit'),
  ('excelImport', 'Import from Excel, Update from Excel'),
  ('transactionHistory', 'Full History, Activity Timeline'),
  ('priceHistory', 'Price changes'),
  ('userManagement', 'User Management'),
  ('roles', 'Roles'),
];

/// The pages somebody may open that had another name, with that name.
List<({FeatureEntry page, String before})> pagesWithNewNames(
  FeatureVisibility vis,
) => [
  for (final (id, before) in _before)
    if (FeatureMap.getById(id) case final page? when vis.allows(page))
      (page: page, before: before),
];

/// Every page that was called something else, and one tap to it.
Future<void> showNewNames(BuildContext context) async {
  final pages = pagesWithNewNames(FeatureVisibility.read(context));
  final route = await showSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: Responsive.sheetConstraints(context),
    builder: (_) => _NewNames(pages),
  );
  if (route != null && context.mounted) Navigator.pushNamed(context, route);
}

class _NewNames extends StatelessWidget {
  const _NewNames(this.pages);

  final List<({FeatureEntry page, String before})> pages;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(20, Desk.of(context) ? 20 : 4, 20, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                container: true,
                header: true,
                child: Text(
                  'New names',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Everything you did there is still there. '
                'Search finds the old names too.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ],
          ),
        ),
        Flexible(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
            children: [
              for (final (:page, :before) in pages)
                AppListRow(
                  inPanel: true,
                  icon: page.icon,
                  title: page.label,
                  subtitle: 'Before: $before',
                  onTap: () => Navigator.pop(context, page.route),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}
