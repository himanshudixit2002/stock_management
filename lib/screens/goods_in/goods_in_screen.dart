import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/feature_map.dart';
import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/bill_scan_model.dart';
import '../../models/goods_draft.dart';
import '../../models/goods_in.dart';
import '../../models/product_model.dart';
import '../../models/purchase_order_model.dart';
import '../../models/user_model.dart';
import '../../models/vendor_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/billing_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/category_provider.dart';
import '../../providers/goods_in_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/purchase_order_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/stock_provider.dart';
import '../../providers/vendor_provider.dart';
import '../../services/bill_scan_service.dart';
import '../../services/goods_from_photo.dart';
import '../../services/goods_in_service.dart';
import '../../utils/date_formats.dart';
import '../../utils/default_location.dart';
import '../../utils/desk.dart';
import '../../utils/dialogs.dart';
import '../../utils/error_helpers.dart';
import '../../utils/invoice_barcode_scan.dart';
import '../../utils/product_hints.dart';
import '../../utils/product_search.dart' show productMatchesBarcodeScan;
import '../../utils/shop_barcode.dart';
import '../../utils/stock_rights.dart';
import '../../widgets/loading_widget.dart';
import '../../widgets/permission_gate.dart';
import '../bills/bill_scan_flow.dart';
import '../pos/pos_sounds.dart';
import '../pos/widgets/camera_scan_sheet.dart';
import '../pos/widgets/pos_ui.dart';
import 'goods_in_controller.dart';
import 'goods_in_desk.dart';
import 'goods_in_phone.dart';
import 'widgets/bill_photos.dart';
import 'widgets/goods_done_view.dart';
import 'widgets/new_thing_sheet.dart';
import 'widgets/who_came.dart';

/// "Goods came in": a delivery with an order behind it, without one, or one
/// single thing.
class GoodsInScreen extends StatelessWidget {
  const GoodsInScreen({
    super.key,
    this.start = const GoodsInStart(),
    this.photo,
  });

  final GoodsInStart start;

  /// A supplier's bill that was photographed. Its lines are on the list already,
  /// to be looked at.
  final BillOnPhoto? photo;

  @override
  Widget build(BuildContext context) => AnyPermissionGate(
    permissions: goodsInRights,
    featureName: 'Goods came in',
    child: _GoodsInPage(start: start, photo: photo),
  );
}

class _GoodsInPage extends StatefulWidget {
  const _GoodsInPage({required this.start, this.photo});

  final GoodsInStart start;
  final BillOnPhoto? photo;

  @override
  State<_GoodsInPage> createState() => GoodsInPageState();
}

/// What the page can do, for the phone's layout and the computer's.
class GoodsInPageState extends State<_GoodsInPage> {
  late final GoodsInController c;
  late final GoodsInProvider _goods;
  late final ProductProvider _products;
  final sounds = PosSounds();
  bool saving = false;
  GoodsDone? _done;

  /// One thing was handed in, so its number is all there is to ask.
  bool get isAlone =>
      widget.start.productIds.length == 1 && widget.start.orderId.isEmpty;

  @override
  void initState() {
    super.initState();
    // Needed in dispose as well, where nothing can be looked up any more.
    _goods = context.read<GoodsInProvider>();
    _products = context.read<ProductProvider>();
    final user = context.read<AuthProvider>().currentUser!;
    final products = _products;
    final stock = context.read<StockProvider>();
    final vendors = context.read<VendorProvider>();
    final orders = context.read<PurchaseOrderProvider>();
    final billing = context.read<BillingSettingsProvider>();
    final settings = context.read<SettingsProvider>();
    c = GoodsInController(
      newDeliveryId: () => _goods.service.newId(),
      shop: GoodsShop(
        companyId: products.companyId,
        userId: user.uid,
        userName: user.name,
        products: () => products.analyticsProducts,
        history: () => stock.allTransactions,
        vendors: () => vendors.vendors,
        billing: () => billing.settings,
        orderById: orders.getOrderById,
        asked: () => [
          for (final order in orders.orders)
            if (order.status == POStatus.sent ||
                order.status == POStatus.partial)
              order,
        ],
        startPlace: () => defaultStockLocation(settings),
        seesPrices: settings.pricingEnabled && user.seesCosts,
        makesBills:
            billing.billingEnabled &&
            user.hasPermission(AppPermissions.createInvoices),
      ),
    );
    c.addListener(_onList);
    _missed = _products.someAreMissing;
    _products.addListener(_onProducts);
    unawaited(_begin());
  }

