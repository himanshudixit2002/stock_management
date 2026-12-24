import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/theme.dart';
import '../../models/bill_scan_model.dart';
import '../../providers/billing_settings_provider.dart';
import '../../services/bill_scan_service.dart';
import '../../utils/currency.dart';
import '../../utils/product_look.dart';
import '../../utils/responsive.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_bar_title_row.dart';
import '../../widgets/bottom_action_bar.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/record_card.dart';

/// Review every OCR line before anything writes to the stock ledger.
class BillReviewScreen extends StatefulWidget {
  const BillReviewScreen({
    super.key,
    required this.scan,
    this.billBytes,
    this.fallbackMimeType = '',
    this.catalog = const [],
    this.onCommit,
    this.onScanNext,
  });

  final BillScanResult scan;
  final Uint8List? billBytes;
  final String fallbackMimeType;
  final List<BillCatalogItem> catalog;
  final BillCommitFn? onCommit;
  final VoidCallback? onScanNext;

  @override
  State<BillReviewScreen> createState() => _BillReviewScreenState();
}

class _LineControllers {
  _LineControllers(BillScanLine line)
    : qty = TextEditingController(
        text: line.qty == line.qty.roundToDouble()
            ? '${line.qty.round()}'
            : '${line.qty}',
      ),
      rate = TextEditingController(text: line.buyRate.toStringAsFixed(2)),
      name = TextEditingController(text: line.newItem?.name ?? line.rawName),
      unit = TextEditingController(text: line.newItem?.unit ?? line.unit);

  final TextEditingController qty;
  final TextEditingController rate;
  final TextEditingController name;
  final TextEditingController unit;

  void dispose() {
    qty.dispose();
    rate.dispose();
    name.dispose();
    unit.dispose();
  }
}

final _decimalFormatter = FilteringTextInputFormatter.allow(
  RegExp(r'^\d*\.?\d*'),
);

class _BillReviewScreenState extends State<BillReviewScreen> {
  late final TextEditingController _supplier;
  late final TextEditingController _billNumber;
  late final TextEditingController _billDate;
  late final TextEditingController _total;
  late List<BillScanLine> _lines;
  late List<_LineControllers> _lineCtrls;
  bool _committing = false;
  bool _locked = false;
  int _added = 0;
  String? _error;

  String get _effectiveMimeType => widget.scan.mimeType.isNotEmpty
      ? widget.scan.mimeType
      : widget.fallbackMimeType;

  @override
  void initState() {
    super.initState();
    _supplier = TextEditingController(text: widget.scan.supplierName);
    _billNumber = TextEditingController(text: widget.scan.billNumber);
    _billDate = TextEditingController(text: widget.scan.billDate);
    _total = TextEditingController(
      text: widget.scan.totalAmount == 0
          ? ''
          : widget.scan.totalAmount.toStringAsFixed(2),
    );
    _lines = widget.scan.lines;
    _lineCtrls = [for (final line in _lines) _LineControllers(line)];
  }

  @override
  void dispose() {
    _supplier.dispose();
    _billNumber.dispose();
    _billDate.dispose();
    _total.dispose();
    for (final c in _lineCtrls) {
      c.dispose();
    }
    super.dispose();
  }

  int get _checkedCount => _lines.where((l) => l.checked).length;

  int get _amberCount => _lines.where((l) => l.isAmbiguousUnresolved).length;

  bool _isLineValid(int i) {
    final q = double.tryParse(_lineCtrls[i].qty.text.trim());
    final r = double.tryParse(_lineCtrls[i].rate.text.trim());
    return q != null &&
        q.isFinite &&
        q > 0 &&
        r != null &&
        r.isFinite &&
        r >= 0;
  }

  bool get _hasInvalidCheckedLine {
    for (var i = 0; i < _lines.length; i++) {
      if (_lines[i].checked && !_isLineValid(i)) return true;
    }
    return false;
  }

  bool get _canCommit =>
      !_locked &&
      !_committing &&
      _checkedCount > 0 &&
      _amberCount == 0 &&
      !_hasInvalidCheckedLine;

