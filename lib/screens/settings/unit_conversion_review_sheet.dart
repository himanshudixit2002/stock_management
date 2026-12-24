import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../models/product_model.dart';
import '../../providers/audit_log_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/unit_conversion_planner.dart';
import '../../services/unit_conversion_service.dart';
import '../../utils/currency.dart';
import '../../utils/product_look.dart';
import '../../utils/responsive.dart';
import '../../widgets/animations.dart';
import '../../widgets/product_visuals.dart';
import 'settings_context.dart';
import 'settings_page_shell.dart';

/// Shows what following the current conversions would do to [catalog], and
/// does it when asked. Resolves to true when anything was written.
///
/// Nothing a rule says reaches a product without passing through here, so
/// this is the one place that has to say what is about to happen: which packs
/// change, whose stock is re-counted, and what has to close first.
Future<bool?> showUnitConversionReview(
  BuildContext context, {
  required List<ProductModel> catalog,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    constraints: Responsive.sheetConstraints(context),
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _ReviewSheet(catalog: catalog),
  );
}

class _ReviewSheet extends StatefulWidget {
  const _ReviewSheet({required this.catalog});

  final List<ProductModel> catalog;

  @override
  State<_ReviewSheet> createState() => _ReviewSheetState();
}

class _ReviewSheetState extends State<_ReviewSheet> {
  late final UnitConversionService _service;
  bool _includeCustom = false;

  /// Open documents per product, or null while loading. Only looked up for an
  /// admin: nobody else may convert stock, and some of those collections are
  /// not readable without their own permissions.
  Map<String, List<String>>? _blockers;
  String? _blockerError;

  bool _applying = false;
  (int, int) _progress = (0, 0);
  UnitConversionReport? _report;

  @override
  void initState() {
    super.initState();
    _service = UnitConversionService(
      companyId: context.read<SettingsProvider>().companyId,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadBlockers());
  }

  List<UnitChange> _plan({required bool includeCustom}) => planUnitChanges(
    widget.catalog,
    context.read<SettingsProvider>().unitConversions,
    includeCustom: includeCustom,
  );

  Future<void> _loadBlockers() async {
    if (!(context.read<AuthProvider>().currentUser?.isAdmin ?? false)) return;
    // Custom products too, so flipping "update these too" needs no reload.
    final ids = {
      for (final change in _plan(includeCustom: true))
        if (change.kind == UnitChangeKind.convertStock) change.product.id,
    };
    try {
      final blockers = ids.isEmpty
          ? <String, List<String>>{}
          : await _service.findBlockers(ids);
      if (mounted) setState(() => _blockers = blockers);
    } catch (e) {
      if (mounted) setState(() => _blockerError = '$e');
    }
  }

  Future<void> _apply(List<UnitChange> changes, int conversions) async {
    final user = context.read<AuthProvider>().currentUser;
    if (user == null) return;
    if (conversions > 0) {
      final ok = await _confirmConversion(conversions);
      if (!ok || !mounted) return;
    }
    final audit = context.read<AuditLogProvider>();
    final products = context.read<ProductProvider>();
    setState(() {
      _applying = true;
      _progress = (0, changes.length);
    });
    final report = await _service.apply(
      changes,
      userId: user.uid,
      userName: user.name,
      onProgress: (done, total) {
        if (mounted) setState(() => _progress = (done, total));
      },
    );
    unawaited(
      audit.logAction(
        action: 'unit_conversions_applied',
        entityType: 'Settings',
        entityName: 'Unit conversions',
        userId: user.uid,
        userName: user.name,
        changes: {
          'packsChanged': report.repacked,
          'stockConverted': report.converted,
          'notChanged': report.failures.length,
        },
      ),
    );
    products.invalidateAnalytics();
    unawaited(products.refreshProducts());
    if (mounted) {
      setState(() {
        _applying = false;
        _report = report;
      });
    }
  }

