import 'dart:async';

import 'package:flutter/gestures.dart' show kPrimaryButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../config/motion.dart';
import '../../../config/permissions.dart';
import '../../../config/theme.dart';
import '../../../models/product_model.dart';
import '../../../models/stock_transaction_model.dart';
import '../../../models/user_model.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/product_provider.dart';
import '../../../providers/settings_provider.dart';
import '../../../providers/stock_provider.dart';
import '../../../utils/default_location.dart';
import '../../../utils/dialogs.dart';
import '../../../utils/finished.dart';
import '../../../widgets/burst.dart';
import '../../../widgets/product_visuals.dart';
import '../../pos/widgets/pos_ui.dart';
import '../../stock/widgets/kept_short_notice.dart';

/// What happened to the stock.
enum QuickStockMode {
  came('Came in', Icons.add_rounded),
  went('Went out', Icons.remove_rounded),
  counted('Count', Icons.fact_check_rounded);

  const QuickStockMode(this.label, this.icon);

  final String label;
  final IconData icon;

  /// What [user] may do, in the order shown.
  static List<QuickStockMode> allowed(UserModel? user) => [
    if (user?.hasPermission(AppPermissions.stockIn) ?? false) came,
    if (user?.hasPermission(AppPermissions.stockOut) ?? false) went,
    if (user?.hasPermission(AppPermissions.adjustStock) ?? false) counted,
  ];
}

/// Changes the stock of [product] without leaving the list.
///
/// Does nothing for somebody who may not change stock. [mode] opens on one of
/// the three when the person is allowed to do it.
Future<void> showQuickStock(
  BuildContext context,
  ProductModel product, {
  QuickStockMode? mode,
}) async {
  final modes = QuickStockMode.allowed(
    context.read<AuthProvider>().currentUser,
  );
  if (modes.isEmpty) return;
  final done = await showPosPanel<QuickStockDone>(
    context,
    maxWidth: 440,
    builder: (_) => QuickStockSheet(
      product: product,
      modes: modes,
      initial: modes.contains(mode) ? mode! : modes.first,
    ),
  );
  if (done == null || !context.mounted) return;
  // Back on the shelf after running low: worth a small cheer.
  if (done.before != StockLevel.good &&
      done.after == StockLevel.good &&
      done.mode == QuickStockMode.came) {
    showBurst(context);
  }
  final stock = context.read<StockProvider>();
  final products = context.read<ProductProvider>();
  final user = context.read<AuthProvider>().currentUser;
  showUndoSnackBar(context, done.message, () async {
    final undone = await done.undo(stock, user);
    if (undone) await products.refreshProductsByIds([product.id]);
    if (!context.mounted) return;
    if (undone) {
      showInfoSnackBar(context, 'Put back as it was');
    } else {
      showErrorSnackBar(
        context,
        stock.errorMessage ?? 'Could not undo. Check the stock.',
      );
    }
  });
}

/// What a finished sheet did, and how to take it back.
class QuickStockDone {
  const QuickStockDone({
    required this.product,
    required this.mode,
    required this.change,
    required this.location,
    required this.before,
    required this.after,
  });

  final ProductModel product;
  final QuickStockMode mode;

  /// Signed: how many more or fewer there are now.
  final int change;
  final String location;
  final StockLevel before;
  final StockLevel after;

  String get message {
    final count = product.formatQuantity(change.abs());
    return switch (mode) {
      QuickStockMode.came => 'Added $count to ${product.name}',
      QuickStockMode.went => 'Took $count out of ${product.name}',
      QuickStockMode.counted => 'Count saved for ${product.name}',
    };
  }

  Future<bool> undo(StockProvider stock, UserModel? user) => switch (mode) {
    // Each by its own opposite, so it needs no right the person lacks beyond
    // the pair Stock In and Stock Out.
    QuickStockMode.came => stock.removeStock(
      productId: product.id,
      productName: product.name,
      quantity: change,
      location: location,
      userId: user?.uid ?? '',
      userName: user?.name ?? '',
      reason: StockTransactionModel.undoReason,
      expectedBaseUnit: product.baseUnit,
    ),
    QuickStockMode.went => stock.addStock(
      productId: product.id,
      productName: product.name,
      quantity: -change,
      location: location,
      userId: user?.uid ?? '',
      userName: user?.name ?? '',
      reason: StockTransactionModel.undoReason,
      expectedBaseUnit: product.baseUnit,
    ),
    QuickStockMode.counted => stock.recordAdjustment(
      productId: product.id,
      productName: product.name,
      adjustmentDelta: -change,
      location: location,
      userId: user?.uid ?? '',
      userName: user?.name ?? '',
      reason: StockTransactionModel.undoReason,
      expectedBaseUnit: product.baseUnit,
    ),
  };
}

