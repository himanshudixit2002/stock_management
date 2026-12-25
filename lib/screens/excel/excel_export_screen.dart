import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/audit_log_model.dart';
import '../../models/khata_model.dart';
import '../../models/product_model.dart';
import '../../models/user_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/customer_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/vendor_provider.dart';
import '../../services/database_service.dart';
import '../../services/excel_service.dart';
import '../../services/file_helper.dart' as file_helper;
import '../../services/lists/book_files.dart';
import '../../services/lists/list_files.dart';
import '../../utils/date_formats.dart';
import '../../utils/error_helpers.dart';
import '../../utils/responsive.dart';
import '../../utils/stock_places.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_bar_title_row.dart';
import '../../widgets/app_list_row.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/khata/khata_data.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/permission_gate.dart';
import '../pos/widgets/pos_ui.dart';
import 'widgets/list_answers.dart';

/// What can be taken out, in the order it is offered.
enum TakeOut {
  products('Products', Icons.inventory_2_rounded, AppTheme.primaryColor),
  customers('Customers', Icons.people_alt_rounded, AppTheme.warningColor),
  suppliers('Suppliers', Icons.local_shipping_rounded, AppTheme.indigoColor),
  bills('Bills', Icons.receipt_long_rounded, AppTheme.dangerColor),
  stock('Stock changes', Icons.swap_vert_rounded, AppTheme.successColor),
  all('All my lists', Icons.all_inbox_rounded, AppTheme.infoColor);

  const TakeOut(this.title, this.icon, this.color);

  final String title;
  final IconData icon;
  final Color color;

  /// It is the file of one month.
  bool get byMonth => this == bills || this == stock || this == all;
}

/// The lists of the shop as a file: to change many things in Excel, to print, or
/// for whoever does the books.
class ExcelExportScreen extends StatelessWidget {
  const ExcelExportScreen({super.key, this.db, this.save, this.send});

  /// For tests. Else the file goes onto the phone, or to another app.
  final DatabaseService? db;
  final Future<bool> Function(ExportResult file)? save;
  final Future<void> Function(ExportResult file)? send;

  @override
  Widget build(BuildContext context) => PermissionGate(
    permission: AppPermissions.exportData,
    featureName: 'Take your list out',
    child: _TakeOut(this),
  );
}

class _TakeOut extends StatefulWidget {
  const _TakeOut(this.screen);

  final ExcelExportScreen screen;

  @override
  State<_TakeOut> createState() => _TakeOutState();
}

class _TakeOutState extends State<_TakeOut> {
  TakeOut _what = TakeOut.products;
  late DateTime _month = _thisMonth;
  bool _csv = false;
  bool _kinds = false;

  /// Making the file, to save it or to send it.
  bool _saving = false;
  bool _sending = false;

  /// The file that went out last.
  String _done = '';
  String _error = '';

  static DateTime get _thisMonth {
    final now = DateTime.now();
    return DateTime(now.year, now.month);
  }

  DateTime get _until => DateTime(_month.year, _month.month + 1);
  bool get _busy => _saving || _sending;

  UserModel get _user => context.read<AuthProvider>().currentUser!;

  /// The shop's name, for the name of the file.
  String get _shop {
    final onBills = context
        .read<BillingSettingsProvider>()
        .settings
        .businessName
        .trim();
    return onBills.isNotEmpty ? onBills : _user.companyName;
  }

  /// Only what somebody may see in the app goes into a file of theirs.
  bool _may(TakeOut what) => switch (what) {
    TakeOut.customers => _user.hasPermission(AppPermissions.viewCustomers),
    TakeOut.suppliers => _user.hasPermission(AppPermissions.viewVendors),
    TakeOut.bills => _user.hasPermission(AppPermissions.viewInvoices),
    _ => true,
  };

  /// What everybody owes, in one list, is not for every key.
  bool _seesOpen(KhataSide side) {
    final rights = KhataRights.of(context, listen: false);
    return rights.seeWhoOwes && rights.seeSide(side);
  }