  Future<bool> _confirmConversion(int count) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          count == 1
              ? 'Convert stock for 1 product?'
              : 'Convert stock for $count products?',
        ),
        content: const Text(
          "Their stock, kept-aside stock, price lists, recipes and repeat "
          "invoices are counted again in the new unit. Each change is saved "
          "in the product's stock history.\n\nAsk your team not to add stock "
          "for these products while this runs.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Convert'),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().currentUser;
    final readOnly = isInspectingWorkspace(context);
    final canConvert = user?.isAdmin ?? false;
    final canRepack =
        canConvert ||
        (user?.hasAnyPermission([
              AppPermissions.editProducts,
              AppPermissions.bulkEdit,
            ]) ??
            false);

    final changes = _plan(includeCustom: _includeCustom);
    final custom = _includeCustom
        ? 0
        : changes.where((c) => c.kind == UnitChangeKind.keptCustom).length;
    final customAvailable =
        _includeCustom ||
        changes.any((c) => c.kind == UnitChangeKind.keptCustom);
    List<UnitChange> ofKind(UnitChangeKind kind) =>
        changes.where((c) => c.kind == kind).toList();
    final repacks = ofKind(UnitChangeKind.repack);
    final conversions = ofKind(UnitChangeKind.convertStock);
    final mismatched = ofKind(UnitChangeKind.unitMismatch);
    final blockers = _blockers;
    final waiting = [
      if (blockers != null)
        for (final c in conversions)
          if (blockers[c.product.id] != null) c,
    ];
    final ready = [
      if (blockers != null)
        for (final c in conversions)
          if (blockers[c.product.id] == null) c,
    ];
    final toApply = [if (canRepack) ...repacks, if (canConvert) ...ready];

    return Container(
      height: MediaQuery.sizeOf(context).height * 0.85,
      decoration: BoxDecoration(
        color: AppTheme.surface(context),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      // The rows and the switch draw their ripples on the nearest Material, and
      // the one under the sheet is hidden by the sheet's own colour.
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 12),
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppTheme.emptyIcon(context),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 4),
              child: Text(
                _report == null ? 'Review changes' : 'Done',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text(
                _report == null
                    ? 'Nothing changes until you tap Update.'
                    : 'Products now follow your conversions.',
                style: TextStyle(
                  fontSize: 14,
                  color: AppTheme.textSec(context),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: _report != null
                  ? _ReportView(report: _report!)
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
                      children: [
                        if (changes.isEmpty)
                          const SettingsNote(
                            text:
                                'Every product already follows its conversion.',
                            icon: Icons.check_circle_outline_rounded,
                            color: AppTheme.successColor,
                          ),
                        _Section(
                          title: 'Change pack size',
                          rows: [
                            for (final c in repacks)
                              (
                                c.product.name,
                                '${_packOf(c.product)} → '
                                    '${c.rule!.label}',
                              ),
                          ],
                        ),
                        _Section(
                          title: 'Convert stock',
                          rows: [
                            for (final c in canConvert ? ready : conversions)
                              (c.product.name, _conversionOf(context, c)),
                          ],
                          trailing: canConvert && blockers == null
                              ? (_blockerError == null
                                    ? const LinearProgressIndicator()
                                    : Text(
                                        'Could not check open documents: '
                                        '$_blockerError',
                                        style: TextStyle(
                                          color: AppTheme.danger(context),
                                        ),
                                      ))
                              : null,
                        ),
                        if (conversions.isNotEmpty && !canConvert)
                          const SettingsNote(
                            text:
                                'Only an owner or admin can convert stock. You can still save the '
                                'pack changes above.',
                            icon: Icons.lock_outline_rounded,
                            color: AppTheme.warningColor,
                          ),
                        if (canConvert && ready.isNotEmpty)
                          const SettingsNote(
                            text:
                                'Old invoices, orders and returns of these products cannot be '
                                'cancelled or returned by the app now, because they use the old '
                                'unit. Change the stock by hand if you need to.',
                            icon: Icons.history_rounded,
                            color: AppTheme.warningColor,
                          ),
                        _Section(
                          title: 'Waiting for open documents',
                          rows: [
                            for (final c in waiting)
                              (
                                c.product.name,
                                blockers![c.product.id]!.join(', '),
                              ),
                          ],
                          footnote:
                              'Receive, dispatch or cancel these first, then '
                              'come back.',
                        ),
                        if (customAvailable)
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            value: _includeCustom,
                            onChanged: (v) =>
                                setState(() => _includeCustom = v),
                            title: Text(
                              _includeCustom
                                  ? 'Updating products with their own conversion'
                                  : '$custom with their own conversion kept',
                            ),
                            subtitle: const Text(
                              'You set this by hand on the product. Turn on to follow these '
                              'conversions too.',
                            ),
                          ),
                        _Section(
                          title: 'Counted in another unit',
                          rows: [
                            for (final c in mismatched)
                              (
                                c.product.name,
                                'Counted in ${c.product.baseUnit}; '
                                    '${c.rule!.label} is for ${c.rule!.packUnit} '
                                    'or ${c.rule!.baseUnit}',
                              ),
                          ],
                          footnote: 'Left as they are.',
                        ),
                      ],
                    ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
                child: _report != null
                    ? ElevatedButton(
                        onPressed: () => Navigator.pop(
                          context,
                          _report!.repacked + _report!.converted > 0,
                        ),
                        child: const Text('Close'),
                      )
                    : _applying
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          LinearProgressIndicator(
                            value: _progress.$2 == 0
                                ? null
                                : _progress.$1 / _progress.$2,
                          ),
                          const SizedBox(height: 8),
                          Text('Updating ${_progress.$1} of ${_progress.$2}…'),
                        ],
                      )
                    : ShimmerButton(
                        label: toApply.length == 1
                            ? 'Update 1 product'
                            : 'Update ${toApply.length} products',
                        onPressed: toApply.isEmpty || readOnly
                            ? null
                            : () => _apply(
                                toApply,
                                toApply
                                    .where(
                                      (c) =>
                                          c.kind == UnitChangeKind.convertStock,
                                    )
                                    .length,
                              ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _packOf(ProductModel p) => p.hasPackUnit
      ? '1 ${p.packUnit} = ${p.unitsPerPack} ${p.baseUnit}'
      : 'no pack';

  static String _conversionOf(BuildContext context, UnitChange change) {
    final p = change.product;
    final rule = change.rule!;
    final f = change.factor;
    final stock =
        '${p.quantity} ${p.baseUnit} → ${p.quantity * f} ${rule.baseUnit}';
    if (p.sellingPrice <= 0) return stock;
    final before = Money.of(context, p.sellingPrice, listen: false);
    final after = Money.of(
      context,
      perUnitPrice(p.sellingPrice, f),
      listen: false,
    );
    return '$stock\n$before for 1 ${p.baseUnit} → $after for 1 ${rule.baseUnit}';
  }
}

/// A titled, collapsible list of products with one line about each. Draws
/// nothing when there is nothing in it.
class _Section extends StatelessWidget {
  const _Section({
    required this.title,
    required this.rows,
    this.trailing,
    this.footnote,
  });

  final String title;
  final List<(String, String)> rows;
  final Widget? trailing;
  final String? footnote;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty && trailing == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: AppTheme.spacingSM),
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        initiallyExpanded: rows.length <= 5,
        title: Text(
          '$title (${rows.length})',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        subtitle: footnote == null || rows.isEmpty ? null : Text(footnote!),
        children: [
          ?trailing,
          for (final (name, detail) in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  ProductAvatar(look: ProductLook.named(name), size: 40),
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
                        Text(
                          detail,
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.35,
                            color: AppTheme.textSec(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _ReportView extends StatelessWidget {
  const _ReportView({required this.report});

  final UnitConversionReport report;

  @override
  Widget build(BuildContext context) {
    String products(int n) => n == 1 ? '1 product' : '$n products';
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
      children: [
        if (report.repacked > 0)
          SettingsNote(
            text: 'Pack size changed on ${products(report.repacked)}.',
            icon: Icons.check_circle_outline_rounded,
            color: AppTheme.successColor,
          ),
        if (report.converted > 0)
          SettingsNote(
            text: 'Stock converted on ${products(report.converted)}.',
            icon: Icons.check_circle_outline_rounded,
            color: AppTheme.successColor,
          ),
        if (report.failures.isNotEmpty) ...[
          SettingsNote(
            text:
                '${products(report.failures.length)} not changed. You can try '
                'again from the conversions page.',
            icon: Icons.error_outline_rounded,
            color: AppTheme.warningColor,
          ),
          for (final entry in report.failures.entries)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(entry.key),
              subtitle: Text(entry.value),
            ),
        ],
      ],
    );
  }
}