  // --- A slow line ------------------------------------------------------------

  /// Some of the products were not here when this was looked at last.
  bool _missed = false;

  /// A big shop on a slow line has only its first products on this phone for a
  /// while. A name that is not found then may be in the shop all the same, so until
  /// the rest is here nothing new is made. It is written down, and looked for again.
  bool get someAreMissing => _products.someAreMissing;

  /// Whether something that is not found can be put on the list of products.
  bool get mayMakeNew =>
      user.hasPermission(AppPermissions.addProducts) && !someAreMissing;

  Future<void> loadTheRest() =>
      _products.loadAnalytics(force: _products.isOnlyPart);

  void _onProducts() {
    final missed = _missed;
    _missed = someAreMissing;
    if (missed && !_missed && mounted && c.isReady && !saving) {
      c.lookAgain(makeNew: _makeNew);
    }
  }

  void _onList() {
    if (c.isReady) unawaited(_lookForSameBill());
  }

  /// The pages of the bill, to compare with.
  List<BillPage> get photos => widget.photo?.pages ?? const [];

  Future<void> _begin() async {
    if (someAreMissing) {
      // Not while the page is being built.
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      final rest = loadTheRest();
      // A whole bill is matched at once, so that waits for them.
      if (widget.photo != null) await rest;
      if (!mounted) return;
    }
    final photo = widget.photo;
    if (photo != null) return _beginWithPhoto(photo.scan);
    final id = widget.start.deliveryId;
    if (id.isEmpty) return c.begin(widget.start);
    try {
      var delivery = await _goods.service.book.read(id);
      if (!mounted) return;
      // Typed under Billing for these goods, it is not written a second time.
      final bill = context.read<BillingProvider>().billOfDelivery(id);
      if (bill != null) delivery = delivery?.copyWith(billId: bill.id);
      if (delivery != null && widget.start.isAgain && delivery.takenBack) {
        return await c.beginAgain(delivery);
      }
      if (delivery != null && (delivery.isOpen || delivery.waitsForBill)) {
        return await c.beginFinishing(delivery);
      }
      if (!mounted) return;
      showInfoSnackBar(context, 'Somebody has finished this one already.');
    } catch (_) {
      if (!mounted) return;
      showErrorSnackBar(
        context,
        'Could not open it. Check your internet and try again.',
      );
    }
    Navigator.pop(context);
  }

  Future<void> _beginWithPhoto(BillScanResult scan) async {
    final read = goodsFromPhoto(
      scan,
      id: _goods.service.newId(),
      now: DateTime.now(),
      place: c.shop.startPlace(),
      products: c.shop.products(),
      vendors: c.shop.vendors(),
      makeNew: _makeNew,
      seesPrices: c.shop.seesPrices,
      allHere: !someAreMissing,
    );
    await c.beginWith(read);
    if (scan.alreadyAdded case final day? when mounted) {
      setState(() => _same = (day: day, by: '', id: ''));
    }
    await _lookForSameBill();
  }

  /// Makes a product out of a name nobody knows here. Null for somebody who may
  /// not: then it is written down for the owner.
  MakeNew? get _makeNew {
    if (!mayMakeNew) return null;
    final kinds = context.read<CategoryProvider>().categories;
    final products = c.shop.products();
    return (name, {unit = 'pcs', mrp = 0}) => newProductOf(
      context,
      id: _goods.service.newProductId(),
      name: name,
      unit: unit,
      mrp: mrp,
      kind: likelyCategories(name, products, kinds).firstOrNull,
    );
  }