  void _choose(TakeOut what) => setState(() {
    _what = what;
    // A CSV holds one list.
    if (what == TakeOut.all) _csv = false;
    _forget();
  });

  void _forget() {
    _done = '';
    _error = '';
  }

  // ------------------------------------------------------------------ the file

  Future<(ExportResult, int)> _make() async {
    final (shop, costs) = (_shop, _user.seesCosts);
    final what = switch (_what) {
      TakeOut.bills ||
      TakeOut.stock => '${_what.title.toLowerCase()} ${_monthName(_month)}',
      _ => _what.title.toLowerCase(),
    };
    final (sheets, count) = switch (_what) {
      TakeOut.products => await _products(costs: costs),
      TakeOut.customers => await _people(suppliers: false),
      TakeOut.suppliers => await _people(suppliers: true),
      TakeOut.bills => _bills(costs: costs),
      TakeOut.stock => await _stock(costs: costs),
      TakeOut.all => await _all(costs: costs),
    };
    return (listFile(shop, what, sheets, csv: _csv), count);
  }

  DatabaseService get _db =>
      widget.screen.db ?? (DatabaseService()..setCompanyId(_user.companyId));

  static const _patience = Duration(seconds: 40);

  Future<(List<OutSheet>, int)> _products({required bool costs}) async {
    final products = await _db.getAllProductsOnce().timeout(_patience);
    if (products.isEmpty) throw const _Nothing('There are no products yet.');
    return (productsFile(products, withCosts: costs), products.length);
  }

  Future<(List<OutSheet>, int)> _people({required bool suppliers}) async {
    final side = suppliers ? KhataSide.supplier : KhataSide.customer;
    final withOpen = _seesOpen(side);
    final book = withOpen ? oweBook(context, side: side, listen: false) : null;
    final people = peopleToTake(
      suppliers: suppliers,
      customers: suppliers
          ? const []
          : await _db.getCustomersOnce().timeout(_patience),
      vendors: suppliers
          ? await _db.getVendorsOnce().timeout(_patience)
          : const [],
      book: book,
    );
    if (people.isEmpty) {
      throw _Nothing(
        suppliers
            ? 'There are no suppliers yet.'
            : 'There are no customers yet.',
      );
    }
    return (
      peopleFile(people, suppliers: suppliers, withOpen: withOpen),
      people.length,
    );
  }

  (List<OutSheet>, int) _bills({required bool costs}) {
    final sheets = billsFile(
      allBills(context, listen: false),
      from: _month,
      until: _until,
      withSuppliers: costs,
    );
    return (sheets, _billCount(listen: false));
  }

  int _billCount({bool listen = true}) => billsIn(
    allBills(context, listen: listen),
    from: _month,
    until: _until,
    withSuppliers: _user.seesCosts,
  );

  Future<(List<OutSheet>, int)> _stock({
    required bool costs,
    bool mayBeEmpty = false,
  }) async {
    final all = await _db
        .getAllTransactionsOnce(startDate: _month, endDate: _until)
        .timeout(_patience);
    final changes = [
      for (final t in all)
        if (t.date.isBefore(_until)) t,
    ];
    if (changes.isEmpty && !mayBeEmpty) {
      throw _Nothing('No stock changed in ${_monthName(_month)}.');
    }
    return ([stockChangesSheet(changes, withSuppliers: costs)], changes.length);
  }

  Future<(List<OutSheet>, int)> _all({required bool costs}) async {
    final (products, count) = await _products(costs: costs);
    final sheets = [...products];
    for (final what in [TakeOut.customers, TakeOut.suppliers]) {
      if (!mounted || !_may(what)) continue;
      try {
        sheets.addAll((await _people(suppliers: what == TakeOut.suppliers)).$1);
      } on _Nothing {
        // A shop without suppliers has no list of them.
      }
    }
    if (mounted && _may(TakeOut.bills)) sheets.addAll(_bills(costs: costs).$1);
    sheets.addAll((await _stock(costs: costs, mayBeEmpty: true)).$1);
    return (sheets, count);
  }

