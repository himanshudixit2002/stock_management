import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/app_navigation.dart';
import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/next_price.dart';
import '../../models/product_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/connectivity_provider.dart';
import '../../providers/price_list_provider.dart';
import '../../providers/product_provider.dart';
import '../../models/price_list_model.dart';
import '../../services/change_book.dart';
import '../../utils/currency.dart';
import '../../utils/dialogs.dart';
import '../../utils/invoice_barcode_scan.dart';
import '../../utils/name_order.dart';
import '../../utils/price_change.dart';
import '../../utils/responsive.dart';
import '../../utils/shop_plan.dart';
import '../../widgets/animations.dart';
import '../../widgets/burst.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/permission_gate.dart';
import '../inventory/widgets/panel_table.dart' show DeskBody;
import '../pos/widgets/pos_ui.dart' show plainNumber;
import 'widgets/price_line.dart';
import 'widgets/price_rule.dart';
import 'widgets/prices_changed.dart';
import 'widgets/which_products.dart';

/// New prices for many products: what they are now and what they will be, line by
/// line, before anything is saved.
///
/// It was a sheet that showed three of them "and 34 more", worked from the list
/// on the screen, and could not touch the MRP.
class ChangePricesScreen extends StatefulWidget {
  const ChangePricesScreen({super.key, this.productIds = const {}});

  /// Without any, the page asks which ones.
  final Set<String> productIds;

  @override
  State<ChangePricesScreen> createState() => _ChangePricesScreenState();
}

class _ChangePricesScreenState extends State<ChangePricesScreen> {
  late Set<String> _ids = widget.productIds;
  PriceField _field = PriceField.selling;
  bool _up = true;
  bool _percent = true;
  PriceRounding _rounding = PriceRounding.one;
  bool _stopsAtMrp = true;
  bool _followsMrp = true;
  final _amount = TextEditingController();
  final _amountFocus = FocusNode(debugLabel: 'by how much');

  final _typed = <String, double>{};
  final _newMrpToo = <String>{};
  final _leftOut = <String>{};

  final _texts = <String, TextEditingController>{};
  final _fields = <String, FocusNode>{};
  final _scroll = ScrollController();
  final _openKey = GlobalKey();
  String? _open;

  /// The products with something to look at first. It is put in order when the
  /// rule changes, and not while a price is typed: the line under the finger
  /// would be another one.
  List<String> _order = const [];

  bool _saving = false;
  (int, int)? _step;

  /// The same for a second try, so that nothing goes up twice.
  String? _changeId;
  PricesChanged? _done;