  Future<void> _commit() async {
    if (!_canCommit) return;
    setState(() {
      _committing = true;
      _error = null;
    });
    widget.scan.supplierName = _supplier.text.trim();
    widget.scan.billNumber = _billNumber.text.trim();
    widget.scan.billDate = _billDate.text.trim();
    widget.scan.totalAmount = double.tryParse(_total.text.trim()) ?? 0;
    try {
      final commit = widget.onCommit ?? BillScanService().commit;
      final result = await commit(widget.scan);
      if (!mounted) return;
      if (!result.success) {
        final msg = result.message.trim().isNotEmpty
            ? result.message.trim()
            : (result.error ?? '').trim().isNotEmpty
            ? result.error!.trim()
            : 'Could not add this bill to stock. Try again.';
        setState(() {
          _committing = false;
          _error = msg;
        });
        return;
      }
      setState(() {
        _committing = false;
        _locked = true;
        _added = result.added;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _committing = false;
        _error = e.toString();
      });
    }
  }

  void _refreshAfter(BillScanLine line) {
    final before = line.beforeStock ?? line.matchedProduct?.currentStock ?? 0;
    line.afterStock = before + line.qty.round();
  }

  Future<void> _searchCatalog(BillScanLine line) async {
    final picked = await showModalBottomSheet<BillCatalogItem>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _CatalogSearchSheet(catalog: widget.catalog),
    );
    if (picked == null || !mounted) return;
    setState(() {
      line.applyMatch(
        BillCandidate(
          productId: picked.productId,
          name: picked.name,
          barcode: picked.barcode,
          currentStock: picked.currentStock,
          unit: picked.unit,
          costPrice: picked.costPrice,
        ),
      );
    });
  }

  void _zoomBill() {
    final bytes = widget.billBytes;
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(16),
        child: bytes == null
            ? const Padding(
                padding: EdgeInsets.all(24),
                child: Text('There is no bill photo to look at.'),
              )
            : InteractiveViewer(
                child: _effectiveMimeType == 'application/pdf'
                    ? const Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                          'PDF bill attached. Line items were read from the file.',
                        ),
                      )
                    : Image.memory(
                        bytes,
                        fit: BoxFit.contain,
                        errorBuilder: (_, _, _) => const Padding(
                          padding: EdgeInsets.all(24),
                          child: Text('Could not preview this bill image.'),
                        ),
                      ),
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.bg(context),
      appBar: AppBar(
        title: const AppBarTitleRow(
          icon: Icons.document_scanner_rounded,
          color: AppTheme.successColor,
          title: 'Review supplier bill',
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: ResponsiveCenter(
              maxWidth: _pageWidth,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                children: [
                  _HeaderStrip(
                    supplier: _supplier,
                    billNumber: _billNumber,
                    billDate: _billDate,
                    total: _total,
                    lineCount: _lines.length,
                    enabled: !_locked,
                    thumbnail: widget.billBytes,
                    mimeType: _effectiveMimeType,
                    onZoom: _zoomBill,
                  ),
                  const SizedBox(height: 12),
                  for (var i = 0; i < _lines.length; i++) ...[
                    _LineCard(
                      line: _lines[i],
                      controllers: _lineCtrls[i],
                      enabled: !_locked,
                      onChanged: () => setState(() => _refreshAfter(_lines[i])),
                      onPickCandidate: (c) =>
                          setState(() => _lines[i].applyMatch(c)),
                      onSearch: () => _searchCatalog(_lines[i]),
                      onNewItem: () => setState(_lines[i].applyNewItem),
                      onLinkExisting: () => _searchCatalog(_lines[i]),
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (_error != null)
                    Text(
                      _error!,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: AppTheme.danger(context),
                      ),
                    ),
                ],
              ),
            ),
          ),
          BottomActionBar(
            maxWidth: _pageWidth,
            minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: _locked
                ? _DoneBar(
                    added: _added,
                    onScanNext:
                        widget.onScanNext ??
                        () => Navigator.of(context).pop('scan_next'),
                    onDone: () => Navigator.of(context).pop('done'),
                  )
                : _CommitBar(
                    checkedCount: _checkedCount,
                    amberCount: _amberCount,
                    committing: _committing,
                    canCommit: _canCommit,
                    onConfirm: _commit,
                    onCancel: () => Navigator.of(context).maybePop(),
                  ),
          ),
        ],
      ),
    );
  }

  static const double _pageWidth = 720;
}

