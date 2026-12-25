import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../services/bill_scan_service.dart';

/// The bill that was photographed, as large as one likes.
Future<void> showBillPhotos(BuildContext context, List<BillPage> pages) =>
    showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        insetPadding: const EdgeInsets.all(16),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            if (pages.every((page) => page.isPdf))
              const Padding(
                padding: EdgeInsets.fromLTRB(24, 24, 60, 24),
                child: Text('This bill is a PDF. The lines were read from it.'),
              )
            else
              InteractiveViewer(
                maxScale: 8,
                child: FittedBox(child: BillPhotos(pages)),
              ),
            Positioned(
              top: 6,
              right: 6,
              child: IconButton.filledTonal(
                tooltip: 'Close',
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close_rounded),
              ),
            ),
          ],
        ),
      ),
    );

/// The pages below each other.
class BillPhotos extends StatelessWidget {
  const BillPhotos(this.pages, {super.key});

  final List<BillPage> pages;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final (i, page) in pages.indexed)
        if (!page.isPdf)
          Image.memory(
            page.bytes,
            semanticLabel: 'Page ${i + 1} of the bill',
            errorBuilder: (context, _, _) => Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'This photo cannot be shown here.',
                style: TextStyle(color: AppTheme.textSec(context)),
              ),
            ),
          ),
    ],
  );
}