  Future<void> _go({required bool send}) async {
    if (_busy) return;
    unawaited(HapticFeedback.mediumImpact());
    setState(() {
      send ? _sending = true : _saving = true;
      _forget();
    });
    final (what, user, db) = (_what, _user, _db);
    try {
      // So that the wheel turns before a big file is written.
      await Future<void>.delayed(const Duration(milliseconds: 30));
      final (file, count) = await _make();
      if (send) {
        await (widget.screen.send?.call(file) ??
            file_helper.saveAndShareFile(file.fileName, file.bytes));
      } else {
        final saved =
            await (widget.screen.save?.call(file) ??
                file_helper.saveFile(file.fileName, file.bytes));
        // They closed the window that asks where to.
        if (!saved) return;
      }
      // Whoever leaves with the customers of a shop should not do so unseen.
      unawaited(
        db
            .addAuditLog(
              AuditLogModel(
                id: '',
                action: 'list_taken',
                entityType: 'List',
                entityName: what.title,
                userId: user.uid,
                userName: user.name,
                changes: {'file': file.fileName, 'lines': count},
                timestamp: DateTime.now(),
              ),
            )
            .catchError((Object e) => debugPrint('TakeOut: not noted: $e')),
      );
      if (mounted) setState(() => _done = file.fileName);
    } on _Nothing catch (e) {
      if (mounted) setState(() => _error = e.words);
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _error = friendlyError(
          e,
          fallback: 'Could not make the file. Try again.',
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = _sending = false);
    }
  }

  // ------------------------------------------------------------------ the page

  static String _monthName(DateTime month) =>
      AppDates.of('MMMM yyyy').format(month);

  String _about(TakeOut what) {
    final products = context.watch<ProductProvider>().products.length;
    final customers = context.watch<CustomerProvider>().activeCustomers.length;
    final suppliers = context.watch<VendorProvider>().activeVendors.length;
    return switch (what) {
      TakeOut.products => '$products, with prices and stock',
      TakeOut.customers =>
        _seesOpen(KhataSide.customer)
            ? '$customers, with what they owe'
            : '$customers, with their phones',
      TakeOut.suppliers =>
        _seesOpen(KhataSide.supplier)
            ? '$suppliers, with what you owe'
            : '$suppliers, with their phones',
      TakeOut.bills => 'Of one month, for your CA',
      TakeOut.stock => 'What came in and went out',
      TakeOut.all => 'Everything in one file',
    };
  }

