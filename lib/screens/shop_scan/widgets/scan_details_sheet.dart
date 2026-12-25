import 'package:flutter/material.dart';

import '../../../config/shop_scan_words.dart';
import '../../../config/theme.dart';
import '../../../models/shop_scan_item.dart';
import '../../../services/shop_scan/shop_scan_controller.dart';
import '../../../utils/responsive.dart';
import '../../../widgets/show_sheet.dart';

/// Everything about a product that is usually right already, for the times it
/// is not.
Future<void> showScanDetails(
  BuildContext context, {
  required ShopScanController controller,
  required ShopScanItem item,
  required ShopScanWords words,
}) => showSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  constraints: Responsive.sheetConstraints(context),
  builder: (_) =>
      _DetailsSheet(controller: controller, item: item, words: words),
);

class _DetailsSheet extends StatefulWidget {
  const _DetailsSheet({
    required this.controller,
    required this.item,
    required this.words,
  });

  final ShopScanController controller;
  final ShopScanItem item;
  final ShopScanWords words;

  @override
  State<_DetailsSheet> createState() => _DetailsSheetState();
}

class _DetailsSheetState extends State<_DetailsSheet> {
  late final _name = TextEditingController(text: widget.item.name);
  late final _brand = TextEditingController(text: widget.item.brand);
  late final _size = TextEditingController(text: widget.item.size);
  late final _category = TextEditingController(text: widget.item.category);
  late String _unit = widget.item.unit;

  @override
  void dispose() {
    for (final c in [_name, _brand, _size, _category]) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    widget.controller
      ..setName(widget.item.id, _name.text)
      ..setDetails(
        widget.item.id,
        brand: _brand.text.trim(),
        size: _size.text.trim(),
        category: _category.text.trim(),
        unit: _unit,
      );
    Navigator.pop(context);
  }

  Widget _box(TextEditingController text, String label) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      controller: text,
      textCapitalization: TextCapitalization.words,
      decoration: InputDecoration(labelText: label),
    ),
  );

  /// Choices as buttons, so the usual ones need no typing.
  Widget _chips(
    List<String> choices,
    String chosen,
    ValueChanged<String> onPick,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Wrap(
      spacing: 8,
      children: [
        for (final choice in choices)
          ChoiceChip(
            label: Text(choice),
            selected: choice.toLowerCase() == chosen.trim().toLowerCase(),
            onSelected: (_) => setState(() => onPick(choice)),
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final w = widget.words;
    final known = widget.controller.context;
    final units = {_unit, ...known.units.take(8), 'pcs', 'kg'}.toList();
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        4,
        20,
        16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              w.details,
              style: TextStyle(
                fontFamily: AppTheme.displayFamily,
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: AppTheme.textPri(context),
              ),
            ),
            const SizedBox(height: 16),
            _box(_name, w.name),
            Row(
              children: [
                Expanded(child: _box(_brand, w.brand)),
                const SizedBox(width: 12),
                Expanded(child: _box(_size, w.size)),
              ],
            ),
            _box(_category, w.category),
            if (known.categories.isNotEmpty)
              _chips(
                known.categories.take(10).toList(),
                _category.text,
                (c) => _category.text = c,
              ),
            Text(
              w.unit,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: AppTheme.textSec(context),
              ),
            ),
            const SizedBox(height: 4),
            _chips(units, _unit, (u) => _unit = u),
            if (widget.item.barcode.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Row(
                  children: [
                    Icon(
                      Icons.qr_code_rounded,
                      size: 20,
                      color: AppTheme.textTer(context),
                    ),
                    const SizedBox(width: 8),
                    Text(widget.item.barcode),
                  ],
                ),
              ),
            SizedBox(
              height: 52,
              child: FilledButton(onPressed: _save, child: Text(w.save)),
            ),
          ],
        ),
      ),
    );
  }
}
