import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/auth_provider.dart';
import 'motion.dart';
import 'permissions.dart';
import 'routes.dart';
import '../models/product_model.dart';
import '../models/vendor_model.dart';
import '../models/customer_model.dart';
import '../models/stock_take_model.dart';
import '../models/role_model.dart';
import '../screens/landing_screen.dart';
import '../screens/auth/key_screen.dart';
import '../screens/auth/login_screen.dart';
import '../screens/auth/register_screen.dart';
import '../screens/home_screen.dart';
import '../widgets/deferred_screen_loader.dart';
import '../widgets/desk/desk_nav.dart';
import '../widgets/desk/record_pane.dart';
import '../widgets/desk/search_window.dart';
import '../widgets/desk/typed_guard.dart';
import '../widgets/permission_gate.dart';
import '../screens/products/add_edit_product_screen.dart';
import '../screens/products/product_detail_screen.dart';
import '../screens/products/product_tidy_screen.dart';
import '../screens/products/product_list_screen.dart';
import '../screens/buying/to_buy_screen.dart' deferred as to_buy;
import '../screens/buying/answer_screen.dart' deferred as supplier_answer;
import '../screens/buying/sent_list_screen.dart' deferred as sent_list;
import '../screens/buying/slip_screen.dart' deferred as slip;
import '../screens/products/widgets/which_products.dart' show WhichProducts;
import '../screens/shop_scan/shop_scan_screen.dart' deferred as shop_scan;
import '../models/goods_in.dart';
import '../services/bring_list.dart' show BringStart;
import '../services/goods_from_photo.dart';
import '../services/last_opened.dart';
import '../services/slip_service.dart' show TieStart;
import '../utils/parcel_way.dart' show ParcelStart;
import '../screens/goods_in/deliveries_screen.dart' deferred as deliveries;
import '../screens/goods_in/goods_in_screen.dart' deferred as goods_in;
import '../screens/stock/stock_out_screen.dart';
import '../screens/stock/damage_report_screen.dart' deferred as stock_damage;
import '../screens/stock/low_stock_screen.dart' deferred as low_stock_scr;
import '../screens/stock/stock_adjustment_screen.dart' deferred as stock_adjust;
import '../screens/stock/kept_aside_screen.dart' deferred as kept_aside;
import '../screens/stock/slip_screen.dart' deferred as slip_page;
import '../screens/stock/tie_slip_screen.dart' deferred as tie_slip;
import '../screens/stock/transaction_history_screen.dart'
    deferred as tx_history;
import '../screens/excel/bring_list_screen.dart' deferred as bring_list;
import '../screens/excel/excel_export_screen.dart' deferred as excel_export;
import '../screens/users/people_screen.dart' deferred as people;
import '../screens/users/person_screen.dart' deferred as person;
import '../screens/users/give_key_screen.dart' deferred as give_key;
import '../screens/vendors/vendor_list_screen.dart' deferred as vendor_list;
import '../screens/vendors/supplier_khata_screen.dart' deferred as vendor_khata;
import '../screens/vendors/vendor_detail_screen.dart' deferred as vendor_detail;
import '../screens/vendors/add_edit_vendor_screen.dart' deferred as vendor_edit;
import '../screens/legal/privacy_policy_screen.dart' deferred as legal_privacy;
import '../screens/legal/terms_screen.dart' deferred as legal_terms;
import '../screens/legal/support_screen.dart' deferred as legal_support;
import '../screens/legal/data_deletion_screen.dart' deferred as legal_deletion;
import '../screens/orders/purchase_order_list_screen.dart' deferred as po_list;
import '../screens/orders/sales_order_list_screen.dart' deferred as so_list;
import '../screens/orders/create_sales_order_screen.dart' deferred as so_create;
import '../screens/orders/sales_order_detail_screen.dart' deferred as so_detail;
import '../screens/returns/returns_list_screen.dart' deferred as returns_list;
import '../screens/returns/create_return_screen.dart'
    deferred as returns_create;
import '../screens/returns/give_back_screen.dart' deferred as give_back;
import '../screens/returns/return_detail_screen.dart'
    deferred as returns_detail;
import '../screens/customers/customer_list_screen.dart'
    deferred as customer_list;
import '../screens/customers/add_edit_customer_screen.dart'
    deferred as customer_edit;
import '../screens/customers/customer_detail_screen.dart'
    deferred as customer_detail;
import '../screens/scanner/barcode_scanner_screen.dart' deferred as scanner;
import '../screens/batches/batch_list_screen.dart' deferred as batch_list;
import '../screens/batches/add_batch_screen.dart' deferred as batch_add;
import '../screens/batches/expiry_alerts_screen.dart' deferred as expiry_alerts;
import '../screens/inventory/stock_forecast_screen.dart' deferred as forecast;
import '../screens/inventory/stock_take_list_screen.dart'
    deferred as stock_take_list;
import '../screens/inventory/create_stock_take_screen.dart'
    deferred as stock_take_create;
import '../screens/inventory/stock_take_count_screen.dart'
    deferred as stock_take_count;
import '../screens/audit/audit_log_screen.dart' deferred as audit_log;
import '../screens/notifications/notifications_screen.dart' deferred as notifs;
import '../screens/search/global_search_screen.dart' deferred as search_all;
import '../screens/onboarding/onboarding_screen.dart' deferred as onboarding;
import '../screens/setup/everything_screen.dart' deferred as setup_everything;
import '../screens/setup/setup_chat_screen.dart' deferred as setup_talk;
import '../screens/setup/setup_home_screen.dart' deferred as setup_home;
import '../screens/features/all_features_screen.dart' deferred as all_features;
import '../screens/company/company_switcher_screen.dart'
    deferred as company_switch;
import '../screens/favorites/favorites_screen.dart' deferred as favorites_scr;
import '../screens/settings/settings_screen.dart' deferred as settings_scr;
import '../screens/settings/settings_appearance_screen.dart'
    deferred as settings_appearance;
import '../screens/settings/settings_features_screen.dart'
    deferred as settings_features;
import '../screens/settings/settings_catalog_screen.dart'
    deferred as settings_catalog_scr;
import '../screens/settings/unit_conversions_screen.dart'
    deferred as unit_conversions;
import '../screens/settings/settings_leaf_page.dart' deferred as settings_leaf;
import '../screens/notifications/notification_settings_screen.dart'
    deferred as notification_settings;
import '../screens/warehouse/warehouse_zones_screen.dart' deferred as warehouse;
import '../screens/help/help_screen.dart' deferred as help_scr;
import '../screens/profile/profile_screen.dart' deferred as profile;
import '../screens/about/about_screen.dart' deferred as about;
import '../screens/settings/home_customization_screen.dart'
    deferred as home_custom;
import '../screens/settings/data_health_screen.dart' deferred as data_health;
import '../screens/settings/plan_features_screen.dart'
    deferred as plan_features;
import '../screens/super_admin/super_admin_shell.dart'
    deferred as super_admin_shell;
import '../screens/super_admin/super_admin_company_screen.dart'
    deferred as super_admin_company;
import '../models/company_model.dart';
import '../screens/reports/stock_ledger_screen.dart' deferred as stock_ledger;
import '../screens/users/jobs_screen.dart' deferred as jobs;
import '../screens/users/job_screen.dart' deferred as job;
import '../screens/pos/fast_pos_screen.dart' deferred as pos;

// Deferred groups — loaded on demand so they stay out of main.dart.js
// and only fetch when the user actually navigates to the feature.
import '../screens/reports/reports_screen.dart' deferred as reports;
import '../screens/reports/damage_history_screen.dart'
    deferred as reports_damage;