  @override
  Widget build(BuildContext context) {
    final hasCustomers = context.watch<CustomerProvider>().customers.isNotEmpty;
    final hasSuppliers = context.watch<VendorProvider>().vendors.isNotEmpty;
    final choices = [
      for (final what in TakeOut.values)
        if (_may(what))
          if (switch (what) {
            TakeOut.customers => hasCustomers,
            TakeOut.suppliers => hasSuppliers,
            _ => true,
          })
            what,
    ];
    final list = RowPanel(
      children: [
        for (final (i, what) in choices.indexed)
          MergeSemantics(
            child: Semantics(
              inMutuallyExclusiveGroup: true,
              checked: _what == what,
              child: AppListRow(
                index: i,
                icon: what.icon,
                accent: what.color,
                title: what.title,
                subtitle: _about(what),
                trailing: Icon(
                  _what == what
                      ? Icons.check_circle_rounded
                      : Icons.radio_button_unchecked_rounded,
                  size: 24,
                  color: _what == what
                      ? AppTheme.primary(context)
                      : AppTheme.iconMute(context),
                ),
                onTap: _busy ? null : () => _choose(what),
              ),
            ),
          ),
      ],
    );
    final wide = FormSides.fitsIn(context);
    final about = [
      if (_what.byMonth) _monthPicker(),
      ..._words(),
      const SizedBox(height: 10),
      _kindOfFile(),
    ];
    const question = BigQuestion(
      'What do you want to take out?',
      note: 'As a file, to change it in Excel, to print it, or for your CA.',
    );
    return PageScaffold(
      maxWidth: _deskWidth,
      appBar: AppBar(
        title: const AppBarTitleRow(
          icon: Icons.file_download_rounded,
          color: AppTheme.successColor,
          title: 'Take your list out',
        ),
      ),
      body: wide
          ? FormSides(
              maxWidth: _deskWidth,
              main: [question, const SizedBox(height: 16), list],
              side: [
                Text(
                  _what.title,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 10),
                ...about,
                const SizedBox(height: 20),
                _buttons(),
              ],
            )
          : FormSides(
              main: [
                question,
                const SizedBox(height: 16),
                list,
                const SizedBox(height: 16),
                ...about,
              ],
              side: const [],
            ),
      bottomNavigationBar: wide
          ? null
          : SafeArea(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  Responsive.horizontalPadding(context),
                  10,
                  Responsive.horizontalPadding(context),
                  12,
                ),
                child: _buttons(),
              ),
            ),
    );
  }

  static const double _deskWidth = 1040;

  Widget _quiet(String words) => Text(
    words,
    style: TextStyle(
      fontSize: 15.5,
      height: 1.45,
      color: AppTheme.textSec(context),
    ),
  );

  /// What the chosen file is good for.
  List<Widget> _words() {
    final brings = _user.hasPermission(AppPermissions.importData);
    return switch (_what) {
      TakeOut.products when brings => [
        _YellowColumn(context.watch<ProductProvider>().products),
        const SizedBox(height: 12),
        _quiet(
          'Many new prices at once? Write them into the file, and new counts '
          'into the yellow column. Then bring it back: only what you changed is '
          'changed. An empty cell changes nothing.',
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            style: AppTheme.flushText,
            onPressed: () =>
                Navigator.of(context).pushNamed(AppRoutes.excelImport),
            child: const Text('Bring your list'),
          ),
        ),
      ],
      TakeOut.customers || TakeOut.suppliers when brings => [
        _quiet(
          'You can write names, phones and addresses into the file and bring it '
          'back. What is open does not change with a file.',
        ),
      ],
      TakeOut.bills => [
        _quiet(
          'Every bill with its GST, and what was on it. The files for GSTR-1, '
          'GSTR-3B and Tally are in Tax summary.',
        ),
      ],
      _ => const [],
    };
  }

  Widget _monthPicker() {
    final isLast = !_month.isBefore(_thisMonth);
    void go(int by) => setState(() {
      _month = DateTime(_month.year, _month.month + by);
      _forget();
    });
    final bills = _what == TakeOut.stock || !_may(TakeOut.bills)
        ? null
        : _billCount();
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Material(
        color: AppTheme.card(context),
        borderRadius: BorderRadius.circular(AppTheme.radiusLG),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              IconButton(
                tooltip: 'The month before',
                iconSize: 30,
                onPressed: _busy ? null : () => go(-1),
                icon: const Icon(Icons.chevron_left_rounded),
              ),
              Expanded(
                child: Column(
                  children: [
                    Text(
                      _monthName(_month),
                      textAlign: TextAlign.center,
                      style: AppTheme.display(
                        18,
                        weight: FontWeight.w700,
                        color: AppTheme.textPri(context),
                      ),
                    ),
                    if (bills != null)
                      Text(
                        switch (bills) {
                          0 => 'No bills',
                          1 => '1 bill',
                          _ => '$bills bills',
                        },
                        style: TextStyle(
                          fontSize: 14.5,
                          color: AppTheme.textSec(context),
                        ),
                      ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'The month after',
                iconSize: 30,
                onPressed: _busy || isLast ? null : () => go(1),
                icon: const Icon(Icons.chevron_right_rounded),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _kindOfFile() {
    if (_what == TakeOut.all) return const SizedBox.shrink();
    if (!_kinds) {
      return Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          _quiet(_csv ? 'It is a CSV file.' : 'It is an Excel file.'),
          TextButton(
            onPressed: () => setState(() => _kinds = true),
            child: const Text('Another kind'),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final csv in const [false, true])
              ChoiceChip(
                label: Text(csv ? 'CSV file' : 'Excel file'),
                selected: _csv == csv,
                onSelected: _busy
                    ? null
                    : (_) => setState(() {
                        _csv = csv;
                        _forget();
                      }),
              ),
          ],
        ),
        const SizedBox(height: 6),
        _quiet(
          _csv
              ? _what == TakeOut.products
                    ? 'For other apps. To change prices, take the Excel file.'
                    : 'For other apps.'
              : 'Opens in Excel and Google Sheets.',
        ),
      ],
    );
  }

  Widget _buttons() {
    final nothing = _what == TakeOut.bills && _billCount() == 0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_error.isNotEmpty) ...[
          PosNotice(_error, tone: PosTone.danger),
          const SizedBox(height: 10),
        ],
        if (_done.isNotEmpty) ...[
          PosNotice('Your file is out: $_done', tone: PosTone.success),
          const SizedBox(height: 10),
        ],
        ShimmerButton(
          label: _saving
              ? 'Making your file...'
              : kIsWeb
              ? 'Save the file'
              : 'Save on this phone',
          icon: Icons.download_rounded,
          onPressed: _busy || nothing ? null : () => _go(send: false),
        ),
        // A browser saves a file, and cannot hand it to WhatsApp.
        if (!kIsWeb) ...[
          const SizedBox(height: 10),
          SizedBox(
            height: 52,
            child: OutlinedButton.icon(
              onPressed: _busy || nothing ? null : () => _go(send: true),
              icon: const Icon(Icons.send_rounded, size: 20),
              label: Text(_sending ? 'Making your file...' : 'Send it'),
            ),
          ),
        ],
      ],
    );
  }
}

