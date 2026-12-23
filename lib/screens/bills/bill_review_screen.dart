import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../config/theme.dart';
import '../../models/bill_scan_model.dart';
import '../../services/bill_scan_service.dart';
import '../../utils/responsive.dart';
import '../../widgets/app_bar_title_row.dart';
import '../../widgets/bottom_action_bar.dart';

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
            : 'Could not add this bill to stock. Please try again.';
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
            child: ListView(
              padding: EdgeInsets.all(Responsive.horizontalPadding(context)),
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
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      _error!,
                      style: TextStyle(color: AppTheme.danger(context)),
                    ),
                  ),
                if (_locked)
                  _SuccessBanner(
                    added: _added,
                    onScanNext:
                        widget.onScanNext ??
                        () => Navigator.of(context).pop('scan_next'),
                    onDone: () => Navigator.of(context).pop('done'),
                  ),
              ],
            ),
          ),
          if (!_locked)
            BottomActionBar(
              maxWidth: Responsive.formMaxWidth(context),
              minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: _CommitBar(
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
}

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
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.card(context),
        borderRadius: BorderRadius.circular(AppTheme.radiusLG),
        border: Border.all(color: AppTheme.dividerC(context)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: onZoom,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Container(
                width: 64,
                height: 80,
                color: AppTheme.inputFill(context),
                child: thumbnail == null || mimeType == 'application/pdf'
                    ? Icon(
                        mimeType == 'application/pdf'
                            ? Icons.picture_as_pdf_rounded
                            : Icons.receipt_long_rounded,
                        color: AppTheme.textTer(context),
                      )
                    : Image.memory(
                        thumbnail!,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => Icon(
                          Icons.broken_image_outlined,
                          color: AppTheme.textTer(context),
                        ),
                      ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              children: [
                TextField(
                  controller: supplier,
                  enabled: enabled,
                  decoration: const InputDecoration(
                    labelText: 'Supplier',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: billNumber,
                        enabled: enabled,
                        decoration: const InputDecoration(
                          labelText: 'Bill #',
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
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
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '$lineCount lines',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    SizedBox(
                      width: 120,
                      child: TextField(
                        controller: total,
                        enabled: enabled,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: [_decimalFormatter],
                        decoration: const InputDecoration(
                          labelText: 'Total ₹',
                          isDense: true,
                          prefixText: '₹ ',
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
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

  Color _border(BuildContext context) {
    if (line.lowConfidenceQty || line.lowConfidenceRate) {
      return AppTheme.warning(context);
    }
    switch (line.status) {
      case BillLineStatus.matched:
        return AppTheme.success(context);
      case BillLineStatus.ambiguous:
        return AppTheme.warning(context);
      case BillLineStatus.unmatched:
        return AppTheme.info(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.card(context),
        borderRadius: BorderRadius.circular(AppTheme.radiusLG),
        border: Border.all(color: _border(context), width: 1.4),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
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
              Expanded(child: _StatusChip(status: line.status)),
              if (line.lowConfidenceQty || line.lowConfidenceRate)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    border: Border.all(color: AppTheme.warning(context)),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    'Check',
                    style: TextStyle(
                      color: AppTheme.warning(context),
                      fontWeight: FontWeight.w600,
                      fontSize: 12,
                    ),
                  ),
                ),
            ],
          ),
          Text(
            line.rawName,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: AppTheme.textTer(context)),
          ),
          const SizedBox(height: 6),
          if (line.status == BillLineStatus.matched) _matchedBody(context),
          if (line.status == BillLineStatus.ambiguous) _ambiguousBody(context),
          if (line.status == BillLineStatus.unmatched) _unmatchedBody(context),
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
    return Row(
      children: [
        Expanded(
          child: TextFormField(
            controller: controllers.qty,
            enabled: enabled,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [_decimalFormatter],
            decoration: InputDecoration(
              labelText: 'Qty',
              isDense: true,
              errorText: qtyInvalid ? 'Enter > 0' : null,
              enabledBorder: line.lowConfidenceQty
                  ? OutlineInputBorder(
                      borderSide: BorderSide(color: AppTheme.warning(context)),
                    )
                  : null,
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
        const SizedBox(width: 8),
        Expanded(
          child: TextFormField(
            controller: controllers.rate,
            enabled: enabled,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [_decimalFormatter],
            decoration: InputDecoration(
              labelText: 'Buy Rate (₹)',
              isDense: true,
              prefixText: '₹ ',
              errorText: rateInvalid ? 'Invalid' : null,
              enabledBorder: line.lowConfidenceRate
                  ? OutlineInputBorder(
                      borderSide: BorderSide(color: AppTheme.warning(context)),
                    )
                  : null,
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
    final product = line.matchedProduct;
    final before = line.beforeStock ?? product?.currentStock ?? 0;
    final after = line.afterStock ?? (before + line.qty.round());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${line.rawName}  →  ${product?.name ?? ''}',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 8),
        _qtyRateRow(context),
        const SizedBox(height: 8),
        Text(
          'Before → After   $before → $after',
          style: TextStyle(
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
        _qtyRateRow(context),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final c in line.candidates.take(3))
              ActionChip(
                label: Text('${c.name} (${c.currentStock})'),
                onPressed: enabled ? () => onPickCandidate(c) : null,
              ),
            ActionChip(
              label: const Text('Search'),
              onPressed: enabled ? onSearch : null,
            ),
            ActionChip(
              label: const Text('+ New item'),
              onPressed: enabled ? onNewItem : null,
            ),
          ],
        ),
      ],
    );
  }

  Widget _unmatchedBody(BuildContext context) {
    final item = line.newItem;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextFormField(
          controller: controllers.name,
          enabled: enabled && line.createNew,
          decoration: const InputDecoration(labelText: 'Name', isDense: true),
          onChanged: (v) {
            item?.name = v;
            onChanged();
          },
        ),
        const SizedBox(height: 8),
        _qtyRateRow(context),
        const SizedBox(height: 8),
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
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            ChoiceChip(
              label: const Text('Link to a product you have'),
              selected: !line.createNew,
              onSelected: enabled
                  ? (_) {
                      onLinkExisting();
                    }
                  : null,
            ),
            ChoiceChip(
              label: const Text('Create & add stock'),
              selected: line.createNew,
              onSelected: enabled
                  ? (_) {
                      onNewItem();
                    }
                  : null,
            ),
          ],
        ),
      ],
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.status});
  final BillLineStatus status;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (status) {
      BillLineStatus.matched => ('✓ Matched', AppTheme.success(context)),
      BillLineStatus.ambiguous => ('⚠ Pick item', AppTheme.warning(context)),
      BillLineStatus.unmatched => ('+ New item', AppTheme.info(context)),
    };
    return Text(
      label,
      style: TextStyle(color: color, fontWeight: FontWeight.w700),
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
    final blocked = amberCount > 0;
    final label = blocked
        ? 'Check $amberCount yellow items to go on'
        : 'Confirm & Add $checkedCount items';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ElevatedButton(
          onPressed: canCommit ? onConfirm : null,
          style: ElevatedButton.styleFrom(
            backgroundColor: AppTheme.successColor,
            disabledBackgroundColor: AppTheme.dividerStrongC(context),
            foregroundColor: Colors.white,
            minimumSize: const Size.fromHeight(48),
          ),
          child: committing
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : Text(label),
        ),
        TextButton(
          onPressed: committing ? null : onCancel,
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}

class _SuccessBanner extends StatelessWidget {
  const _SuccessBanner({
    required this.added,
    required this.onScanNext,
    required this.onDone,
  });

  final int added;
  final VoidCallback onScanNext;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.success(context).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppTheme.radiusLG),
      ),
      child: Column(
        children: [
          Text(
            '✓ $added items added to stock',
            style: TextStyle(
              color: AppTheme.success(context),
              fontWeight: FontWeight.w700,
              fontSize: 16,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: onScanNext,
                  child: const Text('Scan next bill'),
                ),
              ),
              const SizedBox(width: 8),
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
                    title: Text(p.name),
                    subtitle: Text('${p.currentStock} on hand'),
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