import '../screens/reports/profit_loss_screen.dart' deferred as reports_pl;
import '../screens/reports/sales_by_screen.dart' deferred as reports_by;
import '../screens/reports/abc_analysis_screen.dart' deferred as reports_abc;
import '../screens/reports/valuation_trends_screen.dart'
    deferred as reports_val;
import '../screens/products/what_changed_screen.dart' deferred as what_changed;
import '../screens/dashboard/dashboard_screen.dart' deferred as dashboard;
import '../screens/billing/invoice_list_screen.dart' deferred as billing_list;
import '../screens/billing/create_invoice_screen.dart'
    deferred as billing_create;
import '../screens/billing/invoice_detail_screen.dart'
    deferred as billing_detail;
import '../screens/billing/billing_settings_screen.dart'
    deferred as billing_settings;
import '../screens/billing/billing_reports_screen.dart'
    deferred as billing_reports;
import '../screens/billing/customer_statement_screen.dart'
    deferred as billing_cstmt;
import '../screens/billing/vendor_statement_screen.dart'
    deferred as billing_vstmt;
import '../screens/products/change_prices_screen.dart'
    deferred as change_prices;
import '../screens/products/change_together_screen.dart'
    deferred as change_together;

// The ten newer modules. All deferred: none of them is on the first-paint
// path, and several pull in heavy leaves (the label sheet drags in `pdf` and
// `printing`) that would otherwise sit in main.dart.js for every session.
import '../screens/manufacturing/bom_list_screen.dart' deferred as boms;
import '../screens/manufacturing/bom_editor_screen.dart' deferred as bom_edit;
import '../screens/serials/serial_register_screen.dart' deferred as serials;
import '../screens/shelves/shelves_screen.dart' deferred as shelves_scr;
import '../screens/shelves/where_is_it_screen.dart' deferred as where_scr;
import '../screens/transfers/bring_screen.dart' deferred as bring_scr;
import '../screens/transfers/parcel_list_screen.dart' deferred as parcels;
import '../screens/transfers/parcel_screen.dart' deferred as parcel_page;
import '../screens/transfers/send_parcel_screen.dart' deferred as send_parcel;
import '../screens/requisitions/requisition_list_screen.dart'
    deferred as requisitions;
import '../screens/requisitions/create_requisition_screen.dart'
    deferred as requisition_create;
import '../screens/requisitions/requisition_detail_screen.dart'
    deferred as requisition_detail;
import '../screens/reports/tax_summary_screen.dart' deferred as tax_summary;
import '../screens/reports/dead_stock_screen.dart' deferred as dead_stock;
import '../screens/day/close_day_screen.dart' deferred as close_day;
import '../screens/day/day_book_home.dart' deferred as day_book;
import '../screens/products/variant_generator_screen.dart'
    deferred as variant_gen;
import '../screens/billing/recurring_invoice_list_screen.dart'
    deferred as recurring_list;
import '../screens/billing/recurring_invoice_editor_screen.dart'
    deferred as recurring_edit;
import '../screens/pricing/price_list_screen.dart' deferred as price_lists;
import '../screens/pricing/price_list_editor_screen.dart'
    deferred as price_list_edit;
import '../screens/labels/label_print_screen.dart' deferred as labels;
import '../screens/landed_costs/landed_cost_list_screen.dart'
    deferred as landed_costs;
import '../screens/landed_costs/landed_cost_editor_screen.dart'
    deferred as landed_cost_edit;
import '../screens/quotations/quotation_list_screen.dart'
    deferred as quotations;
import '../screens/quotations/quotation_editor_screen.dart'
    deferred as quotation_edit;
import '../screens/quotations/quotation_detail_screen.dart'
    deferred as quotation_detail;
import '../screens/shipments/shipment_list_screen.dart' deferred as shipments;
import '../screens/shipments/create_shipment_screen.dart'
    deferred as shipment_create;
import '../screens/shipments/shipment_detail_screen.dart'
    deferred as shipment_detail;
import '../screens/expenses/expense_list_screen.dart' deferred as expenses;
import '../screens/expenses/expense_editor_screen.dart'
    deferred as expense_edit;
import '../screens/register/register_session_detail_screen.dart'
    deferred as register_detail;
import '../screens/credit/who_owes_screen.dart' deferred as credit;
import '../screens/reports/vendor_scorecard_screen.dart'
    deferred as vendor_scorecard;
import '../screens/commissions/commission_plan_list_screen.dart'
    deferred as commission_plans;
import '../screens/commissions/commission_plan_editor_screen.dart'
    deferred as commission_plan_edit;
import '../screens/commissions/commission_statement_screen.dart'
    deferred as commission_statement;
import '../screens/budgets/budget_list_screen.dart' deferred as budgets;
import '../screens/budgets/budget_editor_screen.dart' deferred as budget_edit;
import '../screens/budgets/budget_detail_screen.dart' deferred as budget_detail;
import '../screens/service/service_job_list_screen.dart'
    deferred as service_jobs;
import '../screens/service/create_service_job_screen.dart'
    deferred as service_job_create;
import '../screens/service/service_job_detail_screen.dart'
    deferred as service_job_detail;
import '../screens/jobwork/job_work_list_screen.dart' deferred as job_work;
import '../screens/jobwork/create_job_work_screen.dart'
    deferred as job_work_create;
import '../screens/jobwork/job_work_detail_screen.dart'
    deferred as job_work_detail;
import '../models/bom_model.dart';
import '../models/transfer_order_model.dart';
import '../models/requisition_model.dart';
import '../models/recurring_invoice_model.dart';
import '../models/price_list_model.dart';
import '../models/landed_cost_model.dart';
import '../models/quotation_model.dart';
import '../models/expense_model.dart';
import '../models/commission_plan_model.dart';
import '../models/budget_model.dart';
import '../models/serial_model.dart';
import '../models/job_work_model.dart';

/// A single, shared page transition for every pushed route: the incoming page
/// fades in while settling from scale 0.98 -> 1.0 and Offset(0, 0.025) -> zero.
/// Uses `animation.drive(...)` so no CurvedAnimation listener leaks on rebuild.
/// Honors reduce-motion by rendering the page instantly.
PageRouteBuilder _slideRoute(RouteSettings settings, Widget page) {
  return PageRouteBuilder(
    settings: settings,
    pageBuilder: (context, animation, secondaryAnimation) => withPane(
      _asksBeforeLeaving.contains(settings.name)
          ? TypedGuard(child: page)
          : page,
    ),
    transitionDuration: kSlideTransitionDuration,
    reverseTransitionDuration: const Duration(milliseconds: 190),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      if (reduceMotion(context)) return child;
      final curve = CurveTween(curve: kSlideTransitionCurve);
      final opacity = animation.drive(curve);
      final slide = animation.drive(
        Tween<Offset>(
          begin: const Offset(0, 0.025),
          end: Offset.zero,
        ).chain(curve),
      );
      final scale = animation.drive(
        Tween<double>(begin: 0.98, end: 1.0).chain(curve),
      );
      return FadeTransition(
        opacity: opacity,
        child: SlideTransition(
          position: slide,
          child: ScaleTransition(scale: scale, child: child),
        ),
      );
    },
  );
}

// --- Duplicate-navigation guard --------------------------------------------
// Rapid double taps — and widgets that accidentally fire a push twice — used to
// stack identical pages on top of each other, so going back "fumbled" through
// duplicate copies of the same screen. We debounce by route name + arguments:
// an identical destination requested again within this short window is ignored.
// Genuinely different destinations (or the same one a moment later) are never
// affected. Tab switches don't go through here, so they're unaffected.
String? _lastNavSignature;
DateTime? _lastNavAt;
const Duration _kDuplicateNavWindow = Duration(milliseconds: 600);

