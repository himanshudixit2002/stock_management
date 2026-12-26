import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/theme.dart';
import '../../models/product_model.dart';
import '../../models/serial_model.dart';
import '../../providers/serial_provider.dart';
import '../../providers/settings_provider.dart';
import '../../utils/dialogs.dart';
import '../../widgets/animations.dart';
import '../../widgets/product_picker.dart';
import '../../widgets/product_visuals.dart';
import '../../utils/date_formats.dart';
import '../../utils/default_location.dart';

/// Registers a batch of serial numbers against one product.
class RegisterSerialsSheet extends StatefulWidget {
  const RegisterSerialsSheet({
    super.key,
    required this.products,
    required this.userId,
    required this.userName,
  });

  final List<ProductModel> products;
  final String userId;
  final String userName;

  @override
  State<RegisterSerialsSheet> createState() => _RegisterSerialsSheetState();
}

class _RegisterSerialsSheetState extends State<RegisterSerialsSheet> {
  final TextEditingController _numbers = TextEditingController();
  final TextEditingController _batchNumber = TextEditingController();
  final _productField = GlobalKey();

  ProductModel? _product;
  String _location = '';
  DateTime? _warrantyUntil;

  /// What is missing or wrong. Told at the fields: a message at the bottom of
  /// the page stands behind this sheet, and the button seemed to do nothing.
  String? _productProblem;
  String? _numbersProblem;

  @override
  void initState() {
    super.initState();
    _location = defaultStockLocation(context.read<SettingsProvider>());
    _numbers.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _numbers.dispose();
    _batchNumber.dispose();
    super.dispose();
  }

