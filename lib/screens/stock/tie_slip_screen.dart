import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../models/name_slip.dart';
import '../../models/product_model.dart';
import '../../models/transfer_order_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/khata_provider.dart';
import '../../providers/price_list_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/slip_provider.dart';
import '../../providers/stock_provider.dart';
import '../../services/khata_service.dart';
import '../../services/slip_service.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/default_location.dart';
import '../../utils/dialogs.dart';
import '../../utils/responsive.dart';
import '../../utils/slip_money.dart';
import '../../utils/slip_words.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/bottom_action_bar.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/goods_table.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/product_visuals.dart';
import '../orders/widgets/order_kit.dart';
import '../pos/widgets/bill_sheets.dart';
import '../pos/widgets/pos_ui.dart' hide plainNumber;
import '../transfers/widgets/parcel_goods.dart';
import 'widgets/ask_amount.dart';
import 'widgets/slip_money_sheet.dart' show MoneyNow, takeForSlip;
import 'widgets/slips_here.dart' show slipsOf;
import 'widgets/slip_tag.dart';
import 'widgets/slip_tied.dart';
import 'widgets/who_sheet.dart';

/// Ties goods up for a person: whose it is, what, till when, and what they gave
/// for it already. The tag on top is written while one fills it in.
class TieSlipScreen extends StatefulWidget {
  const TieSlipScreen({super.key, this.product, this.start});

  /// The first thing on it, for whoever comes from the page of a product.
  final ProductModel? product;
  final TieStart? start;

  @override
  State<TieSlipScreen> createState() => _TieSlipScreenState();
}

class _TieSlipScreenState extends State<TieSlipScreen> {
  /// What people mostly give before.
  final _note = TextEditingController();
  final _cursor = OrderCursor();
  SlipWho? _who;
  List<TransferOrderLine> _lines = [];

  /// Agreed on with this person, by product. Others go by the shop's price.
  final Map<String, double> _agreed = {};
  DateTime? _until;
  String? _place;
  double _given = 0;
  String _way = 'cash';
  bool _more = false;
  bool _touched = false;
  String? _problem;

  /// Made before the first press, so that a second one finds the same slip and
  /// the same money.
  String? _id;
  String? _receiptId;

  /// The goods are tied, and only the money is not written down yet.
  bool _tied = false;
  bool _done = false;

  /// They have a slip already, and want another one beside it.
  bool _apart = false;

  /// The slip the goods are on, once they are tied.
  String _slipId = '';

  /// The slip of the same person these goods go on: a bundle gets bigger, there are
  /// not two of them.
  NameSlip? _onto(BuildContext context) {
    final who = _who?.id ?? '';
    if (who.isEmpty || _apart || _tied) return null;
    return slipsOf(
      context,
      listen: false,
    ).where((s) => s.isSlip && s.customerId == who).firstOrNull;
  }

  @override
  void initState() {
    super.initState();
    if (widget.product case final product?) {
      _lines = [_newLine(product)];
    }
    if (widget.start case final start?) {
      _touched = true;
      if (start.name.isNotEmpty) {
        _who = (id: start.customerId, name: start.name, phone: start.phone);
      }
      for (final goods in start.goods) {
        final at = _lines.indexWhere((l) => l.productId == goods.productId);
        if (at >= 0) {
          _lines[at] = _lines[at].copyWith(
            quantity: _lines[at].quantity + goods.quantity,
          );
          continue;
        }
        _lines.add(
          TransferOrderLine(
            productId: goods.productId,
            productName: goods.name,
            unit: goods.unit,
            quantity: goods.quantity,
          ),
        );
        if (goods.price case final price?) _agreed[goods.productId] = price;
      }
    }
    _note.addListener(() {
      if (!_touched) setState(() => _touched = true);
    });
  }

  @override
  void dispose() {
    _note.dispose();
    _cursor.dispose();
    super.dispose();
  }

  // --- What is on it --------------------------------------------------------

  static TransferOrderLine _newLine(ProductModel product) => TransferOrderLine(
    productId: product.id,
    productName: product.name,
    unit: product.baseUnit,
    // Mostly it is one: the sari on the counter, the mixer in its box.
    quantity: 1,
  );