bool _isDuplicateNavigation(RouteSettings settings) {
  final signature = '${settings.name}#${settings.arguments?.hashCode ?? 0}';
  final now = DateTime.now();
  final isDuplicate =
      signature == _lastNavSignature &&
      _lastNavAt != null &&
      now.difference(_lastNavAt!) < _kDuplicateNavWindow;
  _lastNavSignature = signature;
  _lastNavAt = now;
  return isDuplicate;
}

/// The shelves at one of their views: "companies", "places".
/// The page for goods that came, also behind the addresses it had before.
Widget _goodsIn([
  GoodsInStart start = const GoodsInStart(),
  BillOnPhoto? photo,
]) => DeferredLibraryLoader(
  loadLibrary: goods_in.loadLibrary,
  builder: (_) => goods_in.GoodsInScreen(start: start, photo: photo),
);

PageRouteBuilder _shelves(RouteSettings settings) => _slideRoute(
  settings,
  DeferredLibraryLoader(
    loadLibrary: shelves_scr.loadLibrary,
    builder: (_) => shelves_scr.ShelvesScreen(
      view: shelves_scr.ShelvesView.named(settings.arguments),
    ),
  ),
);

/// The lists for suppliers, or straight to adding something to one.
PageRouteBuilder _toBuy(RouteSettings settings, {bool adding = false}) =>
    _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: to_buy.loadLibrary,
        builder: (_) => to_buy.ToBuyScreen(adding: adding),
      ),
    );

/// An invisible, instantly self-removing route used to swallow a duplicate
/// navigation. Returning `null` from [onGenerateRoute] is unsafe (it crashes
/// `pushNamed`), so instead we push a transparent route that removes itself on
/// the next frame — the user never sees it and the current page stays put.
Route<dynamic> _noopRoute(RouteSettings settings) {
  return PageRouteBuilder(
    settings: settings,
    opaque: false,
    barrierColor: Colors.transparent,
    transitionDuration: Duration.zero,
    reverseTransitionDuration: Duration.zero,
    pageBuilder: (ctx, _, _) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final route = ModalRoute.of(ctx);
        if (ctx.mounted && route != null && route.isActive) {
          Navigator.of(ctx).removeRoute(route);
        }
      });
      return const SizedBox.shrink();
    },
  );
}

/// Lightweight placeholder shown while a deferred library chunk is loading.
/// Uses only colors that are resolved from the current theme — no blocking work.

Route<dynamic>? onGenerateRoute(RouteSettings settings, BuildContext context) {
  // No auth guard here on purpose: [AuthWrapper] is the single global gate for
  // authentication (the app shell is only shown when signed in, and startup is
  // always routed through it via onGenerateInitialRoutes). Re-checking
  // isLoggedIn while generating each route is not only redundant, it actively
  // breaks navigation: the auth stream briefly flips currentUser to null while
  // it re-fetches user data (token refresh / cold start), and any page pushed
  // during that window would get replaced by a static Landing page that never
  // recovers -- i.e. the user gets "thrown out" mid-session.

  // Swallow accidental duplicate pushes (double taps / double-fired handlers)
  // so identical screens don't stack up and back navigation stays predictable.
  if (_isDuplicateNavigation(settings)) {
    return _noopRoute(settings);
  }
  return routeFor(settings, context);
}

/// Gives [page] room for a record beside it, see [openRecord].
Widget withPane(Widget page) => Builder(
  builder: (context) => RecordPaneHost(
    routeFor: (settings) => routeFor(settings, context),
    wholePage: _wholePages.contains,
    child: page,
  ),
);

/// Pages with lines of goods to type, or a sheet of paper to look at. In a pane
/// they would be cramped, so they open over the whole page.
const _wholePages = {
  AppRoutes.goodsIn,
  AppRoutes.createInvoice,
  AppRoutes.createSalesOrder,
  AppRoutes.createReturn,
  AppRoutes.quotationEditor,
  AppRoutes.createShipment,
  AppRoutes.createTransferOrder,
  AppRoutes.stockTransfer,
  AppRoutes.bringGoods,
  AppRoutes.stockHold,
  AppRoutes.createRequisition,
  AppRoutes.landedCostEditor,
  AppRoutes.recurringInvoiceEditor,
  AppRoutes.priceListEditor,
  AppRoutes.bomEditor,
  AppRoutes.createJobWork,
  AppRoutes.stockTakeCount,
  AppRoutes.labelPrint,
  AppRoutes.roleEditor,
  AppRoutes.fastPos,
  AppRoutes.barcodeScanner,
  AppRoutes.categories,
  AppRoutes.bulkEdit,
  AppRoutes.changePrices,
  AppRoutes.customerStatement,
  AppRoutes.vendorStatement,
};

/// Forms without a question of their own before typed work is lost.
const _asksBeforeLeaving = {
  AppRoutes.addCustomer,
  AppRoutes.editCustomer,
  AppRoutes.addBatch,
  AppRoutes.bomEditor,
  AppRoutes.budgetEditor,
  AppRoutes.commissionPlanEditor,
  AppRoutes.createJobWork,
  AppRoutes.createRequisition,
  AppRoutes.createReturn,
  AppRoutes.createSalesOrder,
  AppRoutes.createServiceJob,
  AppRoutes.createShipment,
  AppRoutes.expenseEditor,
  AppRoutes.landedCostEditor,
  AppRoutes.priceListEditor,
  AppRoutes.quotationEditor,
  AppRoutes.recurringInvoiceEditor,
  AppRoutes.roleEditor,
  AppRoutes.variantGenerator,
};

