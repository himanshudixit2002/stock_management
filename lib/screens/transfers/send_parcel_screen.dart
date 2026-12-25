import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../guide/guide_parts.dart';
import '../../models/product_model.dart';
import '../../models/transfer_order_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/stock_provider.dart';
import '../../providers/transfer_order_provider.dart';
import '../../utils/bring_words.dart';
import '../../utils/dialogs.dart';
import '../../utils/invoice_barcode_scan.dart';
import '../../utils/parcel_way.dart';
import '../../utils/parcel_words.dart';
import '../../utils/place_names.dart';
import '../../utils/responsive.dart';
import '../../utils/shop_bring.dart';
import '../../utils/validators.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/bottom_action_bar.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/goods_table.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/searchable_picker.dart';
import '../orders/widgets/order_kit.dart';
import '../pos/widgets/camera_scan_sheet.dart';
import '../pos/widgets/pos_ui.dart' hide plainNumber;
import 'widgets/bring_card.dart';
import 'widgets/parcel_goods.dart';
import 'widgets/parcel_road.dart';
import 'widgets/parcel_sent.dart';

/// Packs goods in one place of the shop and sends them to another: one thing or a
/// whole load, on a cart or only carried next door.
class SendParcelScreen extends StatefulWidget {
  const SendParcelScreen({super.key, this.product, this.parcel, this.start});

  /// The first thing in it, for whoever comes from the page of a product.
  final ProductModel? product;

  /// One that is packed already and waits to go.
  final TransferOrderModel? parcel;

  /// A list of goods to pack, and between which places.
  final ParcelStart? start;

  @override
  State<SendParcelScreen> createState() => _SendParcelScreenState();
}

class _SendParcelScreenState extends State<SendParcelScreen> {
  final _with = TextEditingController();
  final _vehicle = TextEditingController();
  final _number = TextEditingController();
  final _note = TextEditingController();
  final _cursor = OrderCursor();

  /// Null while nobody has chosen: then it goes the way it usually does.
  ({String from, String to})? _chosen;
  List<TransferOrderLine> _lines = [];
  DateTime? _due;
  bool _saidThere = false;
  bool _more = false;
  bool _touched = false;

  /// Made before the first try, so that a second press sends the same parcel.
  String? _id;
  String? _problem;

  /// How it is stored once it has gone.
  TransferOrderModel? _sent;