  ProductModel? _product(TransferOrderLine line) =>
      context.read<ProductProvider>().productById(line.productId);

  void _change(VoidCallback what) => setState(() {
    _touched = true;
    _problem = null;
    what();
  });

  bool _put(ProductModel product) {
    if (product.sellableQuantity <= 0) {
      setState(() {
        _problem = product.onTheRoad > 0
            ? '${product.name} is still on the way. Open the parcel first.'
            : '${product.name}: none is free to keep.';
      });
      return false;
    }
    final at = _lines.indexWhere((l) => l.productId == product.id);
    at == -1
        ? _change(() => _lines = [..._lines, _newLine(product)])
        : _set(at, _lines[at].quantity + 1);
    return true;
  }

  void _set(int at, int many) => _change(() {
    _lines = [
      for (final (i, line) in _lines.indexed)
        if (i != at) line else if (many > 0) line.copyWith(quantity: many),
    ];
  });

  String _placeNow(BuildContext context) =>
      _place ?? defaultStockLocation(context.read<SettingsProvider>());

  /// How many can be kept, and where they lie.
  (String words, bool tooMany) _words(
    TransferOrderLine line,
    ProductModel? product,
    String place,
  ) {
    if (product == null) return ('Not in your products now', true);
    final free = product.sellableQuantity;
    if (line.quantity > free) {
      return (
        free <= 0
            ? 'None is free'
            : 'Only ${product.formatQuantity(free)} free',
        true,
      );
    }
    final where = SlipService.placesFor(
      product.locationQuantities,
      product.heldLocationQuantities,
      place,
      line.quantity,
    );
    if (where == null || where.length == 1 && where.keys.single == place) {
      return (
        '${product.formatQuantity(product.availableAtLocation(place))} '
            'in $place',
        false,
      );
    }
    return (
      [
        for (final MapEntry(key: at, value: many) in where.entries)
          '${product.formatQuantity(many)} in $at',
      ].join(', '),
      false,
    );
  }

  double _priceOf(BuildContext context, ProductModel product, int many) =>
      _agreed[product.id] ??
      context
          .read<PriceListProvider>()
          .priceFor(
            product: product,
            customerId: _who?.id ?? '',
            quantity: many,
          )
          .unitPrice;

  List<({String productId, int many, double price})> _goods(
    BuildContext context,
  ) => [
    for (final line in _lines)
      if (_product(line) case final product?)
        (
          productId: product.id,
          many: line.quantity,
          price: _priceOf(context, product, line.quantity),
        ),
  ];

  /// What the bill of it will come to.
  double _worth(BuildContext context) =>
      SlipMoney.of(context, listen: false).totalOfGoods(_goods(context));

  // --- Asking ---------------------------------------------------------------

  Future<void> _askWho() async {
    final who = await askWho(context, now: _who);
    if (who == null || !mounted) return;
    _change(() {
      _who = who;
      // The shop keeps money only for people it has a record of.
      if (who.id.isEmpty) _given = 0;
    });
  }

  Future<void> _askDay() async {
    final today = DateUtils.dateOnly(DateTime.now());
    final day = await pickOrderDay(
      context,
      at: _until ?? today.add(const Duration(days: 7)),
      first: today,
      last: DateTime(today.year + 2),
      helpText: 'Till when?',
    );
    if (day != null && mounted) _change(() => _until = day);
  }

  Future<void> _askPlace() async {
    final place = await showPosPanel<String>(
      context,
      builder: (_) => PosPlaceSheet(
        title: 'Where does it lie?',
        places: context.read<SettingsProvider>().locations,
        selected: _placeNow(context),
      ),
    );
    if (place != null && mounted) _change(() => _place = place);
  }

  Future<void> _askPrice(ProductModel product, double now) async {
    final price = await askAmount(
      context,
      title: product.name,
      label: 'Price of one',
      amount: now,
    );
    if (price != null && mounted) _change(() => _agreed[product.id] = price);
  }

  // --- Tying ----------------------------------------------------------------