class QuickStockSheet extends StatefulWidget {
  const QuickStockSheet({
    super.key,
    required this.product,
    required this.modes,
    required this.initial,
  });

  final ProductModel product;
  final List<QuickStockMode> modes;
  final QuickStockMode initial;

  @override
  State<QuickStockSheet> createState() => _QuickStockSheetState();
}

class _QuickStockSheetState extends State<QuickStockSheet> {
  late QuickStockMode _mode = widget.initial;
  late final List<String> _places = _allPlaces();
  late String _place = _bestPlace(_mode);
  final _count = TextEditingController();
  bool _saving = false;
  String? _error;

  ProductModel get _product => widget.product;

  @override
  void initState() {
    super.initState();
    _startCount();
  }

  @override
  void dispose() {
    _count.dispose();
    super.dispose();
  }

  List<String> _allPlaces() {
    final settings = context.read<SettingsProvider>();
    final names = <String>{..._product.shelves.keys, ...settings.locations};
    return names.isEmpty ? [defaultStockLocation(settings)] : names.toList();
  }

  /// The place this phone or the shop goes by, when it has some. Else the place
  /// that has most, and for goods that lie nowhere yet the usual one again.
  String _bestPlace(QuickStockMode mode) {
    final usual = defaultStockLocation(context.read<SettingsProvider>());
    if (_at(usual) > 0) return usual;
    var best = _places.contains(usual) ? usual : _places.first;
    for (final place in _places) {
      if (_at(place) > _at(best)) best = place;
    }
    return best;
  }

  int _at(String place) => _product.locationQuantities[place] ?? 0;

  /// The most that can go out of [_place]: not what is kept aside for others.
  int get _free => _product.availableAtLocation(_place);

  int get _typed => int.tryParse(_count.text) ?? 0;

  int get _change => switch (_mode) {
    QuickStockMode.came => _typed,
    QuickStockMode.went => -_typed,
    QuickStockMode.counted => _typed - _at(_place),
  };

  int get _least => _mode == QuickStockMode.counted ? 0 : 1;
  int get _most => _mode == QuickStockMode.went ? _free : 9999999;

  bool get _canSave =>
      !_saving &&
      _count.text.isNotEmpty &&
      (_change != 0 || _isRight) &&
      (_mode != QuickStockMode.went || _typed <= _free);

  /// Somebody said that it is finished, and it was counted: the app is right.
  bool get _isRight =>
      _mode == QuickStockMode.counted &&
      _change == 0 &&
      _typed > 0 &&
      isSaidFinished(_product, context.read<StockProvider>().allTransactions);

  void _startCount() {
    final start = switch (_mode) {
      QuickStockMode.counted => _at(_place),
      QuickStockMode.went => _free > 0 ? 1 : 0,
      QuickStockMode.came => 1,
    };
    _setCount(start);
  }

