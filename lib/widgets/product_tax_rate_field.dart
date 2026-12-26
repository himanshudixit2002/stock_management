import 'package:flutter/material.dart';

/// GST rates on goods in India since 22 September 2025. 3% is gold and silver.
const gstRates = <double>[0, 3, 5, 18, 40];

String taxRateLabel(double rate) =>
    rate == rate.roundToDouble() ? '${rate.round()}%' : '$rate%';

/// The tax rate of one product, or "the usual rate" when it has none.
class ProductTaxRateField extends StatelessWidget {
  const ProductTaxRateField({
    super.key,
    required this.label,
    required this.rate,
    required this.defaultRate,
    required this.onChanged,
  });

  final String label;
  final double? rate;
  final double defaultRate;
  final ValueChanged<double?> onChanged;

  /// Stands for "no rate of its own". A dropdown cannot tell a null choice
  /// from nothing chosen.
  static const double _usual = -1;

  @override
  Widget build(BuildContext context) {
    final options = {...gstRates, ?rate}.toList()..sort();
    return DropdownButtonFormField<double>(
      icon: const Icon(Icons.expand_more_rounded),
      key: const Key('product-tax-rate'),
      initialValue: rate ?? _usual,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: const Icon(Icons.percent_rounded),
        helperText: 'Used when this is sold at the counter',
      ),
      items: [
        DropdownMenuItem(
          value: _usual,
          child: Text('Usual rate, ${taxRateLabel(defaultRate)}'),
        ),
        for (final option in options)
          DropdownMenuItem(value: option, child: Text(taxRateLabel(option))),
      ],
      onChanged: (value) =>
          onChanged(value == null || value == _usual ? null : value),
    );
  }
}
