import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/feature_map.dart';
import '../../config/feature_visibility.dart';
import '../../config/motion.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/customer_model.dart';
import '../../models/invoice_model.dart';
import '../../models/khata_model.dart' show MoneyWay;
import '../../models/name_slip.dart';
import '../../models/pos_cart.dart';
import '../../models/pos_slip.dart';
import '../../models/product_model.dart';
import '../../models/stock_hold_model.dart';
import '../../models/user_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/billing_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/customer_provider.dart';
import '../../providers/favorites_provider.dart';
import '../../providers/khata_provider.dart';
import '../../providers/pos_sync_provider.dart';
import '../../providers/price_list_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/register_session_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/slip_provider.dart';
import '../../providers/stock_provider.dart';
import '../../services/billing_pdf_service.dart';
import '../../services/counter_sale_service.dart';
import '../../services/credit_control_service.dart';
import '../../services/customer_sales.dart';
import '../../services/khata_service.dart';
import '../../services/pos_draft_store.dart';
import '../../services/slip_service.dart' show SlipGoods, TieStart;
import '../../services/thermal_receipt_pdf.dart';
import '../../utils/category_tree.dart';
import '../../utils/desk.dart';
import '../../utils/currency.dart';
import '../../utils/default_location.dart';
import '../../utils/goods_count.dart';
import '../../utils/invoice_print_format.dart';
import '../../utils/linked_order_policy.dart';
import '../../utils/pos_invoice_builder.dart';
import '../../utils/product_look.dart';
import '../../utils/stock_rights.dart';
import '../../utils/slip_words.dart';
import '../../utils/whatsapp_share_ui.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_bar_title_row.dart';
import '../../widgets/brand/toy_elephant.dart';
import '../../widgets/head_actions.dart';
import '../../widgets/khata/khata_data.dart';
import '../../widgets/khata/take_money_sheet.dart';
import '../../widgets/permission_gate.dart';
import '../billing/widgets/goods_back_sheet.dart';
import '../day/cash_out_sheet.dart';
import '../stock/widgets/slips_here.dart'
    show slipOfCode, slipWaits, slipsLike, slipsOf;
import '../stock/widgets/slip_rest.dart';
import 'pos_catalog.dart';
import 'pos_controller.dart';
import 'pos_sounds.dart';
import 'widgets/bill_panel.dart';
import 'widgets/bill_sheets.dart';
import 'widgets/camera_scan_sheet.dart';
import 'widgets/customer_sheet.dart';
import 'widgets/kept_for_sheet.dart';
import 'widgets/line_editor.dart';
import 'widgets/payment_sheet.dart';
import 'widgets/pos_help.dart';
import 'widgets/pos_ui.dart';
import 'widgets/product_panel.dart';
import 'widgets/recent_bills_sheet.dart';
import 'widgets/sale_done_view.dart';
import 'widgets/shift_sheet.dart';
import 'widgets/toy_flight.dart';

/// The counter: ring items up, take the money, start the next customer.
class FastPosScreen extends StatelessWidget {
  const FastPosScreen({super.key});

  @override
  Widget build(BuildContext context) => const PermissionGate(
    permission: AppPermissions.useFastPos,
    featureName: 'Fast POS',
    child: PermissionGate(
      permission: AppPermissions.createInvoices,
      featureName: 'Fast POS',
      child: _Counter(),
    ),
  );
}

class _Counter extends StatefulWidget {
  const _Counter();

  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  static const _store = PosDraftStore();

  /// Any of these lets the database rules accept the stock side of a sale.
  static const _stockRights = [
    AppPermissions.stockOut,
    AppPermissions.stockIn,
    AppPermissions.damage,
    AppPermissions.transfer,
    AppPermissions.adjustStock,
    AppPermissions.bulkStockIn,
    AppPermissions.holdStock,
    AppPermissions.releaseStock,
    AppPermissions.confirmSalesOrders,
    AppPermissions.dispatchSalesOrders,
    AppPermissions.cancelSalesOrders,
  ];

  late final PosController _pos;
  late final PriceListProvider _prices;
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  final _sounds = PosSounds();

  /// The elephant's crate, where a tapped toy lands, and how many are on their
  /// way there.
  final _crate = GlobalKey();
  int _flying = 0;

  /// Messages while the bill is open as a sheet, which covers the usual ones.
  final _sheetMessages = GlobalKey<ScaffoldMessengerState>();

  /// The bill, while it is open as a sheet.
  BuildContext? _billSheet;

  PosCatalog _catalog = PosCatalog(products: const []);
  Object? _catalogOf;
  Map<String, int> _billsPerProduct = const {};

  String? _section;
  String _selected = '';
  bool _autoPrint = false;
  InvoicePrintFormat _printFormat = InvoicePrintFormat.thermal80;

  Timer? _typing;
  DateTime _typedSince = DateTime.now();
  bool _replaceOnType = false;
  Timer? _refresh;
  bool _caughtUp = false;

  UserModel get _user => context.read<AuthProvider>().currentUser!;
  String get _symbol => Money.symbolOf(context, listen: false);
  bool get _compact => MediaQuery.sizeOf(context).width < PosLayout.twoPane;

  /// Key names are only worth showing to someone who has the keys.
  bool get _hasKeyboard =>
      !_compact &&
      // The browser on a tablet reports the tablet's system here.
      const {
        TargetPlatform.macOS,
        TargetPlatform.windows,
        TargetPlatform.linux,
      }.contains(defaultTargetPlatform);

  bool get _hasCamera =>
      !kIsWeb &&
      const {
        TargetPlatform.android,
        TargetPlatform.iOS,
      }.contains(defaultTargetPlatform);

