import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../models/product_model.dart';
import '../../../models/vendor_model.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/product_provider.dart';
import '../../../utils/dialogs.dart';
import '../../../utils/product_search.dart';
import '../../../utils/responsive.dart';
import '../../../widgets/product_visuals.dart';
import '../../../widgets/show_sheet.dart';

/// "What do you buy from Gupta Traders?": ticks beside all products. Those that are
/// ticked go on the list of [vendor] when they run low.
Future<void> showChooseGoods(BuildContext context, VendorModel vendor) =>
    showSheet<void>(
      context: context,
      constraints: Responsive.sheetConstraints(context),
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _ChooseGoods(vendor: vendor),
    );

class _ChooseGoods extends StatefulWidget {
  const _ChooseGoods({required this.vendor});

  final VendorModel vendor;

  @override
  State<_ChooseGoods> createState() => _ChooseGoodsState();
}

class _ChooseGoodsState extends State<_ChooseGoods> {
  late final List<ProductModel> _all = context
      .read<ProductProvider>()
      .analyticsProducts;
  late final Set<String> _before = {
    for (final p in _all)
      if (p.preferredVendorId == widget.vendor.id) p.id,
  };
  late final Set<String> _chosen = {..._before};

  /// Theirs first, as they were when the sheet opened. A tick moves nothing.
  late final List<ProductModel> _ordered = [
    for (final theirs in const [true, false])
      for (final p in _all)
        if (_before.contains(p.id) == theirs) p,
  ];
  String _search = '';
  bool _saving = false;

  Future<void> _save() async {
    final added = _chosen.difference(_before);
    final removed = _before.difference(_chosen);
    if (added.isEmpty && removed.isEmpty) {
      Navigator.pop(context);
      return;
    }
    final products = context.read<ProductProvider>();
    final user = context.read<AuthProvider>().currentUser;
    if (user == null) return;
    setState(() => _saving = true);
    Future<bool> give(Set<String> ids, String id, String name) async =>
        ids.isEmpty ||
        await products.changeMany(
              kind: 'together',
              title: name.isEmpty
                  ? 'Not from ${widget.vendor.name}'
                  : 'Supplier: $name',
              productIds: [...ids],
              next: (_, _) => {
                'preferredVendorId': id,
                'preferredVendorName': name,
              },
              userId: user.uid,
              userName: user.name,
            ) !=
            null;
    final done =
        await give(added, widget.vendor.id, widget.vendor.name) &&
        await give(removed, '', '');
    if (!mounted) return;
    setState(() => _saving = false);
    if (!done) {
      showErrorSnackBar(
        context,
        products.errorMessage ?? 'This could not be saved.',
      );
      return;
    }
    unawaited(products.loadAnalytics());
    final many = added.length + removed.length;
    showSuccessSnackBar(
      context,
      many == 1 ? '1 product is changed' : '$many products are changed',
    );
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final shown = _search.trim().isEmpty
        ? _ordered
        : [for (final hit in searchProductsRanked(_all, _search)) hit.product];
    return Padding(
      // The button stays above the keyboard.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SheetPages(
        initialChildSize: 0.7,
        minChildSize: 0.4,
        maxChildSize: 0.9,
        expand: false,
        builder: (_, controller) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
              child: Text(
                'What do you buy from ${widget.vendor.name}?',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                decoration: const InputDecoration(
                  hintText: 'Search products',
                  prefixIcon: Icon(Icons.search_rounded),
                  isDense: true,
                ),
                onChanged: (typed) => setState(() => _search = typed),
              ),
            ),
            const SizedBox(height: 8),
            const Divider(height: 1),
            Expanded(
              child: ListView.builder(
                controller: controller,
                itemCount: shown.length,
                itemBuilder: (_, i) {
                  final p = shown[i];
                  final other = p.preferredVendorId == widget.vendor.id
                      ? ''
                      : p.preferredVendorName;
                  return CheckboxListTile(
                    secondary: ProductAvatar.of(p, size: 40),
                    title: Text(
                      p.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      other.isEmpty ? p.kindLabel : 'Now from $other',
                    ),
                    value: _chosen.contains(p.id),
                    onChanged: (on) => setState(
                      () => on ?? false
                          ? _chosen.add(p.id)
                          : _chosen.remove(p.id),
                    ),
                  );
                },
              ),
            ),
            const Divider(height: 1),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: FilledButton(
                  onPressed: _saving ? null : _save,
                  child: Text('Save (${_chosen.length})'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