  /// Puts what [text] says on the list. Gives back how many lines those were.
  int takeWords(String text) {
    final lines = c.takeWords(text, makeNew: _makeNew);
    if (lines > 0) sounds.scanned();
    return lines;
  }

  // --- The same bill twice ---------------------------------------------------

  ({DateTime day, String by, String id})? _same;
  String _askedFor = '';

  /// When this very bill went in before, by whom, and the delivery it was.
  ({DateTime day, String by, String id})? get sameBill => _same;

  void forgetSameBill() => setState(() => _same = null);
  void seeSameBill() => Navigator.pushNamed(
    context,
    AppRoutes.goodsCame,
    arguments: _same?.id ?? '',
  );

  /// Looks whether a bill with this number came from this supplier already. Two
  /// people put the same paper in more often than one thinks: one at the door, one
  /// at the desk.
  Future<void> _lookForSameBill() async {
    final number = _plain(c.draft.billNumber);
    final vendor = c.draft.vendorId;
    final ask = '$vendor $number';
    if (number.isEmpty || vendor.isEmpty || ask == _askedFor || c.finishes) {
      return;
    }
    _askedFor = ask;
    try {
      final before = await _goods.service.book.latest(
        vendorId: vendor,
        limit: 40,
      );
      if (!mounted || ask != _askedFor) return;
      final same = before
          .where(
            (d) =>
                !d.takenBack &&
                d.id != c.draft.id &&
                _plain(d.bill?.number ?? '') == number,
          )
          .firstOrNull;
      if (same != null) {
        setState(() => _same = (day: same.at, by: same.byName, id: same.id));
      }
    } catch (_) {
      // Without internet nobody can tell, and the goods still have to go in.
    }
  }

  static String _plain(String number) =>
      number.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

  /// The names on a photographed bill, learned for the next one from the same
  /// supplier.
  void _learnNames(GoodsDraft draft) {
    if (!draft.isRead) return;
    unawaited(
      BillScanService().rememberNames(draft.printedSupplier, {
        for (final line in draft.counted)
          if (line.said.isNotEmpty && !line.isNote) line.said: line.productId,
      }),
    );
  }

  void lookAtPhotos() => showBillPhotos(context, photos);

  @override
  void dispose() {
    // Home says what was left here.
    unawaited(c.kept.then((_) => _goods.loadDrafts()));
    _products.removeListener(_onProducts);
    c.dispose();
    sounds.dispose();
    super.dispose();
  }

  UserModel get user => context.read<AuthProvider>().currentUser!;