  @override
  void initState() {
    super.initState();
    final user = context.read<AuthProvider>().currentUser!;
    final companyId = context.read<SettingsProvider>().companyId;
    final settings = context.read<BillingSettingsProvider>();
    final workspace = context.read<SettingsProvider>();
    final prices = _prices = context.read<PriceListProvider>();
    _pos = PosController(
      companyId: companyId,
      userId: user.uid,
      isAdmin: user.isAdmin,
      askOwner: () => context.read<AuthProvider>().askOwner,
      newId: () => CounterSaleService(companyId: companyId).newId(),
      settings: () => settings.settings,
      productById: (id) => _catalog.byId(id),
      priceFor: (product, customerId, quantity) => prices
          .priceFor(
            product: product,
            customerId: customerId,
            quantity: quantity,
          )
          .unitPrice,
      locations: () => workspace.locations,
      mainPlace: () => mainStockLocation(workspace),
      startPlace: () => defaultStockLocation(workspace),
    );
    unawaited(_pos.restore());
    prices.addListener(_pos.pricesChanged);
    HardwareKeyboard.instance.addHandler(_onKey);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final products = context.read<ProductProvider>();
      unawaited(products.loadAnalytics());
      // Other counters sell too. The save checks real stock, so this only
      // keeps the figures on the tiles from drifting too far.
      _refresh = Timer.periodic(
        const Duration(minutes: 5),
        (_) => products.loadAnalytics(),
      );
      if (companyId.isNotEmpty) {
        context.read<RegisterSessionProvider>().initialize(
          companyId: companyId,
        );
      }
      if (_hasKeyboard) _searchFocus.requestFocus();
    });
    unawaited(_loadPrintChoice());
    // Fetched now, while there is a connection, so a receipt can still be
    // printed in the browser after it drops.
    unawaited(ThermalReceiptPdf.loadFont().then((_) {}, onError: (_) {}));
  }

  Future<void> _loadPrintChoice() async {
    final auto = await _store.loadAutoPrint();
    final format = await InvoicePrintPrefs.loadFastPosFormat();
    if (!mounted) return;
    setState(() {
      _autoPrint = auto;
      _printFormat = format;
    });
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    _typing?.cancel();
    _refresh?.cancel();
    _sounds.dispose();
    _search.dispose();
    _searchFocus.dispose();
    _prices.removeListener(_pos.pricesChanged);
    _pos.dispose();
    super.dispose();
  }

  // --- Catalogue -----------------------------------------------------------

  void _updateCatalog(BuildContext context) {
    final products = context.watch<ProductProvider>().analyticsProducts;
    final favourites = context.watch<FavoritesProvider>().ids;
    final invoices = context.select<BillingProvider, List<InvoiceModel>>(
      (b) => b.invoices,
    );
    // Counted once per visit. Counting again after each sale would move the
    // tiles around under the cashier's finger.
    if (_billsPerProduct.isEmpty && invoices.isNotEmpty) {
      _billsPerProduct = PosCatalog.billsPerProduct(
        invoices,
        now: DateTime.now(),
      );
    }
    final key = (
      products,
      _billsPerProduct,
      favourites.join('|'),
      CategoryTree.now,
    );
    if (key == _catalogOf) return;
    _catalogOf = key;
    _catalog = PosCatalog(
      products: products,
      favourites: favourites,
      billsByProduct: _billsPerProduct,
    );
    // A bill brought back from last time was priced then.
    if (!_caughtUp && products.isNotEmpty && _pos.restored) {
      _caughtUp = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final notes = _pos.catchUp();
        if (notes.isNotEmpty) _say(notes.take(3).join('\n'));
      });
    }
  }

  // --- Messages ------------------------------------------------------------

  void _say(String message, {String? action, VoidCallback? onAction}) {
    final messenger =
        (_billSheet == null ? null : _sheetMessages.currentState) ??
        ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    final wide = !_compact;
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        duration: Duration(milliseconds: action == null ? 2600 : 5000),
        width: wide ? 420 : null,
        // Clear of the bill bar, which is the next thing to be tapped.
        margin: wide ? null : const EdgeInsets.fromLTRB(12, 0, 12, 84),
        action: action == null
            ? null
            : SnackBarAction(label: action, onPressed: onAction!),
      ),
    );
  }

  void _offerUndo(String what) =>
      _say(what, action: 'Undo', onAction: _pos.undo);

  // --- Ringing up ----------------------------------------------------------

  Future<PosScanReply> _add(
    ProductModel product, {
    int quantity = 1,
    String? from,
    bool quiet = false,
  }) async {
    final result = _pos.add(product, quantity: quantity, from: from);
    switch (result) {
      case PosNotAdded(:final reason):
        _sounds.rejected();
        if (!quiet) _say(reason);
        return PosScanReply(reason, added: false);
      case PosNeedsLocation(:final options):
        final place = await showPosPanel<String>(
          context,
          builder: (_) => PosPlaceSheet(
            title: 'Take ${product.name} from',
            places: options,
            describe: (place) => describePlace(_pos, product, place),
          ),
        );
        if (!mounted || place == null) {
          return const PosScanReply('Not added.', added: false);
        }
        return _add(product, quantity: quantity, from: place, quiet: quiet);
      case PosKept(:final reason, quantity: final wanted):
        return _askAboutKept(
          product,
          reason,
          quantity: wanted,
          from: from,
          quiet: quiet,
        );
      case PosAdded(:final line, :final notice):
        _sounds.scanned();
        _selected = '';
        if (notice.isNotEmpty && !quiet) _say(notice);
        if (line.unitPrice <= 0 && !quiet) {
          _say('${product.name} has no price yet. Enter one.');
          unawaited(_editLine(line));
        }
        return PosScanReply(
          notice.isEmpty ? '${product.name}, ${line.quantityLabel}' : notice,
          added: true,
        );
    }
  }

  // --- Goods that are kept for somebody --------------------------------------

  /// Somebody wants [product], and what is there has a name on it: whose, and what
  /// happens now.
  Future<PosScanReply> _askAboutKept(
    ProductModel product,
    String reason, {
    required int quantity,
    String? from,
    bool quiet = false,
  }) async {
    _sounds.rejected();
    final user = _user;
    final own = _pos.cart.slip?.id;
    final slips = [
      if (user.mayKnowForWhom)
        for (final slip in slipsOf(context, listen: false))
          if (slip.id != own && slip.productIds.contains(product.id)) slip,
    ];
    if (slips.isEmpty) {
      if (!quiet) _say(reason);
      return PosScanReply(reason, added: false);
    }
    final answer = await showPosPanel<KeptAnswer>(
      context,
      maxWidth: 460,
      builder: (context) => PosKeptSheet(
        product: product,
        slips: slips,
        productById: _catalog.byId,
        symbol: _symbol,
        maySell: user.hasPermission(AppPermissions.releaseStock),
        askOwner: context.read<AuthProvider>().askOwner,
        mayBeMore: _pos.settings().allowSaleBeyondStock,
      ),
    );
    const no = PosScanReply('Not added.', added: false);
    if (!mounted || answer == null) return no;
    switch (answer) {
      case (KeptChoice.bill, final slip?):
        return _takeSlip(slip, product: product, asked: quantity);
      case (KeptChoice.ask, final slip?):
        await shareSlipOnWhatsApp(context, slip, wanted: true);
        return no;
      case (KeptChoice.sellAnyway, final slip?):
        return _lend(slip, product, quantity, quiet: quiet);
      case (KeptChoice.oneMore, _):
        final added = _pos.add(
          product,
          quantity: quantity,
          from: from,
          moreThere: true,
        );
        if (added is! PosAdded) return no;
        _sounds.scanned();
        return PosScanReply(
          '${product.name}, ${added.line.quantityLabel}',
          added: true,
        );
      default:
        return no;
    }
  }

  /// [quantity] pieces that are kept on [slip] go to the person of this bill. It is
  /// written down when the bill is saved, and not before.
  Future<PosScanReply> _lend(
    NameSlip slip,
    ProductModel product,
    int quantity, {
    bool quiet = false,
  }) async {
    var open = quantity;
    String? from;
    for (final line in slip.lines) {
      if (line.productId != product.id || open <= 0) continue;
      final many = open < line.remainingQuantity
          ? open
          : line.remainingQuantity;
      open -= many;
      if (line.hasLocation) from ??= line.location;
      _pos.lend(
        PosLent(
          lineId: line.id,
          name: slip.name,
          productId: product.id,
          place: line.location,
          many: many,
        ),
      );
    }
    final reply = await _add(
      product,
      quantity: quantity,
      from: from ?? _pos.location,
      quiet: quiet,
    );
    if (reply.added && !quiet && mounted) {
      _say(
        '${slip.name} gets one less. It is written down when the bill is saved.',
      );
    }
    return reply;
  }

  /// The person of [slip] stands here. Their goods and their name go on the open
  /// bill, or on a new one when that is somebody else's.
  Future<PosScanReply> _takeSlip(
    NameSlip slip, {
    ProductModel? product,
    int asked = 0,
  }) async {
    final slips = context.read<SlipProvider>();
    var live = slip;
    if (!slip.isSlip) {
      final id = await slips.asSlip(
        slip,
        isOnline: context.read<PosSyncProvider>().isOnline,
      );
      if (!mounted) return const PosScanReply('Not added.', added: false);
      if (id == null) {
        final why = slips.errorMessage ?? 'It did not work.';
        _say(why);
        return PosScanReply(why, added: false);
      }
      live = slip.named(id);
    }
    final cart = _pos.cart;
    final others =
        cart.isNotEmpty &&
        (cart.slip != null && cart.slip!.id != live.id ||
            product == null &&
                cart.customerName.isNotEmpty &&
                cart.customerId != live.customerId);
    final before = PosHeldBillsSheet.nameOr(cart);
    if (others) _pos.hold();
    final problem = _pos.takeSlip(
      live,
      customer: context.read<CustomerProvider>().getCustomerById(
        live.customerId,
      ),
      product: product,
      asked: asked,
    );
    if (problem != null) {
      _say(problem);
      return PosScanReply(problem, added: false);
    }
    _sounds.scanned();
    _say(
      others
          ? 'The bill of $before waits under "Bills to finish".'
          : 'The goods of ${live.name} are on the bill.',
    );
    return PosScanReply('Tied up for ${live.name}', added: true);
  }

  /// The tag of a bundle was scanned, or its number typed. Null when [code] is
  /// neither, or belongs to a product.
  Future<PosScanReply>? _slipCode(String code) {
    final slip = slipOfCode(context, code);
    if (slipIdIn(code) == null &&
        (slip == null || _catalog.withCode(code.trim()).isNotEmpty)) {
      return null;
    }
    if (slip != null) return _takeSlip(slip);
    const gone =
        'Nothing is tied up on this slip any more. It was handed out, or put '
        'back on the shelf.';
    _sounds.rejected();
    _say(gone);
    return Future.value(const PosScanReply(gone, added: false));
  }

  /// A bundle that lies here for the customer on the bill, and is not on it.
  NameSlip? get _theirSlip {
    final cart = _pos.cart;
    if (cart.slip != null || !cart.hasCustomer || !_user.mayKnowForWhom) {
      return null;
    }
    return slipsOf(
      context,
      listen: false,
    ).where((s) => !s.isOrder && s.customerId == cart.customerId).firstOrNull;
  }

  void _leaveSlip() {
    final name = _pos.cart.slip?.name;
    if (name == null) return;
    _pos.leaveSlip();
    _offerUndo('The goods of $name stay tied up');
  }

  /// The goods lie on the counter already, and the customer comes for them another
  /// day: they are tied up under a name, and this bill is not needed any more.
  Future<void> _keepAside() async {
    final cart = _pos.cart;
    final loose = [
      for (final line in cart.lines)
        if (!line.fromSlip && !line.isCustom) line,
    ];
    if (loose.isEmpty) {
      _say(
        cart.slip == null
            ? 'Only things from your products can be kept.'
            : 'They are tied up already.',
      );
      return;
    }
    final all = cart.lines.fold(0.0, (sum, line) => sum + line.net);
    final off = 1 - cart.discount.percentOf(all) / 100;
    await Navigator.pushNamed(
      context,
      AppRoutes.stockHold,
      arguments: TieStart(
        customerId: cart.customerId,
        name: cart.customerName,
        phone: cart.customerPhone,
        goods: [
          for (final line in loose)
            SlipGoods(
              productId: line.productId,
              name: line.name,
              quantity: line.quantity,
              unit: line.baseUnit,
              price: roundMoney(line.net * off / line.quantity),
            ),
        ],
        onTied: () => _pos.tiedUp([for (final line in loose) line.id]),
      ),
    );
    if (!mounted) return;
    if (_pos.cart.isEmpty) _closeBill();
    unawaited(context.read<ProductProvider>().loadAnalytics(force: true));
  }

  /// Tapped on the shelf: once it is on the bill, its toy goes over to it.
  Future<void> _tapped(ProductModel product, Rect? from) async {
    final reply = await _add(product);
    if (reply.added && from != null && mounted) _fly(product, from);
  }

  void _fly(ProductModel product, Rect from) {
    final crate = _crate.currentContext?.findRenderObject();
    // A fast cashier gets three in the air, not thirty.
    if (crate is! RenderBox || _flying >= 3 || reduceMotion(context)) return;
    final corner = crate.localToGlobal(Offset.zero);
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => Positioned.fill(
        child: ToyFlight(
          toy: ProductLook.of(product).toy ?? 'box',
          from: from,
          // The crate stands on its back, a quarter of the way in.
          to: corner + Offset(crate.size.width * .26, crate.size.height * .22),
          onDone: () {
            entry.remove();
            entry.dispose();
            _flying--;
          },
        ),
      ),
    );
    _flying++;
    Overlay.of(context).insert(entry);
  }

  /// Enter in the search box, or the end of a scan.
  Future<void> _submit(String raw) async {
    _typing?.cancel();
    if (_slipCode(raw) case final slip?) {
      _search.clear();
      await slip;
      return;
    }
    final query = PosQuery.parse(raw);
    if (query.text.isEmpty) return;
    if (_catalog.products.isEmpty) {
      _say('Products are still loading. Try again in a moment.');
      return;
    }
    final coded = _catalog.withCode(query.text);
    if (coded.length > 1) {
      _sounds.rejected();
      _say('${coded.length} products share this code. Tap the right one.');
      _expectNext();
      return;
    }
    final product =
        coded.firstOrNull ??
        (query.looksLikeCode ? null : _catalog.search(query.text).firstOrNull);
    if (product == null) {
      if (slipsLike(context, query.text) case [final slip]) {
        _search.clear();
        await _takeSlip(slip);
        return;
      }
      _sounds.rejected();
      _expectNext();
      return;
    }
    _search.clear();
    if (_hasKeyboard) _searchFocus.requestFocus();
    await _add(product, quantity: query.quantity);
  }

  /// Leaves the text up to be read, and lets the next scan replace it.
  void _expectNext() {
    _replaceOnType = true;
    _search.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _search.text.length,
    );
  }

  Future<PosScanReply> _scanned(String code) async {
    if (_slipCode(code) case final slip?) return slip;
    final matches = _catalog.withCode(code);
    if (matches.isEmpty) {
      _sounds.rejected();
      return PosScanReply('No product has the code $code.', added: false);
    }
    if (matches.length > 1) {
      _sounds.rejected();
      return PosScanReply(
        '${matches.length} products share the code $code. Add it from the '
        'list.',
        added: false,
      );
    }
    return _add(matches.single, quiet: true);
  }

  // --- Keyboard and scanner ------------------------------------------------

  bool get _typingInField =>
      FocusManager.instance.primaryFocus?.context?.widget is EditableText;

  /// In a field that is not on this page: Nova stands beside it on a computer, and
  /// a minus in a question to her took one off the bill.
  bool get _typingElsewhere {
    final field = Desk.writingIn;
    return field != null &&
        !identical(ModalRoute.of(field), ModalRoute.of(context));
  }

  /// Works on key events, not focus, because a scanner types wherever it
  /// likes: over a tile, over the bill, with nothing focused at all.
  bool _onKey(KeyEvent event) {
    if (!mounted || event is KeyUpEvent) return false;
    if (!(ModalRoute.of(context)?.isCurrent ?? false)) return false;
    if (_typingElsewhere) return false;
    final key = event.logicalKey;
    final board = HardwareKeyboard.instance;
    if (event is KeyDownEvent) {
      if (key == LogicalKeyboardKey.f2) {
        _searchFocus.requestFocus();
        return true;
      }
      if (key == LogicalKeyboardKey.f4) {
        unawaited(_chooseCustomer());
        return true;
      }
      if (key == LogicalKeyboardKey.f8) {
        unawaited(board.isShiftPressed ? _showHeld() : _hold());
        return true;
      }
      if (key == LogicalKeyboardKey.f9 ||
          (key == LogicalKeyboardKey.enter && board.isControlPressed)) {
        unawaited(_pay());
        return true;
      }
      if (key == LogicalKeyboardKey.escape && _search.text.isNotEmpty) {
        _search.clear();
        return true;
      }
    }
    if (board.isControlPressed || board.isMetaPressed || board.isAltPressed) {
      return false;
    }

    final empty = _search.text.isEmpty;
    if (empty && _pos.cart.isNotEmpty) {
      if (key == LogicalKeyboardKey.arrowDown) return _select(1);
      if (key == LogicalKeyboardKey.arrowUp) return _select(-1);
      if (event.character == '+') return _nudge(1);
      if (event.character == '-') return _nudge(-1);
      if (key == LogicalKeyboardKey.delete && event is KeyDownEvent) {
        final line = _selectedLine;
        if (line == null) return false;
        _pos.removeLine(line.id);
        _offerUndo('${line.name} removed');
        return true;
      }
    }

    if (_typingInField) {
      // The field is taking the keys itself, selection and all.
      _replaceOnType = false;
      return false;
    }
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      if (empty) return false;
      unawaited(_submit(_search.text));
      return true;
    }
    if (key == LogicalKeyboardKey.backspace && !empty) {
      _setSearch(_search.text.substring(0, _search.text.length - 1));
      return true;
    }
    final character = event.character;
    if (character == null || !_printable.hasMatch(character)) return false;
    // Space presses a focused button until there is something to add it to.
    if (character == ' ' && empty) return false;
    _type(character);
    return true;
  }

  static final _printable = RegExp(r'^[^\x00-\x1F\x7F]$');

  void _type(String character) {
    if (_replaceOnType || _search.text.isEmpty) {
      _replaceOnType = false;
      _typedSince = DateTime.now();
      _setSearch(character);
    } else {
      _setSearch(_search.text + character);
    }
    _typing?.cancel();
    _typing = Timer(const Duration(milliseconds: 180), _typingPaused);
  }

  void _setSearch(String text) => _search.value = TextEditingValue(
    text: text,
    selection: TextSelection.collapsed(offset: text.length),
  );

  void _typingPaused() {
    if (!mounted) return;
    final text = _search.text;
    // Some scanners are set up without an Enter at the end. Nobody types a
    // whole barcode this fast, so take it as one.
    final perKey =
        DateTime.now().difference(_typedSince).inMilliseconds /
        (text.isEmpty ? 1 : text.length);
    if (PosQuery(text).looksLikeCode &&
        perKey < 60 &&
        _catalog.withCode(text).length == 1) {
      unawaited(_submit(text));
      return;
    }
    // Not on a phone, where focus would bring up the on-screen keyboard.
    if (_hasKeyboard && (ModalRoute.of(context)?.isCurrent ?? false)) {
      _searchFocus.requestFocus();
      _setSearch(text);
    }
  }

  PosLine? get _selectedLine =>
      _pos.cart.lineById(_selected) ??
      _pos.cart.lineById(_pos.lastTouched) ??
      _pos.cart.lines.lastOrNull;

  bool _select(int step) {
    final lines = _pos.cart.lines;
    final at = lines.indexWhere((l) => l.id == _selectedLine?.id);
    final next = _selected.isEmpty
        ? at
        : (at + step).clamp(0, lines.length - 1);
    setState(() => _selected = lines[next].id);
    return true;
  }

  bool _nudge(int by) {
    final line = _selectedLine;
    if (line == null) return false;
    if (line.quantity + by <= 0) {
      _pos.removeLine(line.id);
      _offerUndo('${line.name} removed');
    } else {
      _changeQuantity(line, by);
    }
    return true;
  }

  void _changeQuantity(PosLine line, int by) {
    final product = _catalog.byId(line.productId);
    // One more than is tied up for them is an ordinary one, at today's price.
    if (by > 0 &&
        product != null &&
        line.fromSlip &&
        _pos.tiedLeft(line) < by) {
      unawaited(_add(product, quantity: by));
      return;
    }
    final refused = _pos.changeQuantity(line.id, by);
    if (refused == null) return;
    if (product != null && _pos.keptForOthers(product) > 0) {
      unawaited(
        _askAboutKept(product, refused, quantity: by, from: line.location),
      );
      return;
    }
    _sounds.rejected();
    _say(refused);
  }

  // --- Panels --------------------------------------------------------------

  Future<void> _editLine(PosLine line) => showPosPanel<void>(
    context,
    builder: (_) => PosLineEditor(
      pos: _pos,
      lineId: line.id,
      symbol: _symbol,
      showCost: _user.seesCosts,
      onRemoved: _offerUndo,
    ),
  );

  Future<void> _customItem() async {
    final typed = PosQuery.parse(_search.text);
    final added = await showPosPanel<bool>(
      context,
      builder: (_) => PosOtherItemSheet(
        pos: _pos,
        symbol: _symbol,
        initialName: typed.looksLikeCode ? '' : typed.text,
      ),
    );
    if (mounted && (added ?? false)) _search.clear();
  }

  Future<void> _chooseCustomer() async {
    final customers = context.read<CustomerProvider>();
    final owes = oweBook(context, listen: false);
    final user = _user;
    final chosen = await showPosPanel<Object>(
      context,
      builder: (_) => PosCustomerSheet(
        customers: customers,
        symbol: _symbol,
        selectedId: _pos.cart.customerId,
        duesOf: owes.of,
        canAdd: user.hasPermission(AppPermissions.addCustomers),
        canEdit: user.hasPermission(AppPermissions.editCustomers),
        createdBy: user.uid,
        createdByName: user.name,
      ),
    );
    if (!mounted || chosen == null) return;
    final slip = _pos.cart.slip;
    _pos.setCustomer(chosen is CustomerModel ? chosen : null);
    if (slip != null && _pos.cart.slip == null) {
      _offerUndo('The goods of ${slip.name} stay tied up');
    }
  }

  Future<void> _chooseLocation() async {
    final places = context.read<SettingsProvider>().locations;
    final place = await showPosPanel<String>(
      context,
      builder: (_) => PosPlaceSheet(
        title: 'This counter sells from',
        places: places,
        selected: _pos.location,
      ),
    );
    if (place == null || !mounted) return;
    _pos.setLocation(place);
    // Stock In and counting on this phone start there as well.
    unawaited(context.read<SettingsProvider>().setPhonePlace(place));
  }

  Future<void> _discount() => showPosPanel<void>(
    context,
    builder: (_) => PosBillDiscountSheet(pos: _pos, symbol: _symbol),
  );

  Future<void> _note() =>
      showPosPanel<void>(context, builder: (_) => PosNoteSheet(pos: _pos));

  Future<void> _hold() async {
    if (_pos.cart.isEmpty) return;
    final answer = await showPosPanel<Object>(
      context,
      builder: (_) => PosHoldSheet(
        suggestion: PosHeldBillsSheet.nameOf(_pos.cart),
        mayKeep: _user.mayTieSlips && pageIsOpen(context, AppRoutes.stockHold),
      ),
    );
    if (!mounted || answer == null) return;
    if (answer is! String) return _keepAside();
    final name = answer.trim().isEmpty
        ? PosHeldBillsSheet.nameOf(_pos.cart)
        : answer.trim();
    _pos.hold(label: answer);
    // The next customer starts at the shelf.
    _closeBill();
    _say('$name waits under "Bills to finish"');
  }

  Future<void> _showHeld() async {
    if (_pos.held.isEmpty) return;
    final id = await showPosPanel<String>(
      context,
      builder: (_) => PosHeldBillsSheet(
        pos: _pos,
        symbol: _symbol,
        settings: context.read<BillingSettingsProvider>().settings,
      ),
    );
    if (!mounted || id == null) return;
    final notes = _pos.resume(id);
    if (notes.isNotEmpty) _say(notes.take(3).join('\n'));
  }

  Future<void> _scanWithCamera() => showPosPanel<void>(
    context,
    builder: (_) => PosCameraScan(
      onCode: _scanned,
      summary: () => piecesSaid(_pos.cart.unitCount),
    ),
  );

  Future<void> _newProduct(String typed) async {
    final code = PosQuery.parse(typed);
    await Navigator.pushNamed(
      context,
      AppRoutes.addProduct,
      arguments: code.looksLikeCode ? code.text : null,
    );
    if (!mounted) return;
    unawaited(context.read<ProductProvider>().loadAnalytics(force: true));
  }

  Future<void> _showBill() async {
    await showPosPanel<void>(
      context,
      builder: (sheetContext) {
        _billSheet = sheetContext;
        return SizedBox(
          height: MediaQuery.sizeOf(sheetContext).height * 0.92,
          child: ScaffoldMessenger(
            key: _sheetMessages,
            child: Scaffold(
              backgroundColor: Colors.transparent,
              resizeToAvoidBottomInset: false,
              body: _bill(
                inSheet: true,
                onPay: () {
                  _closeBill();
                  unawaited(_pay());
                },
              ),
            ),
          ),
        );
      },
    );
    _billSheet = null;
  }

  /// Closes the sheet with the bill, when it is open. What is said from now on is
  /// said on the page: the sheet would take it away with it.
  void _closeBill() {
    final sheet = _billSheet;
    _billSheet = null;
    if (sheet != null && sheet.mounted) Navigator.pop(sheet);
  }

  // --- Money ---------------------------------------------------------------

  CustomerModel? get _customer =>
      context.read<CustomerProvider>().getCustomerById(_pos.cart.customerId);

  CreditExposure? _creditFor(double due) {
    final customer = _customer;
    if (customer == null) return null;
    if (!KhataRights.of(context, listen: false).see) {
      return CreditControlService.unknown(customer);
    }
    final khata = khataView(context, customer.id, listen: false);
    return CreditControlService.exposureAfterSale(
      customer: customer,
      invoices: khata.bills,
      khata: khata.khata,
      symbol: _symbol,
      amount: due,
    );
  }

  /// Old debts are paid at the counter too, with or without goods.
  void _takeDues() {
    final customer = _customer;
    if (customer == null) return;
    unawaited(showTakeMoney(context, KhataParty.ofCustomer(customer)));
  }

  /// Money of theirs that lies here: what they gave for their slip, when that is on
  /// the bill, else what is meant for none.
  double _heldOf(String customerId) {
    if (customerId.isEmpty || !KhataRights.of(context, listen: false).see) {
      return 0;
    }
    final theirs = khataView(context, customerId, listen: false).khata;
    if (_pos.cart.slip case final slip?) return theirs?.keptFor[slip.id] ?? 0;
    // It needs the internet: another counter could use it at the same time. A bill
    // without a slip can wait on this device, so it goes without this money.
    return context.read<PosSyncProvider>().isOnline ? theirs?.freeKept ?? 0 : 0;
  }

  Future<PosSaleOutcome> _sell(List<PosTender> tenders, double held) async {
    final user = context.read<AuthProvider>().currentUser;
    if (user == null) {
      throw const CounterSaleException(
        'You were signed out. Sign in again to finish this sale.',
      );
    }
    final settings = context.read<BillingSettingsProvider>().settings;
    final products = context.read<ProductProvider>();
    final cart = _pos.cart;
    final invoice = buildCounterInvoice(
      cart: cart,
      settings: settings,
      now: DateTime.now(),
      userId: user.uid,
      userName: user.name,
      tenders: tenders,
      customer: _customer,
      registerSessionId:
          context
              .read<RegisterSessionProvider>()
              .openSessionForUser(user.uid)
              ?.id ??
          '',
      useKept: held,
    );
    final origin = context.read<BillingProvider>().counterOrigin(
      slipId: cart.slip?.id ?? '',
      sold: {
        for (final MapEntry(key: lent, value: many)
            in _pos.soldFromOthers.entries)
          lent.lineId: many,
      },
    );
    final PosSaleOutcome outcome;
    try {
      outcome = await context.read<PosSyncProvider>().sell(
        invoice: invoice,
        invoicePrefix: settings.invoicePrefix,
        defaultLocation: _pos.defaultLocation,
        createSalesOrder: linkedOrdersFor(user, settings).sales,
        allowShortStock: settings.allowSaleBeyondStock,
        useKept: held,
        onStock: products.applyStock,
        stockNow: {
          for (final line in cart.lines)
            if (_catalog.byId(line.productId) case final product?)
              product.id: {
                'quantity': product.quantity,
                'locationQuantities': product.locationQuantities,
                'heldLocationQuantities': product.heldLocationQuantities,
              },
        },
        origin: origin,
        keptSlipId: cart.slip?.id ?? '',
      );
      // What is still kept of them is known only when they are read again.
      if (origin != null) {
        unawaited(
          products.refreshProductsByIds({
            for (final line in cart.lines) line.productId,
          }),
        );
      }
    } on StockShortException {
      unawaited(products.loadAnalytics(force: true));
      rethrow;
    }
    if (outcome.alreadySaved &&
        (outcome.invoice.grandTotal - invoice.grandTotal).abs() > 0.01) {
      // The same open bill was finished in another window, then changed here.
      _pos.renumber();
      throw CounterSaleException(
        'This bill is already saved as ${outcome.invoice.invoiceNumber} for ${fullMoney(Money.symbolOrFallback(settings.currencySymbol), outcome.invoice.grandTotal)}. What you see now is a '
        'new bill. Check it before you finish.',
      );
    }
    return outcome;
  }

  Future<void> _pay() async {
    if (_pos.cart.isEmpty) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final settings = context.read<BillingSettingsProvider>().settings;
    final paid = await showPosPanel<PosPaid>(
      context,
      maxWidth: 520,
      builder: (sheet) => PosPaymentSheet(
        saved: sheet.watch<BillingProvider>().getInvoiceById(_pos.cart.id),
        pos: _pos,
        symbol: _symbol,
        settings: settings,
        onSell: _sell,
        onChooseCustomer: _chooseCustomer,
        creditFor: _creditFor,
        heldOf: _heldOf,
        sentBefore: (customerId) => CustomerSales.sentBefore(
          allBills(context, listen: false),
          customerId,
        ),
        autoPrint: _autoPrint,
        printFormat: _printFormat,
        keyHints: _hasKeyboard,
        onPrintChanged: (auto, format) {
          _autoPrint = auto;
          _printFormat = format;
          unawaited(_store.saveAutoPrint(auto));
          unawaited(InvoicePrintPrefs.saveFastPosFormat(format));
        },
        onSetUpUpi: _user.hasPermission(AppPermissions.manageCompanySettings)
            ? () => Navigator.pushNamed(context, AppRoutes.billingSettings)
            : null,
      ),
    );
    if (!mounted || paid == null) return;
    final took = _pos.timeOnBill;
    final left = _slipLeft(paid.outcome.invoice);
    final goods = goodsOnBill(_pos);
    // The next bill is ready before the last one's screen closes.
    _pos.startNext();
    _search.clear();
    setState(() => _selected = '');
    unawaited(HapticFeedback.mediumImpact());
    await showPosPanel<void>(
      context,
      builder: (_) => PosSaleDone(
        paid: paid,
        took: took,
        goods: goods,
        symbol: _symbol,
        settings: settings,
        printNow: _autoPrint,
        format: _printFormat,
        keyHints: _hasKeyboard,
        onKeyThrough: _type,
        rest: left == null ? null : SlipRest(left),
      ),
    );
    if (mounted && _hasKeyboard && _search.text.isEmpty) {
      _searchFocus.requestFocus();
    }
  }

  /// What stays of the slip that [bill] was made of. Null when it is done.
  SlipLeft? _slipLeft(InvoiceModel bill) {
    final cart = _pos.cart;
    final slip = cart.slip;
    if (slip == null) return null;
    final goods = slip.goods.keys.any(
      (id) => slip.keptOf(id) > cart.quantityOf(id),
    );
    final given = _heldOf(slip.customerId);
    final used = bill.payments
        .where((p) => p.method == MoneyWay.advance)
        .fold(0.0, (sum, p) => sum + p.amount);
    final left = SlipLeft(
      slipId: slip.id,
      party: KhataParty(
        id: slip.customerId,
        name: slip.name,
        phone: slip.phone,
      ),
      goods: goods,
      money: goods ? 0 : roundMoney(given - used),
    );
    return left.isNothing ? null : left;
  }

  // --- Bills already made --------------------------------------------------

  Future<void> _showRecent() => showPosPanel<void>(
    context,
    maxWidth: 560,
    builder: (sheetContext) => PosRecentBills(
      billing: context.read<BillingProvider>(),
      sync: context.read<PosSyncProvider>(),
      symbol: _symbol,
      canRefund:
          mayTakeBack(_user) &&
          pageIsOpen(context, AppRoutes.returns, listen: false),
      onAction: (action, invoice) {
        final settings = context.read<BillingSettingsProvider>().settings;
        switch (action) {
          case PosBillAction.open:
            Navigator.pushNamed(
              context,
              AppRoutes.invoiceDetail,
              arguments: invoice.id,
            );
          case PosBillAction.print:
            unawaited(
              BillingPdfService()
                  .printByFormat(
                    withOldDues(context, invoice),
                    settings,
                    _printFormat,
                  )
                  .catchError((_) => _say('The receipt did not print.')),
            );
          case PosBillAction.whatsApp:
            unawaited(
              shareInvoiceOnWhatsApp(sheetContext, invoice, settings: settings),
            );
          case PosBillAction.refund:
            Navigator.pop(sheetContext);
            unawaited(showGoodsBack(context, invoice));
        }
      },
    ),
  );

  Future<void> _shift() => showPosPanel<void>(
    context,
    builder: (_) => PosShiftSheet(symbol: _symbol),
  );

  // --- Drawing -------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    _updateCatalog(context);
    // Watched here, once: the parts below are built inside layout callbacks,
    // where a provider can be read but not listened to.
    context.watch<PriceListProvider>();
    context.watch<BillingSettingsProvider>();
    context.watch<SettingsProvider>();
    final user = context.watch<AuthProvider>().currentUser;
    if (user == null) return const Scaffold();
    // What is tied up may change on another phone while it is on this bill.
    final holds = context.select<StockProvider, List<StockHoldModel>>(
      (s) => s.stockHolds,
    );
    if (_pos.cart.slip?.id case final id?) {
      final now = NameSlip.of(
        holds.where((line) => line.sourceId == id),
      ).firstOrNull;
      if (now != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _pos.slipIs(now);
        });
      }
    }
    return PosCalmHints(
      child: Scaffold(
        backgroundColor: AppTheme.bg(context),
        appBar: _appBar(context, user),
        body: SafeArea(
          top: false,
          child: Column(
            children: [
              if (!user.hasAnyPermission(_stockRights))
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                  child: PosNotice(
                    'You may not take goods out of stock, so you cannot save a '
                    'sale. ${context.read<AuthProvider>().askOwner} to allow '
                    '"Goods went out" for you.',
                    tone: PosTone.danger,
                  ),
                ),
              // Without them every price is the usual one, also for somebody
              // who was promised less.
              if (_prices.loadFailed)
                ListenableBuilder(
                  listenable: _pos,
                  builder: (context, _) => _pos.cart.customerId.isEmpty
                      ? const SizedBox.shrink()
                      : Padding(
                          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                          child: PosNotice(
                            'The special prices did not load. These are the '
                            'usual prices: look if they are right for '
                            '${_pos.cart.customerName}.',
                            tone: PosTone.warning,
                            actionLabel: 'Try again',
                            onAction: () => _prices.initialize(
                              companyId: context
                                  .read<SettingsProvider>()
                                  .companyId,
                            ),
                          ),
                        ),
                ),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) =>
                      constraints.maxWidth < PosLayout.twoPane
                      ? _narrow(context)
                      : _wide(context, constraints.maxWidth),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  PreferredSizeWidget _appBar(BuildContext context, UserModel user) {
    final sync = context.watch<PosSyncProvider>();
    final shiftsOn =
        user.hasPermission(AppPermissions.viewRegisterSessions) &&
        switch (FeatureMap.getById('registerSessions')) {
          null => false,
          final entry => FeatureVisibility.watch(context).allows(entry),
        };
    final shift = context.watch<RegisterSessionProvider>().openSessionForUser(
      user.uid,
    );
    return AppBar(
      backgroundColor: Colors.transparent,
      scrolledUnderElevation: 0,
      title: const AppBarTitleRow(
        icon: Icons.point_of_sale_rounded,
        color: AppTheme.primaryColor,
        title: 'Fast POS',
      ),
      actions: [
        if (sync.waiting.isNotEmpty)
          TextButton.icon(
            key: const Key('pos-waiting'),
            style: TextButton.styleFrom(
              foregroundColor: sync.attentionCount > 0
                  ? AppTheme.danger(context)
                  : AppTheme.warning(context),
            ),
            onPressed: _showRecent,
            icon: const Icon(Icons.cloud_upload_outlined, size: 18),
            label: Text('${sync.waiting.length} to send'),
          )
        else if (!sync.isOnline)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Semantics(
              label: 'Offline. You can keep selling.',
              excludeSemantics: true,
              child: Row(
                children: [
                  Icon(
                    Icons.cloud_off_rounded,
                    size: 18,
                    color: AppTheme.warning(context),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'Offline',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.warning(context),
                    ),
                  ),
                ],
              ),
            ),
          ),
        HeadActions([
          if (shiftsOn)
            HeadAction(
              key: const Key('pos-shift'),
              icon: shift == null
                  ? Icons.lock_open_rounded
                  : Icons.savings_rounded,
              word: shift == null ? 'Open shift' : 'Shift',
              tooltip: shift == null
                  ? 'No shift open. Open one'
                  : 'Shift open on ${shift.registerName}',
              color: shift == null ? null : AppTheme.success(context),
              onTap: shift == null
                  ? _shift
                  : () => Navigator.pushNamed(
                      context,
                      AppRoutes.registerSessionDetail,
                      arguments: shift.id,
                    ),
            ),
          if (mayWriteCashOut(user))
            HeadAction(
              key: const Key('pos-cash-out'),
              icon: Icons.payments_outlined,
              word: 'Cash out',
              onTap: () => showCashOut(context),
            ),
          HeadAction(
            key: const Key('pos-recent'),
            icon: Icons.history_rounded,
            word: 'Last bills',
            onTap: _showRecent,
          ),
          if (_hasKeyboard)
            HeadAction(
              icon: Icons.keyboard_outlined,
              word: 'Keys',
              tooltip: 'What the keys do',
              onTap: () =>
                  showPosPanel<void>(context, builder: (_) => const PosHelp()),
            ),
        ]),
        const SizedBox(width: 6),
      ],
    );
  }

  Widget _products({required bool compact, required bool rail}) {
    final user = _user;
    return PosProductPanel(
      pos: _pos,
      catalog: _catalog,
      symbol: _symbol,
      search: _search,
      searchFocus: _searchFocus,
      section:
          _section ??
          (_catalog.hasBestSellers ? PosSection.best : PosSection.all),
      loading: context.read<ProductProvider>().isLoadingAnalytics,
      compact: compact,
      showRail: rail,
      keyHint: _hasKeyboard,
      onSection: (id) => setState(() => _section = id),
      onSubmitSearch: _submit,
      onAdd: _tapped,
      onCustomItem: _customItem,
      onReload: () =>
          context.read<ProductProvider>().loadAnalytics(force: true),
      onScan: _hasCamera ? _scanWithCamera : null,
      onLocation: context.read<SettingsProvider>().locations.length > 1
          ? _chooseLocation
          : null,
      onNewProduct: user.hasPermission(AppPermissions.addProducts)
          ? _newProduct
          : null,
      insteadOf: _bundles,
    );
  }

  /// Somebody typed the name or the number that stands on a bundle.
  Widget? _bundles(String words) {
    final slips = slipsLike(context, words);
    if (slips.isEmpty) return null;
    return PosBundles(
      slips: slips,
      productById: context.read<ProductProvider>().productById,
      symbol: _symbol,
      onTake: (slip) {
        _search.clear();
        unawaited(_takeSlip(slip));
      },
    );
  }

  Widget _bill({bool inSheet = false, VoidCallback? onPay}) {
    // Watched so dues and queued bills stay current while the bill is open.
    return Consumer3<BillingProvider, PosSyncProvider, KhataProvider?>(
      builder: (context, _, _, _, _) => ListenableBuilder(
        listenable: _pos,
        builder: (context, _) => PosBillPanel(
          waiting: switch (_theirSlip) {
            null => null,
            final slip => slipWaits(slip),
          },
          onTakeSlip: () {
            if (_theirSlip case final slip?) unawaited(_takeSlip(slip));
          },
          pos: _pos,
          symbol: _symbol,
          dues: oweBook(context, listen: false).of(_pos.cart.customerId),
          onTakeDues: KhataRights.of(context, listen: false).take
              ? _takeDues
              : null,
          selectedLine: _selected,
          showLocations: context.read<SettingsProvider>().locations.length > 1,
          keyHints: _hasKeyboard,
          inSheet: inSheet,
          // On a phone it is on the bar under the shelf.
          crateKey: inSheet ? null : _crate,
          onPay: onPay ?? _pay,
          onKeep: _user.mayTieSlips && pageIsOpen(context, AppRoutes.stockHold)
              ? _keepAside
              : null,
          onLeaveSlip: _leaveSlip,
          slipGiven: _pos.cart.slip == null ? 0 : _heldOf(_pos.cart.customerId),
          onHold: _hold,
          onShowHeld: _showHeld,
          onCustomer: _chooseCustomer,
          onEditLine: _editLine,
          onDiscount: _discount,
          onNote: _note,
          onQuantity: _changeQuantity,
          onRemoved: _offerUndo,
        ),
      ),
    );
  }

  Widget _wide(BuildContext context, double width) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: _products(compact: false, rail: width >= PosLayout.withRail),
        ),
        const SizedBox(width: 16),
        SizedBox(
          width: PosLayout.isBig(context)
              ? 500
              : (width * 0.36).clamp(300, 420),
          child: Material(
            color: AppTheme.card(context),
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTheme.radiusLG),
              side: BorderSide(color: AppTheme.dividerC(context)),
            ),
            child: PosLayout.readable(context, _bill()),
          ),
        ),
      ],
    ),
  );

  Widget _narrow(BuildContext context) => Column(
    children: [
      Expanded(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 2, 14, 0),
          child: _products(compact: true, rail: false),
        ),
      ),
      ListenableBuilder(
        listenable: _pos,
        builder: (context, _) => _BillBar(
          pos: _pos,
          symbol: _symbol,
          onOpen: _showBill,
          onPay: _pay,
          onHeld: _showHeld,
          onScan: _hasCamera ? _scanWithCamera : null,
          crateKey: _crate,
        ),
      ),
    ],
  );
}

