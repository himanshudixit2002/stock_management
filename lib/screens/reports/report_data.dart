import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../models/expense_model.dart';
import '../../models/invoice_model.dart';
import '../../models/product_model.dart';
import '../../models/stock_transaction_model.dart';
import '../../providers/billing_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/expense_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/stock_provider.dart';
import '../../services/shop_report.dart';
import '../../utils/report_range.dart';

/// The days chosen for the reports. One choice for all of them: somebody who is
/// looking at last month wants last month on the next page too.
class ReportDays extends ChangeNotifier {
  ReportDays._();
  static final ReportDays instance = ReportDays._();
  static const _key = 'report_days';

  ReportPreset _preset = ReportPreset.last7;
  DateTimeRange? _dates;
  bool _loaded = false;

  ReportPreset get preset => _preset;
  DateTimeRange? get dates => _dates;

  /// Worked out afresh, so a page left open overnight moves on to the new day.
  ReportRange get range {
    final now = DateTime.now();
    final dates = _dates;
    return _preset == ReportPreset.custom && dates != null
        ? ReportRange.days(dates.start, dates.end, now: now)
        : ReportRange.of(_preset, now: now);
  }

  /// Brings back the last choice. Dates are not remembered: opened a week later
  /// they would only confuse.
  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final name = prefs.getString(_key);
      final found = ReportPreset.values
          .where((p) => p.name == name)
          .firstOrNull;
      if (found == null || found == ReportPreset.custom || found == _preset) {
        return;
      }
      _preset = found;
      notifyListeners();
    } catch (_) {
      // The usual seven days.
    }
  }

  void select(ReportPreset preset) {
    _loaded = true;
    if (preset == ReportPreset.custom || preset == _preset) return;
    _preset = preset;
    notifyListeners();
    SharedPreferences.getInstance()
        .then((p) => p.setString(_key, preset.name))
        .catchError((_) => false);
  }

  void choose(DateTimeRange dates) {
    _loaded = true;
    _dates = dates;
    _preset = ReportPreset.custom;
    notifyListeners();
  }
}

/// A report and the one before it.
class ReportBook {
  const ReportBook(this.report, this.before, {required this.expensesCounted});

  final ShopReport report;
  final ShopReport? before;

  /// False for someone who may not see expenses: what is left after them is then
  /// not theirs to see either.
  final bool expensesCounted;
}

class _Memo {
  _Memo(this.invoices, this.transactions, this.products, this.expenses);
  final List<InvoiceModel> invoices;
  final List<StockTransactionModel> transactions;
  final List<ProductModel> products;
  final List<ExpenseModel> expenses;
  final Map<Object, ShopReport> done = {};

  bool matches(
    List<InvoiceModel> i,
    List<StockTransactionModel> t,
    List<ProductModel> p,
    List<ExpenseModel> e,
  ) =>
      identical(invoices, i) &&
      identical(transactions, t) &&
      identical(products, p) &&
      identical(expenses, e);
}

_Memo? _memo;

/// Reads the shop's records and works out [range], or the chosen days.
///
/// The providers replace their lists whole, so the same lists mean the same
/// answer and a rebuild costs nothing.
ReportBook watchReports(BuildContext context, {ReportRange? range}) {
  final days = range ?? ReportDays.instance.range;
  final vis = FeatureVisibility.watch(context);
  final seesExpenses =
      vis.has(AppPermissions.viewExpenses) ||
      vis.has(AppPermissions.manageExpenses);
  final invoices = context.watch<BillingProvider>().invoices;
  final transactions = context.watch<StockProvider>().allTransactions;
  final products = context.watch<ProductProvider>().analyticsProducts;
  final expenses = seesExpenses
      ? context.watch<ExpenseProvider>().expenses
      : const <ExpenseModel>[];
  final costsIncludeTax = context.select<BillingSettingsProvider, bool>(
    (b) => b.settings.costIncludesTax ?? false,
  );

  var memo = _memo;
  if (memo == null ||
      !memo.matches(invoices, transactions, products, expenses)) {
    memo = _memo = _Memo(invoices, transactions, products, expenses);
  }
  ShopReport build(ReportRange r) {
    final key = (r, costsIncludeTax);
    if (memo!.done.length > 24) memo.done.clear();
    return memo.done[key] ??= ShopReport.of(
      range: r,
      invoices: invoices,
      transactions: transactions,
      products: products,
      expenses: expenses,
      costsIncludeTax: costsIncludeTax,
    );
  }

  final before = days.before;
  return ReportBook(
    build(days),
    before == null ? null : build(before),
    expensesCounted: seesExpenses,
  );
}

/// The report on screen, for a button that makes a file of it.
ShopReport readReport(BuildContext context, {ReportRange? range}) {
  final billing = context.read<BillingSettingsProvider>().settings;
  final vis = FeatureVisibility.read(context);
  return ShopReport.of(
    range: range ?? ReportDays.instance.range,
    invoices: context.read<BillingProvider>().invoices,
    transactions: context.read<StockProvider>().allTransactions,
    products: context.read<ProductProvider>().analyticsProducts,
    expenses:
        vis.has(AppPermissions.viewExpenses) ||
            vis.has(AppPermissions.manageExpenses)
        ? context.read<ExpenseProvider>().expenses
        : const [],
    costsIncludeTax: billing.costIncludesTax ?? false,
  );
}

/// Expenses are only loaded by the pages that need them.
void loadExpenses(BuildContext context) {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!context.mounted) return;
    final vis = FeatureVisibility.read(context);
    if (!vis.has(AppPermissions.viewExpenses) &&
        !vis.has(AppPermissions.manageExpenses)) {
      return;
    }
    final companyId = context.read<SettingsProvider>().companyId;
    if (companyId.isNotEmpty) {
      context.read<ExpenseProvider>().initialize(companyId: companyId);
    }
  });
}