  /// One serial per line or comma. Blank entries are dropped, and duplicates
  /// within the paste are collapsed here so the count on screen matches what
  /// will actually be written.
  List<String> get _parsedNumbers {
    final seen = <String>{};
    final out = <String>[];
    for (final raw in _numbers.text.split(RegExp(r'[\n,]'))) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) continue;
      if (!seen.add(SerialModel.normalizeSerial(trimmed))) continue;
      out.add(trimmed);
    }
    return out;
  }

  Future<void> _pickProduct() async {
    final picked = await showProductPicker(
      context: context,
      products: widget.products,
      selectedProductId: _product?.id,
      title: 'Which product?',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _product = picked;
      _productProblem = null;
    });
  }

  Future<void> _pickWarranty() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _warrantyUntil ?? DateTime(now.year + 1, now.month, now.day),
      firstDate: now,
      lastDate: DateTime(now.year + 20),
    );
    if (picked != null && mounted) setState(() => _warrantyUntil = picked);
  }

  Future<void> _submit() async {
    final product = _product;
    final numbers = _parsedNumbers;
    setState(() {
      _productProblem = product == null ? 'Choose a product first.' : null;
      _numbersProblem = numbers.isEmpty
          ? 'Enter at least one serial number.'
          : null;
    });
    if (product == null) {
      // It is the first field, and may be out of sight by now.
      if (_productField.currentContext case final field?) {
        unawaited(Scrollable.ensureVisible(field, alignment: .5));
      }
      return;
    }
    if (numbers.isEmpty) return;

    final now = DateTime.now();
    final provider = context.read<SerialProvider>();
    final accepted = await provider.register([
      for (final number in numbers)
        SerialModel(
          id: '',
          serialNumber: number,
          productId: product.id,
          productName: product.name,
          batchNumber: _batchNumber.text.trim(),
          location: _location,
          status: SerialStatus.inStock,
          warrantyUntil: _warrantyUntil,
          history: [
            SerialEvent(
              action: 'Registered',
              note: 'Received into $_location',
              userId: widget.userId,
              userName: widget.userName,
              at: now,
            ),
          ],
          createdBy: widget.userId,
          createdByName: widget.userName,
          createdAt: now,
          updatedAt: now,
        ),
    ]);

    if (!mounted) return;
    final rejected = provider.lastRejected;
    if (accepted == 0) {
      setState(
        () => _numbersProblem =
            provider.errorMessage ?? 'All these numbers are already saved.',
      );
      return;
    }

    Navigator.of(context).pop();
    if (rejected.isEmpty) {
      showSuccessSnackBar(
        context,
        accepted == 1 ? '1 piece added.' : '$accepted pieces added.',
      );
    } else {
      // Named rather than counted: the operator needs to know which labels to
      // go and check.
      showInfoSnackBar(
        context,
        '$accepted added. Already saved before: ${rejected.take(5).join(', ')}'
        '${rejected.length > 5 ? ' and ${rejected.length - 5} more' : ''}.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final locations = context.watch<SettingsProvider>().locations;
    final busy = context.watch<SerialProvider>().isBusy;
    final count = _parsedNumbers.length;
    final location = DropdownButtonFormField<String>(
      icon: const Icon(Icons.expand_more_rounded),
      initialValue: locations.contains(_location) ? _location : null,
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'Place'),
      items: [
        for (final location in locations)
          DropdownMenuItem(
            value: location,
            child: Text(location, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (value) {
        if (value != null) setState(() => _location = value);
      },
    );
    final batch = TextField(
      controller: _batchNumber,
      decoration: const InputDecoration(labelText: 'Batch (optional)'),
    );
    // Side by side they show a word each on a small phone or with big letters.
    final under =
        MediaQuery.sizeOf(context).width /
            MediaQuery.textScalerOf(context).scale(1) <
        330;

    return SlideUpSheet(
      title: 'Add serial numbers',
      subtitle: 'Each one with its own serial number',
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          16,
          20,
          24 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _TapField(
              key: _productField,
              label: 'Product',
              errorText: _productProblem,
              value: _product?.name,
              onTap: _pickProduct,
              leading: switch (_product) {
                final product? => Padding(
                  padding: const EdgeInsets.fromLTRB(12, 7, 10, 7),
                  child: ProductAvatar.of(product, size: 32),
                ),
                null => const Icon(Icons.inventory_2_outlined),
              },
              trailing: const Icon(Icons.expand_more_rounded),
            ),
            const SizedBox(height: 12),
            if (under) ...[
              location,
              const SizedBox(height: 12),
              batch,
            ] else
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 12,
                children: [
                  Expanded(child: location),
                  Expanded(child: batch),
                ],
              ),
            const SizedBox(height: 12),
            TextField(
              controller: _numbers,
              minLines: 4,
              maxLines: 8,
              onChanged: (_) => setState(() => _numbersProblem = null),
              decoration: InputDecoration(
                labelText: 'Serial numbers',
                errorText: _numbersProblem,
                helperText: count == 0
                    ? 'One on each line, or with commas between them'
                    : count == 1
                    ? '1 number ready'
                    : '$count different numbers ready',
                alignLabelWithHint: true,
              ),
            ),
            const SizedBox(height: 12),
            _TapField(
              label: 'Warranty until (optional)',
              value: _warrantyUntil == null
                  ? null
                  : AppDates.day.format(_warrantyUntil!),
              onTap: _pickWarranty,
              leading: const Icon(Icons.verified_user_outlined),
              trailing: _warrantyUntil == null
                  ? null
                  : IconButton(
                      tooltip: 'Clear the date',
                      onPressed: () => setState(() => _warrantyUntil = null),
                      icon: const Icon(Icons.close_rounded, size: 18),
                    ),
            ),
            const SizedBox(height: 20),
            ShimmerButton(
              label: busy
                  ? 'Saving...'
                  : switch (count) {
                      0 => 'Add serial numbers',
                      1 => 'Add 1 serial number',
                      _ => 'Add $count serial numbers',
                    },
              onPressed: busy || count == 0 ? null : _submit,
            ),
          ],
        ),
      ),
    );
  }
}

/// A field that opens something instead of the keyboard, drawn like the ones
/// beside it: its name stays above it when it is filled.
class _TapField extends StatelessWidget {
  const _TapField({
    super.key,
    required this.label,
    required this.value,
    required this.leading,
    required this.onTap,
    this.trailing,
    this.errorText,
  });

  final String label;
  final String? value;
  final Widget leading;
  final Widget? trailing;
  final String? errorText;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(AppTheme.radiusMD),
    child: InputDecorator(
      isEmpty: value == null,
      decoration: InputDecoration(
        labelText: label,
        errorText: errorText,
        prefixIcon: leading,
        suffixIcon: trailing,
      ),
      // Also when nothing is chosen there is a line of text, so that the field
      // keeps its height.
      child: Text(
        value ?? '',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.bodyLarge,
      ),
    ),
  );
}
