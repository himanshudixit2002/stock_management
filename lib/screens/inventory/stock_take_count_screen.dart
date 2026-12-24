import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../config/theme.dart';
import '../../models/product_model.dart';
import '../../models/stock_take_model.dart';
import '../../providers/product_provider.dart';
import '../../providers/stock_take_provider.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/app_bar_title_row.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/pack_quantity_field.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/record_card.dart';
import '../../widgets/animations.dart';
import '../../widgets/success_overlay.dart';
import '../../utils/dialogs.dart';
import '../../utils/product_look.dart';
import '../../utils/responsive.dart';

class StockTakeCountScreen extends StatefulWidget {
  final StockTakeModel stockTake;

  const StockTakeCountScreen({super.key, required this.stockTake});

  @override
  State<StockTakeCountScreen> createState() => _StockTakeCountScreenState();
}

class _StockTakeCountScreenState extends State<StockTakeCountScreen> {
  late List<StockTakeItem> _items;
  late List<TextEditingController> _controllers;

  /// What stood in the fields when the count was opened or last saved.
  late List<String> _saved;
  List<String> get _texts => [for (final c in _controllers) c.text];

  /// Products by id, for counting by the box: items carry pieces, products
  /// know the pack.
  late Map<String, ProductModel> _productsById;
  bool _isSubmitting = false;
  bool _isSaving = false;
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _items = List.from(widget.stockTake.items);
    _productsById = {
      for (final p in context.read<ProductProvider>().analyticsProducts)
        p.id: p,
    };
    _controllers = _items.map((item) {
      return TextEditingController(
        text: item.countedQty > 0 ? item.countedQty.toString() : '',
      );
    }).toList();
    _saved = _texts;
  }

  @override
  void dispose() {
    _scrollController.dispose();
    for (final c in _controllers) {
      c.dispose();
    }
    super.dispose();
  }

  int? get _nextUncountedIndex {
    for (int i = 0; i < _items.length; i++) {
      if (_controllers[i].text.isEmpty) return i;
    }
    return null;
  }

  int? _nextUncountedIndexAfter(int fromIndex) {
    for (int i = fromIndex + 1; i < _items.length; i++) {
      if (_controllers[i].text.isEmpty) return i;
    }
    return null;
  }

  int _variance(int index) {
    final counted = int.tryParse(_controllers[index].text) ?? 0;
    return counted - _items[index].expectedQty;
  }

  /// Counted, and not the number that should be there.
  int get _wrongItems {
    int count = 0;
    for (int i = 0; i < _items.length; i++) {
      if (_controllers[i].text.isNotEmpty && _variance(i) != 0) count++;
    }
    return count;
  }

  int get _countedItems {
    int count = 0;
    for (final c in _controllers) {
      if (c.text.isNotEmpty) count++;
    }
    return count;
  }

  /// The items with what is typed in.
  ///
  /// When finishing stops halfway, the numbers that are in the stock already are
  /// marked in the saved count. They stay marked, unless they were typed anew:
  /// a second try wrote them again, over what was sold since.
  List<StockTakeItem> _typed() {
    for (final saved in context.read<StockTakeProvider>().stockTakes) {
      if (saved.id == widget.stockTake.id &&
          saved.items.length == _items.length) {
        _items = List.of(saved.items);
      }
    }
    return [
      for (final (i, item) in _items.indexed)
        if (int.tryParse(_controllers[i].text) ?? 0 case final counted)
          item.copyWith(
            countedQty: counted,
            variance: counted - item.expectedQty,
            applied: item.applied && counted == item.countedQty,
          ),
    ];
  }

  Future<void> _saveDraft() async {
    if (_isSaving || _isSubmitting) return;
    setState(() => _isSaving = true);
    final texts = _texts;
    try {
      final updated = widget.stockTake.copyWith(
        items: _typed(),
        status: StockTakeStatus.inProgress,
      );

      final success = await context.read<StockTakeProvider>().updateStockTake(
        updated,
      );

      if (!mounted) return;
      if (success) {
        _saved = texts;
        showSuccessSnackBar(context, 'Saved for later');
      } else {
        showErrorSnackBar(context, 'Could not save. Try again.');
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _submit() async {
    if (_isSubmitting || _isSaving) return;
    final uncounted = _items.length - _countedItems;
    if (uncounted > 0) {
      final proceed = await showConfirmDialog(
        context,
        title: 'Not everything is counted',
        message: uncounted == 1
            ? '1 item is not counted yet. It will be saved as 0.'
            : '$uncounted items are not counted yet. They will be saved as 0.',
        confirmLabel: 'Save anyway',
        icon: Icons.warning_amber_rounded,
        iconColor: AppTheme.warningColor,
        confirmColor: AppTheme.primaryColor,
      );
      if (!proceed || !mounted) return;
    }

    setState(() => _isSubmitting = true);
    try {
      final updated = widget.stockTake.copyWith(items: _typed());
      final auth = context.read<AuthProvider>();
      final user = auth.currentUser;

      final success = await context.read<StockTakeProvider>().completeStockTake(
        stockTake: updated,
        userId: user?.uid ?? '',
        userName: user?.name ?? '',
      );

      if (!mounted) return;
      if (success) {
        _saved = _texts;
        showSuccessOverlay(
          context,
          message: 'Stock count saved and numbers corrected',
        );
      } else {
        showErrorSnackBar(
          context,
          context.read<StockTakeProvider>().errorMessage ??
              'Could not save the count',
        );
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  /// To the item at [index]. Not all are equally high (one that comes in boxes
  /// has two fields), so it goes by the height they have on average.
  void _goTo(int index) {
    final position = _scrollController.position;
    final each =
        (position.maxScrollExtent + position.viewportDimension) / _items.length;
    _scrollController.animateTo(
      (index * each).clamp(0.0, position.maxScrollExtent),
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
    );
  }

  /// How the count is going, above the buttons.
  String get _progress {
    final left = _items.length - _countedItems;
    final wrong = _wrongItems;
    if (left == 0) {
      return wrong == 0
          ? 'All counted, and everything matches'
          : 'All counted. $wrong ${wrong == 1 ? 'number' : 'numbers'} will be corrected';
    }
    return '$left left to count'
        '${wrong == 0 ? '' : ', $wrong ${wrong == 1 ? 'does' : 'do'} not match'}';
  }

  @override
  Widget build(BuildContext context) {
    final isCompleted = widget.stockTake.status == StockTakeStatus.completed;
    final side = math.max(
      Responsive.horizontalPadding(context),
      (MediaQuery.sizeOf(context).width - 860) / 2,
    );

    return PopScope(
      canPop: listEquals(_saved, _texts),
      // The keyboard covers the buttons and is closed with Back. One Back too
      // many threw away all that was counted.
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final leave = await confirmDiscardChanges(context, hasChanges: true);
        if (leave && context.mounted) Navigator.of(context).pop();
      },
      child: Container(
        decoration: BoxDecoration(gradient: AppTheme.scaffoldGrad(context)),
        child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(
            title: AppBarTitleRow(
              icon: Icons.fact_check_rounded,
              color: AppTheme.indigoColor,
              title: widget.stockTake.name,
              subtitle: _items.isEmpty
                  ? null
                  : isCompleted
                  ? 'Done'
                  : '$_countedItems of ${_items.length} counted',
            ),
          ),
          bottomNavigationBar: isCompleted
              ? null
              : SafeArea(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(side, 10, side, 14),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_items.isNotEmpty) ...[
                          Text(
                            _progress,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.textSec(context),
                            ),
                          ),
                          const SizedBox(height: 10),
                        ],
                        _isSubmitting
                            ? SizedBox(
                                height: 54,
                                child: Center(
                                  child: SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: AppTheme.primary(context),
                                    ),
                                  ),
                                ),
                              )
                            : Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    flex: 2,
                                    child: OutlinedButton(
                                      style: OutlinedButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 13,
                                        ),
                                      ),
                                      onPressed: _saveDraft,
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(
                                          _isSaving
                                              ? 'Saving...'
                                              : 'Save for later',
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    flex: 3,
                                    child: ShimmerButton.child(
                                      onPressed: _submit,
                                      child: const FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text('Save and finish'),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                      ],
                    ),
                  ),
                ),
          body: _items.isEmpty
              ? const EmptyStateWidget(
                  icon: Icons.inventory_2_rounded,
                  title: 'Nothing to count',
                  subtitle: 'This count has no items.',
                )
              : Column(
                  children: [
                    LinearProgressIndicator(
                      // Whoever finished it settled the ones left at 0 as well.
                      value: isCompleted ? 1 : _countedItems / _items.length,
                      minHeight: 4,
                    ),
                    Expanded(
                      child: ListView.builder(
                        padding: EdgeInsets.fromLTRB(side, 12, side, 24),
                        controller: _scrollController,
                        itemCount: _items.length,
                        itemBuilder: (context, index) => Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: _buildItem(context, index, isCompleted),
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _buildItem(BuildContext context, int index, bool isCompleted) {
    final item = _items[index];
    final product = _productsById[item.productId];
    final counted = isCompleted || _controllers[index].text.isNotEmpty;
    final off = !counted
        ? 0
        : isCompleted
        ? item.variance
        : _variance(index);
    final letters = MediaQuery.textScalerOf(context).scale(1);
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= 760 && letters <= 1.25;
    final inBoxes = product?.hasPackUnit ?? false;

    final field = inBoxes
        ? PackQuantityField(
            controller: _controllers[index],
            unitsPerPack: product!.unitsPerPack,
            packUnit: product.packUnit,
            baseUnit: product.baseUnit,
            label: 'Counted',
            dense: true,
            onChanged: (_) => setState(() {}),
          )
        : TextField(
            controller: _controllers[index],
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            style: AppTheme.display(
              20,
              weight: FontWeight.w700,
              color: AppTheme.textPri(context),
            ),
            decoration: const InputDecoration(
              isDense: true,
              labelText: 'Counted',
              contentPadding: EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 13,
              ),
            ),
            onChanged: (_) => setState(() {}),
          );

    final next = _nextUncountedIndexAfter(index);
    final small = TextButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 8),
    );
    final buttons = Wrap(
      alignment: WrapAlignment.end,
      children: [
        TextButton(
          style: small,
          onPressed: () {
            _controllers[index].text = '0';
            _controllers[index].selection = TextSelection.collapsed(
              offset: _controllers[index].text.length,
            );
            setState(() {});
          },
          child: const Text('Mark as Zero'),
        ),
        TextButton(
          style: small,
          onPressed: next == null ? null : () => _goTo(next),
          child: const Text('Skip'),
        ),
      ],
    );

    // The number to look at: first how many there should be, and once it is
    // counted, how many are missing.
    final amount = !counted
        ? '${item.expectedQty}'
        : off == 0
        ? null
        : '${off.abs()}';
    final note = !counted
        ? 'should be here'
        : off == 0
        ? 'Matches'
        : off < 0
        ? 'missing'
        : 'too many';
    final noteColor = !counted
        ? null
        : off == 0
        ? AppTheme.success(context)
        : AppTheme.danger(context);
    // On a small phone, or with big letters, "Salted Peanuts 200g" lost its
    // end, and that is what tells two packs apart. Then the figures stand under
    // the name.
    final under = width / letters < 330;

    return DecoratedBox(
      // Always there, also without a frame: a field that moves in the tree when
      // the first digit is typed loses the keyboard.
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppTheme.radiusLG),
        border: !isCompleted && _nextUncountedIndex == index
            ? Border.all(color: AppTheme.primary(context), width: 2)
            : null,
      ),
      child: RecordCard(
        leading: product == null
            ? ProductAvatar(look: ProductLook.named(item.productName))
            : ProductAvatar.of(product),
        title: item.productName,
        subtitle: isCompleted
            ? 'Should be ${item.expectedQty}, you counted ${item.countedQty}'
            : counted
            ? 'Should be ${item.expectedQty}'
            : null,
        amount: under ? null : amount,
        amountColor: noteColor,
        note: under ? null : note,
        noteColor: noteColor,
        badges: [
          if (under)
            Text(
              [?amount, note].join(' '),
              style: TextStyle(
                fontSize: 14,
                height: 1.4,
                fontWeight: FontWeight.w700,
                color: noteColor ?? AppTheme.textPri(context),
              ),
            ),
        ],
        trailing: !wide || isCompleted
            ? null
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(width: 16),
                  SizedBox(width: 240, child: field),
                  const SizedBox(width: 4),
                  buttons,
                ],
              ),
        footer: wide || isCompleted
            ? null
            : inBoxes || under
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  field,
                  const SizedBox(height: 2),
                  Align(alignment: Alignment.centerRight, child: buttons),
                ],
              )
            : Row(
                children: [
                  Expanded(child: field),
                  const SizedBox(width: 4),
                  buttons,
                ],
              ),
      ),
    );
  }
}