/// There is nothing to put into the file, and that is no fault.
class _Nothing implements Exception {
  const _Nothing(this.words);

  final String words;
}

/// The file as it looks in Excel, with goods of this shop and the column that is
/// to be written in.
class _YellowColumn extends StatelessWidget {
  const _YellowColumn(this.products);

  final List<ProductModel> products;

  static const _line = Color(0xFFD5DDDA);
  static const _ink = Color(0xFF1B2B2B);

  @override
  Widget build(BuildContext context) {
    final shown = products.take(3).toList();
    if (shown.isEmpty) return const SizedBox.shrink();
    Widget cell(
      String text, {
      Color color = Colors.white,
      bool right = false,
      Widget? child,
    }) => Container(
      height: 30,
      alignment: right ? Alignment.centerRight : Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      color: color,
      child:
          child ??
          Text(
            text,
            softWrap: false,
            overflow: TextOverflow.fade,
            // It is a picture of a file, so it does not grow with the letters.
            textScaler: TextScaler.noScaling,
            style: const TextStyle(fontSize: 12, color: _ink),
          ),
    );
    Widget head(String text, {bool fill = false, bool right = false}) => cell(
      text,
      color: fill ? const Color(0xFFB45309) : AppTheme.peacock,
      right: right,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          text,
          textScaler: TextScaler.noScaling,
          style: const TextStyle(
            fontSize: 12,
            color: Colors.white,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Table(
          columnWidths: const {
            0: FlexColumnWidth(2.3),
            1: FlexColumnWidth(),
            2: FlexColumnWidth(1.1),
            3: FlexColumnWidth(1.15),
          },
          border: const TableBorder.symmetric(
            inside: BorderSide(color: _line, width: .7),
          ),
          children: [
            TableRow(
              children: [
                head('Name'),
                head('Price', right: true),
                head('Stock now', right: true),
                head('New stock', fill: true, right: true),
              ],
            ),
            for (final (i, p) in shown.indexed)
              TableRow(
                children: [
                  cell(p.name),
                  cell(
                    p.sellingPrice == p.sellingPrice.roundToDouble()
                        ? '${p.sellingPrice.round()}'
                        : p.sellingPrice.toStringAsFixed(2),
                    right: true,
                  ),
                  cell('${onShelves(p.locationQuantities)}', right: true),
                  cell(
                    '',
                    color: const Color(0xFFFFF4C7),
                    child: i == 1
                        ? const Icon(
                            Icons.edit_rounded,
                            size: 16,
                            color: Color(0xFFB45309),
                          )
                        : null,
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
