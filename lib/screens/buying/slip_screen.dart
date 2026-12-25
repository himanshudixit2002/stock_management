import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/product_model.dart';
import '../../models/purchase_order_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/purchase_order_provider.dart';
import '../../providers/vendor_provider.dart';
import '../../services/buy_list_service.dart';
import '../../services/buy_lists.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/dialogs.dart';
import '../../utils/responsive.dart';
import '../../utils/shop_plan.dart';
import '../../utils/supplier_list_ui.dart';
import '../../utils/supplier_message.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_list_row.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/bottom_action_bar.dart';
import '../../widgets/buying/chat_bubble.dart';
import '../../widgets/buying/slip_paper.dart';
import '../../widgets/buying/supplier_slip.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/pack_quantity_field.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/product_picker.dart';
import '../../widgets/product_visuals.dart';
import '../products/widgets/quick_stock_sheet.dart';
import 'somebody_else.dart';
import 'to_buy_screen.dart';

/// The list for one supplier, to look over, change and send.
class SlipScreen extends StatefulWidget {
  const SlipScreen({super.key, required this.supplierId});

  final String supplierId;

  @override
  State<SlipScreen> createState() => _SlipScreenState();
}

class _SlipScreenState extends State<SlipScreen> {
  /// Typed here and not written down yet, by product. Null takes the note away.
  final Map<String, int?> _typed = {};
  Timer? _pause;

  /// The lines keep their place while the page is open. A thing that is crossed
  /// out must not jump away from under the finger.
  final List<String> _order = [];