/// The page at the address in [settings].
Route<dynamic>? routeFor(RouteSettings settings, BuildContext context) {
  LastOpened.instance.opened(settings.name, settings.arguments);
  return switch (settings.name) {
    AppRoutes.landing => MaterialPageRoute(
      settings: settings,
      builder: (_) => const LandingScreen(),
    ),
    AppRoutes.login => _slideRoute(settings, const LoginScreen()),
    AppRoutes.register => _slideRoute(settings, const RegisterScreen()),
    AppRoutes.openWithKey => _slideRoute(
      settings,
      KeyScreen(
        number: settings.arguments is String
            ? settings.arguments as String
            : null,
      ),
    ),
    AppRoutes.home => MaterialPageRoute(
      settings: settings,
      builder: (_) => const HomeScreen(),
    ),

    // -- Products --
    AppRoutes.productList => _slideRoute(
      settings,
      ProductListScreen(picking: settings.arguments == WhichProducts.pickSome),
    ),
    AppRoutes.addProduct => () {
      final args = settings.arguments;
      return _slideRoute(
        settings,
        AddEditProductScreen(
          product: args is ProductModel ? args : null,
          initialBarcode: args is String ? args : null,
        ),
      );
    }(),
    AppRoutes.editProduct => () {
      final product = settings.arguments as ProductModel?;
      return product == null
          ? _slideRoute(settings, const ProductListScreen())
          : _slideRoute(settings, AddEditProductScreen(product: product));
    }(),
    AppRoutes.productDetail => () {
      final product = settings.arguments as ProductModel?;
      return product == null
          ? _slideRoute(settings, const ProductListScreen())
          : _slideRoute(settings, ProductDetailScreen(product: product));
    }(),
    AppRoutes.productTidy => _slideRoute(settings, const ProductTidyScreen()),
    AppRoutes.changePrices => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: change_prices.loadLibrary,
        builder: (_) => change_prices.ChangePricesScreen(
          productIds: settings.arguments is Set<String>
              ? settings.arguments! as Set<String>
              : const {},
        ),
      ),
    ),
    AppRoutes.categories => _shelves(settings),
    AppRoutes.whereIsIt => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: where_scr.loadLibrary,
        builder: (_) => where_scr.WhereIsItScreen(),
      ),
    ),

    // -- Stock --
    AppRoutes.goodsIn => _slideRoute(
      settings,
      _goodsIn(
        switch (settings.arguments) {
          final GoodsInStart start => start,
          _ => const GoodsInStart(),
        },
        switch (settings.arguments) {
          final BillOnPhoto photo => photo,
          _ => null,
        },
      ),
    ),
    AppRoutes.goodsCame => _slideRoute(
      settings,
      withPane(
        DeferredLibraryLoader(
          loadLibrary: deliveries.loadLibrary,
          builder: (_) => deliveries.DeliveriesScreen(
            openId: switch (settings.arguments) {
              final String id => id,
              _ => '',
            },
          ),
        ),
      ),
    ),
    // The old address of one thing. A product opens its number at once.
    AppRoutes.stockIn => _slideRoute(
      settings,
      _goodsIn(switch (settings.arguments) {
        final ProductModel product => GoodsInStart(productIds: [product.id]),
        _ => const GoodsInStart(),
      }),
    ),
    AppRoutes.billReview => _slideRoute(settings, _goodsIn()),
    AppRoutes.stockOut => _slideRoute(
      settings,
      StockOutScreen(
        product: settings.arguments is ProductModel
            ? settings.arguments as ProductModel
            : null,
      ),
    ),
    AppRoutes.damageReport => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: stock_damage.loadLibrary,
        builder: (_) => stock_damage.DamageReportScreen(
          product: settings.arguments as ProductModel?,
        ),
      ),
    ),
    // One page for one thing and for a whole load. It opens with a product in it,
    // or with a parcel that is packed already.
    AppRoutes.stockTransfer || AppRoutes.createTransferOrder => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: send_parcel.loadLibrary,
        builder: (_) => send_parcel.SendParcelScreen(
          product: switch (settings.arguments) {
            final ProductModel product => product,
            _ => null,
          },
          parcel: switch (settings.arguments) {
            final TransferOrderModel parcel => parcel,
            _ => null,
          },
          start: switch (settings.arguments) {
            final ParcelStart start => start,
            _ => null,
          },
        ),
      ),
    ),
    AppRoutes.lowStock => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: low_stock_scr.loadLibrary,
        builder: (_) => low_stock_scr.LowStockScreen(),
      ),
    ),
    AppRoutes.stockAdjustment => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: stock_adjust.loadLibrary,
        builder: (_) => stock_adjust.StockAdjustmentScreen(
          product: settings.arguments as ProductModel?,
        ),
      ),
    ),
    AppRoutes.stockHold => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: tie_slip.loadLibrary,
        builder: (_) => tie_slip.TieSlipScreen(
          product: switch (settings.arguments) {
            final ProductModel product => product,
            _ => null,
          },
          start: switch (settings.arguments) {
            final TieStart start => start,
            _ => null,
          },
        ),
      ),
    ),
    // What is kept, and what to do with it, are one page. From a product it opens
    // with the slips that product is on.
    AppRoutes.stockHolds || AppRoutes.stockRelease => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: kept_aside.loadLibrary,
        builder: (_) => kept_aside.KeptAsideScreen(
          product: switch (settings.arguments) {
            final ProductModel product => product.id,
            _ => '',
          },
        ),
      ),
    ),
    AppRoutes.nameSlip => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: slip_page.loadLibrary,
        builder: (_) => slip_page.SlipScreen(
          slipId: switch (settings.arguments) {
            final String id => id,
            _ => '',
          },
        ),
      ),
    ),
    AppRoutes.transactionHistory => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: tx_history.loadLibrary,
        builder: (_) => tx_history.TransactionHistoryScreen(),
      ),
    ),

    // Deferred: brings the camera with it, for a job done a few times a year.
    AppRoutes.shopScan => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: shop_scan.loadLibrary,
        builder: (_) => shop_scan.ShopScanScreen(),
      ),
    ),

    // -- Excel --
    // Deferred: these pull in the `excel` and `file_picker` packages, which
    // are dead weight for the majority of sessions that never import a sheet.
    AppRoutes.excelImport => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: bring_list.loadLibrary,
        builder: (_) => bring_list.BringListScreen(),
      ),
    ),
    AppRoutes.excelExport => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: excel_export.loadLibrary,
        builder: (_) => excel_export.ExcelExportScreen(),
      ),
    ),
    AppRoutes.excelUpdate => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: bring_list.loadLibrary,
        builder: (_) => bring_list.BringListScreen(),
      ),
    ),

    // -- Users --
    AppRoutes.userManagement => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: people.loadLibrary,
        builder: (_) => people.PeopleScreen(),
      ),
    ),
    AppRoutes.giveKey => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: give_key.loadLibrary,
        builder: (_) => give_key.GiveKeyScreen(),
      ),
    ),
    AppRoutes.staffPermissions => _slideRoute(
      settings,
      // "Special permissions" was a page of its own at this address. Without a
      // person it is the list of people now.
      settings.arguments is String
          ? DeferredLibraryLoader(
              loadLibrary: person.loadLibrary,
              builder: (_) =>
                  person.PersonScreen(uid: settings.arguments as String),
            )
          : DeferredLibraryLoader(
              loadLibrary: people.loadLibrary,
              builder: (_) => people.PeopleScreen(),
            ),
    ),

    // -- Reports (deferred) --
    AppRoutes.reports => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: reports.loadLibrary,
        builder: (_) => reports.ReportsScreen(isTab: false),
      ),
    ),
    AppRoutes.dashboard => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: dashboard.loadLibrary,
        builder: (_) => dashboard.DashboardScreen(),
      ),
    ),
    AppRoutes.damageHistory => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: reports_damage.loadLibrary,
        builder: (_) => reports_damage.DamageHistoryScreen(),
      ),
    ),
    AppRoutes.salesBy => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: reports_by.loadLibrary,
        builder: (_) => reports_by.SalesByScreen(
          by: settings.arguments is String ? settings.arguments as String : '',
        ),
      ),
    ),
    AppRoutes.profitLoss => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: reports_pl.loadLibrary,
        builder: (_) => reports_pl.ProfitLossScreen(),
      ),
    ),
    AppRoutes.abcAnalysis => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: reports_abc.loadLibrary,
        builder: (_) => reports_abc.AbcAnalysisScreen(),
      ),
    ),
    AppRoutes.valuationTrends => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: reports_val.loadLibrary,
        builder: (_) => reports_val.ValuationTrendsScreen(),
      ),
    ),
    AppRoutes.priceHistory => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: what_changed.loadLibrary,
        builder: (_) => what_changed.WhatChangedScreen(),
      ),
    ),

    // -- Vendors --
    AppRoutes.vendors => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: vendor_list.loadLibrary,
        builder: (_) => vendor_list.VendorListScreen(),
      ),
    ),
    AppRoutes.addVendor => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: vendor_edit.loadLibrary,
        builder: (_) => vendor_edit.AddEditVendorScreen(),
      ),
    ),
    AppRoutes.editVendor => () {
      final vendor = settings.arguments as VendorModel?;
      return vendor == null
          ? _slideRoute(
              settings,
              DeferredLibraryLoader(
                loadLibrary: vendor_list.loadLibrary,
                builder: (_) => vendor_list.VendorListScreen(),
              ),
            )
          : _slideRoute(
              settings,
              DeferredLibraryLoader(
                loadLibrary: vendor_edit.loadLibrary,
                builder: (_) => vendor_edit.AddEditVendorScreen(vendor: vendor),
              ),
            );
    }(),
    AppRoutes.vendorDetail => () {
      final vendor = settings.arguments as VendorModel?;
      return vendor == null
          ? _slideRoute(
              settings,
              DeferredLibraryLoader(
                loadLibrary: vendor_list.loadLibrary,
                builder: (_) => vendor_list.VendorListScreen(),
              ),
            )
          : _slideRoute(
              settings,
              DeferredLibraryLoader(
                loadLibrary: vendor_detail.loadLibrary,
                builder: (_) =>
                    vendor_detail.VendorDetailScreen(vendor: vendor),
              ),
            );
    }(),
    AppRoutes.vendorKhata => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: vendor_khata.loadLibrary,
        builder: (_) => vendor_khata.SupplierKhataScreen(
          vendorId: settings.arguments as String? ?? '',
        ),
      ),
    ),
    AppRoutes.giveBack => _slideRoute(settings, switch (settings.arguments) {
      final String supplier when supplier.isNotEmpty => DeferredLibraryLoader(
        loadLibrary: give_back.loadLibrary,
        builder: (_) => give_back.GiveBackScreen(supplierId: supplier),
      ),
      // Opened by its address there is nobody to give anything to.
      _ => DeferredLibraryLoader(
        loadLibrary: returns_list.loadLibrary,
        builder: (_) => returns_list.ReturnsListScreen(),
      ),
    }),

    // -- Legal (public) --
    AppRoutes.privacyPolicy => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: legal_privacy.loadLibrary,
        builder: (_) => legal_privacy.PrivacyPolicyScreen(),
      ),
    ),
    AppRoutes.terms => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: legal_terms.loadLibrary,
        builder: (_) => legal_terms.TermsScreen(),
      ),
    ),
    AppRoutes.support => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: legal_support.loadLibrary,
        builder: (_) => legal_support.SupportScreen(),
      ),
    ),
    AppRoutes.dataDeletion => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: legal_deletion.loadLibrary,
        builder: (_) => legal_deletion.DataDeletionScreen(),
      ),
    ),

    // -- Orders --
    AppRoutes.purchaseOrders ||
    AppRoutes.reorderSuggestions => _toBuy(settings),
    AppRoutes.createPurchaseOrder => _toBuy(settings, adding: true),
    AppRoutes.buySlip => () {
      final supplier = settings.arguments;
      return supplier is! String || supplier.isEmpty
          ? _toBuy(settings)
          : _slideRoute(
              settings,
              DeferredLibraryLoader(
                loadLibrary: slip.loadLibrary,
                builder: (_) => slip.SlipScreen(supplierId: supplier),
              ),
            );
    }(),
    AppRoutes.sentLists => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: po_list.loadLibrary,
        builder: (_) => po_list.PurchaseOrderListScreen(),
      ),
    ),
    AppRoutes.purchaseOrderDetail => () {
      final poId = settings.arguments as String?;
      return poId == null
          ? _toBuy(settings)
          : _slideRoute(
              settings,
              DeferredLibraryLoader(
                loadLibrary: sent_list.loadLibrary,
                builder: (_) => sent_list.SentListScreen(orderId: poId),
              ),
            );
    }(),
    AppRoutes.supplierAnswer => () {
      final order = settings.arguments;
      return order is! String || order.isEmpty
          ? _toBuy(settings)
          : _slideRoute(
              settings,
              DeferredLibraryLoader(
                loadLibrary: supplier_answer.loadLibrary,
                builder: (_) => supplier_answer.AnswerScreen(orderId: order),
              ),
            );
    }(),
    AppRoutes.salesOrders => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: so_list.loadLibrary,
        builder: (_) => so_list.SalesOrderListScreen(),
      ),
    ),
    AppRoutes.createSalesOrder => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: so_create.loadLibrary,
        builder: (_) => so_create.CreateSalesOrderScreen(),
      ),
    ),
    AppRoutes.salesOrderDetail => () {
      final soId = settings.arguments as String?;
      return soId == null
          ? _slideRoute(
              settings,
              DeferredLibraryLoader(
                loadLibrary: so_list.loadLibrary,
                builder: (_) => so_list.SalesOrderListScreen(),
              ),
            )
          : _slideRoute(
              settings,
              DeferredLibraryLoader(
                loadLibrary: so_detail.loadLibrary,
                builder: (_) => so_detail.SalesOrderDetailScreen(orderId: soId),
              ),
            );
    }(),

    // -- Returns --
    AppRoutes.returns => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: returns_list.loadLibrary,
        builder: (_) => returns_list.ReturnsListScreen(),
      ),
    ),
    AppRoutes.createReturn => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: returns_create.loadLibrary,
        builder: (_) => returns_create.CreateReturnScreen(),
      ),
    ),
    AppRoutes.returnDetail => () {
      final retId = settings.arguments as String?;
      return retId == null
          ? _slideRoute(
              settings,
              DeferredLibraryLoader(
                loadLibrary: returns_list.loadLibrary,
                builder: (_) => returns_list.ReturnsListScreen(),
              ),
            )
          : _slideRoute(
              settings,
              DeferredLibraryLoader(
                loadLibrary: returns_detail.loadLibrary,
                builder: (_) =>
                    returns_detail.ReturnDetailScreen(returnId: retId),
              ),
            );
    }(),

    // -- Customers --
    AppRoutes.customers => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: customer_list.loadLibrary,
        builder: (_) => customer_list.CustomerListScreen(),
      ),
    ),
    AppRoutes.addCustomer => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: customer_edit.loadLibrary,
        builder: (_) => customer_edit.AddEditCustomerScreen(),
      ),
    ),
    AppRoutes.editCustomer => () {
      final customer = settings.arguments as CustomerModel?;
      return customer == null
          ? _slideRoute(
              settings,
              DeferredLibraryLoader(
                loadLibrary: customer_list.loadLibrary,
                builder: (_) => customer_list.CustomerListScreen(),
              ),
            )
          : _slideRoute(
              settings,
              DeferredLibraryLoader(
                loadLibrary: customer_edit.loadLibrary,
                builder: (_) =>
                    customer_edit.AddEditCustomerScreen(customer: customer),
              ),
            );
    }(),
    AppRoutes.customerDetail => () {
      final customerId = settings.arguments as String?;
      return customerId == null
          ? _slideRoute(
              settings,
              DeferredLibraryLoader(
                loadLibrary: customer_list.loadLibrary,
                builder: (_) => customer_list.CustomerListScreen(),
              ),
            )
          : _slideRoute(
              settings,
              DeferredLibraryLoader(
                loadLibrary: customer_detail.loadLibrary,
                builder: (_) => customer_detail.CustomerDetailScreen(
                  customerId: customerId,
                ),
              ),
            );
    }(),

    // -- Scanner & Batches --
    AppRoutes.barcodeScanner => () {
      final scanArgs = settings.arguments;
      final captureOnly =
          scanArgs is BarcodeScannerArgs && scanArgs.captureOnly;
      // Deferred: carries the `mobile_scanner` package.
      return _slideRoute(
        settings,
        DeferredLibraryLoader(
          loadLibrary: scanner.loadLibrary,
          builder: (_) =>
              scanner.BarcodeScannerScreen(captureOnly: captureOnly),
        ),
      );
    }(),
    AppRoutes.batches => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: batch_list.loadLibrary,
        builder: (_) => batch_list.BatchListScreen(),
      ),
    ),
    AppRoutes.addBatch => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: batch_add.loadLibrary,
        builder: (_) => batch_add.AddBatchScreen(),
      ),
    ),
    AppRoutes.expiryAlerts => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: expiry_alerts.loadLibrary,
        builder: (_) => expiry_alerts.ExpiryAlertsScreen(),
      ),
    ),

    // -- Inventory --
    AppRoutes.stockForecast => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: forecast.loadLibrary,
        builder: (_) => forecast.StockForecastScreen(),
      ),
    ),
    AppRoutes.stockTakes => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: stock_take_list.loadLibrary,
        builder: (_) => stock_take_list.StockTakeListScreen(),
      ),
    ),
    AppRoutes.createStockTake => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: stock_take_create.loadLibrary,
        builder: (_) => stock_take_create.CreateStockTakeScreen(),
      ),
    ),
    AppRoutes.stockTakeCount => () {
      final st = settings.arguments as StockTakeModel?;
      return st == null
          ? _slideRoute(
              settings,
              DeferredLibraryLoader(
                loadLibrary: stock_take_list.loadLibrary,
                builder: (_) => stock_take_list.StockTakeListScreen(),
              ),
            )
          : _slideRoute(
              settings,
              DeferredLibraryLoader(
                loadLibrary: stock_take_count.loadLibrary,
                builder: (_) =>
                    stock_take_count.StockTakeCountScreen(stockTake: st),
              ),
            );
    }(),

    // -- Audit & Notifications --
    AppRoutes.auditLog => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: audit_log.loadLibrary,
        builder: (_) => audit_log.AuditLogScreen(),
      ),
    ),
    AppRoutes.notifications => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: notifs.loadLibrary,
        builder: (_) => notifs.NotificationsScreen(),
      ),
    ),
    AppRoutes.globalSearch => () {
      final search = DeferredLibraryLoader(
        loadLibrary: search_all.loadLibrary,
        builder: (_) => search_all.GlobalSearchScreen(),
      );
      return DeskNav.instance.menuShown
          ? searchWindow(settings, search)
          : _slideRoute(settings, search);
    }(),
    AppRoutes.activityTimeline => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: tx_history.loadLibrary,
        builder: (_) => tx_history.TransactionHistoryScreen(),
      ),
    ),

    // -- Bulk (deferred) --
    AppRoutes.bulkStockIn => _slideRoute(settings, _goodsIn()),
    AppRoutes.bulkEdit => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: change_together.loadLibrary,
        builder: (_) => change_together.ChangeTogetherScreen(
          productIds: settings.arguments is Set<String>
              ? settings.arguments! as Set<String>
              : const {},
        ),
      ),
    ),

    // -- Onboarding & Company --
    AppRoutes.onboarding => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: onboarding.loadLibrary,
        builder: (_) => onboarding.OnboardingScreen(),
      ),
    ),
    AppRoutes.setupGuide => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: setup_home.loadLibrary,
        builder: (_) => PermissionGate(
          permission: AppPermissions.manageCompanySettings,
          featureName: 'Set up your shop',
          child: setup_home.SetupHomeScreen(),
        ),
      ),
    ),
    AppRoutes.setupTalk => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: setup_talk.loadLibrary,
        builder: (_) => PermissionGate(
          permission: AppPermissions.manageCompanySettings,
          featureName: 'Set up your shop',
          child: setup_talk.SetupChatScreen(
            args: settings.arguments is SetupTalkArgs
                ? settings.arguments! as SetupTalkArgs
                : const SetupTalkArgs(),
          ),
        ),
      ),
    ),
    AppRoutes.setupEverything => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: setup_everything.loadLibrary,
        builder: (_) => setup_everything.EverythingScreen(),
      ),
    ),
    AppRoutes.allFeatures => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: all_features.loadLibrary,
        builder: (_) => all_features.AllFeaturesScreen(),
      ),
    ),
    AppRoutes.companySwitcher => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: company_switch.loadLibrary,
        builder: (_) => company_switch.CompanySwitcherScreen(),
      ),
    ),

    // -- Favorites & Warehouse --
    AppRoutes.favorites => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: favorites_scr.loadLibrary,
        builder: (_) => favorites_scr.FavoritesScreen(),
      ),
    ),
    AppRoutes.warehouseZones => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: warehouse.loadLibrary,
        builder: (_) => warehouse.WarehouseZonesScreen(),
      ),
    ),

    // -- Profile & Settings --
    AppRoutes.profile => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: profile.loadLibrary,
        builder: (_) =>
            profile.ProfileScreen(focusId: settings.arguments as String?),
      ),
    ),
    AppRoutes.about => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: about.loadLibrary,
        builder: (_) => about.AboutScreen(),
      ),
    ),
    AppRoutes.help => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: help_scr.loadLibrary,
        builder: (_) => help_scr.HelpScreen(),
      ),
    ),
    AppRoutes.homeCustomization => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: home_custom.loadLibrary,
        builder: (_) => home_custom.HomeCustomizationScreen(
          focusId: settings.arguments as String?,
        ),
      ),
    ),
    AppRoutes.dataHealth => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: data_health.loadLibrary,
        builder: (_) => data_health.DataHealthScreen(),
      ),
    ),

    // -- Settings sub-pages --
    // Each takes the route argument as its focus anchor, so a settings search
    // hit opens the page already scrolled to the group it named. Deferred for
    // the same reason the Settings hub is: none of them is on a hot path.
    AppRoutes.settingsAppearance => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: settings_appearance.loadLibrary,
        builder: (_) => settings_appearance.SettingsAppearanceScreen(
          focusId: settings.arguments as String?,
        ),
      ),
    ),
    AppRoutes.settingsFeatures => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: settings_features.loadLibrary,
        builder: (_) => settings_features.SettingsFeaturesScreen(
          focusId: settings.arguments as String?,
        ),
      ),
    ),
    // Links from before the lists of companies and places were shelves.
    AppRoutes.settingsCatalog
        when const {'companies', 'locations'}.contains(settings.arguments) =>
      _shelves(settings),
    AppRoutes.settingsCatalog => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: settings_catalog_scr.loadLibrary,
        builder: (_) => settings_catalog_scr.SettingsCatalogScreen(
          focusId: settings.arguments as String?,
        ),
      ),
    ),
    AppRoutes.unitConversions => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: unit_conversions.loadLibrary,
        builder: (_) => unit_conversions.UnitConversionsScreen(),
      ),
    ),
    AppRoutes.settingsTeam => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: settings_leaf.loadLibrary,
        builder: (_) => settings_leaf.SettingsTeamScreen(
          focusId: settings.arguments as String?,
        ),
      ),
    ),
    AppRoutes.settingsData => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: settings_leaf.loadLibrary,
        builder: (_) => settings_leaf.SettingsDataScreen(
          focusId: settings.arguments as String?,
        ),
      ),
    ),
    AppRoutes.settingsHelp => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: settings_leaf.loadLibrary,
        builder: (_) => settings_leaf.SettingsHelpScreen(
          focusId: settings.arguments as String?,
        ),
      ),
    ),
    AppRoutes.notificationSettings => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: notification_settings.loadLibrary,
        builder: (_) => notification_settings.NotificationSettingsScreen(
          focusId: settings.arguments as String?,
        ),
      ),
    ),
    AppRoutes.planFeatures => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: plan_features.loadLibrary,
        builder: (_) => plan_features.PlanFeaturesScreen(),
      ),
    ),

    // -- Super admin (cross-tenant; gated by SuperAdminProvider + rules) --
    AppRoutes.superAdmin => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: super_admin_shell.loadLibrary,
        builder: (_) => super_admin_shell.SuperAdminShell(),
      ),
    ),
    // Nullable cast with a fallback, like every other argument-taking route
    // here. These two cast to non-nullable, so a push with no arguments —
    // including the unknown-route and deep-link recovery paths — threw a
    // TypeError during route *generation* instead of degrading to a list.
    AppRoutes.superAdminCompany => () {
      final company = settings.arguments as CompanyModel?;
      return company == null
          ? _slideRoute(
              settings,
              DeferredLibraryLoader(
                loadLibrary: super_admin_shell.loadLibrary,
                builder: (_) => super_admin_shell.SuperAdminShell(),
              ),
            )
          : _slideRoute(
              settings,
              DeferredLibraryLoader(
                loadLibrary: super_admin_company.loadLibrary,
                builder: (_) => super_admin_company.SuperAdminCompanyScreen(
                  company: company,
                ),
              ),
            );
    }(),
    AppRoutes.aging || AppRoutes.creditControl => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: credit.loadLibrary,
        builder: (_) => credit.WhoOwesScreen(),
      ),
    ),
    AppRoutes.paymentsLedger => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: day_book.loadLibrary,
        builder: (_) =>
            day_book.DayBookHome(view: day_book.DayBookView.payments),
      ),
    ),
    AppRoutes.stockLedger => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: stock_ledger.loadLibrary,
        builder: (_) => stock_ledger.StockLedgerScreen(
          initialProduct: settings.arguments as ProductModel?,
        ),
      ),
    ),
    AppRoutes.settings => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: settings_scr.loadLibrary,
        builder: (_) => settings_scr.SettingsScreen(
          initialSection: settings.arguments as String?,
        ),
      ),
    ),

    // -- Roles --
    AppRoutes.roles => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: jobs.loadLibrary,
        builder: (_) => jobs.JobsScreen(),
      ),
    ),
    AppRoutes.roleEditor => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: job.loadLibrary,
        builder: (_) => job.JobScreen(role: settings.arguments as RoleModel?),
      ),
    ),

    // -- Billing (deferred) --
    AppRoutes.invoices => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: billing_list.loadLibrary,
        builder: (_) => billing_list.InvoiceListScreen(),
      ),
    ),
    AppRoutes.createInvoice => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: billing_create.loadLibrary,
        builder: (_) =>
            billing_create.CreateInvoiceScreen.from(settings.arguments),
      ),
    ),
    AppRoutes.invoiceDetail => () {
      final invoiceId = settings.arguments as String?;
      if (invoiceId == null) {
        return _slideRoute(
          settings,
          DeferredLibraryLoader(
            loadLibrary: billing_list.loadLibrary,
            builder: (_) => billing_list.InvoiceListScreen(),
          ),
        );
      }
      return _slideRoute(
        settings,
        DeferredLibraryLoader(
          loadLibrary: billing_detail.loadLibrary,
          builder: (_) =>
              billing_detail.InvoiceDetailRouteEntry(routeArgument: invoiceId),
        ),
      );
    }(),
    AppRoutes.billingSettings => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: billing_settings.loadLibrary,
        builder: (_) => billing_settings.BillingSettingsScreen(
          focusId: settings.arguments as String?,
        ),
      ),
    ),
    AppRoutes.billingReports => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: billing_reports.loadLibrary,
        builder: (_) => billing_reports.BillingReportsScreen(),
      ),
    ),
    AppRoutes.customerStatement => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: billing_cstmt.loadLibrary,
        builder: (_) => billing_cstmt.CustomerStatementScreen(
          customerId: settings.arguments as String?,
        ),
      ),
    ),
    AppRoutes.vendorStatement => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: billing_vstmt.loadLibrary,
        builder: (_) => billing_vstmt.VendorStatementScreen(
          vendorId: settings.arguments as String?,
        ),
      ),
    ),
    AppRoutes.fastPos => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: pos.loadLibrary,
        builder: (_) => pos.FastPosScreen(),
      ),
    ),

    // -- Manufacturing & assembly --
    AppRoutes.boms => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: boms.loadLibrary,
        builder: (_) => boms.BomListScreen(),
      ),
    ),
    AppRoutes.bomEditor => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: bom_edit.loadLibrary,
        builder: (_) =>
            bom_edit.BomEditorScreen(bom: settings.arguments as BomModel?),
      ),
    ),

    // -- Serial numbers --
    AppRoutes.serials => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: serials.loadLibrary,
        builder: (_) => serials.SerialRegisterScreen(),
      ),
    ),

    // -- Transfer orders --
    AppRoutes.transferOrders => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: parcels.loadLibrary,
        builder: (_) => parcels.ParcelListScreen(),
      ),
    ),
    AppRoutes.bringGoods => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: bring_scr.loadLibrary,
        builder: (_) => bring_scr.BringScreen(
          start: switch (settings.arguments) {
            final BringStart start => start,
            _ => null,
          },
        ),
      ),
    ),
    // Detail screens take an id and re-read the live document: pushing the
    // model itself would render a copy that a dispatch or receipt elsewhere has
    // already made stale.
    AppRoutes.transferOrderDetail => () {
      final order = settings.arguments;
      final id = order is TransferOrderModel
          ? order.id
          : (order is String ? order : '');
      return _slideRoute(
        settings,
        DeferredLibraryLoader(
          loadLibrary: parcel_page.loadLibrary,
          builder: (_) => parcel_page.ParcelScreen(parcelId: id),
        ),
      );
    }(),

    // -- Requisitions --
    AppRoutes.requisitions => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: requisitions.loadLibrary,
        builder: (_) => requisitions.RequisitionListScreen(),
      ),
    ),
    AppRoutes.createRequisition => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: requisition_create.loadLibrary,
        builder: (_) => requisition_create.CreateRequisitionScreen(
          requisition: settings.arguments as RequisitionModel?,
        ),
      ),
    ),
    AppRoutes.requisitionDetail => () {
      final requisition = settings.arguments;
      final id = requisition is RequisitionModel
          ? requisition.id
          : (requisition is String ? requisition : '');
      return _slideRoute(
        settings,
        DeferredLibraryLoader(
          loadLibrary: requisition_detail.loadLibrary,
          builder: (_) =>
              requisition_detail.RequisitionDetailScreen(requisitionId: id),
        ),
      );
    }(),

    // -- Reports --
    AppRoutes.taxSummary => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: tax_summary.loadLibrary,
        builder: (_) => tax_summary.TaxSummaryScreen(),
      ),
    ),
    AppRoutes.deadStock => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: dead_stock.loadLibrary,
        builder: (_) => dead_stock.DeadStockScreen(),
      ),
    ),
    AppRoutes.closeDay => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: close_day.loadLibrary,
        builder: (_) => close_day.CloseDayScreen(),
      ),
    ),
    AppRoutes.dayBook => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: day_book.loadLibrary,
        builder: (_) => day_book.DayBookHome(),
      ),
    ),
    AppRoutes.variantGenerator => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: variant_gen.loadLibrary,
        builder: (_) => variant_gen.VariantGeneratorScreen(),
      ),
    ),

    // -- Billing schedules --
    AppRoutes.recurringInvoices => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: recurring_list.loadLibrary,
        builder: (_) => recurring_list.RecurringInvoiceListScreen(),
      ),
    ),
    AppRoutes.recurringInvoiceEditor => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: recurring_edit.loadLibrary,
        builder: (_) => recurring_edit.RecurringInvoiceEditorScreen(
          schedule: settings.arguments as RecurringInvoiceModel?,
        ),
      ),
    ),

    // -- Customer pricing --
    AppRoutes.priceLists => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: price_lists.loadLibrary,
        builder: (_) => price_lists.PriceListScreen(),
      ),
    ),
    AppRoutes.priceListEditor => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: price_list_edit.loadLibrary,
        builder: (_) => price_list_edit.PriceListEditorScreen(
          list: settings.arguments as PriceListModel?,
        ),
      ),
    ),

    // -- Label printing --
    AppRoutes.labelPrint => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: labels.loadLibrary,
        builder: (_) => labels.LabelPrintScreen(
          initialProducts: switch (settings.arguments) {
            final ProductModel product => [product],
            final List<ProductModel> products => products,
            _ => const [],
          },
        ),
      ),
    ),

    // -- Landed costs --
    AppRoutes.landedCosts => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: landed_costs.loadLibrary,
        builder: (_) => landed_costs.LandedCostListScreen(),
      ),
    ),
    AppRoutes.landedCostEditor => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: landed_cost_edit.loadLibrary,
        builder: (_) => landed_cost_edit.LandedCostEditorScreen(
          sheet: settings.arguments as LandedCostModel?,
        ),
      ),
    ),

    // -- Quotations --
    AppRoutes.quotations => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: quotations.loadLibrary,
        builder: (_) => quotations.QuotationListScreen(),
      ),
    ),
    AppRoutes.quotationEditor => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: quotation_edit.loadLibrary,
        builder: (_) => quotation_edit.QuotationEditorScreen(
          quotation: settings.arguments as QuotationModel?,
        ),
      ),
    ),
    // Detail screens take an id and re-read the live document: pushing the
    // model itself would render a copy that a decision made elsewhere has
    // already made stale.
    AppRoutes.quotationDetail => () {
      final argument = settings.arguments;
      final id = argument is QuotationModel
          ? argument.id
          : (argument is String ? argument : '');
      return _slideRoute(
        settings,
        DeferredLibraryLoader(
          loadLibrary: quotation_detail.loadLibrary,
          builder: (_) =>
              quotation_detail.QuotationDetailScreen(quotationId: id),
        ),
      );
    }(),

    // -- Pick, pack & ship --
    AppRoutes.shipments => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: shipments.loadLibrary,
        builder: (_) => shipments.ShipmentListScreen(),
      ),
    ),
    AppRoutes.createShipment => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: shipment_create.loadLibrary,
        builder: (_) => shipment_create.CreateShipmentScreen(
          salesOrderId: settings.arguments as String?,
        ),
      ),
    ),
    AppRoutes.shipmentDetail => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: shipment_detail.loadLibrary,
        builder: (_) => shipment_detail.ShipmentDetailScreen(
          shipmentId: settings.arguments is String
              ? settings.arguments as String
              : '',
        ),
      ),
    ),

    // -- Operating expenses --
    AppRoutes.expenses => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: expenses.loadLibrary,
        builder: (_) => expenses.ExpenseListScreen(),
      ),
    ),
    AppRoutes.expenseEditor => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: expense_edit.loadLibrary,
        builder: (_) => expense_edit.ExpenseEditorScreen(
          expense: settings.arguments as ExpenseModel?,
        ),
      ),
    ),

    // -- Register shifts --
    AppRoutes.registerSessions => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: day_book.loadLibrary,
        builder: (_) => day_book.DayBookHome(view: day_book.DayBookView.shifts),
      ),
    ),
    AppRoutes.registerSessionDetail => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: register_detail.loadLibrary,
        builder: (_) => register_detail.RegisterSessionDetailScreen(
          sessionId: settings.arguments is String
              ? settings.arguments as String
              : '',
        ),
      ),
    ),

    // -- Vendor scorecard --
    AppRoutes.vendorScorecard => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: vendor_scorecard.loadLibrary,
        builder: (_) => vendor_scorecard.VendorScorecardScreen(),
      ),
    ),

    // -- Commissions --
    AppRoutes.commissionStatement => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: commission_statement.loadLibrary,
        builder: (_) => commission_statement.CommissionStatementScreen(),
      ),
    ),
    AppRoutes.commissionPlans => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: commission_plans.loadLibrary,
        builder: (_) => commission_plans.CommissionPlanListScreen(),
      ),
    ),
    AppRoutes.commissionPlanEditor => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: commission_plan_edit.loadLibrary,
        builder: (_) => commission_plan_edit.CommissionPlanEditorScreen(
          plan: settings.arguments as CommissionPlanModel?,
        ),
      ),
    ),

    // -- Budgets --
    AppRoutes.budgets => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: budgets.loadLibrary,
        builder: (_) => budgets.BudgetListScreen(),
      ),
    ),
    AppRoutes.budgetEditor => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: budget_edit.loadLibrary,
        builder: (_) => budget_edit.BudgetEditorScreen(
          budget: settings.arguments as BudgetModel?,
        ),
      ),
    ),
    AppRoutes.budgetDetail => () {
      final argument = settings.arguments;
      final id = argument is BudgetModel
          ? argument.id
          : (argument is String ? argument : '');
      return _slideRoute(
        settings,
        DeferredLibraryLoader(
          loadLibrary: budget_detail.loadLibrary,
          builder: (_) => budget_detail.BudgetDetailScreen(budgetId: id),
        ),
      );
    }(),

    // -- Service & repairs --
    AppRoutes.serviceJobs => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: service_jobs.loadLibrary,
        builder: (_) => service_jobs.ServiceJobListScreen(),
      ),
    ),
    AppRoutes.createServiceJob => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: service_job_create.loadLibrary,
        builder: (_) => service_job_create.CreateServiceJobScreen(
          serial: settings.arguments as SerialModel?,
        ),
      ),
    ),
    AppRoutes.serviceJobDetail => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: service_job_detail.loadLibrary,
        builder: (_) => service_job_detail.ServiceJobDetailScreen(
          jobId: settings.arguments is String
              ? settings.arguments as String
              : '',
        ),
      ),
    ),

    // -- Job work (subcontracting) --
    AppRoutes.jobWork => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: job_work.loadLibrary,
        builder: (_) => job_work.JobWorkListScreen(),
      ),
    ),
    AppRoutes.createJobWork => _slideRoute(
      settings,
      DeferredLibraryLoader(
        loadLibrary: job_work_create.loadLibrary,
        builder: (_) => job_work_create.CreateJobWorkScreen(
          order: settings.arguments as JobWorkOrderModel?,
        ),
      ),
    ),
    AppRoutes.jobWorkDetail => () {
      final argument = settings.arguments;
      final id = argument is JobWorkOrderModel
          ? argument.id
          : (argument is String ? argument : '');
      return _slideRoute(
        settings,
        DeferredLibraryLoader(
          loadLibrary: job_work_detail.loadLibrary,
          builder: (_) => job_work_detail.JobWorkDetailScreen(orderId: id),
        ),
      );
    }(),

    // Unknown route: keep a signed-in user inside the app (Home) rather than
    // bouncing them out to the public Landing page. Only signed-out sessions
    // fall back to Landing.
    _ =>
      context.read<AuthProvider>().isLoggedIn
          ? MaterialPageRoute(builder: (_) => const HomeScreen())
          : MaterialPageRoute(builder: (_) => const LandingScreen()),
  };
}