  void _setCount(int value) {
    final text = '$value';
    _count.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  void _step(int by) {
    final next = (_typed + by).clamp(
      _mode == QuickStockMode.went && _free == 0 ? 0 : _least,
      _most < _least ? _least : _most,
    );
    if (next == _typed && _count.text.isNotEmpty) {
      // At the end: a stronger tap says "no further".
      HapticFeedback.heavyImpact();
      return;
    }
    HapticFeedback.selectionClick();
    setState(() {
      _error = null;
      _setCount(next);
    });
  }

  void _choose(QuickStockMode mode) {
    if (mode == _mode) return;
    HapticFeedback.selectionClick();
    setState(() {
      _mode = mode;
      _place = _bestPlace(mode);
      _error = null;
      _startCount();
    });
  }

  Future<void> _save() async {
    if (!_canSave) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final stock = context.read<StockProvider>();
    final products = context.read<ProductProvider>();
    final user = context.read<AuthProvider>().currentUser;
    if (_isRight) {
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context);
      // Nothing moved, so there is nothing for the history. Only the mark goes.
      final off = await products.sayFinished(_product, by: null);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            off
                ? 'So ${_product.name} is not finished.'
                : products.errorMessage ?? 'Could not write this down.',
          ),
        ),
      );
      return;
    }
    final change = _change;
    final saved = switch (_mode) {
      QuickStockMode.came => await stock.addStock(
        productId: _product.id,
        productName: _product.name,
        quantity: _typed,
        location: _place,
        userId: user?.uid ?? '',
        userName: user?.name ?? '',
        expectedBaseUnit: _product.baseUnit,
      ),
      QuickStockMode.went => await stock.removeStock(
        productId: _product.id,
        productName: _product.name,
        quantity: _typed,
        location: _place,
        userId: user?.uid ?? '',
        userName: user?.name ?? '',
        expectedBaseUnit: _product.baseUnit,
      ),
      // The number counted, not the difference: stock may have moved since this
      // sheet opened, and the count is what is true.
      QuickStockMode.counted => await stock.recordAdjustment(
        productId: _product.id,
        productName: _product.name,
        countedQuantity: _typed,
        location: _place,
        userId: user?.uid ?? '',
        userName: user?.name ?? '',
        reason: 'Correction: counted',
        expectedBaseUnit: _product.baseUnit,
      ),
    };
    if (!saved) {
      HapticFeedback.heavyImpact();
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = stock.errorMessage ?? 'Could not save. Try again.';
      });
      return;
    }
    HapticFeedback.mediumImpact();
    await products.refreshProductsByIds([_product.id]);
    if (!mounted) return;
    Navigator.pop(
      context,
      QuickStockDone(
        product: _product,
        mode: _mode,
        change: change,
        location: _place,
        before: _product.stockLevel,
        after: StockMeter.levelOf(
          _product.availableQuantity + change,
          _product.lowStockThreshold,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final after = _product.availableQuantity + _change;
    final level = StockMeter.levelOf(after, _product.lowStockThreshold);
    final showPlaces = _places.length > 1;
    return PosPanel(
      title: 'Change stock',
      footer: _footer(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              ProductAvatar.of(_product, size: 48),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  _product.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textPri(context),
                  ),
                ),
              ),
            ],
          ),
          if (widget.modes.length > 1) ...[
            const SizedBox(height: 16),
            _modes(context),
          ],
          const SizedBox(height: 20),
          _counter(context),
          const SizedBox(height: 12),
          _shortcuts(context),
          if (showPlaces) ...[const SizedBox(height: 16), _placeChips(context)],
          const SizedBox(height: 20),
          StockMeter(
            available: after < 0 ? 0 : after,
            limit: _product.lowStockThreshold,
            height: 12,
          ),
          const SizedBox(height: 8),
          Semantics(
            liveRegion: true,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 12,
              runSpacing: 4,
              children: [
                Text(
                  '${_product.formatQuantity(_product.availableQuantity)} now',
                  style: TextStyle(
                    fontSize: 13,
                    color: AppTheme.textTer(context),
                  ),
                ),
                Text(
                  '${_product.formatQuantity(after < 0 ? 0 : after)} after',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    fontFeatures: AppTheme.tabular,
                    color: level.color(context),
                  ),
                ),
              ],
            ),
          ),
          if (_mode == QuickStockMode.went && _typed > _free) ...[
            const SizedBox(height: 12),
            PosNotice(
              _free == 0
                  ? 'Nothing free to take out${showPlaces ? ' of $_place' : ''}.'
                  : 'Only ${_product.formatQuantity(_free)} free'
                        '${showPlaces ? ' in $_place' : ''}.',
              tone: PosTone.warning,
            ),
          ],
          // The answer to pressing the button says the same.
          if (_mode == QuickStockMode.counted && _error == null)
            KeptShortNotice(
              _product,
              place: _place,
              counted: _typed,
              padding: const EdgeInsets.only(top: 12),
            ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            PosNotice(_error!, tone: PosTone.danger),
          ],
        ],
      ),
    );
  }

  Widget _modes(BuildContext context) => Row(
    children: [
      for (final mode in widget.modes) ...[
        if (mode != widget.modes.first) const SizedBox(width: 8),
        Expanded(
          child: _ModeButton(
            mode: mode,
            selected: mode == _mode,
            onTap: () => _choose(mode),
          ),
        ),
      ],
    ],
  );

  Widget _counter(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      _RoundStep(
        icon: Icons.remove_rounded,
        label: 'One less',
        onStep: () => _step(-1),
      ),
      Expanded(
        child: TextField(
          key: const Key('quick-stock-count'),
          controller: _count,
          textAlign: TextAlign.center,
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.done,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(7),
          ],
          onTap: () => _count.selection = TextSelection(
            baseOffset: 0,
            extentOffset: _count.text.length,
          ),
          onChanged: (_) => setState(() => _error = null),
          onSubmitted: (_) => _save(),
          style: TextStyle(
            fontFamily: AppTheme.displayFamily,
            fontSize: 44,
            height: 1.1,
            fontWeight: FontWeight.w700,
            fontFeatures: AppTheme.tabular,
            color: AppTheme.textPri(context),
          ),
          decoration: InputDecoration(
            filled: false,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            helper: Center(
              child: Text(
                _product.baseUnit,
                style: TextStyle(color: AppTheme.textTer(context)),
              ),
            ),
          ),
        ),
      ),
      _RoundStep(
        icon: Icons.add_rounded,
        label: 'One more',
        onStep: () => _step(1),
      ),
    ],
  );

  Widget _shortcuts(BuildContext context) => Wrap(
    alignment: WrapAlignment.center,
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final by in const [5, 10, 25])
        _Bump(label: '+$by', onTap: () => _step(by)),
      if (_product.hasPackUnit)
        _Bump(
          label: '+1 ${_product.packUnit}',
          onTap: () => _step(_product.unitsPerPack),
        ),
    ],
  );

  Widget _placeChips(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        'Where',
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: AppTheme.textSec(context),
        ),
      ),
      const SizedBox(height: 6),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final place in _places)
            PosChoice(
              label: '$place · ${_at(place)}',
              selected: place == _place,
              onTap: () => setState(() {
                _place = place;
                _error = null;
                if (_mode == QuickStockMode.counted) _startCount();
              }),
            ),
        ],
      ),
    ],
  );

  Widget _footer(BuildContext context) {
    final amount = _product.formatQuantity(_typed);
    final label = switch (_mode) {
      QuickStockMode.came => 'Add $amount',
      QuickStockMode.went => 'Take out $amount',
      QuickStockMode.counted when _isRight => 'The app is right: $amount',
      QuickStockMode.counted =>
        _change == 0 ? 'Same as now' : 'Save count: $amount',
    };
    return SizedBox(
      width: double.infinity,
      child: FilledButton(
        key: const Key('quick-stock-save'),
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 52),
          backgroundColor: _mode == QuickStockMode.came
              ? AppTheme.success(context)
              : AppTheme.primary(context),
          foregroundColor: AppTheme.isDark(context)
              ? AppTheme.bg(context)
              : Colors.white,
          textStyle: const TextStyle(
            fontFamily: AppTheme.fontFamily,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        onPressed: _canSave ? _save : null,
        child: _saving
            ? const SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2.4),
              )
            : Text(label),
      ),
    );
  }
}

