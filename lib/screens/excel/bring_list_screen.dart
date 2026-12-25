import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/brought_list.dart';
import '../../models/company_plan_model.dart';
import '../../models/khata_model.dart';
import '../../models/user_model.dart';
import '../../models/vendor_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/brought_lists_provider.dart';
import '../../providers/category_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/vendor_provider.dart';
import '../../services/database_service.dart';
import '../../services/excel_service.dart';
import '../../services/lists/list_files.dart';
import '../../services/lists/list_plan.dart';
import '../../services/lists/people_plan.dart';
import '../../services/lists/people_write.dart';
import '../../services/lists/rate_list.dart';
import '../../services/lists/rate_saver.dart';
import '../../services/shop_scan/shop_media.dart' as media;
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/default_location.dart';
import '../../utils/dialogs.dart';
import '../../utils/product_look.dart';
import '../../utils/responsive.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_bar_title_row.dart';
import '../../widgets/bottom_action_bar.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/khata/khata_data.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/permission_gate.dart';
import '../goods_in/widgets/who_came.dart' show showWhoCame;
import 'bring_list_controller.dart';
import 'widgets/brought_lists.dart';
import 'widgets/list_ask_step.dart';
import 'widgets/list_checks_step.dart';
import 'widgets/list_people_step.dart';
import 'widgets/list_right_step.dart';
import 'widgets/list_run_step.dart';
import 'widgets/list_shop_step.dart';
import 'widgets/list_start_step.dart';
import 'widgets/rate_done_step.dart';
import 'widgets/rate_others_step.dart';
import 'widgets/rate_row.dart' show RateWords, askOldPacks;
import 'widgets/rates_step.dart';

/// Brings a list into the shop: an Excel file, a file of another app, or a text
/// out of WhatsApp.
///
/// It asks what the list leaves open, one thing at a time and always with a
/// product of theirs. Then it shows their shop with the list in it. Everything
/// that goes in can be taken back as a whole.
class BringListScreen extends StatelessWidget {
  const BringListScreen({
    super.key,
    this.pickFile,
    this.loadShop,
    this.loadPeople,
  });

  /// Injected in tests.
  final Future<PlatformFile?> Function()? pickFile;
  final Future<ListShop> Function()? loadShop;
  final Future<List<KnownPerson>> Function()? loadPeople;

  @override
  Widget build(BuildContext context) => PermissionGate(
    permission: AppPermissions.importData,
    featureName: 'Bring your list',
    child: _BringList(this),
  );
}

class _BringList extends StatefulWidget {
  const _BringList(this.screen);

  final BringListScreen screen;

  @override
  State<_BringList> createState() => _BringListState();
}

class _BringListState extends State<_BringList> {
  late final BringListController _c;
  late final VoidCallback _stopDrops;
  bool _dropping = false;
  bool _fixing = false;

  UserModel get _user => context.read<AuthProvider>().currentUser!;
  BroughtListsProvider get _brought => context.read<BroughtListsProvider>();