  Future<void> _tie() async {
    final who = _who;
    if (who == null) {
      setState(() => _problem = 'Whose is it? Tap the tag and write a name.');
      return;
    }
    final lines = [
      for (final line in _lines)
        if (line.quantity > 0) line,
    ];
    if (lines.isEmpty) {
      setState(() => _problem = 'What is kept? Choose something first.');
      return;
    }
    final onto = _onto(context);
    final before = _before(SlipMoney.of(context, listen: false), onto);
    final worth = _worth(context) + (before ?? 0);
    if (!_tied && before != null && _given > worth + 0.005) {
      final all = Money.short(Money.symbolOf(context, listen: false), worth);
      setState(
        () => _problem = 'All of it costs $all. Take no more than that.',
      );
      return;
    }
    final slips = context.read<SlipProvider>();
    final khata = context.read<KhataProvider>();
    final user = context.read<AuthProvider>().currentUser;
    if (user == null || slips.isBusy) return;
    if (!khata.isOnline) {
      setState(
        () => _problem =
            'There is no internet now. Nothing is lost. Press it again when it '
            'is back.',
      );
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    final id = _id ??= slips.newId();
    if (!_tied) {
      final tied = await slips.tie(
        SlipDraft(
          id: id,
          onto: onto,
          customerId: who.id,
          customerName: who.name,
          customerPhone: who.phone,
          place: _placeNow(context),
          until: _until,
          note: _note.text,
          goods: [
            for (final line in lines)
              SlipGoods(
                productId: line.productId,
                name: line.productName,
                quantity: line.quantity,
                unit: line.unit,
                price: switch (_product(line)) {
                  null => null,
                  final p => _priceOf(context, p, line.quantity),
                },
              ),
          ],
        ),
        userId: user.uid,
        userName: user.name,
      );
      if (!mounted) return;
      if (!tied) {
        setState(() => _problem = slips.errorMessage ?? 'It did not work.');
        return;
      }
      _tied = true;
      _slipId = onto?.id ?? id;
      widget.start?.onTied?.call();
    }
    if (_given > 0 && !await _takeMoney(who, _slipId)) return;
    if (!mounted) return;
    unawaited(
      context.read<ProductProvider>().refreshProductsByIds([
        for (final line in lines) line.productId,
      ]),
    );
    HapticFeedback.mediumImpact();
    setState(() {
      _touched = false;
      _problem = null;
      _done = true;
    });
  }

  /// Writes the money down as kept for this slip. False when it did not work: the
  /// goods are tied then, and pressing again only does this.
  Future<bool> _takeMoney(SlipWho who, String slipId) async {
    final why = await takeForSlip(
      context,
      party: KhataParty(id: who.id, name: who.name, phone: who.phone),
      slipId: slipId,
      receiptId: _receiptId ??= context.read<KhataProvider>().newId(),
      amount: _given,
      way: _way,
    );
    if (why != null && mounted) {
      setState(
        () => _problem =
            'The goods are kept, but the money is not written down yet. '
            '$why Press again.',
      );
    }
    return why == null;
  }

  void _another() => setState(() {
    _id = _receiptId = null;
    _slipId = '';
    _apart = false;
    _who = null;
    _lines = [];
    _agreed.clear();
    _until = null;
    _given = 0;
    _tied = _done = _touched = false;
    _note.clear();
  });

  // --- The page -------------------------------------------------------------

  @override
  Widget build(BuildContext context) => PermissionGate(
    permission: AppPermissions.holdStock,
    featureName: 'Keep for someone',
    child: Builder(builder: _buildPage),
  );

  Widget _buildPage(BuildContext context) {
    if (_done) {
      return AppScreenScaffold(
        icon: Icons.sell_rounded,
        title: 'Kept aside',
        maxWidth: 640,
        body: SlipTied(slipId: _slipId, onAnother: _another),
      );
    }
    return PopScope(
      canPop: !_touched,
      onPopInvokedWithResult: (popped, _) async {
        if (popped) return;
        final leave = await confirmDiscardChanges(context, hasChanges: true);
        if (leave && context.mounted) Navigator.of(context).pop();
      },
      child: _buildForm(context),
    );
  }

  /// What is left to pay for the goods that are on the slip already. Null while
  /// nobody can say it.
  static double? _before(SlipMoney money, NameSlip? onto) =>
      onto == null ? 0 : money.leftOf(onto);

  Widget _buildForm(BuildContext context) {
    final products = context.watch<ProductProvider>();
    final busy = context.watch<SlipProvider>().isBusy;
    final vis = FeatureVisibility.watch(context);
    final money = vis.gates.billing && vis.has(AppPermissions.recordPayments);
    final symbol = Money.symbolOf(context);
    final wide = FormSides.fitsIn(context);
    final side = Responsive.horizontalPadding(context);
    final place = _placeNow(context);
    final worth = _worth(context);
    context.watch<StockProvider>();
    final onto = _onto(context);
    final until = _until ?? onto?.until;
    final before = _before(SlipMoney.of(context), onto);
    final due = worth + (before ?? 0) - _given;
    // Tax comes on top in some shops: then the tag shows more than the prices
    // below it, and has to say why.
    final onTop =
        worth -
            _goods(
              context,
            ).fold<double>(0, (sum, g) => sum + g.many * g.price) >
        0.005;

    final tag = PaperTag(
      name: _who?.name ?? 'Whose is it?',
      until: until == null ? '' : dayWords(until),
      untilColor: AppTheme.info(context),
      goods: [
        for (final line in _lines.take(6))
          if (_product(line) case final product?)
            ProductAvatar.of(product, size: 30),
      ],
      words: _who == null
          ? 'Tap here and write the name.'
          : _lines.isEmpty
          ? _who!.phone
          : '',
      money: worth <= 0
          ? ''
          : [
              if (_given > 0) '${Money.short(symbol, _given)} given',
              // Said on the button too, and in the words for it.
              if (before != null && due < -0.005)
                'more than it costs'
              else if (before != null) ...[
                '${Money.short(symbol, due)} to pay',
                if (onTop) 'with GST',
              ],
            ].join(', '),
      onTap: _tied ? null : _askWho,
    );
    final has = _who?.id.isEmpty ?? true
        ? null
        : slipsOf(
            context,
          ).where((s) => s.isSlip && s.customerId == _who!.id).firstOrNull;
    final same = has == null || _tied
        ? null
        : PosNotice(
            onto == null
                ? 'This makes a second slip for ${has.name}.'
                : '${has.name} has something here already: ${has.goods}. This '
                      'goes on the same slip.',
            actionLabel: onto == null
                ? 'Put it on the same slip'
                : 'Make a second slip',
            onAction: () => _change(() => _apart = !_apart),
          );
    final what = OrderPanel(
      title: 'What is kept?',
      children: wide
          ? [_table(context, place, products.analyticsProducts, symbol)]
          : _phoneLines(place, products.analyticsProducts, symbol),
    );
    final when = OrderPanel(
      title: 'Till when?',
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (words, day) in slipDays())
              PosChoice(
                label: words,
                selected: _until == day,
                onTap: () => _change(() => _until = _until == day ? null : day),
              ),
            PosChoice(
              label: _until == null || slipDays().any((d) => d.$2 == _until)
                  ? 'Another day'
                  : AppDates.shortDay.format(_until!),
              selected:
                  _until != null && slipDays().every((d) => d.$2 != _until),
              onTap: _askDay,
            ),
          ],
        ),
      ],
    );
    final paid = OrderPanel(
      title: 'Do they give money now?',
      children: _who?.id.isEmpty ?? true
          ? [
              const OrderSmallPrint(
                'For money the shop needs a customer with a phone number.',
              ),
            ]
          : [
              MoneyNow(
                given: _given,
                way: _way,
                onGiven: (sum) => _change(() => _given = sum),
                onWay: (way) => _change(() => _way = way),
              ),
            ],
    );
    final places = context.watch<SettingsProvider>().locations;
    final more = _more
        ? OrderPanel(
            children: [
              if (places.length > 1)
                OrderPickField(
                  label: 'Where it lies',
                  icon: Icons.location_on_rounded,
                  picture: const Icon(Icons.location_on_rounded),
                  name: place,
                  hint: 'Tap to choose',
                  onTap: _askPlace,
                ),
              TextField(
                controller: _note,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Note, if you like',
                  hintText: 'Blue border, blouse size 36',
                ),
              ),
            ],
          )
        : Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              style: AppTheme.flushText,
              onPressed: () => setState(() => _more = true),
              icon: const Icon(Icons.expand_more_rounded, size: 20),
              label: Text(
                places.length > 1 ? 'Add a place or a note' : 'Add a note',
              ),
            ),
          );
    final button = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        if (_problem case final problem?)
          PosNotice(problem, tone: PosTone.warning),
        ShimmerButton(
          key: const Key('tie-slip'),
          icon: Icons.sell_rounded,
          label: busy
              ? 'One moment…'
              : _who == null
              ? 'Tie it up'
              : 'Keep it for ${calledShort(_who!.name)}',
          onPressed: busy ? null : _tie,
        ),
      ],
    );
    return AppScreenScaffold(
      icon: Icons.sell_rounded,
      title: 'Keep for someone',
      maxWidth: FormSides.widest,
      bottomNavigationBar: wide
          ? null
          : BottomActionBar(
              maxWidth: Responsive.formMaxWidth(context),
              minimum: EdgeInsets.fromLTRB(side, 8, side, 12),
              child: button,
            ),
      body: FormSides(
        sideWidth: orderSideWidth(context),
        padding: EdgeInsets.fromLTRB(side, 4, side, 28),
        main: orderApart([tag, ?same, what]),
        side: orderApart([when, if (money) paid, more, button]),
        narrow: orderApart([tag, ?same, what, when, if (money) paid, more]),
      ),
    );
  }

  Widget _priceTag(ProductModel product, int many, String symbol) {
    final price = _priceOf(context, product, many);
    return TextButton(
      onPressed: () => _askPrice(product, price),
      style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
      child: Text('${Money.short(symbol, price)} each'),
    );
  }

  List<Widget> _phoneLines(
    String place,
    List<ProductModel> products,
    String symbol,
  ) => [
    for (final (i, line) in _lines.indexed)
      if (_product(line) case final product)
        if (_words(line, product, place) case (final words, final tooMany)) ...[
          PackedLine(
            key: ValueKey(line.productId),
            line: line,
            product: product,
            free: product?.sellableQuantity ?? 0,
            words: words,
            tooMany: tooMany,
            onChanged: (many) => _set(i, many),
          ),
          if (product != null)
            Align(
              alignment: Alignment.centerRight,
              child: _priceTag(product, line.quantity, symbol),
            ),
        ],
    GoodsSearch(
      products: products,
      hint: _lines.isEmpty ? 'Type its name' : 'Add another thing',
      onPicked: _put,
    ),
  ];

  Widget _table(
    BuildContext context,
    String place,
    List<ProductModel> products,
    String symbol,
  ) {
    final packed = _lines.any((l) => _product(l)?.hasPackUnit ?? false);
    return OrderTable(
      columns: [
        const OrderColumn.name(),
        OrderCountFields.column(packed: packed),
        const OrderColumn('Price', width: 120),
      ],
      count: _lines.length,
      empty: 'Nothing on it yet. Type a name below.',
      keyOf: (i) => ValueKey(_lines[i].productId),
      onRemove: (i) => _set(i, 0),
      cells: (context, i) {
        final line = _lines[i];
        final product = _product(line);
        final (words, tooMany) = _words(line, product, place);
        return [
          GoodsName(
            line.productName,
            line: words,
            lineColor: tooMany ? AppTheme.danger(context) : null,
          ),
          OrderCountCell(
            quantity: line.quantity,
            product: product,
            unit: line.unit,
            besidePacks: packed,
            focusNode: _cursor.many(line.productId),
            onChanged: (many) => _change(
              () => _lines = [..._lines]..[i] = line.copyWith(quantity: many),
            ),
            onDone: _cursor.toGoods,
          ),
          if (product == null)
            const SizedBox.shrink()
          else
            _priceTag(product, line.quantity, symbol),
        ];
      },
      foot: GoodsSearch(
        focusNode: _cursor.goods,
        products: products,
        onPicked: (product) {
          if (_put(product)) _cursor.toMany(product.id);
        },
      ),
    );
  }
}