class _ModeButton extends StatelessWidget {
  const _ModeButton({
    required this.mode,
    required this.selected,
    required this.onTap,
  });

  final QuickStockMode mode;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = switch (mode) {
      QuickStockMode.came => AppTheme.success(context),
      QuickStockMode.went => AppTheme.danger(context),
      QuickStockMode.counted => AppTheme.primary(context),
    };
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? AppTheme.tint(context, color) : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusMD),
          side: BorderSide(
            color: selected ? color : AppTheme.dividerC(context),
            width: selected ? 1.6 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
            child: Column(
              children: [
                Icon(mode.icon, size: 22, color: color),
                const SizedBox(height: 2),
                Text(
                  mode.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textPri(context),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A big round button that keeps going, faster and faster, while held.
class _RoundStep extends StatefulWidget {
  const _RoundStep({
    required this.icon,
    required this.label,
    required this.onStep,
  });

  final IconData icon;
  final String label;
  final VoidCallback onStep;

  @override
  State<_RoundStep> createState() => _RoundStepState();
}

class _RoundStepState extends State<_RoundStep> {
  Timer? _repeat;
  bool _down = false;

  @override
  void dispose() {
    _repeat?.cancel();
    super.dispose();
  }

  void _press() {
    setState(() => _down = true);
    widget.onStep();
    var pause = 260;
    void again() {
      _repeat = Timer(Duration(milliseconds: pause), () {
        widget.onStep();
        pause = (pause * 0.86).round().clamp(40, 260);
        again();
      });
    }

    _repeat = Timer(const Duration(milliseconds: 380), () {
      widget.onStep();
      again();
    });
  }

  void _release() {
    _repeat?.cancel();
    if (_down && mounted) setState(() => _down = false);
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: widget.label,
    onTap: widget.onStep,
    excludeSemantics: true,
    // Not a GestureDetector: a long press would win over the tap after half a
    // second and stop the count just as it got going.
    child: Listener(
      onPointerDown: (event) {
        if (event.buttons == kPrimaryButton) _press();
      },
      onPointerUp: (_) => _release(),
      onPointerCancel: (_) => _release(),
      child: AnimatedScale(
        scale: _down && !reduceMotion(context) ? 0.9 : 1,
        duration: kPressDuration,
        curve: kPressCurve,
        child: Container(
          width: 64,
          height: 64,
          decoration: BoxDecoration(
            color: AppTheme.card(context),
            shape: BoxShape.circle,
            border: Border.all(color: AppTheme.dividerStrongC(context)),
            boxShadow: AppTheme.shadowFor(context, level: _down ? 0 : 1),
          ),
          child: Icon(widget.icon, size: 30, color: AppTheme.primary(context)),
        ),
      ),
    ),
  );
}

class _Bump extends StatelessWidget {
  const _Bump({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => OutlinedButton(
    style: OutlinedButton.styleFrom(
      minimumSize: const Size(56, 44),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      shape: const StadiumBorder(),
      side: BorderSide(color: AppTheme.dividerStrongC(context)),
      textStyle: const TextStyle(
        fontFamily: AppTheme.fontFamily,
        fontSize: 14,
        fontWeight: FontWeight.w600,
      ),
    ),
    onPressed: onTap,
    child: Text(label),
  );
}