  ListLanguage? _language;
  DateTime? _comes;
  final _note = TextEditingController();
  late final PurchaseOrderProvider _orders = context
      .read<PurchaseOrderProvider>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      unawaited(context.read<ProductProvider>().loadAnalytics());
      final language = await languageFor(
        shopBuyLists(context, listen: false),
        widget.supplierId,
      );
      if (mounted) setState(() => _language ??= language);
    });
  }

  @override
  void dispose() {
    if (_pause?.isActive ?? false) unawaited(_writeDown());
    _pause?.cancel();
    _note.dispose();
    super.dispose();
  }

  // --- What stands on it ---------------------------------------------------

  /// The slip with what was typed, in the order of this page.
  BuyList _slip(BuyLists lists) {
    final stored = lists.of(widget.supplierId);
    final lines = {
      for (final line in stored?.all ?? const <BuyLine>[])
        line.product.id: line,
    };
    // What was put on it a moment ago is there at once. The database answers
    // later, or not at all without internet.
    final products = context.read<ProductProvider>();
    for (final MapEntry(key: id, value: quantity) in _typed.entries) {
      if (quantity == null || lines.containsKey(id)) continue;
      if (products.productById(id) case final product?) {
        lines[id] = BuyLine(
          plan: productPlan(context, product, listen: false),
          quantity: quantity,
          reason: BuyReason.added,
          byHand: true,
        );
      }
    }
    lines.removeWhere((id, _) => _typed.containsKey(id) && _typed[id] == null);
    for (final id in lines.keys) {
      if (!_order.contains(id)) _order.add(id);
    }
    final shown = [
      for (final id in _order)
        if (lines[id] case final line?)
          switch (_typed[id]) {
            final quantity? => line.withQuantity(quantity),
            null => line,
          },
    ];
    return BuyList(
      supplierId: widget.supplierId,
      supplierName:
          context
              .read<VendorProvider>()
              .getVendorById(widget.supplierId)
              ?.name ??
          stored?.supplierName ??
          '',
      lines: [
        for (final line in shown)
          if (line.quantity > 0) line,
      ],
      notNow: [
        for (final line in shown)
          if (line.quantity <= 0) line,
      ],
    );
  }

  void _set(BuyLine line, int quantity) {
    HapticFeedback.selectionClick();
    final id = line.product.id;
    // Crossed out and only there because somebody wrote it: then it goes. The
    // others stay, crossed out, with "Put back" beside them.
    final goes = quantity <= 0 && line.onlyByHand;
    final place = _order.indexOf(id);
    setState(() {
      _typed[id] = goes ? null : quantity;
      if (goes) _order.remove(id);
    });
    _soon();
    if (!goes) return;
    showUndoSnackBar(context, '${line.product.name} is off the list.', () {
      if (!mounted) return;
      setState(() {
        _typed[id] = line.quantity;
        if (!_order.contains(id)) {
          _order.insert(place.clamp(0, _order.length), id);
        }
      });
      _soon();
    });
  }

  /// Written down when the finger rests: ten taps on + are one line.
  void _soon() {
    _pause?.cancel();
    _pause = Timer(const Duration(milliseconds: 700), _writeDown);
  }

  /// Writes what was typed. While it is on its way more can be typed.
  Future<void> _writeDown() async {
    _pause?.cancel();
    final typed = Map.of(_typed);
    final user = context.read<AuthProvider>().currentUser;
    if (typed.isEmpty || user == null) return;
    final supplier = context.read<VendorProvider>().getVendorById(
      widget.supplierId,
    );
    final lists = shopBuyLists(context, listen: false);
    final products = context.read<ProductProvider>();
    final messenger = ScaffoldMessenger.maybeOf(context);
    final written = await _orders.writeOnList(
      supplierId: widget.supplierId,
      supplierName: supplier?.name ?? '',
      notes: [
        for (final MapEntry(key: id, value: quantity) in typed.entries)
          if (products.productById(id) case final product?)
            BuyNote(
              productId: id,
              name: product.name,
              quantity: quantity,
              price:
                  product.vendorPrices[widget.supplierId] ?? product.costPrice,
            ),
      ],
      papers: lists.papersOf(widget.supplierId),
      expected: dayTheyCome(supplier),
      userId: user.uid,
      userName: user.name,
    );
    if (!written) {
      // They stay on the page, and go with the next one.
      messenger?.showSnackBar(
        SnackBar(
          content: Text(_orders.errorMessage ?? 'Could not write this down.'),
        ),
      );
      return;
    }
    await _untilItStands(typed);
    if (!mounted) return;
    setState(() {
      // Unless another number was typed since.
      typed.forEach((id, quantity) {
        if (_typed[id] == quantity) _typed.remove(id);
      });
    });
  }

  /// The answer can be here before the list itself is. Forgotten too early, a
  /// new line would go and come again.
  Future<void> _untilItStands(Map<String, int?> typed) {
    final here = Completer<void>();
    void look() {
      final written = {
        for (final order in _orders.orders)
          if (order.status == POStatus.draft &&
              order.vendorId == widget.supplierId)
            for (final line in order.items) line.productId: line.quantity,
      };
      final stands = typed.entries.every((e) => written[e.key] == e.value);
      if (stands && !here.isCompleted) here.complete();
    }

    _orders.addListener(look);
    look();
    return here.future
        .timeout(const Duration(seconds: 2), onTimeout: () {})
        .whenComplete(() => _orders.removeListener(look));
  }

  /// What they bring stands first. Everything else can be asked for too.
  Future<void> _add() async {
    final suppliers = context.read<VendorProvider>().getVendorIdMap();
    bool isTheirs(ProductModel p) =>
        BuyLists.supplierOf(p, suppliers) == widget.supplierId ||
        p.vendorPrices.containsKey(widget.supplierId);
    final (theirs, others) = (<ProductModel>[], <ProductModel>[]);
    for (final p in context.read<ProductProvider>().analyticsProducts) {
      (isTheirs(p) ? theirs : others).add(p);
    }
    final product = await showProductPicker(
      context: context,
      products: [...theirs, ...others],
      title: 'What do you need?',
      note: (p) => switch (suppliers[BuyLists.supplierOf(p, suppliers)]) {
        final usual? when !isTheirs(p) => 'From ${usual.name}',
        _ => '',
      },
    );
    if (product == null || !mounted) return;
    final lists = shopBuyLists(context, listen: false);
    if (_slip(lists).lines.any((line) => line.product.id == product.id)) {
      showInfoSnackBar(context, '${product.name} is on the list already.');
      return;
    }
    final plan = productPlan(context, product, listen: false);
    setState(() => _typed[product.id] = lists.quantityToStartWith(plan));
    await _writeDown();
  }

  Future<void> _type(BuyLine line) async {
    final quantity = await showDialog<int>(
      context: context,
      builder: (_) => _HowMany(line: line),
    );
    if (quantity != null && mounted) _set(line, quantity);
  }

  Future<void> _send(BuyList slip, {bool byHand = false}) async {
    if (_pause?.isActive ?? false) unawaited(_writeDown());
    await askSupplier(
      context,
      slip,
      language: _language,
      expected: _comes,
      note: _note.text.trim(),
      byHand: byHand,
    );
  }

  // --- The page ------------------------------------------------------------

  @override
  Widget build(BuildContext context) => AnyPermissionGate(
    permissions: ToBuyScreen.rights,
    featureName: 'To buy',
    child: Builder(builder: _page),
  );

  Widget _page(BuildContext context) {
    final rights = BuyRights.of(context);
    final orders = context.watch<PurchaseOrderProvider>();
    final asked = orders.askedNow[widget.supplierId];
    final slip = asked?.list ?? _slip(shopBuyLists(context));
    final open = asked == null;
    final name = slip.supplierName.isEmpty ? 'Supplier' : slip.supplierName;
    final symbol = Money.symbolOf(context);
    final side = Responsive.horizontalPadding(context);
    final supplier = context.watch<VendorProvider>().getVendorById(
      widget.supplierId,
    );
    final all = [
      for (final id in _order)
        ...slip.all.where((line) => line.product.id == id),
    ];
    var number = 0;
    final twoSides = FormSides.fitsIn(context);
    final next = !open || slip.lines.isEmpty
        ? null
        : rights.send
        ? ShimmerButton(label: 'Send on WhatsApp', onPressed: () => _send(slip))
        : Text(
            '${context.watch<AuthProvider>().askOwner} to send this list.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppTheme.textSec(context)),
          );

    return AppScreenScaffold(
      icon: Icons.shopping_cart_rounded,
      title: 'To buy',
      maxWidth: twoSides ? FormSides.widest : 760,
      actions: [
        if (supplier != null && rights.seesSuppliers)
          IconButton(
            tooltip: 'All about ${supplier.name}',
            icon: const Icon(Icons.store_rounded),
            onPressed: () => Navigator.of(
              context,
            ).pushNamed(AppRoutes.vendorDetail, arguments: supplier),
          ),
      ],
      body: FormSides(
        padding: EdgeInsets.fromLTRB(side, 10, side, 24),
        main: [
          SlipPaper(
            seed: widget.supplierId.hashCode,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SlipHead(
                  name: name,
                  under: [
                    Text(
                      SupplierSlip.sumOf(
                        slip,
                        symbol: symbol,
                        seesCosts: rights.seesCosts,
                      ),
                    ),
                  ],
                ),
                const Divider(height: 1, thickness: 1, color: SlipPaint.rule),
                SlipLines(
                  children: [
                    for (final line in open ? all : slip.lines)
                      SlipEditLine(
                        key: ValueKey(line.product.id),
                        line: line,
                        number: line.quantity > 0 ? ++number : null,
                        notFrom: widget.supplierId,
                        onSet: open && rights.write
                            ? (quantity) => _set(line, quantity)
                            : null,
                        onType: open && rights.write ? () => _type(line) : null,
                      ),
                    if (slip.lines.isEmpty && slip.notNow.isEmpty)
                      const SlipLine(
                        child: Text('Nothing to ask them for now.'),
                      ),
                    if (open && rights.write)
                      SlipLine(
                        height: 52,
                        onTap: _add,
                        child: const Row(
                          children: [
                            Icon(
                              Icons.add_rounded,
                              size: 22,
                              color: SlipPaint.pen,
                            ),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Add something',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: SlipPaint.pen,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
                if (asked != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
                    child: DidYouSendIt(
                      asked,
                      onYes: () => Navigator.maybePop(context),
                    ),
                  ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        ],
        side: [
          const SizedBox(height: 18),
          if (twoSides && next != null) ...[next, const SizedBox(height: 18)],
          if (open && rights.send && slip.lines.isNotEmpty) ...[
            Text(
              'What they get',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final language in ListLanguage.values)
                  ChoiceChip(
                    label: Text(language.label),
                    selected: language == (_language ?? ListLanguage.english),
                    onSelected: (_) => setState(() => _language = language),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            ChatBubble(
              textOfList(
                context,
                slip,
                language: _language ?? ListLanguage.english,
                note: _note.text,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _note,
              minLines: 1,
              maxLines: 4,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Write something under it (optional)',
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            RowPanel(
              children: [
                AppListRow(
                  icon: Icons.event_rounded,
                  title:
                      'Should come ${_dayOf(_comes ?? dayTheyCome(supplier))}',
                  subtitle: 'Then the app tells you when it is late',
                  onTap: () => _pickDay(_comes ?? dayTheyCome(supplier)),
                ),
                AppListRow(
                  icon: Icons.call_rounded,
                  title: 'I told them myself',
                  subtitle: 'On the phone or at the counter. Nothing is sent',
                  onTap: () => _send(slip, byHand: true),
                ),
              ],
            ),
          ],
        ],
      ),
      bottomNavigationBar: twoSides || next == null
          ? null
          : BottomActionBar(
              maxWidth: 760 - side * 2,
              minimum: EdgeInsets.fromLTRB(side, 8, side, 12),
              child: next,
            ),
    );
  }

  static String _dayOf(DateTime day) => switch (AppDates.daysUntil(day)) {
    0 => 'today',
    1 => 'tomorrow',
    _ => 'on ${AppDates.of('EEE, d MMM').format(day)}',
  };

  Future<void> _pickDay(DateTime now) async {
    final today = DateUtils.dateOnly(DateTime.now());
    final day = await showDatePicker(
      context: context,
      initialDate: now.isBefore(today) ? today : now,
      firstDate: today,
      lastDate: today.add(const Duration(days: 365)),
    );
    if (day != null && mounted) setState(() => _comes = day);
  }
}

/// A thing on the slip that can be changed: more, less, or crossed out.
class SlipEditLine extends StatelessWidget {
  const SlipEditLine({
    super.key,
    required this.line,
    required this.number,
    this.notFrom = '',
    this.onSet,
    this.onType,
  });

  final BuyLine line;
  final int? number;

  /// Whose list it is, to ask somebody else for what they do not have.
  final String notFrom;

  /// Null for somebody who may only look.
  final ValueChanged<int>? onSet;
  final VoidCallback? onType;

  @override
  Widget build(BuildContext context) {
    final product = line.product;
    final crossed = line.quantity <= 0;
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          product.name,
          style: TextStyle(
            fontSize: 15,
            height: 1.25,
            fontWeight: FontWeight.w600,
            color: crossed ? SlipPaint.quiet : SlipPaint.ink,
            decoration: crossed ? TextDecoration.lineThrough : null,
            decorationColor: SlipPaint.crossed,
            decorationThickness: 2,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          crossed ? 'Not now' : line.why,
          style: const TextStyle(
            fontSize: 12.5,
            height: 1.35,
            color: SlipPaint.quiet,
          ),
        ),
        if (!crossed && line.notThereOn != null && notFrom.isNotEmpty)
          AskSomebodyElse(
            product: product,
            quantity: line.quantity,
            notFrom: notFrom,
          ),
        if (!crossed && _shouldCount(context))
          TextButton(
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              foregroundColor: SlipPaint.pen,
            ),
            onPressed: () =>
                showQuickStock(context, product, mode: QuickStockMode.counted),
            child: const Text('Count it'),
          ),
      ],
    );
    final change = onSet == null
        ? Text(
            product.formatQuantity(line.quantity),
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: SlipPaint.pen,
            ),
          )
        : crossed
        ? TextButton(
            onPressed: () => onSet!(BuyLists.usualQuantity(line.plan)),
            child: const Text('Put back'),
          )
        : _MoreOrLess(line: line, onSet: onSet!, onType: onType);
    final cross = onSet == null || crossed
        ? null
        : IconButton(
            tooltip: 'Not now',
            onPressed: () => onSet!(0),
            icon: const Icon(
              Icons.close_rounded,
              size: 20,
              color: SlipPaint.quiet,
            ),
          );
    return SlipLine(
      number: number,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: LayoutBuilder(
          builder: (context, box) {
            final room =
                box.maxWidth / MediaQuery.textScalerOf(context).scale(1);
            if (room >= 380) {
              return Row(
                children: [
                  ProductAvatar.of(product, size: 40),
                  const SizedBox(width: 12),
                  Expanded(child: words),
                  const SizedBox(width: 12),
                  change,
                  ?cross,
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ProductAvatar.of(product, size: 40),
                    const SizedBox(width: 12),
                    Expanded(child: words),
                    ?cross,
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(left: 52),
                  // With very big letters it gets smaller rather than cut.
                  child: FittedBox(
                    alignment: Alignment.centerLeft,
                    fit: BoxFit.scaleDown,
                    child: change,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// A helper says it is finished and the app counts some: one of them is wrong.
  bool _shouldCount(BuildContext context) =>
      line.reason == BuyReason.finished &&
      line.product.availableQuantity > 0 &&
      (context.read<AuthProvider>().currentUser?.hasPermission(
            AppPermissions.adjustStock,
          ) ??
          false);
}

/// `−  2 box  +`. A tap on the number types another one.
class _MoreOrLess extends StatelessWidget {
  const _MoreOrLess({
    required this.line,
    required this.onSet,
    required this.onType,
  });

  final BuyLine line;
  final ValueChanged<int> onSet;
  final VoidCallback? onType;

  @override
  Widget build(BuildContext context) {
    final ProductModel(:unitsPerPack, :name) = line.product;
    Widget key(IconData icon, String words, bool more) => IconButton(
      tooltip: words,
      onPressed: () => onSet(
        BuyLists.nextQuantity(line.quantity, pack: unitsPerPack, more: more),
      ),
      constraints: const BoxConstraints.tightFor(width: 44, height: 44),
      icon: Icon(icon, size: 22, color: SlipPaint.ink),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: SlipPaint.rule),
        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          key(Icons.remove_rounded, 'Less $name', false),
          InkWell(
            onTap: onType,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 62, minHeight: 44),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    line.product.formatQuantity(line.quantity),
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: SlipPaint.pen,
                    ),
                  ),
                ),
              ),
            ),
          ),
          key(Icons.add_rounded, 'More $name', true),
        ],
      ),
    );
  }
}

/// Types how many, in boxes and pieces where there are boxes.
class _HowMany extends StatefulWidget {
  const _HowMany({required this.line});

  final BuyLine line;

  @override
  State<_HowMany> createState() => _HowManyState();
}

class _HowManyState extends State<_HowMany> {
  late final _number = TextEditingController(text: '${widget.line.quantity}');

  @override
  void dispose() {
    _number.dispose();
    super.dispose();
  }

  void _done() => Navigator.pop(context, int.tryParse(_number.text.trim()));

  @override
  Widget build(BuildContext context) {
    final product = widget.line.product;
    return AlertDialog(
      title: Text(product.name),
      content: PackQuantityField(
        controller: _number,
        unitsPerPack: product.unitsPerPack,
        packUnit: product.packUnit,
        baseUnit: product.baseUnit,
        label: 'How many',
        autofocus: true,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _done, child: const Text('Done')),
      ],
    );
  }
}