  @override
  void initState() {
    super.initState();
    final parcel = widget.parcel;
    if (parcel != null) {
      _id = parcel.id;
      _chosen = (from: parcel.fromLocation, to: parcel.toLocation);
      _lines = [...parcel.lines];
      _due = parcel.expectedAt;
      _with.text = parcel.carrier;
      _vehicle.text = parcel.trackingReference;
      _number.text = parcel.referenceNumber;
      _note.text = parcel.notes;
      _more = [
        parcel.trackingReference,
        parcel.referenceNumber,
        parcel.notes,
      ].any((text) => text.isNotEmpty);
    } else if (widget.start case final start?) {
      _chosen = (from: start.from, to: start.to);
      _lines = [...start.lines];
    } else if (widget.product case final product?) {
      _lines = [_newLine(product, _way(context, listen: false).from)];
    }
    for (final field in [_with, _vehicle, _number, _note]) {
      field.addListener(_typed);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final parcels = context.read<TransferOrderProvider>();
      final companyId = context.read<SettingsProvider>().companyId;
      // The last ones say which way it goes, who takes it and what is packed.
      parcels.initialize(companyId: companyId);
      if (parcel != null) return;
      final there = await parcels.wasThereAtOnce();
      if (mounted && !_touched) setState(() => _saidThere = there);
    });
  }

  @override
  void dispose() {
    _with.dispose();
    _vehicle.dispose();
    _number.dispose();
    _note.dispose();
    _cursor.dispose();
    super.dispose();
  }

  void _typed() {
    if (!_touched) setState(() => _touched = true);
  }

  // --- What goes where ------------------------------------------------------

  ({String from, String to}) _way(BuildContext context, {bool listen = true}) {
    final settings = Provider.of<SettingsProvider>(context, listen: listen);
    if (_chosen case final chosen?) {
      // While the page was open one of them can have got another name, or be
      // closed, with its goods in the other.
      final from = PlaceNames.now.of(chosen.from);
      final to = PlaceNames.now.of(chosen.to);
      return (from: from, to: from == to && chosen.from != chosen.to ? '' : to);
    }
    final parcels = Provider.of<TransferOrderProvider>(context, listen: listen);
    return usualWay(
      settings.locations,
      past: parcels.orders,
      here: settings.phonePlace,
      main: settings.likelyMainPlace,
      product: widget.product,
    );
  }

  void _go({String? from, String? to}) {
    final now = _way(context, listen: false);
    setState(() {
      _touched = true;
      _problem = null;
      _chosen = (
        from: from ?? (to == now.from ? now.to : now.from),
        to: to ?? (from == now.to ? now.from : now.to),
      );
    });
  }

  Future<void> _choosePlace({required bool from}) async {
    final settings = context.read<SettingsProvider>();
    final way = _way(context, listen: false);
    final now = from ? way.from : way.to;
    final picked = await showSearchablePicker(
      context: context,
      title: from ? 'Where does it leave?' : 'Where does it go?',
      selectedValue: now.isEmpty ? null : now,
      addNewLabel: 'Add a place',
      addNewValue: '__new__',
      items: [
        for (final place in {
          ...settings.locations,
          // Goods can lie in a place that was taken off the list.
          if (from)
            for (final line in _lines) ...?_product(line)?.shelves.keys,
        })
          PickerItem(
            value: place,
            label: place,
            leading: ParcelRoad.houseOf(place),
          ),
      ],
    );
    if (picked == null || !mounted) return;
    var place = picked;
    if (picked == '__new__') {
      final added = await showAddNameDialog(
        context,
        title: 'Add a place',
        labelText: 'Name of the place',
        hint: 'Godown, second shop',
        validator: validateLocationName,
        onAdd: settings.addLocation,
      );
      if (added == null || !mounted) return;
      place = added;
    }
    from ? _go(from: place) : _go(to: place);
  }

  // --- What is in it --------------------------------------------------------

  ProductModel? _product(TransferOrderLine line) =>
      context.read<ProductProvider>().productById(line.productId);

  static TransferOrderLine _newLine(ProductModel product, String from) =>
      TransferOrderLine(
        productId: product.id,
        productName: product.name,
        unit: product.baseUnit,
        quantity: stepFor(product, 0, product.availableAtLocation(from)),
      );

  /// Puts one of [product] in, or one more. False when none of it can leave.
  bool _put(ProductModel product) {
    final from = _way(context, listen: false).from;
    final at = _lines.indexWhere((l) => l.productId == product.id);
    final free = product.availableAtLocation(from);
    if (at == -1 && free <= 0) {
      setState(() => _problem = _noneOf(product, from));
      return false;
    }
    final has = at == -1 ? 0 : _lines[at].quantity;
    _set(
      at == -1 ? _lines.length : at,
      has + stepFor(product, has, free - has),
      product: product,
    );
    return true;
  }

  /// Why [product] cannot go, and where it is instead.
  static String _noneOf(ProductModel product, String from) {
    final here = product.shelves[from] ?? 0;
    final elsewhere = [
      for (final MapEntry(key: place, value: many) in product.shelves.entries)
        if (place != from) '${product.formatQuantity(many)} in $place',
    ];
    return [
      here > 0
          ? '${product.name}: all of it in $from is kept aside.'
          : '${product.name}: none in $from.',
      if (elsewhere.isNotEmpty) 'There are ${elsewhere.join(' and ')}.',
    ].join(' ');
  }

  void _set(int at, int many, {ProductModel? product}) => setState(() {
    _touched = true;
    _problem = null;
    final lines = [..._lines];
    if (at == lines.length) {
      lines.add(
        TransferOrderLine(
          productId: product!.id,
          productName: product.name,
          unit: product.baseUnit,
          quantity: many,
        ),
      );
    } else if (many <= 0) {
      lines.removeAt(at);
    } else {
      lines[at] = lines[at].copyWith(quantity: many);
    }
    _lines = lines;
  });

  /// Found by typing. On a computer the cursor then stands in how many.
  void _pick(ProductModel product) {
    if (!_put(product)) return;
    _cursor.toMany(product.id);
  }

  Future<void> _browse() async {
    final from = _way(context, listen: false).from;
    final products = context.read<ProductProvider>().analyticsProducts;
    final picked = await showSearchablePicker(
      context: context,
      title: 'In $from',
      searchHint: 'Search in $from',
      items: [
        for (final p in products)
          if (p.availableAtLocation(from) > 0)
            PickerItem(
              value: p.id,
              label: p.name,
              subtitle: packedWords(_newLine(p, from), p, from).$1,
            ),
      ],
    );
    if (picked == null || !mounted) return;
    final product = context.read<ProductProvider>().productById(picked);
    if (product != null) _put(product);
  }

  /// Whether goods can be on their way in this shop. Where the list of parcels is
  /// not part of the plan, or switched off, nobody could open one. Then goods only
  /// change their place at once, as they always could.
  bool _hasParcels = true;
  bool get _there => _saidThere || !_hasParcels;

  static bool get _hasCamera =>
      !kIsWeb &&
      const {
        TargetPlatform.android,
        TargetPlatform.iOS,
      }.contains(defaultTargetPlatform);

  Future<void> _scan() => showPosPanel<void>(
    context,
    builder: (_) => PosCameraScan(
      summary: () => howMany(_lines.length, 'thing'),
      onCode: (code) async {
        final found = productsWithBarcode(
          context.read<ProductProvider>().analyticsProducts,
          code,
        );
        if (found.isEmpty) {
          return const PosScanReply(
            'Nobody knows this code yet.',
            added: false,
          );
        }
        final product = found.first;
        return _put(product)
            ? PosScanReply('${product.name} is in.', added: true)
            : PosScanReply(_problem ?? 'It cannot go.', added: false);
      },
    ),
  );

  Future<void> _pickDay() async {
    final today = DateUtils.dateOnly(DateTime.now());
    final picked = await pickOrderDay(
      context,
      at: _due ?? today,
      first: today,
      last: DateTime(today.year + 2),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _touched = true;
      _due = picked;
    });
  }

  // --- Off it goes ----------------------------------------------------------

  /// What is still missing, before anything is tried.
  String? _missing(({String from, String to}) way) {
    if (way.from.isEmpty) return 'Choose where it leaves.';
    if (way.to.isEmpty) return 'Choose where it goes.';
    if (way.from == way.to) return 'Choose two different places.';
    if (_lines.every((line) => line.quantity <= 0)) {
      return 'Put something in the parcel first.';
    }
    return null;
  }

  Future<void> _save({bool pack = false}) async {
    final way = _way(context, listen: false);
    final parcels = context.read<TransferOrderProvider>();
    final user = context.read<AuthProvider>().currentUser;
    final problem =
        _missing(way) ??
        (pack && !parcels.isOnline
            ? 'There is no internet now. Nothing is lost. Press it again when '
                  'it is back.'
            : null);
    if (problem != null || user == null) {
      setState(() => _problem = problem ?? 'Sign in again.');
      return;
    }
    if (parcels.isBusy) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final now = DateTime.now();
    final there = _there && !pack;
    final parcel = TransferOrderModel(
      id: _id ??= parcels.newId(),
      referenceNumber: _number.text.trim(),
      fromLocation: way.from,
      toLocation: way.to,
      lines: [
        for (final line in _lines)
          if (line.quantity > 0) line,
      ],
      notes: _note.text.trim(),
      // Nobody takes what was only carried next door.
      carrier: there ? '' : _with.text.trim(),
      trackingReference: there ? '' : _vehicle.text.trim(),
      direct: there,
      expectedAt: there ? null : _due,
      createdAt: widget.parcel?.createdAt ?? now,
      updatedAt: now,
    );
    final products = context.read<ProductProvider>();
    final result = pack
        ? await parcels.pack(parcel, userId: user.uid, userName: user.name)
        : await parcels.send(
            parcel,
            userId: user.uid,
            userName: user.name,
            stockNow: (id) => products.productById(id)?.locationQuantities,
          );
    if (!mounted) return;
    if (result == null) {
      setState(() => _problem = parcels.errorMessage ?? 'It did not go.');
      return;
    }
    showStockOf(result, products);
    HapticFeedback.mediumImpact();
    if (pack) {
      setState(() => _touched = false);
      showSuccessSnackBar(context, 'Packed. It waits in ${way.from}.');
      Navigator.of(context).pop();
      return;
    }
    if (widget.parcel == null && _hasParcels) parcels.rememberThere(there);
    setState(() {
      _touched = false;
      _problem = null;
      _sent = result.parcel;
    });
  }

  void _another() => setState(() {
    final sent = _sent!;
    // The next one goes the same way.
    _chosen = (from: sent.fromLocation, to: sent.toLocation);
    _sent = null;
    _id = null;
    _lines = [];
    _due = null;
    _note.clear();
    _number.clear();
    _touched = false;
  });

  // --- The page -------------------------------------------------------------

  @override
  Widget build(BuildContext context) => AnyPermissionGate(
    permissions: const [
      AppPermissions.transfer,
      AppPermissions.createTransferOrders,
    ],
    featureName: 'Send to another place',
    child: Builder(builder: _buildPage),
  );

  Widget _buildPage(BuildContext context) {
    const icon = Icons.outbox_rounded;
    if (_sent case final sent?) {
      return AppScreenScaffold(
        icon: icon,
        title: 'Send to another place',
        maxWidth: 640,
        body: ParcelSent(parcel: sent, onAnother: _another),
      );
    }
    final settings = context.watch<SettingsProvider>();
    if (settings.locations.length < 2 && widget.parcel == null) {
      return AppScreenScaffold(
        icon: icon,
        title: 'Send to another place',
        body: EmptyStateWidget(
          icon: Icons.add_location_alt_rounded,
          title: 'Your shop has one place',
          subtitle:
              'Do you keep goods in a godown, at home or in a second shop? Add '
              'that place, and send goods there and back.',
          buttonText: 'Add a place',
          onButtonPressed: () => showAddNameDialog(
            context,
            title: 'Add a place',
            labelText: 'Name of the place',
            hint: 'Godown, second shop',
            validator: validateLocationName,
            onAdd: settings.addLocation,
          ),
        ),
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

  Widget _buildForm(BuildContext context) {
    final way = _way(context);
    final user = context.watch<AuthProvider>().currentUser;
    final busy = context.watch<TransferOrderProvider>().isBusy;
    final wide = FormSides.fitsIn(context);
    final side = Responsive.horizontalPadding(context);
    final products = context.watch<ProductProvider>();
    final maySend = user?.maySendParcels ?? false;
    _hasParcels = FeatureVisibility.watch(context).allowsId('transferOrders');

    final road = ClipRRect(
      borderRadius: BorderRadius.circular(AppTheme.radiusLG),
      child: ParcelRoad(
        from: way.from,
        to: way.to,
        at: _there ? 1 : 0,
        height: wide ? 118 : 128,
        goods: toysIn([
          for (final line in _lines)
            (
              line.quantity,
              line.productName,
              products.productById(line.productId),
            ),
        ]),
        onFrom: () => _choosePlace(from: true),
        onTo: () => _choosePlace(from: false),
        onTurn: way.from.isEmpty || way.to.isEmpty
            ? null
            : () => _go(from: way.to, to: way.from),
      ),
    );
    final goods = OrderPanel(
      title: 'In the parcel',
      children: wide
          ? [_buildTable(way.from, products.analyticsProducts), ..._likely(way)]
          : [
              ..._buildLines(way.from, products.analyticsProducts),
              ..._likely(way),
            ],
    );
    final how = maySend && _hasParcels
        ? HowItGoes(
            there: _there,
            to: way.to,
            onChanged: (there) => setState(() {
              _touched = true;
              _saidThere = there;
            }),
          )
        : null;
    final button = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_problem case final problem?) ...[
          PosNotice(problem, tone: PosTone.warning),
          const SizedBox(height: 10),
        ],
        ShimmerButton(
          key: const Key('send-parcel'),
          icon: !maySend
              ? Icons.inventory_2_rounded
              : _there
              ? Icons.done_all_rounded
              : Icons.local_shipping_rounded,
          label: busy
              ? 'One moment…'
              : !maySend
              ? 'Pack it'
              : [
                  _there ? 'Put it' : 'Send it',
                  if (way.to.isNotEmpty)
                    _there ? 'in ${way.to}' : 'to ${way.to}',
                ].join(' '),
          onPressed: busy ? null : () => _save(pack: !maySend),
        ),
        if (maySend && !_there && (user?.mayPackParcels ?? false))
          TextButton(
            onPressed: busy ? null : () => _save(pack: true),
            child: const Text('Only pack it, send it later'),
          ),
      ],
    );

    return AppScreenScaffold(
      icon: Icons.outbox_rounded,
      title: widget.parcel == null
          ? 'Send to another place'
          : widget.parcel!.title,
      maxWidth: FormSides.widest,
      bottomNavigationBar: wide
          ? null
          : BottomActionBar(
              maxWidth: Responsive.formMaxWidth(context),
              minimum: EdgeInsets.fromLTRB(side, 8, side, 10),
              child: button,
            ),
      body: FormSides(
        sideWidth: orderSideWidth(context),
        padding: EdgeInsets.fromLTRB(side, 8, side, 28),
        main: orderApart([road, goods]),
        side: orderApart([
          ?how,
          if (!_there) OrderPanel(children: _whoAndWhen(context)),
          button,
          if (_there) OrderPanel(children: [_noteField()]),
        ]),
        narrow: orderApart([
          road,
          goods,
          ?how,
          if (!_there) OrderPanel(children: _whoAndWhen(context)),
          if (_there) OrderPanel(children: [_noteField()]),
        ]),
      ),
    );
  }

  /// On a phone: a line for each with its stepper, then the search.
  List<Widget> _buildLines(String from, List<ProductModel> products) => [
    for (final (i, line) in _lines.indexed)
      if (_product(line) case final product)
        if (packedWords(line, product, from) case (final words, final tooMany))
          GuideMark(
            key: ValueKey(line.productId),
            part: GuidePart.packed,
            // The one that was put in last.
            when: i == _lines.length - 1,
            child: PackedLine(
              line: line,
              product: product,
              free: product?.availableAtLocation(from) ?? 0,
              words: words,
              tooMany: tooMany,
              onChanged: (many) => _set(i, many),
            ),
          ),
    GoodsSearch(
      products: products,
      showPrice: false,
      staysAfterScan: true,
      hint: _lines.isEmpty ? 'What goes? Type its name' : 'Add another thing',
      onScan: _hasCamera ? _scan : null,
      onPicked: _put,
    ),
    if (from.isNotEmpty && _lines.isEmpty)
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: _browse,
          icon: const Icon(Icons.list_rounded, size: 20),
          label: Text('Show all in $from'),
        ),
      ),
  ];

  /// On a computer: a name or a code, how many, Enter, and the next one.
  Widget _buildTable(String from, List<ProductModel> products) {
    final packed = _lines.any((l) => _product(l)?.hasPackUnit ?? false);
    return OrderTable(
      columns: [
        const OrderColumn.name(),
        OrderCountFields.column(packed: packed),
      ],
      count: _lines.length,
      empty: 'Nothing in it yet. Type a name below.',
      keyOf: (i) => ValueKey(_lines[i].productId),
      onRemove: (i) => _set(i, 0),
      cells: (context, i) {
        final line = _lines[i];
        final product = _product(line);
        final (words, tooMany) = packedWords(line, product, from);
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
            // While it is typed the field is empty for a moment. The line stays.
            onChanged: (many) => setState(() {
              _touched = true;
              _lines = [..._lines]..[i] = line.copyWith(quantity: many);
            }),
            onDone: _cursor.toGoods,
          ),
        ];
      },
      foot: GoodsSearch(
        focusNode: _cursor.goods,
        products: products,
        showPrice: false,
        autofocus: widget.product == null && widget.parcel == null,
        hint: 'What goes? Type its name, or scan it',
        onPicked: _pick,
      ),
    );
  }

  List<Widget> _likely(({String from, String to}) way) {
    final bring = _lines.isNotEmpty
        ? null
        : shopBringLists(
            context,
            place: way.to,
          ).where((list) => list.from == way.from).firstOrNull;
    final likely = likelyGoods(
      context.watch<ProductProvider>().analyticsProducts,
      from: way.from,
      to: way.to,
      past: context.watch<TransferOrderProvider>().orders,
      history: context.watch<StockProvider>().allTransactions,
      packed: {for (final line in _lines) line.productId},
      most: FormSides.fitsIn(context) ? 10 : 4,
    );
    return [
      if (bring != null)
        BringCard(
          key: const Key('put-in-bring'),
          list: bring,
          button: bring.lines.length == 1 ? 'Put it in' : 'Put them in',
          onTap: () => setState(() {
            _touched = true;
            _problem = null;
            _lines = asPacked(bring.goods, bring.from);
          }),
        ),
      if (likely.runOut.isNotEmpty || likely.often.isNotEmpty)
        LikelyGoods(
          runOut: likely.runOut,
          often: likely.often,
          to: way.to,
          onTap: _put,
        ),
    ];
  }

  Widget _noteField() => TextField(
    controller: _note,
    textCapitalization: TextCapitalization.sentences,
    decoration: const InputDecoration(labelText: 'Note, if you like'),
  );

  List<Widget> _whoAndWhen(BuildContext context) {
    final names = usualCarriers(context.watch<TransferOrderProvider>().orders);
    final typed = _with.text.trim().toLowerCase();
    return [
      TextField(
        controller: _with,
        textCapitalization: TextCapitalization.words,
        onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(
          labelText: 'Who takes it?',
          hintText: 'Raju, own tempo, Porter',
        ),
      ),
      if (names.isNotEmpty)
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final name in names)
              PosChoice(
                label: name,
                selected: typed == name.toLowerCase(),
                onTap: () => setState(
                  () => _with.text = typed == name.toLowerCase() ? '' : name,
                ),
              ),
          ],
        ),
      if (_more) ...[
        OrderDateField(
          label: _due == null ? 'When should it be there?' : 'There on',
          date: _due,
          onTap: _pickDay,
          onClear: () => setState(() => _due = null),
        ),
        TextField(
          controller: _vehicle,
          decoration: const InputDecoration(labelText: 'Number of the vehicle'),
        ),
        TextField(
          controller: _number,
          decoration: const InputDecoration(
            labelText: 'Your own number for it',
          ),
        ),
        _noteField(),
      ] else
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => setState(() => _more = true),
            icon: const Icon(Icons.expand_more_rounded, size: 20),
            label: const Text('Add a day, a vehicle or a note'),
          ),
        ),
    ];
  }
}
