import 'package:flutter/material.dart';

import '../config/theme.dart';
import '../utils/invoice_print_format.dart';
import '../utils/responsive.dart';

/// Lets the shopkeeper pick A4, 58mm, or 80mm before a counter print.
Future<InvoicePrintFormat?> showInvoicePrintFormatSheet(
  BuildContext context, {
  required InvoicePrintFormat selected,
  bool includeA4 = true,
  String title = 'Print format',
}) {
  return showModalBottomSheet<InvoicePrintFormat>(
    context: context,
    backgroundColor: AppTheme.surface(context),
    constraints: Responsive.sheetConstraints(context),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) {
      return InvoicePrintFormatSheet(
        selected: selected,
        includeA4: includeA4,
        title: title,
      );
    },
  );
}

class InvoicePrintFormatSheet extends StatelessWidget {
  const InvoicePrintFormatSheet({
    super.key,
    required this.selected,
    this.includeA4 = true,
    this.title = 'Print format',
  });

  final InvoicePrintFormat selected;
  final bool includeA4;
  final String title;

  @override
  Widget build(BuildContext context) {
    final options = <InvoicePrintFormat>[
      if (includeA4) InvoicePrintFormat.a4,
      InvoicePrintFormat.thermal58,
      InvoicePrintFormat.thermal80,
    ];

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 48,
                height: 5,
                decoration: BoxDecoration(
                  color: AppTheme.dividerStrongC(context),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              title,
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              'A4 stays the full tax invoice. Thermal rolls are for the counter.',
              style: TextStyle(
                fontSize: 12.5,
                color: AppTheme.textSec(context),
              ),
            ),
            const SizedBox(height: 12),
            for (final format in options)
              ListTile(
                key: Key('print-format-${format.storageValue}'),
                contentPadding: EdgeInsets.zero,
                leading: Icon(_iconFor(format)),
                title: Text(format.label),
                subtitle: Text(_subtitleFor(format)),
                trailing: selected == format
                    ? Icon(
                        Icons.check_rounded,
                        color: AppTheme.primary(context),
                      )
                    : null,
                onTap: () => Navigator.of(context).pop(format),
              ),
          ],
        ),
      ),
    );
  }

  static IconData _iconFor(InvoicePrintFormat format) => switch (format) {
    InvoicePrintFormat.a4 => Icons.picture_as_pdf_outlined,
    InvoicePrintFormat.thermal58 => Icons.receipt_long_outlined,
    InvoicePrintFormat.thermal80 => Icons.receipt_outlined,
  };

  static String _subtitleFor(InvoicePrintFormat format) => switch (format) {
    InvoicePrintFormat.a4 => 'Full tax invoice on A4 paper',
    InvoicePrintFormat.thermal58 => 'Compact 2-inch counter receipt',
    InvoicePrintFormat.thermal80 => 'Standard 3-inch counter receipt',
  };
}
