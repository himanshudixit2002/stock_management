import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../config/theme.dart';
import '../../models/bill_scan_model.dart';
import '../../providers/product_provider.dart';
import '../../services/bill_scan_service.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_list_row.dart';
import '../../widgets/show_sheet.dart';
import 'bill_review_screen.dart';

enum BillPickSource { camera, gallery, pdf }

/// Gives at most [most] pages. None when the owner changed their mind.
typedef BillPickerFn =
    Future<List<BillPage>> Function(BillPickSource source, int most);

/// Camera / gallery / PDF → progress pill → review. Nothing writes until Confirm.
class BillScanFlow {
  static Future<void> start(
    BuildContext context, {
    BillPickerFn? picker,
    BillScanFn? scanner,
    BillCommitFn? committer,
    List<BillCatalogItem>? catalog,
  }) async {
    final source = await showSheet<BillPickSource>(
      context: context,
      builder: (ctx) => SlideUpSheet(
        title: 'Add a supplier bill',
        subtitle: 'You check it before anything is saved.',
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: RowPanel(
            children: [
              AppListRow(
                icon: Icons.photo_camera_rounded,
                title: 'Camera',
                subtitle: 'Take a photo of the bill',
                onTap: () => Navigator.pop(ctx, BillPickSource.camera),
              ),
              AppListRow(
                icon: Icons.photo_library_rounded,
                accent: AppTheme.successColor,
                title: 'Gallery',
                subtitle: 'Choose a photo you have',
                onTap: () => Navigator.pop(ctx, BillPickSource.gallery),
              ),
              AppListRow(
                icon: Icons.picture_as_pdf_rounded,
                accent: AppTheme.dangerColor,
                title: 'PDF',
                subtitle: 'Choose a file',
                onTap: () => Navigator.pop(ctx, BillPickSource.pdf),
              ),
            ],
          ),
        ),
      ),
    );
    if (source == null || !context.mounted) return;

    final pages = await _allPages(context, source, picker ?? _defaultPicker);
    if (pages.isEmpty || !context.mounted) return;

    await _scanAndReview(
      context,
      pages: pages,
      scanner: scanner,
      committer: committer,
      catalog: catalog,
      picker: picker,
    );
  }

  /// One photo is most bills. A long one is asked for page by page.
  static Future<List<BillPage>> _allPages(
    BuildContext context,
    BillPickSource source,
    BillPickerFn pick,
  ) async {
    final pages = <BillPage>[];
    while (context.mounted) {
      final room = BillScanService.mostPages - pages.length;
      try {
        pages.addAll((await pick(source, room)).take(room));
      } catch (e) {
        debugPrint('Bill picker failed: ${e.runtimeType}');
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Could not open that. Please try again.'),
            ),
          );
        }
      }
      // A PDF has all its pages in it.
      if (pages.isEmpty || source == BillPickSource.pdf || !context.mounted) {
        return pages;
      }
      final next = await showDialog<_AfterPhoto>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _PagesDialog(pages: pages),
      );
      if (next == _AfterPhoto.read) return pages;
      if (next != _AfterPhoto.another) return const [];
    }
    return const [];
  }

  static Future<List<BillPage>> _defaultPicker(
    BillPickSource source,
    int most,
  ) async {
    if (source == BillPickSource.pdf) {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const ['pdf'],
      );
      return [if (file != null) BillPage(await file.readAsBytes())];
    }
    // The picker makes the photos small before the app ever holds them.
    final side = kBillPhotoSide.toDouble();
    final picker = ImagePicker();
    final photos = source == BillPickSource.camera
        ? [
            ?await picker.pickImage(
              source: ImageSource.camera,
              maxWidth: side,
              maxHeight: side,
              imageQuality: kBillPhotoQuality,
            ),
          ]
        : await picker.pickMultiImage(
            maxWidth: side,
            maxHeight: side,
            imageQuality: kBillPhotoQuality,
            limit: most,
          );
    return [for (final p in photos) BillPage(await p.readAsBytes())];
  }

  static List<BillCatalogItem> catalogFrom(BuildContext context) {
    try {
      final products = context.read<ProductProvider>().analyticsProducts;
      return products
          .map(
            (p) => BillCatalogItem(
              productId: p.id,
              name: p.name,
              barcode: p.barcode,
              currentStock: p.quantity,
              unit: p.baseUnit,
              unitsPerPack: p.unitsPerPack,
              costPrice: p.costPrice,
            ),
          )
          .toList();
    } catch (_) {
      return const [];
    }
  }

  static Future<void> _scanAndReview(
    BuildContext context, {
    required List<BillPage> pages,
    BillScanFn? scanner,
    BillCommitFn? committer,
    List<BillCatalogItem>? catalog,
    BillPickerFn? picker,
  }) async {
    final cancelled = ValueNotifier(false);
    final phase = ValueNotifier('Reading bill…');
    String? error;
    var usedUp = false;

    Future<BillScanResult?> run() async {
      phase.value = 'Reading bill…';
      error = null;
      try {
        final scan = scanner ?? BillScanService().scan;
        final result = await scan(pages);
        if (cancelled.value) return null;
        phase.value = 'Matching with your shop items…';
        await Future<void>.delayed(const Duration(milliseconds: 250));
        return result;
      } catch (e) {
        error = e.toString();
        usedUp = e is BillScanException && e.isUsedUp;
        return null;
      }
    }

    BillScanResult? result;
    try {
      while (context.mounted && !cancelled.value) {
        final future = run();
        if (!context.mounted) return;
        final action = await showDialog<String>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) {
            return _ScanProgressDialog(
              phase: phase,
              future: future,
              onCancel: () {
                cancelled.value = true;
                Navigator.pop(ctx, 'cancel');
              },
            );
          },
        );
        result = await future;
        if (cancelled.value || action == 'cancel') return;
        if (result != null) break;
        if (!context.mounted) return;
        final retry = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Could not read this bill'),
            content: Text(error ?? 'Try a sharper photo or a PDF.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(usedUp ? 'OK' : 'Cancel'),
              ),
              // Not before next month.
              if (!usedUp)
                TextButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Try again'),
                ),
            ],
          ),
        );
        if (retry != true) return;
      }
    } finally {
      cancelled.dispose();
      phase.dispose();
    }

    if (result == null || !context.mounted) return;
    final items = catalog ?? catalogFrom(context);
    final next = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => BillReviewScreen(
          scan: result!,
          pages: pages,
          catalog: items,
          onCommit: committer,
          onScanNext: () => Navigator.of(context).pop('scan_next'),
        ),
      ),
    );
    if (next == 'scan_next' && context.mounted) {
      await start(
        context,
        picker: picker,
        scanner: scanner,
        committer: committer,
        catalog: items,
      );
    }
  }
}

