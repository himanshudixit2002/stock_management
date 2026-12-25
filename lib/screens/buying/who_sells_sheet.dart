import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/product_model.dart';
import '../../models/vendor_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/vendor_provider.dart';
import '../../services/buy_lists.dart';
import '../../services/who_sells.dart';
import '../../utils/dialogs.dart';
import '../../utils/responsive.dart';
import '../../utils/shop_plan.dart';
import '../../widgets/animations.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/searchable_picker.dart';
import '../../widgets/show_sheet.dart';

const _addSupplier = '__add_supplier__';

/// Asks who sells the things that have no supplier: [only] these, or all that
/// are to buy now. One tap for each, and never again: the answer stays with the
/// product.
Future<void> showWhoSells(BuildContext context, {List<ProductModel>? only}) {
  final things =
      only ??
      [
        for (final line
            in shopBuyLists(context, listen: false).of('')?.all ??
                const <BuyLine>[])
          line.product,
      ];
  if (things.isEmpty) return Future.value();
  return showSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    constraints: Responsive.sheetConstraints(context),
    builder: (_) => _WhoSells(things: things),
  );
}

class _WhoSells extends StatefulWidget {
  const _WhoSells({required this.things});

  final List<ProductModel> things;

  @override
  State<_WhoSells> createState() => _WhoSellsState();
}

class _WhoSellsState extends State<_WhoSells> {
  /// The answers so far, by product. The row stays, so that a wrong tap can be
  /// put right where it happened.
  final Map<String, String> _answers = {};

  Future<void> _answer(List<ProductModel> things, VendorModel supplier) async {
    final user = context.read<AuthProvider>().currentUser;
    final products = context.read<ProductProvider>();
    if (user == null) return;
    final before = {for (final t in things) t.id: _answers[t.id]};
    setState(() {
      for (final thing in things) {
        _answers[thing.id] = supplier.id;
      }
    });
    final done = await products.changeMany(
      kind: 'together',
      title: 'Supplier: ${supplier.name}',
      productIds: [for (final thing in things) thing.id],
      next: (_, _) => {
        'preferredVendorId': supplier.id,
        'preferredVendorName': supplier.name,
      },
      userId: user.uid,
      userName: user.name,
    );
    if (done != null || !mounted) return;
    setState(() {
      for (final MapEntry(:key, :value) in before.entries) {
        value == null ? _answers.remove(key) : _answers[key] = value;
      }
    });
    showErrorSnackBar(
      context,
      products.errorMessage ?? 'Could not save who sells this.',
    );
  }

  Future<void> _someoneElse(List<ProductModel> things) async {
    final suppliers = context.read<VendorProvider>();
    final mayAdd =
        context.read<AuthProvider>().currentUser?.hasPermission(
          AppPermissions.addVendors,
        ) ??
        false;
    var id = await showSearchablePicker(
      context: context,
      title: things.length == 1
          ? 'Who sells ${things.single.name}?'
          : 'Who sells these?',
      searchHint: 'Name of the supplier',
      addNewLabel: mayAdd ? 'Add a new supplier' : null,
      addNewValue: mayAdd ? _addSupplier : null,
      items: [
        for (final supplier in suppliers.activeVendors)
          PickerItem(
            value: supplier.id,
            label: supplier.name,
            leading: LetterBlock(supplier.name, size: 34),
          ),
      ],
    );
    if (id == _addSupplier && mounted) {
      final added = await Navigator.of(context).pushNamed(AppRoutes.addVendor);
      id = added is String ? added : null;
    }
    if (id == null || !mounted) return;
    final supplier = suppliers.getVendorById(id);
    if (supplier != null) await _answer(things, supplier);
  }

  @override
  Widget build(BuildContext context) {
    final suppliers = {
      for (final v in context.watch<VendorProvider>().vendors) v.id: v,
    };
    final all = context.read<ProductProvider>().analyticsProducts;
    final things = widget.things;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
          child: Text(
            things.length == 1 ? 'Who sells this?' : 'Who sells these?',
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
          child: Text(
            'Then it goes on their list by itself, from now on.',
            style: TextStyle(color: AppTheme.textSec(context)),
          ),
        ),
        Flexible(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
            children: [
              if (things.length > 2)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    style: AppTheme.flushText,
                    onPressed: () => _someoneElse(things),
                    child: const Text('All of them from one supplier'),
                  ),
                ),
              for (final (i, thing) in things.indexed) ...[
                if (i > 0) const Divider(height: 1),
                _Question(
                  thing: thing,
                  answer: suppliers[_answers[thing.id]],
                  guesses: likelySuppliers(thing, all, suppliers),
                  onAnswer: (supplier) => _answer([thing], supplier),
                  onSomeoneElse: () => _someoneElse([thing]),
                ),
              ],
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
          child: ShimmerButton(
            label: 'Done',
            onPressed: () => Navigator.pop(context),
          ),
        ),
      ],
    );
  }
}

/// One thing, and who could sell it.
class _Question extends StatelessWidget {
  const _Question({
    required this.thing,
    required this.answer,
    required this.guesses,
    required this.onAnswer,
    required this.onSomeoneElse,
  });

  final ProductModel thing;
  final VendorModel? answer;
  final List<VendorModel> guesses;
  final ValueChanged<VendorModel> onAnswer;
  final VoidCallback onSomeoneElse;

  @override
  Widget build(BuildContext context) {
    final answer = this.answer;
    final offered = [
      ...guesses,
      if (answer != null && !guesses.any((g) => g.id == answer.id)) answer,
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Row(
            children: [
              ProductAvatar.of(thing, size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  thing.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ],
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final supplier in offered)
                ChoiceChip(
                  label: Text(supplier.name),
                  selected: supplier.id == answer?.id,
                  onSelected: (_) => onAnswer(supplier),
                ),
              ActionChip(
                label: Text(offered.isEmpty ? 'Choose' : 'Someone else'),
                onPressed: onSomeoneElse,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
