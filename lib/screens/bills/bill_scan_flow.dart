import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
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

class PickedBill {
  const PickedBill({
    required this.bytes,
    required this.mimeType,
    required this.filename,
  });

  final Uint8List bytes;
  final String mimeType;
  final String filename;
}

typedef BillPickerFn = Future<PickedBill?> Function(BillPickSource source);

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

    final pick = picker ?? _defaultPicker;
    PickedBill? picked;
    try {
      picked = await pick(source);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not open the picker: $e')),
        );
      }
      return;
    }
    if (picked == null || !context.mounted) return;

    await _scanAndReview(
      context,
      picked: picked,
      scanner: scanner,
      committer: committer,
      catalog: catalog,
      picker: picker,
    );
  }

  static Future<PickedBill?> _defaultPicker(BillPickSource source) async {
    if (source == BillPickSource.camera && !kIsWeb) {
      final shot = await ImagePicker().pickImage(
        source: ImageSource.camera,
        maxWidth: 2048,
        maxHeight: 2048,
        imageQuality: 85,
      );
      if (shot == null) return null;
      final bytes = await shot.readAsBytes();
      return PickedBill(
        bytes: bytes,
        mimeType: BillScanService.mimeForFilename(shot.name),
        filename: shot.name,
      );
    }

    final file = await FilePicker.pickFile(
      type: source == BillPickSource.pdf ? FileType.custom : FileType.image,
      allowedExtensions: source == BillPickSource.pdf ? const ['pdf'] : null,
    );
    if (file == null) return null;
    return PickedBill(
      bytes: await file.readAsBytes(),
      mimeType: BillScanService.mimeForFilename(
        file.name,
        fallback: source == BillPickSource.pdf
            ? 'application/pdf'
            : 'image/jpeg',
      ),
      filename: file.name,
    );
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
    required PickedBill picked,
    BillScanFn? scanner,
    BillCommitFn? committer,
    List<BillCatalogItem>? catalog,
    BillPickerFn? picker,
  }) async {
    final cancelled = ValueNotifier(false);
    final phase = ValueNotifier('Reading bill…');
    String? error;

    Future<BillScanResult?> run() async {
      phase.value = 'Reading bill…';
      error = null;
      try {
        final scan = scanner ?? BillScanService().scan;
        final result = await scan(
          bytes: picked.bytes,
          mimeType: picked.mimeType,
          filename: picked.filename,
        );
        if (cancelled.value) return null;
        phase.value = 'Matching with your shop items…';
        await Future<void>.delayed(const Duration(milliseconds: 250));
        return result;
      } catch (e) {
        error = e.toString();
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
                child: const Text('Cancel'),
              ),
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
          billBytes: picked.bytes,
          fallbackMimeType: picked.mimeType,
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