/// The bill on a phone, under the thumb: scan, look, pay.
///
/// The elephant waits here from the start, so that nothing jumps when the first
/// thing goes on the bill.
class _BillBar extends StatelessWidget {
  const _BillBar({
    required this.pos,
    required this.symbol,
    required this.onOpen,
    required this.onPay,
    required this.onHeld,
    required this.onScan,
    required this.crateKey,
  });

  final PosController pos;
  final String symbol;
  final VoidCallback onOpen;
  final VoidCallback onPay;
  final VoidCallback onHeld;
  final VoidCallback? onScan;
  final GlobalKey crateKey;

  @override
  Widget build(BuildContext context) {
    final cart = pos.cart;
    final scan = onScan;
    return Material(
      color: AppTheme.peacock,
      child: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, box) => Padding(
            padding: const EdgeInsets.fromLTRB(14, 9, 14, 10),
            child: Row(
              children: [
                // The first to go where there is no room for everything.
                if (box.maxWidth >= (scan == null ? 300 : 370)) ...[
                  KeyedSubtree(
                    key: crateKey,
                    child: ToyElephant(
                      width: 62,
                      load: ElephantLoad.crate,
                      goods: goodsOnBill(pos),
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
                if (cart.isEmpty) ..._waiting(scan) else ..._open(cart, scan),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _waiting(VoidCallback? scan) => [
    if (scan != null)
      Expanded(
        child: ShimmerButton(
          key: const Key('pos-scan'),
          label: 'Scan items',
          icon: Icons.qr_code_scanner_rounded,
          onPressed: scan,
        ),
      )
    else if (pos.held.isEmpty)
      const Expanded(
        child: Text(
          'Tap something to start a bill.',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: Colors.white,
          ),
        ),
      ),
    if (pos.held.isNotEmpty) ...[
      if (scan != null) const SizedBox(width: 10),
      Expanded(
        child: OutlinedButton.icon(
          key: const Key('pos-held'),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, 50),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            backgroundColor: Colors.transparent,
            foregroundColor: Colors.white,
            side: const BorderSide(color: Color(0x80FFFFFF)),
          ),
          onPressed: onHeld,
          icon: const Icon(Icons.receipt_long_rounded, size: 20),
          label: Text('${pos.held.length} to finish'),
        ),
      ),
    ],
  ];

  List<Widget> _open(PosCart cart, VoidCallback? scan) {
    final count = cart.unitCount;
    final items = piecesSaid(count);
    final total = cart.totals(pos.settings()).grandTotal;
    return [
      if (scan != null) ...[
        IconButton.outlined(
          key: const Key('pos-scan'),
          tooltip: 'Scan items',
          style: IconButton.styleFrom(
            minimumSize: const Size(52, 56),
            foregroundColor: Colors.white,
            side: const BorderSide(color: Color(0x80FFFFFF)),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTheme.radiusMD),
            ),
          ),
          onPressed: scan,
          icon: const Icon(Icons.qr_code_scanner_rounded),
        ),
        const SizedBox(width: 8),
      ],
      Expanded(
        child: Semantics(
          button: true,
          label: 'See the bill, $items, ${fullMoney(symbol, total)}',
          excludeSemantics: true,
          onTap: onOpen,
          child: InkWell(
            key: const Key('pos-open-bill'),
            onTap: onOpen,
            borderRadius: BorderRadius.circular(AppTheme.radiusSM),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      fullMoney(symbol, total),
                      style: AppTheme.display(20, color: Colors.white),
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          '$items, see bill',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.sceneQuiet,
                          ),
                        ),
                      ),
                      const Icon(
                        Icons.expand_less_rounded,
                        size: 18,
                        color: AppTheme.sceneQuiet,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      const SizedBox(width: 8),
      SizedBox(
        width: 100,
        child: ShimmerButton(
          key: const Key('pos-bar-pay'),
          label: 'Pay',
          onPressed: onPay,
        ),
      ),
    ];
  }
}