  @override
  void initState() {
    super.initState();
    _c = BringListController(
      companyId: DatabaseService().companyId,
      loadShop: widget.screen.loadShop ?? _loadShop,
      loadPeople: widget.screen.loadPeople ?? _loadPeople,
      sameLists: (mark) => _brought.saver.allWithMark(mark),
      earlier: () => _brought.lists ?? const [],
      loadMemory: _loadMemory,
      gst: _shopGst,
      loadNames: () => _brought.saver.namesSaid(_brought.lists ?? const []),
      shopNames: [
        _user.companyName,
        context.read<BillingSettingsProvider>().settings.businessName,
      ],
    )..addListener(_follow);
    _stopDrops = media.listenForDrops(
      onHover: (over) {
        if (mounted && _c.step == BringStep.start) {
          setState(() => _dropping = over);
        }
      },
      onFiles: (files) async {
        if (_c.step != BringStep.start || _c.isBusy) return;
        final file = files.first;
        await _c.openFile(file.name, await file.readAsBytes());
      },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // How the last one ended was seen when the page was left.
      if (_brought.run?.isOver ?? false) _brought.forget();
      unawaited(_brought.load());
    });
  }

  @override
  void dispose() {
    _stopDrops();
    _c
      ..removeListener(_follow)
      ..dispose();
    super.dispose();
  }

  void _follow() {
    if (!mounted) return;
    if (_c.step != BringStep.right) _fixing = false;
    setState(() {});
  }

  /// All goods, and not the page of them the lists show. When they cannot be
  /// loaded nothing is compared: what the shop has would come in a second time.
  Future<ListShop> _loadShop() async {
    final settings = context.read<SettingsProvider>();
    final categories = context.read<CategoryProvider>().categories;
    final vendors = context.read<VendorProvider>().vendors;
    final bills = context.read<BillingSettingsProvider>().settings;
    final user = _user;
    final products = await DatabaseService().getAllProductsOnce().timeout(
      const Duration(seconds: 40),
    );
    return ListShop(
      products: products,
      places: settings.locations,
      mainPlace: defaultStockLocation(settings),
      units: settings.units,
      lowDefault: settings.lowStockDefault,
      categories: {
        for (final c in categories) c.name.trim().toLowerCase(): c.id,
      },
      suppliers: {
        for (final v in vendors)
          v.name.trim().toLowerCase(): (id: v.id, name: v.name),
      },
      packRules: settings.unitConversions,
      gstInPrices: bills.billingEnabled && bills.enableTax
          ? bills.taxInclusive
          : null,
      gstInCosts: bills.costIncludesTax,
      usualGst: bills.defaultTaxRate,
      seesCosts: user.seesCosts,
    );
  }

  /// Everybody, the hidden ones among them, with what is open: a balance of the
  /// old book comes on top of the bills that are here already.
  Future<List<KnownPerson>> _loadPeople() async {
    final db = DatabaseService();
    final rights = KhataRights.of(context, listen: false);
    final khatas = khatasOf(context, listen: false);
    final open = {
      for (final side in KhataSide.values)
        if (rights.seeSide(side))
          side: oweBook(context, side: side, listen: false),
    };
    double old(String id) => khatas.khataOf(id)?.old ?? 0;
    final (customers, vendors) = await (
      db.getCustomersOnce(),
      db.getVendorsOnce(),
    ).wait.timeout(const Duration(seconds: 40));
    return [
      for (final c in customers)
        KnownPerson.customer(
          c,
          open: open[KhataSide.customer]?.of(c.id) ?? 0,
          old: old(c.id),
        ),
      for (final v in vendors)
        KnownPerson.vendor(
          v,
          open: open[KhataSide.supplier]?.of(v.id) ?? 0,
          old: old(v.id),
        ),
    ];
  }

  Future<RateMemory> _loadMemory(String supplierId) async {
    final known = await _brought.rateSaver.memoryOf(supplierId);
    return RateMemory(
      gstInside: known.gstInside,
      names: RateMemory.read(known.names),
    );
  }

  ShopGst _shopGst() {
    final settings = context.read<BillingSettingsProvider>().settings;
    return (
      onBills: settings.billingEnabled && settings.enableTax,
      usualRate: settings.defaultTaxRate,
      inCosts: settings.costIncludesTax,
    );
  }

  String get _symbol => Money.symbolOf(context, listen: false);
  String _money(double value) => Money.short(_symbol, value);

  // ----------------------------------------------------------------- what is done

  Future<void> _file() async {
    try {
      final pick = widget.screen.pickFile;
      // Any file: some phones grey out a CSV that came by WhatsApp. What is no
      // list is told in words.
      final file = await (pick?.call() ?? FilePicker.pickFile());
      if (file == null || !mounted) return;
      await _c.openFile(file.name, await file.readAsBytes());
    } catch (e) {
      if (mounted) {
        showErrorSnackBar(context, 'Could not open this file. Try again.');
      }
    }
  }

  Future<void> _emptyFile() async {
    try {
      await ExcelService().saveAndShare(emptyListFile());
    } catch (e) {
      if (mounted) {
        showErrorSnackBar(context, 'Could not make the file. Try again.');
      }
    }
  }

  /// How many of the new goods the plan has no room for.
  int _tooMany(ListPlan plan, CompanyPlan limits) {
    final cap = limits.limitFor(PlanLimitKeys.products);
    if (cap == null || cap <= 0) return 0;
    final room = cap - plan.shop.products.length;
    return plan.newCount - (room < 0 ? 0 : room);
  }

  Future<void> _put() async {
    final plan = _c.plan!;
    if (_brought.isRunning) return;
    unawaited(HapticFeedback.mediumImpact());
    final products = context.read<ProductProvider>();
    final settings = context.read<SettingsProvider>();
    final toys = {
      for (final line in plan.goingIn.take(200))
        ?ProductLook.of(line.asProduct).toy,
    }.take(6).toList();
    await _brought.bring(
      plan.order,
      id: _c.listId,
      title: _c.title,
      mark: _c.mark,
      user: _user,
      products: products,
      settings: settings,
      toys: [...toys, for (var i = toys.length; i < 6; i++) 'box'],
    );
  }

  /// Sides of the list this person may not add to: "customers", "suppliers".
  List<String> _notAllowed(PeoplePlan plan) => [
    for (final (supplier, right, words) in const [
      (false, AppPermissions.addCustomers, 'customers'),
      (true, AppPermissions.addVendors, 'suppliers'),
    ])
      if (!_user.hasPermission(right) &&
          plan.goingIn.any((l) => l.isSupplier == supplier && l.known == null))
        words,
  ];

  static KhataSide _sideOf(bool supplier) =>
      supplier ? KhataSide.supplier : KhataSide.customer;

  bool _mayFill({required bool supplier}) => _user.hasPermission(
    supplier ? AppPermissions.editVendors : AppPermissions.editCustomers,
  );

  bool _mayWriteOld({required bool supplier}) =>
      KhataRights.of(context, listen: false).writeOld(_sideOf(supplier));

  List<PersonWrite> _peopleWrites(PeoplePlan plan) =>
      plan.writes(mayWriteOld: _mayWriteOld, mayFill: _mayFill);

  Future<void> _putPeople() async {
    if (_brought.isRunning) return;
    unawaited(HapticFeedback.mediumImpact());
    await _brought.bringPeople(
      _peopleWrites(_c.people!),
      id: _c.listId,
      title: _c.title,
      mark: _c.mark,
      user: _user,
      products: context.read<ProductProvider>(),
    );
  }

  // -------------------------------------------------------- the list of a supplier

  /// All suppliers to choose from, and a field for somebody new.
  Future<void> _pickSender() async {
    final suppliers = context.read<VendorProvider>().activeVendors;
    final picked = await showWhoCame(
      context,
      suppliers: suppliers,
      title: 'Who sent it?',
    );
    if (!mounted) return;
    if (picked is VendorModel) {
      _c.answerSender((id: picked.id, name: picked.name, isNew: false));
    } else if (picked is String && picked.trim().isNotEmpty) {
      if (!_user.hasPermission(AppPermissions.addVendors)) {
        return showInfoSnackBar(
          context,
          'You cannot add a supplier. '
          '${context.read<AuthProvider>().askOwner} to do it.',
        );
      }
      // The id follows from the list: a second try makes nobody twice.
      _c.answerSender((id: '${_c.listId}_s', name: picked.trim(), isNew: true));
    }
  }

  /// Whether GST is in the shop's own buying prices holds for all of the app, and
  /// is not asked again in the reports.
  void _ownGstSaid(bool inside) {
    if (!_user.hasPermission(AppPermissions.manageCompanySettings)) return;
    unawaited(
      context.read<BillingSettingsProvider>().change(
        (now) => now.copyWith(costIncludesTax: inside),
      ),
    );
  }

  /// Where packs with a lower MRP are on the shelf, it is asked first what they
  /// are sold for.
  Future<void> _saveRates() async {
    if (_brought.isRunning) return;
    final old = _c.rates!.oldPacks;
    if (old.isEmpty) return _putRates();
    FocusManager.instance.primaryFocus?.unfocus();
    final oldFirst = await askOldPacks(context, old, money: _money);
    if (oldFirst != null && mounted) await _putRates(oldFirst: oldFirst);
  }

  /// [oldFirst]: packs with the lower MRP are sold at the old price first.
  Future<void> _putRates({bool oldFirst = false}) async {
    final plan = _c.rates!;
    if (_brought.isRunning) return;
    FocusManager.instance.primaryFocus?.unfocus();
    unawaited(HapticFeedback.mediumImpact());
    _oldFirst = oldFirst;
    final saver = _brought.rateSaver;
    final ids = _c.changeIds ??= (
      costs: saver.newChangeId(),
      prices: saver.newChangeId(),
    );
    final since = DateTime.now();
    final going = plan.goingIn.toList();
    final sender = _c.sender!;
    final done = await _brought.bringRates(
      RateOrder(
        id: _c.listId,
        mark: _c.mark,
        supplierId: plan.supplierId,
        supplierName: plan.supplierName,
        supplierIsNew: sender.isNew,
        gstInside: plan.inList,
        layout: _c.layout,
        columns: {
          for (final MapEntry(:key, :value) in _c.saidOfHeadings.entries)
            key: value.name,
        },
        names: RateMemory.write(plan.names),
        costs: {
          for (final line in going)
            if (line.now != null) line.product.id: line.costPatch,
        },
        prices: {
          for (final line in going)
            if (line.sellNext != null || line.mrpNext != null)
              line.product.id: (now) =>
                  line.pricePatch(now, oldFirst: oldFirst, since: since),
        },
        costsChange: ids.costs,
        pricesChange: ids.prices,
        count: plan.newPrices,
      ),
      user: _user,
      products: context.read<ProductProvider>(),
      toys: [
        ...{
          for (final line in going.take(60)) ?ProductLook.of(line.product).toy,
        }.take(6),
      ],
      tags: [
        for (final line in going)
          if (line.sellNext case final next?
              when line.sells > 0 && !(oldFirst && line.hasOldPacks))
            (
              look: ProductLook.of(line.product),
              before: RateWords(line, _money).money(line.sells),
              after: RateWords(line, _money).money(next),
            ),
      ].take(4).toList(),
    );
    if (done != null && mounted) await _putNewGoods(done);
  }

  /// What was chosen among the things the shop did not sell, after the prices.
  Future<void> _putNewGoods(RateOutcome done) async {
    final plan = _c.rates;
    final fresh = plan?.newGoods;
    if (plan == null || fresh == null) return;
    final order = fresh.order;
    await _brought.bring(
      ListOrder(
        count: order.count,
        categories: order.categories,
        companies: order.companies,
        sizes: order.sizes,
        mainPlace: order.mainPlace,
        goods: ({required categories, required suppliers}) => [
          for (final write in order.goods(
            categories: categories,
            suppliers: suppliers,
          ))
            ListWrite(
              name: write.name,
              unit: write.unit,
              make: {
                ...write.make,
                if (write.make['costPrice'] case final num cost when cost > 0)
                  'vendorPrices': {plan.supplierId: cost.toDouble()},
              },
            ),
        ],
      ),
      id: '${_c.listId}_n',
      title: 'New from ${plan.supplierName}',
      mark: '${_c.mark}_n',
      user: _user,
      products: context.read<ProductProvider>(),
      settings: context.read<SettingsProvider>(),
      rates: done,
      tags: _brought.run?.tags ?? const [],
    );
  }

  bool _oldFirst = false;

  /// The new tags for the shelf, ready on their sheet.
  void _printTags(RateOutcome done) {
    final products = context.read<ProductProvider>();
    unawaited(
      Navigator.of(context).pushNamed(
        AppRoutes.labelPrint,
        arguments: [for (final id in done.oldTags) ?products.productById(id)],
      ),
    );
  }

  Future<void> _carryOn(BroughtList list) async {
    await _brought.carryOn(
      list,
      user: _user,
      products: context.read<ProductProvider>(),
    );
  }

  Future<void> _takeBack(BroughtList list) async {
    final known = list.count - list.fresh;
    final sure = await showConfirmDialog(
      context,
      title: list.isRates
          ? 'Put the old prices back?'
          : 'Take back "${list.title}"?',
      message: list.isRates
          ? 'All prices of ${list.supplierName} are as before this list. What '
                'was changed since stays.'
          : list.about == ListAbout.people
          ? takenBackPeople(list.fresh, known)
          : [
              if (list.fresh > 0)
                list.fresh == 1
                    ? '1 product goes out of your shop.'
                    : '${list.fresh} products go out of your shop.',
              if (known > 0)
                known == 1
                    ? '1 is as it was before.'
                    : '$known are as they were before.',
              'What was sold since stays true.',
            ].join(' '),
      confirmLabel: list.isRates ? 'Put them back' : 'Take it back',
      cancelLabel: 'Leave it',
      icon: Icons.undo_rounded,
      iconColor: AppTheme.warningColor,
    );
    if (!sure || !mounted) return;
    await _brought.takeBack(
      list,
      user: _user,
      products: context.read<ProductProvider>(),
    );
  }

  Future<void> _openBundle(BroughtList list) async {
    final wish = await openBundle(context, list);
    if (!mounted) return;
    switch (wish) {
      case BundleWish.carryOn:
        await _carryOn(list);
      case BundleWish.takeBack:
        await _takeBack(list);
      case null:
    }
  }

  void _seeProducts() {
    final run = _brought.run;
    _brought.forget();
    _c.startOver();
    if (run == null || run.isPeople || run.rates != null || run.isRates) return;
    unawaited(Navigator.of(context).pushNamed(AppRoutes.productList));
  }

  // -------------------------------------------------------------------- the page

  @override
  Widget build(BuildContext context) {
    final brought = context.watch<BroughtListsProvider>();
    final run = brought.run;
    final step = _c.step;
    final (body, bar) = run != null
        ? (_runBody(run), null)
        : switch (step) {
            BringStep.start => (_start(brought), null),
            BringStep.paste => (
              _page(ListPasteStep(controller: _c)),
              _button('Go on', _c.isBusy ? null : _readPasted),
            ),
            BringStep.asking => (
              _page(
                ListAskStep(
                  controller: _c,
                  money: _money,
                  suppliers: context.watch<VendorProvider>().activeVendors,
                  onSomebodyElse: _pickSender,
                  onOwnGst: _ownGstSaid,
                  askOwner: context.read<AuthProvider>().askOwner,
                ),
              ),
              null,
            ),
            BringStep.right => (
              _page(
                ListRightStep(
                  controller: _c,
                  money: _money,
                  seesCosts: _user.seesCosts,
                  fixing: _fixing,
                  askOwner: context.read<AuthProvider>().askOwner,
                ),
              ),
              _rightBar(),
            ),
            BringStep.shop => (
              _shop(),
              FormSides.fitsIn(context) ? null : _inBar(_shopButton()),
            ),
            BringStep.people => (_peoplePage(), _peopleBar()),
            BringStep.checks => (
              _page(ListChecksStep(controller: _c, money: _money)),
              _button(
                _c.showsChanges ? 'Back to the changes' : 'Back to my shop',
                _c.openShop,
              ),
            ),
            BringStep.rates => (
              _rates(),
              FormSides.fitsIn(context) ? null : _inBar(_ratesButton()),
            ),
            BringStep.guesses => (
              _page(RateGuessesStep(controller: _c, money: _money)),
              _button('Back to the prices', _c.openRates),
            ),
            BringStep.others => (
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: _narrow),
                  child: RateOthersStep(
                    controller: _c,
                    money: _money,
                    symbol: _symbol,
                  ),
                ),
              ),
              _button(switch (_c.rates!.chosen.length) {
                0 => 'Back to the prices',
                1 => 'Take this one, and go on',
                final n => 'Take these $n, and go on',
              }, _c.openRates),
            ),
          };
    return PopScope(
      canPop: run != null || step == BringStep.start,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _c.back();
      },
      child: PageScaffold(
        maxWidth: run != null
            ? _narrow
            : switch (step) {
                BringStep.shop || BringStep.rates => null,
                BringStep.start
                    when FormSides.fitsIn(context) &&
                        (brought.lists ?? const []).isNotEmpty =>
                  _wide,
                _ => _narrow,
              },
        appBar: AppBar(
          title: const AppBarTitleRow(
            icon: Icons.upload_file_rounded,
            color: AppTheme.infoColor,
            title: 'Bring your list',
          ),
        ),
        body: body,
        bottomNavigationBar: bar,
      ),
    );
  }

  static const double _narrow = 680;

  /// The start with the lists beside it, on a computer.
  static const double _wide = 1080;

  /// One thing at a time, in a column that can be read.
  Widget _page(Widget child) => SingleChildScrollView(
    key: ValueKey((_c.step, _c.ask, _c.asksStock)),
    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
    padding: EdgeInsets.fromLTRB(
      Responsive.horizontalPadding(context),
      8,
      Responsive.horizontalPadding(context),
      32,
    ),
    child: Center(
      child: ConstrainedBox(
        // As wide as the button under it.
        constraints: BoxConstraints(
          maxWidth: _narrow - 2 * Responsive.horizontalPadding(context),
        ),
        child: child,
      ),
    ),
  );

  Widget _start(BroughtListsProvider brought) {
    final start = ListStartStep(
      controller: _c,
      dropping: _dropping,
      onFile: _file,
      onEmptyFile: _emptyFile,
    );
    final lists = brought.lists ?? const <BroughtList>[];
    if (lists.isEmpty && brought.error.isEmpty) return _page(start);
    final before = [
      Text('Lists you brought', style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 10),
      if (lists.isEmpty)
        ListProblem(brought.error)
      else
        BroughtLists(lists: lists, onOpen: _openBundle),
    ];
    if (!FormSides.fitsIn(context)) {
      return _page(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [start, const SizedBox(height: 26), ...before],
        ),
      );
    }
    return FormSides(
      maxWidth: _wide,
      sideWidth: 400,
      main: [start],
      side: before,
    );
  }

  Widget _runBody(ListRun run) {
    final rates = run.rates;
    if (rates != null && run.isOver && !run.isBack) {
      final slip = (_brought.lists ?? const <BroughtList>[])
          .where((l) => l.id == _c.listId && l.isRates && !l.isBack)
          .firstOrNull;
      return _page(
        RateDoneStep(
          run: run,
          onDone: _seeProducts,
          onLabels: FeatureVisibility.watch(context).allowsId('labelPrint')
              ? () => _printTags(rates)
              : null,
          onTakeBack: slip == null ? null : () => _takeBack(slip),
        ),
      );
    }
    return _page(
      ListRunStep(
        run: run,
        onCarryOn: () => run.isBack
            ? _brought.takeBack(
                run.list!,
                user: _user,
                products: context.read<ProductProvider>(),
              )
            : run.list != null
            ? _carryOn(run.list!)
            : run.isPeople
            ? _putPeople()
            : rates != null
            ? _putNewGoods(rates)
            : run.isRates
            ? _putRates(oldFirst: _oldFirst)
            : _put(),
        onDone: _seeProducts,
        onTakeBack: () => _takeBack(run.list!),
        onSeeKhata: _khataPage(run),
        onlyChanges: _c.showsChanges,
      ),
    );
  }

  /// "See who owes you", after a list of people with money in it.
  VoidCallback? _khataPage(ListRun run) {
    if (!run.isPeople || run.isBack) return null;
    final rights = KhataRights.of(context);
    final people = _c.people;
    if (people == null || !rights.seeWhoOwes) return null;
    if (people.goingIn.every((l) => l.old == 0)) return null;
    return () {
      _seeProducts();
      unawaited(Navigator.of(context).pushNamed(AppRoutes.aging));
    };
  }

  /// What got dearer.
  Widget _rates() {
    final over = _tooManyNew;
    final before = _c.before;
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: Responsive.contentMaxWidth(context),
        ),
        child: RatesStep(
          controller: _c,
          money: _money,
          symbol: _symbol,
          button: _ratesButton(),
          notes: [
            if (before != null && !before.isBack)
              ListProblem(
                'You brought this same list on '
                '${AppDates.day.format(before.at)}.',
              ),
            if (_c.list!.ours && !_c.showsChanges)
              const ListProblem(
                'This kind of file does not say what you changed in it. So look '
                'at the prices once: here you see all that are not as in your '
                'shop now.',
              ),
            if (over > 0)
              ListProblem(
                'Your plan has no room for $over of the new products. Take '
                'fewer, or ask support for a bigger plan.',
              ),
          ],
        ),
      ),
    );
  }

  /// How many of the chosen new things the plan has no room for.
  int get _tooManyNew {
    final cap = context.read<SettingsProvider>().plan.limitFor(
      PlanLimitKeys.products,
    );
    final chosen = _c.rates!.chosen.length;
    if (cap == null || cap <= 0 || chosen == 0) return 0;
    final room = cap - _c.shop!.products.length;
    final over = chosen - (room < 0 ? 0 : room);
    return over < 0 ? 0 : over;
  }

  Widget _ratesButton() {
    final plan = _c.rates!;
    final prices = plan.newPrices;
    final fresh = plan.chosen.length;
    final waiting = plan.asking.length;
    // The same list was here already, and everything is as it says.
    final isKnown = !(_c.before?.isBack ?? true) && prices + fresh == 0;
    final nothing = plan.goingIn.isEmpty && fresh == 0;
    String many(int n, String one, String more) => n == 1 ? one : '$n $more';
    final label = isKnown
        ? 'Done'
        : nothing
        ? 'Nothing to save'
        : prices == 0 && fresh == 0
        ? 'Write down that they are the same'
        : 'Save ${[if (prices > 0) many(prices, '1 new price', 'new prices'), if (fresh > 0) many(fresh, '1 new product', 'new products')].join(' and ')}';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ShimmerButton(
          key: const Key('rates-save'),
          label: label,
          onPressed: isKnown
              ? _c.startOver
              : nothing || _tooManyNew > 0
              ? null
              : _saveRates,
        ),
        if (waiting > 0)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              many(
                waiting,
                'One more waits for your answer.',
                'more wait for your answer.',
              ),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14.5,
                color: AppTheme.textSec(context),
              ),
            ),
          ),
      ],
    );
  }

  Widget _shop() {
    final plan = _c.plan!;
    final over = _tooMany(plan, context.read<SettingsProvider>().plan);
    final before = _c.before;
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: Responsive.contentMaxWidth(context),
        ),
        child: ListShopStep(
          controller: _c,
          money: _money,
          seesCosts: _user.seesCosts,
          button: _shopButton(),
          notes: [
            if (before != null && !before.isBack)
              ListProblem(
                'You brought this same list on '
                '${AppDates.day.format(before.at)}.',
              ),
            if (_c.list!.ours && !_c.showsChanges)
              const ListProblem(
                'This kind of file does not say what you changed in it. So look '
                'at the prices once: here you see all that are not as in your '
                'shop now.',
              ),
            if (over > 0)
              ListProblem(
                'Your plan has no room for $over of the new products. Leave '
                'some out, or ask support for a bigger plan.',
              ),
          ],
        ),
      ),
    );
  }

  Widget _peoplePage() {
    final plan = _c.people!;
    final not = _notAllowed(plan);
    final before = _c.before;
    final askOwner = context.read<AuthProvider>().askOwner;
    final withoutOld = [
      for (final supplier in const [false, true])
        if (!_mayWriteOld(supplier: supplier) &&
            plan.goingIn.any((l) => l.isSupplier == supplier && l.old != 0))
          supplier,
    ];
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _narrow),
        child: ListPeopleStep(
          controller: _c,
          money: _money,
          symbol: _symbol,
          notes: [
            if (before != null && !before.isBack)
              ListProblem(
                'You brought this same list on '
                '${AppDates.day.format(before.at)}. Nobody comes in twice.',
              ),
            if (not.isNotEmpty)
              ListProblem(
                'You cannot add ${not.join(' or ')}. $askOwner to do it, or to '
                'let you.',
              ),
            if (withoutOld.isNotEmpty)
              ListProblem(
                'What is open stays out, because your key does not open the '
                'khata of ${withoutOld.length == 2
                    ? 'these people'
                    : withoutOld.single
                    ? 'suppliers'
                    : 'customers'}. $askOwner to bring this list.',
              ),
          ],
        ),
      ),
    );
  }

  Widget _peopleBar() {
    final plan = _c.people!;
    final writes = _peopleWrites(plan).length;
    final waiting = plan.asking.length;
    final not = _notAllowed(plan);
    final isKnown = writes == 0 && waiting == 0;
    return _button(
      isKnown
          ? _c.showsChanges
                ? 'Done'
                : 'Done, they are all there'
          : _c.showsChanges
          ? 'Save the changes'
          : writes == 1
          ? 'Put 1 in my shop'
          : 'Put $writes in my shop',
      isKnown
          ? _c.startOver
          : writes == 0 || not.isNotEmpty
          ? null
          : _putPeople,
      below: waiting == 0
          ? null
          : Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                waiting == 1
                    ? 'One more waits for your answer.'
                    : '$waiting more wait for your answer.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14.5,
                  color: AppTheme.textSec(context),
                ),
              ),
            ),
    );
  }

  Future<void> _readPasted() async {
    FocusScope.of(context).unfocus();
    await _c.openPasted(_c.pasted);
  }

  /// The marigold button, and a quieter one under it.
  Widget _twoButtons(String label, VoidCallback? onPressed, [Widget? below]) =>
      Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ShimmerButton(label: label, onPressed: onPressed),
          ?below,
        ],
      );

  Widget _button(String label, VoidCallback? onPressed, {Widget? below}) =>
      _inBar(_twoButtons(label, onPressed, below));

  Widget _inBar(Widget child) => BottomActionBar(
    maxWidth: _narrow,
    minimum: const EdgeInsets.only(bottom: 10),
    child: Padding(
      padding: EdgeInsets.fromLTRB(
        Responsive.horizontalPadding(context),
        8,
        Responsive.horizontalPadding(context),
        0,
      ),
      child: child,
    ),
  );

  Widget _rightBar() => _button(
    'Yes, this is right',
    _c.confirm,
    below: TextButton(
      onPressed: () => setState(() => _fixing = !_fixing),
      child: Text(_fixing ? 'Nothing is wrong' : 'Something is wrong'),
    ),
  );

  Widget _shopButton() {
    final plan = _c.plan!;
    final going = plan.writes.length;
    final waiting = plan.waitingCount;
    final over = _tooMany(plan, context.read<SettingsProvider>().plan);
    if (_c.showsChanges && going == 0 && waiting == 0) {
      return _twoButtons('Done', _c.startOver, null);
    }
    // The same list once more, and everything is as it says.
    if (going == 0 && waiting == 0 && !(_c.before?.isBack ?? true)) {
      return _twoButtons('Done', _c.startOver, null);
    }
    return _twoButtons(
      _c.showsChanges
          ? 'Save the changes'
          : going == 0
          ? 'Nothing to put in'
          : going == 1
          ? 'Put 1 in my shop'
          : 'Put $going in my shop',
      going == 0 || over > 0 ? null : _put,
      waiting == 0
          ? null
          : TextButton(
              onPressed: _c.openChecks,
              child: Text(
                waiting == 1
                    ? 'One more waits for your answer'
                    : '$waiting more wait for your answer',
              ),
            ),
    );
  }
}