enum _AfterPhoto { read, another }

/// What was photographed, and whether there is more of it.
class _PagesDialog extends StatelessWidget {
  const _PagesDialog({required this.pages});

  final List<BillPage> pages;

  @override
  Widget build(BuildContext context) {
    final height = (MediaQuery.sizeOf(context).height * 0.4).clamp(
      120.0,
      340.0,
    );
    final full = pages.length >= BillScanService.mostPages;
    return AlertDialog(
      title: Text(pages.length == 1 ? '1 page' : '${pages.length} pages'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            // The page just added is the one to look at.
            reverse: true,
            child: Row(
              spacing: 10,
              children: [
                for (final (i, page) in pages.indexed)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(AppTheme.radiusMD),
                    child: Image.memory(
                      page.bytes,
                      height: height,
                      cacheHeight: 900,
                      semanticLabel: 'Page ${i + 1}',
                      errorBuilder: (context, _, _) => Container(
                        width: height * 0.7,
                        height: height,
                        color: AppTheme.toyTile(context),
                        child: Icon(
                          Icons.receipt_long_rounded,
                          color: AppTheme.textSec(context),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          const Text('Can you read it, from the first item to the total?'),
          const SizedBox(height: 14),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, _AfterPhoto.read),
            child: const Text('Read this bill'),
          ),
          const SizedBox(height: 4),
          TextButton.icon(
            onPressed: full
                ? null
                : () => Navigator.pop(context, _AfterPhoto.another),
            icon: const Icon(Icons.add_a_photo_outlined, size: 18),
            label: const Text('Add another page'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
  }
}

class _ScanProgressDialog extends StatefulWidget {
  const _ScanProgressDialog({
    required this.phase,
    required this.future,
    required this.onCancel,
  });

  final ValueNotifier<String> phase;
  final Future<BillScanResult?> future;
  final VoidCallback onCancel;

  @override
  State<_ScanProgressDialog> createState() => _ScanProgressDialogState();
}

class _ScanProgressDialogState extends State<_ScanProgressDialog> {
  @override
  void initState() {
    super.initState();
    widget.future.whenComplete(() {
      if (mounted) Navigator.of(context).pop('done');
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircularProgressIndicator(),
          const SizedBox(height: 16),
          ValueListenableBuilder<String>(
            valueListenable: widget.phase,
            builder: (context, label, _) => Text(
              label,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: widget.onCancel, child: const Text('Cancel')),
      ],
    );
  }
}

/// Compact entry used on Stock-In.
class ScanSupplierBillButton extends StatelessWidget {
  const ScanSupplierBillButton({
    super.key,
    this.onPressed,
    this.inHead = false,
  });

  final VoidCallback? onPressed;

  /// Among the buttons in the head of a page, only as wide as its words.
  final bool inHead;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      style: inHead
          ? OutlinedButton.styleFrom(
              minimumSize: const Size(0, 42),
              padding: const EdgeInsets.symmetric(horizontal: 14),
            )
          : null,
      onPressed: onPressed ?? () => BillScanFlow.start(context),
      icon: const Icon(Icons.document_scanner_rounded),
      label: const Text('Scan Supplier Bill'),
    );
  }
}