  @override
  Widget build(BuildContext context) {
    // What is on the list is shown with the stock and the prices of this moment.
    context.watch<ProductProvider>();
    context.watch<StockProvider>();
    context.watch<VendorProvider>();
    context.watch<PurchaseOrderProvider>();
    context.watch<BillingSettingsProvider>();
    if (_done case final done?) {
      return GoodsDoneView(
        done: done,
        onTakenBack: ({required bool allOfIt}) => _takenBack(done, allOfIt),
        onAnother: () => setState(() => _done = null),
      );
    }
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) => !c.isReady
          ? const Scaffold(body: LoadingWidget())
          : Desk.of(context)
          ? GoodsInDesk(page: this)
          : GoodsInPhone(page: this),
    );
  }

  /// Says something at the foot of the page, now and not after what is there: who
  /// taps a button four times does not want to read four of them.
  void tell(String words) {
    hush();
    showInfoSnackBar(context, words, foot: footHeight);
  }

  /// Whoever goes on typing has read it, and wants the buttons under it.
  void hush() => ScaffoldMessenger.of(context).hideCurrentSnackBar();

  /// The buttons at the foot of the phone's page. What is said stands above them:
  /// the next tap is for them.
  final foot = GlobalKey();
  double get footHeight => foot.currentContext?.size?.height ?? 0;

  void _takenBack(GoodsDone done, bool allOfIt) {
    setState(() => _done = null);
    // Forty things are not typed again because one of them was wrong.
    if (allOfIt) c.openAgain(done.draft);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      showSuccessSnackBar(
        context,
        allOfIt
            ? 'Taken back. Your list is here again, to put it right.'
            : 'What was left is taken back.',
        foot: footHeight,
      );
    });
  }

  // --- Choosing ------------------------------------------------------------

  /// The list [order] is what stands in the van.
  void countAgainst(PurchaseOrderModel order) {
    final undo = c.countAgainst(order);
    showUndoSnackBar(
      context,
      'Your list is here. Change what is different.',
      undo,
      foot: footHeight,
    );
  }

  Future<void> chooseSupplier() async {
    final mayAdd = user.hasPermission(AppPermissions.addVendors);
    final picked = await showWhoCame(
      context,
      suppliers: c.suppliers,
      chosenId: c.draft.vendorId,
    );
    if (picked == null || !mounted) return;
    switch (picked) {
      case VendorModel(:final id, :final name):
        c.chooseSupplier(id, name);
      case final String name when name.isEmpty:
        c.chooseSupplier('', '');
      case final String name:
        // Somebody new. Whoever may not add suppliers still says who it was.
        final vendor = mayAdd
            ? context.read<VendorProvider>().addByName(
                name,
                userId: user.uid,
                userName: user.name,
              )
            : null;
        c.chooseSupplier(vendor?.id ?? '', name);
    }
  }

  Future<void> choosePlace() async {
    final places = context.read<SettingsProvider>().locations;
    final place = await showPosPanel<String>(
      context,
      builder: (context) => PosPanel(
        title: 'Where do you put it?',
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final name in places)
              PosChoice(
                label: name,
                selected: name == c.draft.place,
                onTap: () => Navigator.pop(context, name),
              ),
          ],
        ),
      ),
    );
    if (place != null) c.choosePlace(place);
  }

  /// Opens the camera and gives back the first code it sees.
  Future<String?> scanCode() => showPosPanel<String>(
    context,
    builder: (sheet) => PosCameraScan(
      summary: () => _countWords(c.draft.things),
      onCode: (code) async {
        Navigator.pop(sheet, code);
        return PosScanReply(code, added: true);
      },
    ),
  );

  static String _countWords(int things) =>
      things == 1 ? '1 thing' : '$things things';

  /// The products with [code]: one mostly, none for something new. The code of a
  /// whole carton finds the pack that is in it.
  List<ProductModel> withCode(String code) {
    final products = _products.analyticsProducts;
    final found = productsWithBarcode(products, code);
    final pack = found.isEmpty ? packInCarton(code) : null;
    return pack == null ? found : productsWithBarcode(products, pack);
  }

  /// Puts what was scanned on the list: a piece of [product], or a box when [code]
  /// is that of a whole carton. The same code again is one more. How many are in a
  /// carton stands beside the line as a question where the shop has not said it.
  DraftLine takeScanned(String code, ProductModel product) {
    if (packInCarton(code) == null ||
        productMatchesBarcodeScan(product, code)) {
      return c.take(product, paid: const Count(loose: 1));
    }
    if (product.hasPackUnit) {
      return c.take(product, paid: const Count(boxes: 1));
    }
    final line = c
        .take(product)
        .copyWith(look: 'This is the code of a whole box. How many are in it?');
    c.change(line);
    return line;
  }

  /// Something that is in no list: made right here, or written down for the owner
  /// by whoever may not add it. Null when they thought better of it.
  Future<DraftLine?> newThing({String name = '', String barcode = ''}) async {
    if (barcode.isNotEmpty && someAreMissing) return _codeInTheRest(barcode);
    final typed = c.read(name).firstOrNull;
    final called = typed?.name ?? name.trim();
    if (!mayMakeNew) {
      final said = called.isNotEmpty
          ? called
          : await askName(context, barcode: barcode);
      return said == null || said.isEmpty
          ? null
          : c.takeNew(tidyName(said), as: typed);
    }
    final product = await showNewThing(
      context,
      name: called,
      barcode: barcode,
      next: typed?.counts ?? false ? 'Add it' : 'Next, how many came',
      newId: _goods.service.newProductId,
    );
    return product == null
        ? null
        : c.takeNew(product.name, product: product, as: typed);
  }

  /// Looks for a code among the products that were not here yet. A code says no
  /// name, so there is nothing to write down.
  Future<DraftLine?> _codeInTheRest(String code) async {
    tell('One moment, your other products are coming.');
    await loadTheRest();
    if (!mounted) return null;
    final found = withCode(code);
    if (found.length == 1) {
      sounds.scanned();
      return takeScanned(code, found.single);
    }
    if (!someAreMissing) return newThing(barcode: code);
    tell(
      'The internet is too slow to look through all of your products. Type its '
      'name instead.',
    );
    return null;
  }

  /// Which product a line means that has only a name: one of the list, or a new
  /// one. Gives back the line as it is then, or null when nothing changed.
  Future<DraftLine?> whatWasIt(DraftLine line) async {
    final mayAdd = mayMakeNew;
    // The words on their paper, and not what they were taken for.
    final said = line.said.isEmpty ? line.name : line.said;
    final product = await showWhatWasIt(
      context,
      name: said,
      products: context.read<ProductProvider>().analyticsProducts,
      mayAdd: mayAdd,
    );
    if (product == null || !mounted) return null;
    final DraftLine next;
    if (product.id.isNotEmpty) {
      next = line.meaning(product);
    } else if (!mayAdd) {
      // It stays a name, and the owner adds it.
      next = line.copyWith(said: '');
    } else {
      final made = await showNewThing(
        context,
        name: line.isNote ? line.name : tidyName(said),
        next: c.finishes ? 'Next, the price' : 'Add it',
        newId: _goods.service.newProductId,
      );
      if (made == null) return null;
      next = line.meaning(made).copyWith(newProduct: made.toMap());
    }
    c.change(next);
    return next;
  }

  /// Whether this shop's plan reads bills from photos.
  bool get readsBills =>
      FeatureVisibility.read(context).allowsId(FeatureMap.billPhotos);

  /// Reads a photo of their bill. It opens as a list of its own on top of this
  /// page, so an empty one makes room for it.
  Future<void> readBill() async {
    await BillScanFlow.start(context, replaces: c.draft.isEmpty);
  }

  void earlier() => Navigator.pushNamed(context, AppRoutes.goodsCame);
  void billACustomer() => Navigator.pushNamed(context, AppRoutes.fastPos);

  /// The list goes, with a way to have it back.
  void clearList() {
    final undo = c.clear();
    showUndoSnackBar(
      context,
      'The list is empty again',
      undo,
      foot: footHeight,
    );
  }

  // --- Saving --------------------------------------------------------------

  /// What is typed from here on would be on no list: this one is on its way. The
  /// pages take no taps while [saving], and no field has the cursor.
  void _holdStill() {
    hush();
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => saving = true);
  }

  /// What is done here, for the top of the page and for its button.
  ({String title, String save}) get finishing => c.onlyTheirBill
      ? (title: 'Their bill', save: 'Save their bill')
      : (title: 'Write the prices', save: 'Save the prices');

  /// The prices of a delivery that is in already.
  Future<void> _finish() async {
    final names = [
      for (final line in c.draft.counted)
        if (line.isNote) line.name,
    ];
    // After this nobody is asked about them again.
    if (names.isNotEmpty) {
      final one = names.length == 1;
      final leaveOut = await showConfirmDialog(
        context,
        title: one
            ? '"${names.single}" is only a name'
            : '${names.length} things are only names',
        message: one
            ? 'It is not in your products, so it does not count as stock. Tap its '
                  'name in the list to say what it is.'
            : '${names.join(', ')} are not in your products, so they do not count '
                  'as stock. Tap a name in the list to say what it is.',
        confirmLabel: one ? 'Leave it out' : 'Leave them out',
        cancelLabel: 'Not yet',
        icon: Icons.help_rounded,
        iconColor: AppTheme.warningColor,
        confirmColor: AppTheme.primary(context),
      );
      if (!leaveOut || !mounted) return;
    }
    _holdStill();
    final products = context.read<ProductProvider>();
    final goods = c.toFinished();
    try {
      final done = await context.read<GoodsInProvider>().finish(
        (await context.read<GoodsInProvider>().service.book.read(c.draft.id))!,
        goods,
      );
      products
        ..applyStock(done.stock)
        ..applyFields(done.fields);
      unawaited(products.bringIn(goods.newThings.keys));
      c.letGo();
      if (!mounted) return;
      sounds.scanned();
      showSuccessSnackBar(
        Navigator.of(context).context,
        c.onlyTheirBill
            ? 'Their bill is written down.'
            : 'The prices are written.',
      );
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => saving = false);
      showErrorSnackBar(
        context,
        friendlyError(e, fallback: 'The prices could not be saved. Try again.'),
      );
    }
  }

  Future<void> putIn({bool again = false}) async {
    if (saving) return;
    final problem = c.problem;
    if (problem != null) {
      tell(problem);
      if (c.draft.counted.isNotEmpty && c.draft.vendorName.isEmpty) {
        await chooseSupplier();
      }
      return;
    }
    if (c.finishes) return _finish();
    _holdStill();
    final app = Navigator.of(context);
    final products = context.read<ProductProvider>();
    final provider = context.read<GoodsInProvider>();
    final draft = c.draft;
    final goods = c.toGoods();
    final before = {
      for (final line in goods.lines)
        line.productId: ?products.productById(line.productId),
    };
    try {
      final outcome = await provider.putIn(
        goods,
        again: again,
        onKept: c.letGo,
        stockNow: {
          for (final MapEntry(:key, :value) in before.entries)
            key: value.toMap(),
        },
        onStock: (stock, fields) {
          products
            ..applyStock(stock)
            ..applyFields(fields);
        },
      );
      // Something new, and what had gone in with an earlier try.
      final result = outcome.result;
      if (result != null) {
        unawaited(
          products.bringIn({...goods.newThings.keys, ...result.reload}),
        );
      }
      _learnNames(draft);
      if (!mounted) return;
      sounds.scanned();
      final done = GoodsDone(
        goods: goods,
        result: result,
        before: before,
        draft: draft,
        took: _tookFor(draft),
      );
      if (isAlone && goods.lines.length == 1 && goods.bill == null) {
        _leaveWithUndo(done);
        return;
      }
      setState(() {
        saving = false;
        _done = done;
      });
      // The next van finds an empty list behind this one.
      unawaited(c.begin(const GoodsInStart()));
    } on OrderMovedOnException catch (e) {
      c.keepAgain();
      if (!mounted) return _sayItIsHere(app, provider, draft, e);
      setState(() => saving = false);
      await _askSameVan(e);
    } catch (e) {
      c.keepAgain();
      if (!mounted) return _sayItIsHere(app, provider, draft, e);
      setState(() => saving = false);
      sounds.rejected();
      showErrorSnackBar(
        context,
        friendlyError(e, fallback: 'These goods could not go in. Try again.'),
      );
    }
  }

  /// It did not go in, and whoever put it in has gone on to something else. They
  /// hear it there, and the list stands on Home again.
  void _sayItIsHere(
    NavigatorState app,
    GoodsInProvider provider,
    GoodsDraft draft,
    Object error,
  ) {
    unawaited(c.kept.then((_) => provider.loadDrafts()));
    if (!app.mounted) return;
    final from = draft.vendorName.isEmpty
        ? 'The goods'
        : 'The goods from ${draft.vendorName}';
    showErrorSnackBar(
      app.context,
      '$from are not in. ${friendlyError(error, fallback: 'Try again.')} '
      'Your list is still there.',
    );
  }

  /// Measured, from the first thing to the last tap, and left out when they were
  /// away for hours in between.
  static Duration? _tookFor(GoodsDraft draft) {
    final took = DateTime.now().difference(draft.startedAt);
    return took.inMinutes > 90 || took.isNegative ? null : took;
  }

  Future<void> _askSameVan(OrderMovedOnException e) async {
    final when = e.at == null ? '' : ' at ${AppDates.time.format(e.at!)}';
    final who = e.by.isEmpty ? 'Somebody' : e.by;
    final another = await showConfirmDialog(
      context,
      title: 'Is this another van?',
      message:
          '$who put goods in on this order$when. If it was the same van, do not '
          'put it in again.',
      confirmLabel: 'Another van, put it in',
      cancelLabel: 'The same van',
      icon: Icons.local_shipping_rounded,
      iconColor: AppTheme.warningColor,
      confirmColor: AppTheme.primary(context),
    );
    if (!mounted) return;
    another ? await putIn(again: true) : clearList();
  }

  /// One thing went in: back to where they came from, with "Undo" for a while.
  void _leaveWithUndo(GoodsDone done) {
    final app = Navigator.of(context).context;
    final provider = context.read<GoodsInProvider>();
    final products = context.read<ProductProvider>();
    final line = done.goods.lines.single;
    final product = done.before[line.productId];
    final amount =
        product?.formatQuantity(line.good) ?? '${line.good} ${line.unit}';
    Navigator.pop(context, true);
    showUndoSnackBar(app, '$amount of ${line.name} are in', () async {
      final String? problem;
      try {
        problem = await takeBackNow(provider, products, done);
      } on GoodsSoldException catch (e) {
        if (app.mounted) showInfoSnackBar(app, e.message);
        return;
      }
      if (!app.mounted) return;
      problem == null
          ? showSuccessSnackBar(app, 'Taken back')
          : showErrorSnackBar(app, problem);
    });
  }
}