  @override
  void initState() {
    super.initState();
    _putInOrder();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _startTyping();
      unawaited(_readAgain());
    });
  }

  /// With keys under the hands the number can be typed at once. On a phone the
  /// keyboard would cover the lines.
  void _startTyping() {
    if (_ids.isNotEmpty && FormSides.fitsIn(context)) {
      _amountFocus.requestFocus();
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    _amountFocus.dispose();
    _scroll.dispose();
    for (final text in _texts.values) {
      text.dispose();
    }
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  /// The prices as they are now. The list can be minutes old, and somebody may
  /// have changed one on another phone.
  Future<void> _readAgain() async {
    final products = context.read<ProductProvider>();
    if (_ids.length > 60) {
      await products.loadAnalytics(force: true);
    } else {
      await products.refreshProductsByIds(_ids);
    }
    if (mounted) setState(_ruleChanged);
  }

  PricePlan get _plan => PricePlan(
    field: _field,
    amount: double.tryParse(_amount.text) ?? 0,
    up: _up,
    percent: _percent,
    rounding: _rounding,
    stopsAtMrp: _stopsAtMrp,
    followsMrp: _followsMrp,
    typed: _typed,
    newMrpToo: _newMrpToo,
    leftOut: _leftOut,
  );

  bool get _seesCosts =>
      context.read<AuthProvider>().currentUser?.seesCosts ?? false;

  /// Every price is written by hand: there is no rule, only one after the other.
  bool get _byHand => _plan.amount <= 0 || _field == PriceField.mrp;

  void _putInOrder() {
    final products = context.read<ProductProvider>();
    final plan = _plan;
    final costs = _seesCosts;
    final found = [for (final id in _ids) ?products.productById(id)];
    int rank(ProductModel p) =>
        plan.of(p, cost: costs).note?.index ?? PriceNote.values.length;
    final ranks = {for (final p in found) p.id: rank(p)};
    found.sort((a, b) {
      final first = ranks[a.id]! - ranks[b.id]!;
      return first != 0 ? first : compareNames(a.name, b.name);
    });
    _order = [for (final p in found) p.id];
  }

  /// The sentence says something else now.
  void _ruleChanged() {
    _changeId = null;
    _open = null;
    _putInOrder();
    for (final id in _texts.keys) {
      if (_fields[id]?.hasFocus ?? false) continue;
      final p = context.read<ProductProvider>().productById(id);
      if (p != null) _texts[id]!.text = _textFor(p);
    }
  }

  String _textFor(ProductModel p) {
    if (_leftOut.contains(p.id)) return '';
    if (_typed[p.id] case final typed?) return plainNumber(typed);
    final price = _plan.of(p, cost: false);
    return price.changes ? plainNumber(price.next) : '';
  }

  TextEditingController _textOf(ProductModel p) =>
      _texts.putIfAbsent(p.id, () => TextEditingController(text: _textFor(p)));

  FocusNode _fieldOf(ProductModel p) => _fields.putIfAbsent(p.id, () {
    final field = FocusNode(debugLabel: 'price of ${p.name}');
    // Left empty, the price is the one from the sentence again.
    field.addListener(() {
      if (!field.hasFocus && mounted && !_typed.containsKey(p.id)) {
        final now = context.read<ProductProvider>().productById(p.id);
        if (now != null) _texts[p.id]?.text = _textFor(now);
      }
    });
    return field;
  });

  void _set(VoidCallback change) => setState(() {
    change();
    _ruleChanged();
  });

  void _changeField(PriceField field) => _set(() {
    _field = field;
    // A price that was typed is one for this field and no other.
    _typed.clear();
    _newMrpToo.clear();
    // The buying price is what stands on the supplier's paper.
    _rounding = field == PriceField.selling
        ? PriceRounding.one
        : PriceRounding.none;
  });

  void _typedOver(ProductModel p) => setState(() {
    _changeId = null;
    final price = double.tryParse(_textOf(p).text);
    _newMrpToo.remove(p.id);
    if (price == null || price <= 0 && _field != PriceField.mrp) {
      _typed.remove(p.id);
    } else {
      _typed[p.id] = price;
      _leftOut.remove(p.id);
    }
  });

  void _leave(ProductModel p) => setState(() {
    _changeId = null;
    if (!_leftOut.remove(p.id)) {
      _leftOut.add(p.id);
      _typed.remove(p.id);
      _newMrpToo.remove(p.id);
    }
    _textOf(p).text = _textFor(p);
  });

  void _mrpToo(ProductModel p) => setState(() {
    _changeId = null;
    _newMrpToo.add(p.id);
  });

  // -- Going through the lines ------------------------------------------------

  void _openLine(ProductModel p) {
    setState(() => _open = p.id);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final text = _textOf(p);
      text.selection = TextSelection(
        baseOffset: 0,
        extentOffset: text.text.length,
      );
      _fieldOf(p).requestFocus();
      if (_openKey.currentContext case final line?) {
        Scrollable.ensureVisible(
          line,
          alignment: .2,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  void _nextLine(List<ProductModel> products, int at) {
    if (_byHand && at + 1 < products.length) {
      _openLine(products[at + 1]);
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _open = null);
  }

  void _typeIn(List<ProductModel> products, int line) {
    if (line >= products.length) return;
    if (_scroll.hasClients) {
      final position = _scroll.position;
      final height = PriceTable.rowHeight(context);
      final last = (line + 2) * height - position.viewportDimension;
      final first = (line - 1) * height;
      final to = position.pixels > first
          ? first
          : position.pixels < last
          ? last
          : null;
      if (to != null) {
        _scroll.jumpTo(
          to.clamp(position.minScrollExtent, position.maxScrollExtent),
        );
      }
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _fieldOf(products[line]).requestFocus();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _scanned(List<ProductModel> products, String code) {
    final found = productsWithBarcode(products, code);
    if (found.isEmpty) {
      showInfoSnackBar(context, 'This one is not on the list.');
      return;
    }
    _typeIn(products, products.indexOf(found.first));
  }

  // -- Saving -----------------------------------------------------------------

  /// [oldFirst]: where packs with the lower MRP are on the shelf, they are sold
  /// at the old price before the new one begins.
  Future<void> _save(
    List<ProductModel> products, {
    bool oldFirst = false,
  }) async {
    final plan = _plan;
    final changing = [
      for (final p in products)
        if (plan.patch(p) != null) p,
    ];
    if (_saving || changing.isEmpty) return;
    if (context.read<ConnectivityProvider?>()?.isOffline ?? false) {
      showInfoSnackBar(
        context,
        'No internet. Prices can be changed when it is back.',
      );
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    final provider = context.read<ProductProvider>();
    final user = context.read<AuthProvider>().currentUser;
    final symbol = Money.symbolOf(context, listen: false);
    setState(() {
      _saving = true;
      _step = null;
      _open = null;
    });
    final since = DateTime.now();
    final outcome = await provider.changeMany(
      kind: _field == PriceField.cost ? ChangeKind.costs : ChangeKind.prices,
      title: plan.title(changing, symbol),
      productIds: [for (final p in changing) p.id],
      // Worked out from what the database has then, not from this list.
      next: (id, now) {
        final product = ProductModel.fromMap(now, id);
        return oldFirst
            ? plan.patchOldFirst(product, since)
            : plan.patch(product);
      },
      userId: user?.uid ?? '',
      userName: user?.name ?? '',
      changeId: _changeId ??= provider.changeBook.newId(),
      onStep: (done, all) {
        if (mounted) setState(() => _step = (done, all));
      },
    );
    if (!mounted) return;
    if (outcome == null || outcome.interrupted != null) {
      setState(() => _saving = false);
      final some = outcome?.changed.length ?? 0;
      showErrorSnackBar(
        context,
        some == 0
            ? provider.errorMessage ?? 'Could not save. Try again.'
            : '$some prices are changed. Press once more for the other '
                  '${changing.length - some}.',
      );
      return;
    }
    final before = {for (final p in changing) p.id: p};
    var rows = [
      for (final MapEntry(key: id, value: fields) in outcome.changed.entries)
        if (before[id] case final p?)
          (
            product: p,
            before: _field.of(p),
            after: switch (NextPrice.from(fields[NextPrice.field])) {
              final later? =>
                _field == PriceField.mrp ? later.mrp : later.selling,
              null => (fields[_field.key] as num?)?.toDouble() ?? _field.of(p),
            },
          ),
    ];
    // Somebody was quicker with one of them: its price came from theirs.
    if (outcome.id case final id?
        when rows.any(
          (r) => (r.after - plan.of(r.product, cost: false).next).abs() > .005,
        )) {
      try {
        final book = {
          for (final row in await provider.changeBook.rowsOf(id))
            row.productId: row.fields[_field.key]?.$1,
        };
        rows = [
          for (final r in rows)
            (
              product: r.product,
              before: (book[r.product.id] as num?)?.toDouble() ?? r.before,
              after: r.after,
            ),
        ];
      } catch (_) {
        // Only for telling.
      }
    }
    if (!mounted) return;
    setState(() {
      _saving = false;
      _done = PricesChanged(
        outcome: outcome,
        rows: rows,
        field: _field,
        title: plan.title(changing, symbol),
        later: {
          for (final MapEntry(:key, :value) in outcome.changed.entries)
            key: ?NextPrice.from(value[NextPrice.field]),
        },
      );
    });
    showBurst(context);
  }

  Future<void> _putBack() async {
    final id = _done?.outcome.id;
    if (_saving || id == null) return;
    final provider = context.read<ProductProvider>();
    final user = context.read<AuthProvider>().currentUser;
    setState(() => _saving = true);
    final back = await provider.putBackChange(
      id,
      userId: user?.uid ?? '',
      userName: user?.name ?? '',
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (back == null || back.interrupted != null) {
      showErrorSnackBar(
        context,
        provider.errorMessage ?? 'Could not put the old prices back.',
      );
      return;
    }
    // Back to the lines, with everything that was typed: mostly one number was
    // wrong.
    setState(() {
      _done = null;
      _ruleChanged();
    });
    showInfoSnackBar(context, putBackWords(back, 'The old prices are back.'));
  }

  void _printLabels() {
    final provider = context.read<ProductProvider>();
    context.pushAppRoute(
      AppRoutes.labelPrint,
      extra: [
        // What waits for its old packs keeps its label until then.
        for (final r in _done!.rows)
          if (!_done!.later.containsKey(r.product.id))
            provider.productById(r.product.id) ?? r.product,
      ],
    );
  }

  // -- Build ------------------------------------------------------------------

  @override
  Widget build(BuildContext context) => PermissionGate(
    permission: AppPermissions.editProducts,
    featureName: 'Change prices',
    child: Builder(builder: _page),
  );

  Widget _page(BuildContext context) {
    final provider = context.watch<ProductProvider>();
    final products = [for (final id in _order) ?provider.productById(id)];
    final desk = FormSides.fitsIn(context);
    final done = _done;
    return PopScope(
      canPop: !_saving && (done != null || _typed.length < 2),
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop || _saving) return;
        final leave = await showConfirmDialog(
          context,
          title: 'Leave without changing?',
          message: 'You wrote ${_typed.length} prices. They would be lost.',
          confirmLabel: 'Leave',
        );
        if (leave && context.mounted) Navigator.of(context).pop();
      },
      child: PageScaffold(
        maxWidth: FormSides.widest,
        appBar: AppBar(
          title: const Text('Change prices'),
          // Leaving by the arrow tells the list that the ticks did their work.
          leading: done != null && Navigator.canPop(context)
              ? BackButton(onPressed: () => Navigator.of(context).pop(true))
              : null,
        ),
        bottomNavigationBar: done != null
            ? _doneBar(context)
            : desk || products.isEmpty
            ? null
            : _bar(context, products),
        body: done != null
            ? DeskBody(
                maxWidth: FormSides.widest,
                child: PricesChangedView(
                  done,
                  busy: _saving,
                  onPutBack: done.outcome.id == null ? null : _putBack,
                  onLabels:
                      _field != PriceField.cost &&
                          FeatureVisibility.watch(
                            context,
                          ).allowsId('labelPrint')
                      ? _printLabels
                      : null,
                ),
              )
            : products.isEmpty
            ? WhichProducts(
                title: 'What gets a new price?',
                onChosen: (ids) {
                  setState(() {
                    _ids = ids;
                    _putInOrder();
                  });
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) _startTyping();
                  });
                  unawaited(_readAgain());
                },
              )
            : desk
            ? _onDesk(context, products)
            : _onPhone(context, products),
      ),
    );
  }

  Widget _rule(List<ProductModel> products, {VoidCallback? onDone}) =>
      PriceRule(
        fields: [
          PriceField.selling,
          if (_seesCosts) PriceField.cost,
          PriceField.mrp,
        ],
        field: _field,
        up: _up,
        percent: _percent,
        rounding: _rounding,
        stopsAtMrp: _stopsAtMrp,
        followsMrp: _followsMrp,
        hasMrp: products.any((p) => p.mrp > 0),
        amount: _amount,
        amountFocus: _amountFocus,
        symbol: Money.symbolOf(context),
        onField: _changeField,
        onUp: (up) => _set(() => _up = up),
        onPercent: (percent) => _set(() => _percent = percent),
        onRounding: (rounding) => _set(() => _rounding = rounding),
        onStopsAtMrp: (stops) => _set(() => _stopsAtMrp = stops),
        onFollowsMrp: (follows) => _set(() => _followsMrp = follows),
        onAmount: () => _set(() {}),
        onDone: onDone,
      );

  /// "37 products. 2 stop at the MRP. 3 stay the same."
  String _summary(List<ProductModel> products) {
    final plan = _plan;
    final costs = _seesCosts;
    final counts = <PriceNote, int>{};
    for (final p in products) {
      if (plan.of(p, cost: costs).note case final note?) {
        counts[note] = (counts[note] ?? 0) + 1;
      }
    }
    String many(int n, String one, String more) => '$n ${n == 1 ? one : more}';
    final fixed = _fixedInLists(products);
    return [
      '${many(products.length, 'product', 'products')}.',
      if (counts[PriceNote.aboveMrp] case final n?)
        '${many(n, 'is', 'are')} above the MRP.',
      if (counts[PriceNote.farOff] case final n?)
        '${many(n, 'is', 'are')} far from the old price.',
      if (counts[PriceNote.belowCost] case final n?)
        '${many(n, 'sells', 'sell')} for less than you paid.',
      if (counts[PriceNote.stopsAtMrp] case final n?)
        '${many(n, 'stops', 'stop')} at the MRP.',
      if ((counts[PriceNote.tooSmall] ?? 0) +
              (counts[PriceNote.nothingLeft] ?? 0)
          case final n when n > 0)
        '${many(n, 'stays', 'stay')} the same.',
      if (counts[PriceNote.noPrice] case final n?)
        '${many(n, 'has', 'have')} no price yet.',
      if (fixed > 0)
        '${many(fixed, 'has', 'have')} a price of their own in a price list, '
            'and that stays.',
      if (_byHand)
        FormSides.fitsIn(context)
            ? _field == PriceField.mrp
                  ? 'Write it, press Enter, and go on with the next.'
                  : 'Or write the new prices in the lines.'
            : 'Tap one to write its new price.',
    ].join(' ');
  }

  /// How many have a fixed price for some customers. It does not move along.
  int _fixedInLists(List<ProductModel> products) {
    if (_field != PriceField.selling) return 0;
    final lists = context.watch<PriceListProvider?>()?.active ?? const [];
    final fixed = {
      for (final list in lists)
        for (final entry in list.entries)
          if (entry.mode == PriceListMode.fixedPrice) entry.productId,
    };
    return products.where((p) => fixed.contains(p.id)).length;
  }

  /// "About ₹1,900 more a month, as things sell now." Empty when nobody can say.
  String _aMonth(List<ProductModel> products) {
    final plan = _plan;
    final changes = <(ProductModel, double)>[];
    for (final p in products) {
      final patch = plan.patch(p);
      if (patch == null) continue;
      final (key, now) = _field == PriceField.cost
          ? ('costPrice', p.costPrice)
          : ('sellingPrice', p.sellingPrice);
      // A first price says nothing about before.
      if (patch[key] case final num next when now > 0) {
        changes.add((p, next - now));
      }
    }
    final sum = monthlyEffect(changes, shopPlan(context));
    if (sum == null || sum.abs() < 10) return '';
    final money = Money.short(Money.symbolOf(context), roughly(sum.abs()));
    final more = sum > 0 ? 'more' : 'less';
    return _field == PriceField.cost
        ? 'You pay about $money $more a month, as things sell now.'
        : 'About $money $more a month, as things sell now.';
  }

  Widget _saveButton(List<ProductModel> products) {
    final plan = _plan;
    final n = products.where((p) => plan.patch(p) != null).length;
    final old = products.where(plan.waits).toList();
    final save = ShimmerButton(
      key: const Key('prices-save'),
      label: _saving
          ? switch (_step) {
              (final done, final all) when all > ChangeBook.perStep =>
                '$done of $all',
              _ => 'Saving...',
            }
          : n == 0
          ? _byHand
                ? 'Write a new price'
                : 'Nothing changes'
          : n == 1
          ? 'Change 1 price'
          : 'Change $n prices',
      onPressed: _saving || n == 0 ? null : () => _save(products),
    );
    if (old.isEmpty || _saving) return save;
    final one = old.length == 1 ? old.single : null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          one != null
              ? 'You still have ${one.formatQuantity(one.shelfQuantity)} of '
                    '${one.name} with '
                    '${Money.short(Money.symbolOf(context), one.mrp)} on it.'
              : 'Of ${old.length} you still have packs with the old MRP.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 13.5,
            height: 1.35,
            color: AppTheme.textPri(context),
          ),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          key: const Key('prices-old-first'),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(double.infinity, 50),
            backgroundColor: AppTheme.card(context),
          ),
          onPressed: () => _save(products, oldFirst: true),
          child: const Text('Old packs first, at the old price'),
        ),
        const SizedBox(height: 8),
        save,
      ],
    );
  }

  Widget _doneBar(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: ShimmerButton(
            key: const Key('prices-done'),
            label: 'Done',
            onPressed: _saving ? null : () => Navigator.of(context).pop(true),
          ),
        ),
      ),
    ),
  );

  Widget _bar(BuildContext context, List<ProductModel> products) {
    final aMonth = _aMonth(products);
    final side = math.max(
      Responsive.horizontalPadding(context),
      (MediaQuery.sizeOf(context).width - 760) / 2,
    );
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(side, 10, side, 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (aMonth.isNotEmpty) ...[
              Text(
                aMonth,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textSec(context),
                ),
              ),
              const SizedBox(height: 8),
            ],
            _saveButton(products),
          ],
        ),
      ),
    );
  }

  Widget _onPhone(BuildContext context, List<ProductModel> products) {
    final side = math.max(
      Responsive.horizontalPadding(context),
      (MediaQuery.sizeOf(context).width - 760) / 2,
    );
    final plan = _plan;
    final costs = _seesCosts;
    final symbol = Money.symbolOf(context);
    return AbsorbPointer(
      absorbing: _saving,
      child: CustomScrollView(
        controller: _scroll,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(side, 10, side, 0),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  GlassPanel(
                    useContentVariant: true,
                    padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
                    child: _rule(
                      products,
                      onDone: FocusScope.of(context).unfocus,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(2, 12, 2, 10),
                    child: Text(
                      _summary(products),
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.4,
                        color: AppTheme.textSec(context),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(side, 0, side, 24),
            sliver: SliverList.separated(
              itemCount: products.length,
              separatorBuilder: (_, _) => const SizedBox(height: 6),
              itemBuilder: (context, i) {
                final p = products[i];
                final open = _open == p.id;
                return KeyedSubtree(
                  key: open ? _openKey : ValueKey(p.id),
                  child: PriceLine(
                    product: p,
                    plan: plan,
                    price: plan.of(p, cost: costs),
                    symbol: symbol,
                    open: open,
                    controller: _textOf(p),
                    focus: _fieldOf(p),
                    last: !_byHand || i == products.length - 1,
                    onOpen: () => _openLine(p),
                    onTyped: () => _typedOver(p),
                    onLeave: () {
                      _leave(p);
                      if (_leftOut.contains(p.id)) _nextLine(products, i);
                    },
                    onMrpToo: () => _mrpToo(p),
                    onNext: () => _nextLine(products, i),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _onDesk(BuildContext context, List<ProductModel> products) {
    final side = Responsive.horizontalPadding(context);
    final plan = _plan;
    final costs = _seesCosts;
    final quiet = TextStyle(
      fontSize: 13.5,
      height: 1.45,
      color: AppTheme.textSec(context),
    );
    final aMonth = _aMonth(products);
    return DeskBody(
      maxWidth: FormSides.widest,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Padding(
              padding: EdgeInsets.fromLTRB(side, 4, 10, 24),
              child: AbsorbPointer(
                absorbing: _saving,
                child: PriceTable(
                  products: products,
                  plan: plan,
                  priceOf: (p) => plan.of(p, cost: costs),
                  symbol: Money.symbolOf(context),
                  textOf: _textOf,
                  focusOf: _fieldOf,
                  scroll: _scroll,
                  onTyped: _typedOver,
                  onLeave: _leave,
                  onMrpToo: _mrpToo,
                  onDone: (line) => _typeIn(products, line + 1),
                  onCode: (code) => _scanned(products, code),
                ),
              ),
            ),
          ),
          SizedBox(
            width: 360 + side,
            child: ListView(
              primary: false,
              padding: EdgeInsets.fromLTRB(10, 4, side, 24),
              children: [
                GlassPanel(
                  useContentVariant: true,
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: _rule(products, onDone: () => _typeIn(products, 0)),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(2, 14, 2, 14),
                  child: Text(_summary(products), style: quiet),
                ),
                _saveButton(products),
                if (aMonth.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(
                    aMonth,
                    textAlign: TextAlign.center,
                    style: quiet.copyWith(fontWeight: FontWeight.w600),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
