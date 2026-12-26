import 'package:flutter/material.dart';

import '../../../config/feature_map.dart';
import '../../../config/feature_visibility.dart';
import '../../../config/routes.dart';
import '../../../config/theme.dart';
import '../../../guide/guide_parts.dart';
import '../../../utils/responsive.dart';
import '../../../widgets/app_list_row.dart';
import '../../../widgets/show_sheet.dart';
import '../../bills/bill_scan_flow.dart';

/// Every way to get products in, easiest first.
///
/// The video walk was only offered while setting a shop up, so a shop that
/// already had one product never saw it. Everywhere a product can be added
/// shows this same list.
class AddProductsWays extends StatelessWidget {
  const AddProductsWays({
    super.key,
    required this.onVideo,
    required this.onBill,
    required this.onExcel,
    this.onScanBarcode,
    required this.onType,
  });

  /// The ways the signed-in person may use, each opening its own screen.
  ///
  /// [before] runs first, to close the sheet the list is in.
  factory AddProductsWays.of(BuildContext context, {VoidCallback? before}) {
    final vis = FeatureVisibility.watch(context);
    final navigator = Navigator.of(context);
    VoidCallback open(String route) => () {
      before?.call();
      navigator.pushNamed(route);
    };
    return AddProductsWays(
      onVideo: vis.allowsId('shopScan') ? open(AppRoutes.shopScan) : null,
      onBill: vis.allowsId(FeatureMap.billPhotos)
          ? () {
              before?.call();
              BillScanFlow.start(navigator.context);
            }
          : null,
      onExcel: vis.allowsId('excelImport') ? open(AppRoutes.excelImport) : null,
      onType: open(AppRoutes.addProduct),
    );
  }

  /// Null hides the row when the owner has switched this off.
  final VoidCallback? onVideo;

  /// Null hides the row for somebody whose plan does not read bills, or who may
  /// not put goods in.
  final VoidCallback? onBill;
  final VoidCallback? onExcel;
  final VoidCallback? onScanBarcode;
  final VoidCallback onType;

  @override
  Widget build(BuildContext context) {
    return Column(
      key: GuidePart.waysToAdd,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (onVideo case final video?)
          AppListRow(
            icon: Icons.videocam_rounded,
            title: 'Add products by video',
            subtitle: 'Fastest. Show your shelves and say the prices',
            accent: AppTheme.marigold,
            highlighted: true,
            onTap: video,
          ),
        if (onBill case final bill?)
          AppListRow(
            icon: Icons.document_scanner_rounded,
            title: 'Photo of a supplier bill',
            subtitle: 'I read the bill and add everything on it',
            onTap: bill,
          ),
        if (onExcel case final excel?)
          AppListRow(
            icon: Icons.upload_file_rounded,
            title: 'Bring your list',
            subtitle: 'From Excel, Tally, Vyapar, WhatsApp or a notebook',
            onTap: excel,
          ),
        if (onScanBarcode case final scanBarcode?)
          AppListRow(
            icon: Icons.qr_code_scanner_rounded,
            title: 'Scan a barcode',
            subtitle: 'Add products one by one with the camera',
            onTap: scanBarcode,
          ),
        AppListRow(
          icon: Icons.edit_rounded,
          title: 'Type it in',
          subtitle: 'Name, price and stock',
          onTap: onType,
        ),
      ],
    );
  }
}

/// Asks how to add products, or goes straight to the form for somebody who has
/// no other way.
Future<void> showAddProductsSheet(BuildContext context) async {
  final vis = FeatureVisibility.read(context);
  final typingOnly = !const [
    'shopScan',
    FeatureMap.billPhotos,
    'excelImport',
  ].any(vis.allowsId);
  if (typingOnly) {
    await Navigator.pushNamed(context, AppRoutes.addProduct);
    return;
  }
  await showSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    constraints: Responsive.sheetConstraints(context),
    builder: (sheet) => SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          AppTheme.spacingMD,
          // Where a phone has the handle.
          SheetInMiddle.isHere(sheet) ? AppTheme.spacingLG : 0,
          AppTheme.spacingMD,
          AppTheme.spacingLG,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppTheme.spacingLG,
                0,
                AppTheme.spacingLG,
                AppTheme.spacingMD,
              ),
              child: Semantics(
                container: true,
                header: true,
                child: Text(
                  'How do you want to add products?',
                  style: Theme.of(
                    sheet,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
            ),
            AddProductsWays.of(sheet, before: () => Navigator.pop(sheet)),
          ],
        ),
      ),
    ),
  );
}