/// A delivery that has just gone in, with what the products had before it.
class GoodsDone {
  const GoodsDone({
    required this.goods,
    required this.result,
    required this.before,
    required this.draft,
    this.took,
  });

  final GoodsIn goods;

  /// The list it was typed in.
  final GoodsDraft draft;

  /// Null while it waits on the phone for the internet.
  final GoodsInResult? result;
  final Map<String, ProductModel> before;
  final Duration? took;

  bool get isWaiting => result == null;
}

/// Takes [done] back right away. Gives back what went wrong, or null. Throws a
/// [GoodsSoldException] when some of it is sold and a person has to decide.
Future<String?> takeBackNow(
  GoodsInProvider provider,
  ProductProvider products,
  GoodsDone done, {
  bool whatIsLeft = false,
}) async {
  try {
    if (done.isWaiting &&
        provider.waiting.any((w) => w.goods.id == done.goods.id)) {
      await provider.forget(done.goods.id);
      products
        ..applyStock({
          for (final p in done.before.values) p.id: p.locationQuantities,
        })
        ..applyFields({
          for (final p in done.before.values)
            p.id: {
              'costPrice': p.costPrice,
              'vendorPrices': p.vendorPrices,
              'lastVendorId': p.lastVendorId,
              'lastVendorName': p.lastVendorName,
            },
        });
      return null;
    }
    final delivery = await provider.service.book.read(done.goods.id);
    if (delivery == null) return 'This delivery is not there any more.';
    final back = await provider.takeBack(delivery, whatIsLeft: whatIsLeft);
    products
      ..applyStock(back.stock)
      ..applyFields(back.fields);
    return null;
  } on GoodsSoldException {
    // Somebody has to say whether the rest may go back.
    rethrow;
  } catch (e) {
    return friendlyError(e, fallback: 'These goods could not be taken back.');
  }
}