/// "1 item", "3 items".
String _items(int count) => count == 1 ? '1 item' : '$count items';

/// The shop's own currency, in front of an amount.
String _currency(BuildContext context) =>
    '${Money.symbolOrFallback(context.watch<BillingSettingsProvider?>()?.settings.currencySymbol)} ';

class _HeaderStrip extends StatelessWidget {
  const _HeaderStrip({
    required this.supplier,
    required this.billNumber,
    required this.billDate,
    required this.total,
    required this.lineCount,
    required this.enabled,
    required this.onZoom,
    this.thumbnail,
    this.mimeType = '',
  });

  final TextEditingController supplier;
  final TextEditingController billNumber;
  final TextEditingController billDate;
  final TextEditingController total;
  final int lineCount;
  final bool enabled;
  final VoidCallback onZoom;
  final Uint8List? thumbnail;
  final String mimeType;

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      useContentVariant: true,
      padding: const EdgeInsets.all(14),
      child: Column(
        children: [
          Row(
            children: [
              Tooltip(
                message: 'Look at the bill',
                child: GestureDetector(
                  onTap: onZoom,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(AppTheme.radiusSM),
                    child: Container(
                      width: 54,
                      height: 66,
                      color: AppTheme.toyTile(context),
                      child: thumbnail == null || mimeType == 'application/pdf'
                          ? Icon(
                              mimeType == 'application/pdf'
                                  ? Icons.picture_as_pdf_rounded
                                  : Icons.receipt_long_rounded,
                              color: AppTheme.textSec(context),
                            )
                          : Image.memory(
                              thumbnail!,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => Icon(
                                Icons.broken_image_outlined,
                                color: AppTheme.textSec(context),
                              ),
                            ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: supplier,
                  enabled: enabled,
                  decoration: const InputDecoration(labelText: 'Supplier'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: billNumber,
                  enabled: enabled,
                  decoration: const InputDecoration(
                    labelText: 'Bill number',
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: billDate,
                  enabled: enabled,
                  decoration: const InputDecoration(
                    labelText: 'Date',
                    isDense: true,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${_items(lineCount)} on this bill',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: total,
                  enabled: enabled,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [_decimalFormatter],
                  decoration: InputDecoration(
                    labelText: 'Total',
                    isDense: true,
                    prefixText: _currency(context),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LineCard extends StatelessWidget {
  const _LineCard({
    required this.line,
    required this.controllers,
    required this.enabled,
    required this.onChanged,
    required this.onPickCandidate,
    required this.onSearch,
    required this.onNewItem,
    required this.onLinkExisting,
  });

  final BillScanLine line;
  final _LineControllers controllers;
  final bool enabled;
  final VoidCallback onChanged;
  final ValueChanged<BillCandidate> onPickCandidate;
  final VoidCallback onSearch;
  final VoidCallback onNewItem;
  final VoidCallback onLinkExisting;

  (String, Color) _state(BuildContext context) => switch (line.status) {
    BillLineStatus.matched => ('In your shop', AppTheme.success(context)),
    BillLineStatus.ambiguous => ('Choose which', AppTheme.warning(context)),
    BillLineStatus.unmatched => ('New item', AppTheme.info(context)),
  };

  @override
  Widget build(BuildContext context) {
    final name =
        line.matchedProduct?.name ?? line.newItem?.name ?? line.rawName;
    final (label, color) = _state(context);
    return GlassPanel(
      useContentVariant: true,
      padding: const EdgeInsets.fromLTRB(4, 12, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Checkbox(
                value: line.checked,
                onChanged: enabled
                    ? (v) {
                        line.checked = v ?? false;
                        onChanged();
                      }
                    : null,
              ),
              ProductAvatar(look: ProductLook.named(name), size: 42),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    if (name != line.rawName)
                      Text(
                        'On the bill: ${line.rawName}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.35,
                          color: AppTheme.textSec(context),
                        ),
                      ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 5,
                      children: [
                        StatusBadge(label, color: color),
                        // In words too: the field it is about only has a line
                        // of another colour around it.
                        if (line.lowConfidenceQty || line.lowConfidenceRate)
                          StatusBadge(
                            !line.lowConfidenceRate
                                ? 'Check how many'
                                : !line.lowConfidenceQty
                                ? 'Check the price'
                                : 'Check both numbers',
                            color: AppTheme.warning(context),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.only(left: 10),
            child: switch (line.status) {
              BillLineStatus.matched => _matchedBody(context),
              BillLineStatus.ambiguous => _ambiguousBody(context),
              BillLineStatus.unmatched => _unmatchedBody(context),
            },
          ),
        ],
      ),
    );
  }

  Widget _qtyRateRow(BuildContext context) {
    final parsedQty = double.tryParse(controllers.qty.text.trim());
    final qtyInvalid =
        parsedQty == null || !parsedQty.isFinite || parsedQty <= 0;
    final parsedRate = double.tryParse(controllers.rate.text.trim());
    final rateInvalid =
        parsedRate == null || !parsedRate.isFinite || parsedRate < 0;
    final unsure = OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppTheme.radiusMD),
      borderSide: BorderSide(color: AppTheme.warning(context), width: 1.6),
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: TextFormField(
            controller: controllers.qty,
            enabled: enabled,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [_decimalFormatter],
            decoration: InputDecoration(
              labelText: 'How many',
              isDense: true,
              errorText: qtyInvalid ? 'Must be more than 0' : null,
              enabledBorder: line.lowConfidenceQty ? unsure : null,
            ),
            onChanged: (v) {
              final next = double.tryParse(v.trim());
              if (next != null && next.isFinite) {
                line.qty = next;
                if (line.newItem != null) line.newItem!.qty = next;
              }
              onChanged();
            },
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: TextFormField(
            controller: controllers.rate,
            enabled: enabled,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [_decimalFormatter],
            decoration: InputDecoration(
              labelText: 'Buying price',
              isDense: true,
              prefixText: _currency(context),
              errorText: rateInvalid ? 'Write a price' : null,
              enabledBorder: line.lowConfidenceRate ? unsure : null,
            ),
            onChanged: (v) {
              final next = double.tryParse(v.trim());
              if (next != null && next.isFinite) {
                line.buyRate = next;
                if (line.newItem != null) line.newItem!.buyRate = next;
              }
              onChanged();
            },
          ),
        ),
      ],
    );
  }

  Widget _matchedBody(BuildContext context) {
    final before = line.beforeStock ?? line.matchedProduct?.currentStock ?? 0;
    final after = line.afterStock ?? (before + line.qty.round());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _qtyRateRow(context),
        const SizedBox(height: 10),
        Text(
          'Stock goes from $before to $after',
          style: TextStyle(
            fontSize: 13.5,
            color: AppTheme.success(context),
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }

  Widget _ambiguousBody(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Which of your products is it?',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: AppTheme.textPri(context),
          ),
        ),
        const SizedBox(height: 2),
        for (final c in line.candidates.take(3)) ...[
          InkWell(
            onTap: enabled ? () => onPickCandidate(c) : null,
            borderRadius: BorderRadius.circular(AppTheme.radiusMD),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  ProductAvatar(look: ProductLook.named(c.name), size: 36),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          c.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text(
                          '${c.currentStock} in stock',
                          style: TextStyle(
                            fontSize: 13,
                            color: AppTheme.textSec(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: AppTheme.iconMute(context),
                  ),
                ],
              ),
            ),
          ),
          const Divider(height: 1, indent: 48),
        ],
        Wrap(
          children: [
            TextButton.icon(
              onPressed: enabled ? onSearch : null,
              icon: const Icon(Icons.search_rounded, size: 18),
              label: const Text('Another one'),
            ),
            TextButton.icon(
              onPressed: enabled ? onNewItem : null,
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('It is new'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _qtyRateRow(context),
      ],
    );
  }

  Widget _unmatchedBody(BuildContext context) {
    final item = line.newItem;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          children: [
            ChoiceChip(
              label: const Text('Create & add stock'),
              selected: line.createNew,
              onSelected: enabled
                  ? (_) {
                      onNewItem();
                    }
                  : null,
            ),
            ChoiceChip(
              label: const Text('Link to a product you have'),
              selected: !line.createNew,
              onSelected: enabled
                  ? (_) {
                      onLinkExisting();
                    }
                  : null,
            ),
          ],
        ),
        const SizedBox(height: 12),
        TextFormField(
          controller: controllers.name,
          enabled: enabled && line.createNew,
          decoration: const InputDecoration(labelText: 'Name', isDense: true),
          onChanged: (v) {
            item?.name = v;
            onChanged();
          },
        ),
        const SizedBox(height: 12),
        _qtyRateRow(context),
        const SizedBox(height: 12),
        TextFormField(
          controller: controllers.unit,
          enabled: enabled,
          decoration: const InputDecoration(labelText: 'Unit', isDense: true),
          onChanged: (v) {
            line.unit = v;
            item?.unit = v;
            onChanged();
          },
        ),
      ],
    );
  }
}

class _CommitBar extends StatelessWidget {
  const _CommitBar({
    required this.checkedCount,
    required this.amberCount,
    required this.committing,
    required this.canCommit,
    required this.onConfirm,
    required this.onCancel,
  });

  final int checkedCount;
  final int amberCount;
  final bool committing;
  final bool canCommit;
  final VoidCallback onConfirm;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final label = committing
        ? 'Adding…'
        : amberCount == 1
        ? '1 item still needs a choice'
        : amberCount > 1
        ? '$amberCount items still need a choice'
        : 'Add ${_items(checkedCount)} to stock';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Smaller rather than cut off: this line also tells why it cannot go on.
        ShimmerButton.child(
          onPressed: canCommit ? onConfirm : null,
          child: FittedBox(fit: BoxFit.scaleDown, child: Text(label)),
        ),
        TextButton(
          onPressed: committing ? null : onCancel,
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}

/// Takes the place of the buttons once the goods are in, so that it is seen
/// from anywhere in a long bill.
class _DoneBar extends StatelessWidget {
  const _DoneBar({
    required this.added,
    required this.onScanNext,
    required this.onDone,
  });

  final int added;
  final VoidCallback onScanNext;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      useContentVariant: true,
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Row(
            children: [
              const ToyBlock(icon: Icons.check_rounded, color: AppTheme.leaf),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  '${_items(added)} added to stock',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  onPressed: onScanNext,
                  child: const Text('Scan next bill'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton(
                  onPressed: onDone,
                  child: const Text('Done'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CatalogSearchSheet extends StatefulWidget {
  const _CatalogSearchSheet({required this.catalog});
  final List<BillCatalogItem> catalog;

  @override
  State<_CatalogSearchSheet> createState() => _CatalogSearchSheetState();
}

class _CatalogSearchSheetState extends State<_CatalogSearchSheet> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final q = _q.trim().toLowerCase();
    final rows = widget.catalog
        .where((p) => q.isEmpty || p.name.toLowerCase().contains(q))
        .toList();
    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 16,
        bottom: MediaQuery.of(context).viewInsets.bottom + 16,
      ),
      child: SizedBox(
        height: 420,
        child: Column(
          children: [
            TextField(
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Search',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (v) => setState(() => _q = v),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ListView.builder(
                itemCount: rows.length,
                itemBuilder: (_, i) {
                  final p = rows[i];
                  return ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                    leading: ProductAvatar(
                      look: ProductLook.named(p.name),
                      size: 40,
                    ),
                    title: Text(p.name),
                    subtitle: Text('${p.currentStock} in stock'),
                    onTap: () => Navigator.pop(context, p),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
