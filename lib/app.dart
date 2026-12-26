// ignore_for_file: use_build_context_synchronously
import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuth;
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'config/feature_visibility.dart';
import 'config/motion.dart';
import 'config/permissions.dart';
import 'config/router.dart' as app_router;
import 'config/routes.dart';
import 'config/theme.dart';
import 'services/notification_engine.dart';
import 'utils/currency.dart';
import 'utils/error_helpers.dart';
import 'providers/auth_provider.dart';
import 'providers/brought_lists_provider.dart';
import 'providers/product_provider.dart';
import 'providers/category_provider.dart';
import 'providers/stock_provider.dart';
import 'providers/settings_provider.dart';
import 'providers/place_work.dart';
import 'providers/vendor_provider.dart';
import 'providers/purchase_order_provider.dart';
import 'providers/sales_order_provider.dart';
import 'providers/return_provider.dart';
import 'providers/customer_provider.dart';
import 'providers/batch_provider.dart';
import 'providers/stock_take_provider.dart';
import 'providers/audit_log_provider.dart';
import 'providers/notification_provider.dart';
import 'providers/theme_provider.dart';
import 'providers/price_history_provider.dart';
import 'providers/warehouse_zone_provider.dart';
import 'providers/favorites_provider.dart';
import 'providers/home_customization_provider.dart';
import 'providers/plan_catalog_provider.dart';
import 'providers/platform_news_provider.dart';
import 'providers/super_admin_provider.dart';
import 'screens/closed/closed_screen.dart';
import 'screens/super_admin/inspection_banner.dart';
import 'screens/super_admin/super_admin_shell.dart'
    deferred as super_admin_shell;
import 'providers/billing_provider.dart';
import 'providers/billing_settings_provider.dart';
import 'providers/role_provider.dart';
import 'providers/connectivity_provider.dart';
import 'providers/pos_sync_provider.dart';
import 'providers/goods_in_provider.dart';
import 'providers/khata_provider.dart';
import 'providers/bom_provider.dart';
import 'providers/serial_provider.dart';
import 'providers/transfer_order_provider.dart';
import 'providers/requisition_provider.dart';
import 'providers/recurring_invoice_provider.dart';
import 'providers/price_list_provider.dart';
import 'providers/landed_cost_provider.dart';
import 'providers/quotation_provider.dart';
import 'providers/shipment_provider.dart';
import 'providers/slip_provider.dart';
import 'providers/expense_provider.dart';
import 'providers/register_session_provider.dart';
import 'providers/shop_day_provider.dart';
import 'providers/commission_provider.dart';
import 'providers/budget_provider.dart';
import 'providers/service_job_provider.dart';
import 'providers/job_work_provider.dart';
import 'screens/auth/opened_link.dart';
import 'screens/landing_screen.dart';
import 'screens/home_screen.dart';
import 'screens/company/company_switcher_screen.dart'
    deferred as company_switch;
import 'config/dev_emulators.dart';
import 'config/firebase_app_options.dart';
import 'config/shop_localizations.dart';
import 'services/day_end.dart';
import 'services/evening_call.dart';
import 'services/app_visit.dart';
import 'services/feature_usage.dart';
import 'services/firestore_config.dart';
import 'services/local_notification_service.dart';
import 'services/today_widget.dart';
import 'utils/hidden_amounts.dart';
import 'utils/notification_routing.dart';
import 'utils/parcel_words.dart';
import 'utils/html_splash.dart';
import 'utils/shop_bills.dart';
import 'utils/web_device.dart';
import 'widgets/brand/toy_elephant.dart';
import 'widgets/branded_splash.dart';
import 'widgets/deferred_screen_loader.dart';
import 'widgets/desk/desk_nav.dart';
import 'widgets/desk/desk_shell.dart';
import 'widgets/evening_call_row.dart' show hasEveningMessage;
import 'widgets/guide/guide_layer.dart';

/// App-wide scroll behavior tuned for a soft, "cloudy" feel that is identical
/// on every platform: iOS-style bouncy overscroll everywhere (mobile, web and
/// desktop), drag support for all pointer kinds, and no Android glow (the
/// bounce already conveys the edge, so the glow would feel inconsistent).
class SoftScrollBehavior extends MaterialScrollBehavior {
  const SoftScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => {
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.stylus,
    PointerDeviceKind.trackpad,
    PointerDeviceKind.unknown,
  };

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => child;
}

class _RootHashObserver extends NavigatorObserver {
  void _syncIfRoot(Route<dynamic>? previousRoute) {
    if (kIsWeb && (previousRoute?.isFirst ?? false)) {
      syncWebUrlHash(previousRoute?.settings.name ?? '/');
    }
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _syncIfRoot(previousRoute);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _syncIfRoot(previousRoute);
  }
}

class StockManagementApp extends StatelessWidget {
  const StockManagementApp({super.key});

  /// Lets code outside the widget tree navigate — specifically a tap on an
  /// Android tray notification, which arrives with no BuildContext of its own.
  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>();
  static final _RootHashObserver _rootHashObserver = _RootHashObserver();
  static final FeatureUsageObserver _usageObserver = FeatureUsageObserver();

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AuthProvider()),
        ChangeNotifierProvider(create: (_) => ProductProvider()),
        ChangeNotifierProvider(create: (_) => BroughtListsProvider()),
        ChangeNotifierProvider(create: (_) => CategoryProvider()),
        ChangeNotifierProvider(create: (_) => StockProvider()),
        ChangeNotifierProvider(create: (_) => PlatformNewsProvider()),
        // What is switched off in super admin reaches whoever asks the settings of the shop.
        ChangeNotifierProxyProvider<PlatformNewsProvider, SettingsProvider>(
          create: (_) => SettingsProvider(),
          update: (_, news, settings) => settings!..platformSaid(news.config),
        ),
        ChangeNotifierProvider(
          create: (context) => PlaceWork(
            settings: context.read<SettingsProvider>(),
            products: context.read<ProductProvider>(),
          ),
        ),
        ChangeNotifierProvider(create: (_) => VendorProvider()),
        ChangeNotifierProvider(create: (_) => PurchaseOrderProvider()),
        ChangeNotifierProvider(create: (_) => SalesOrderProvider()),
        ChangeNotifierProvider(create: (_) => ReturnProvider()),
        ChangeNotifierProvider(create: (_) => CustomerProvider()),
        ChangeNotifierProvider(create: (_) => BatchProvider()),
        ChangeNotifierProvider(create: (_) => StockTakeProvider()),
        ChangeNotifierProvider(create: (_) => AuditLogProvider()),
        ChangeNotifierProvider(create: (_) => NotificationProvider()),
        ChangeNotifierProvider(create: (_) => ThemeProvider()),
        ChangeNotifierProvider(create: (_) => FavoritesProvider()),
        ChangeNotifierProvider(create: (_) => PriceHistoryProvider()),
        ChangeNotifierProvider(create: (_) => WarehouseZoneProvider()),
        ChangeNotifierProvider(create: (_) => HomeCustomizationProvider()),
        ChangeNotifierProvider(create: (_) => BillingProvider()),
        ChangeNotifierProvider(create: (_) => BillingSettingsProvider()),
        ChangeNotifierProvider(create: (_) => RoleProvider()),
        ChangeNotifierProvider(create: (_) => SuperAdminProvider()),
        ChangeNotifierProvider(create: (_) => PlanCatalogProvider()),
        ChangeNotifierProvider(create: (_) => ConnectivityProvider()),
        // Created with the app, not with the counter: bills made offline have
        // to be sent from whatever screen is open when the connection returns.
        ChangeNotifierProxyProvider<ConnectivityProvider, PosSyncProvider>(
          lazy: false,
          create: (_) => PosSyncProvider(),
          update: (_, connectivity, sync) =>
              sync!..setOnline(connectivity.isOnline),
        ),
        // With the app too: money taken offline waits in the same queue.
        ChangeNotifierProxyProvider<PosSyncProvider, KhataProvider>(
          lazy: false,
          create: (_) => KhataProvider(),
          update: (_, sync, khata) => khata!..attach(sync),
        ),
        ChangeNotifierProxyProvider<PosSyncProvider, GoodsInProvider>(
          lazy: false,
          create: (_) => GoodsInProvider(),
          update: (_, sync, goods) => goods!..attach(sync),
        ),
        ChangeNotifierProvider(create: (_) => SlipProvider()),
        ChangeNotifierProvider(create: (_) => BomProvider()),
        ChangeNotifierProvider(create: (_) => SerialProvider()),
        ChangeNotifierProxyProvider<PosSyncProvider, TransferOrderProvider>(
          lazy: false,
          create: (_) => TransferOrderProvider(),
          update: (_, sync, parcels) => parcels!..attach(sync),
        ),
        ChangeNotifierProvider(create: (_) => RequisitionProvider()),
        ChangeNotifierProvider(create: (_) => RecurringInvoiceProvider()),
        ChangeNotifierProvider(create: (_) => PriceListProvider()),
        ChangeNotifierProvider(create: (_) => LandedCostProvider()),
        ChangeNotifierProvider(create: (_) => QuotationProvider()),
        ChangeNotifierProvider(create: (_) => ShipmentProvider()),
        ChangeNotifierProvider(create: (_) => ExpenseProvider()),
        ChangeNotifierProvider(create: (_) => RegisterSessionProvider()),
        ChangeNotifierProvider(create: (_) => ShopDayProvider()),
        ChangeNotifierProvider(create: (_) => CommissionProvider()),
        ChangeNotifierProvider(create: (_) => BudgetProvider()),
        ChangeNotifierProvider(create: (_) => ServiceJobProvider()),
        ChangeNotifierProvider(create: (_) => JobWorkProvider()),
      ],
      child: Consumer<ThemeProvider>(
        builder: (context, themeProvider, child) => MaterialApp(
          navigatorKey: navigatorKey,
          navigatorObservers: [
            _rootHashObserver,
            _usageObserver,
            DeskNav.instance.observer,
          ],
          title: 'SmartShelfKart',
          localizationsDelegates: const [ShopLocalizations.delegate],
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: themeProvider.themeMode,
          // Custom containers and gradients snap on rebuild; match them so
          // ElevatedButton/input fills never flash mismatched contrast mid-lerp.
          themeAnimationDuration: Duration.zero,
          scrollBehavior: const SoftScrollBehavior(),
          debugShowCheckedModeBanner: false,
          // Always boot into the AuthWrapper, ignoring any deep path the
          // browser supplies (refresh, back/forward, bookmarks). Without this,
          // Flutter web decomposes a deep URL like /orders/sales/detail into
          // segments and asks onGenerateRoute to rebuild each one — but the
          // intermediate segments aren't real routes and the page arguments
          // can't be restored, so the user was dumped onto the Landing page.
          // Booting at the AuthWrapper lets the normal auth flow decide where
          // to land (home when signed in, landing otherwise).
          onGenerateInitialRoutes: (_) => [
            MaterialPageRoute(
              settings: const RouteSettings(name: '/'),
              builder: (_) => const AuthWrapper(),
            ),
          ],
          onGenerateRoute: (settings) =>
              app_router.onGenerateRoute(settings, context),
          builder: (context, child) {
            final mediaQuery = MediaQuery.of(context);
            // 1.25x was too tight to be useful for anyone who actually needs
            // larger text. Layouts now use a 12px floor and grow vertically,
            // so 1.4x is safe; count badges opt out via TextScaler.noScaling.
            // The size chosen in Settings comes on top of the phone's own, and
            // both together stay inside what the pages can hold.
            final clampedTextScaler = TextScaler.linear(
              mediaQuery.textScaler.scale(14) /
                  14 *
                  themeProvider.textSize.factor,
            ).clamp(minScaleFactor: 0.8, maxScaleFactor: 1.4);
            return MediaQuery(
              data: mediaQuery.copyWith(textScaler: clampedTextScaler),
              // Wraps every route: while a platform admin is inspecting a
              // workspace read-only, the banner must not be navigable away.
              child: InspectionBanner(
                navigatorKey: navigatorKey,
                child: ListenableBuilder(
                  listenable: DeskNav.instance,
                  builder: (context, shell) => GuideLayer(
                    navigatorKey: navigatorKey,
                    products: () => {
                      for (final p
                          in context.read<ProductProvider>().allProducts)
                        p.id: (name: p.name, quantity: p.quantity),
                    },
                    // Not for a platform admin who looks into the shop.
                    person: () {
                      final auth = context.read<AuthProvider>();
                      return auth.isInspecting ? null : auth.currentUser?.uid;
                    },
                    // Asked once a shop is open. Before that he is nowhere, and on the
                    // web there is no database yet that could say it.
                    lives:
                        !DeskNav.instance.inShop ||
                        FeatureVisibility.watch(context).allowsId('guide'),
                    child: shell!,
                  ),
                  child: DeskShell(
                    navigatorKey: navigatorKey,
                    child: child ?? const SizedBox(),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Wrapper that checks if user is logged in and initializes providers
const _splashTitle = TextStyle(
  fontFamily: AppTheme.displayFamily,
  fontSize: 28,
  fontWeight: FontWeight.w800,
  color: Colors.white,
);

class AuthWrapper extends StatefulWidget {
  const AuthWrapper({super.key});

  @override
  State<AuthWrapper> createState() => _AuthWrapperState();
}

class _AuthWrapperState extends State<AuthWrapper>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  bool _initialized = false;
  bool _providersInitializing = false;
  String? _initError;
  String? _providerInitError;
  String? _activeCompanyId;

  /// Last company id that completed [_initializeProviders] successfully; drives rebind vs auth.
  String? _providersBoundCompanyId;
  bool _companyRebindPending = false;

  /// Delays the post-login alert scan until the data streams have landed.
  Timer? _firstScanTimer;
  Timer? _backgroundProvidersTimer;
  Future<void>? _superAdminLoad;
  Future<void>? _companySwitchLoad;
  late AnimationController _animController;
  late Animation<double> _fadeAnim;
  late Animation<double> _scaleAnim;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
    );
    _fadeAnim = CurvedAnimation(
      parent: _animController,
      curve: Curves.easeOutCubic,
    );
    _scaleAnim = Tween<double>(begin: 0.94, end: 1.0).animate(
      CurvedAnimation(parent: _animController, curve: Curves.easeOutQuart),
    );
    if (!kIsWeb) {
      _animController.forward();
    }
    if (kIsWeb) {
      // Keep the HTML splash visible until [_initialized] — hiding it on the
      // first frame exposed a duplicate Flutter loading screen underneath.
      _bootstrapWebFirebase();
    } else {
      WidgetsBinding.instance.addObserver(this);
      _setUpAlerts();
      _initializeApp();
    }
  }

  /// Connects the alert pipeline: scans raise tray notifications, and tapping
  /// one deep-links to whatever it is about.
  void _setUpAlerts() {
    final notifications = context.read<NotificationProvider>();
    notifications.onNewAlerts = LocalNotificationService.instance.showAlerts;
    LocalNotificationService.instance.initialize(onSelect: _openFromOutside);
    _endEveningWatch = EveningCall.instance.watch(
      Listenable.merge([
        context.read<BillingProvider>(),
        // Bills made without internet wait on this phone, and are sold all the same.
        context.read<PosSyncProvider>(),
        context.read<ShopDayProvider>(),
        context.read<AuthProvider>(),
        // It can be switched off in super admin.
        context.read<SettingsProvider>(),
        HiddenAmounts.instance,
      ]),
      _eveningFacts,
    );
    _endWidgetWatch = TodayWidget.instance.watch(
      Listenable.merge([
        context.read<BillingProvider>(),
        context.read<PosSyncProvider>(),
        context.read<AuthProvider>(),
        context.read<SettingsProvider>(),
      ]),
      _widgetFacts,
      onNewBill: () => _openFromOutside('new_bill|'),
    );
  }

  VoidCallback? _endEveningWatch;
  VoidCallback? _endWidgetWatch;

  TodayFacts? _widgetFacts() {
    final user = context.read<AuthProvider>().currentUser;
    if (user == null || !context.read<BillingProvider>().hasLoaded) return null;
    final vis = FeatureVisibility.read(context);
    if (!vis.allowsId('invoices') || !vis.isOpen('todayTile')) return null;
    return TodayFacts(
      bills: readShopBills(context),
      symbol: Money.symbolOf(context, listen: false),
      by: user.hasPermission(AppPermissions.viewReports) ? null : user.uid,
    );
  }

  /// Opens what somebody tapped outside the app: a message, or the button of the
  /// widget. The app may only just be starting, or ask who it is first, so this waits
  /// for half a minute until somebody stands in the shop.
  void _openFromOutside(String payload, [int tries = 60]) {
    if (!mounted) return;
    final isIn =
        _initialized &&
        DeskNav.instance.inShop &&
        context.read<AuthProvider>().currentUser != null &&
        // Where a new bill is made is known when the shop has loaded. Some people
        // never load any bills.
        (payload != 'new_bill|' ||
            context.read<BillingProvider>().hasLoaded ||
            tries < 45);
    if (isIn) return _openFromTray(payload);
    if (tries > 0) {
      Timer(
        const Duration(milliseconds: 500),
        () => _openFromOutside(payload, tries - 1),
      );
    }
  }

  EveningFacts _eveningFacts() => EveningFacts(
    bills: readShopBills(context),
    isClosed:
        context
            .read<ShopDayProvider>()
            .closingOf(dayToClose(DateTime.now()))
            ?.isClosed ??
        false,
    symbol: Money.symbolOf(context, listen: false),
    mayClose:
        context.read<AuthProvider>().currentUser != null &&
        hasEveningMessage(FeatureVisibility.read(context)),
    hidesAmounts: HiddenAmounts.instance.value,
  );

  void _openFromTray(String payload) {
    final (entityType, entityId) = NotificationRouting.decodePayload(payload);
    // The tap can arrive before the first frame, so wait for a navigator.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final navContext = StockManagementApp.navigatorKey.currentContext;
      if (navContext == null) return;
      NotificationRouting.open(
        navContext,
        entityType: entityType,
        entityId: entityId,
      );
    });
  }

  /// Re-checks for alerts when the app comes back to the foreground.
  ///
  /// [NotificationProvider.runScan] throttles itself, so a user flicking
  /// between apps does not trigger repeated work.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state != AppLifecycleState.resumed) return;
    if (_providersBoundCompanyId == null) return;
    unawaited(context.read<SettingsProvider>().refreshIfOld());
    _runAlertScan();
  }

  /// Keeps the workspace's shared alert inbox to what this member can act on.
  /// Applied after the frame: the provider notifies, and this runs in build.
  void _syncAlertRelevance(FeatureVisibility vis) {
    final types = !vis.isOpen('alerts')
        ? const <String>{}
        : AlertType.relevantFor(
            products:
                vis.has(AppPermissions.viewProducts) && vis.isOpen('lowStock'),
            batches:
                vis.allowsId('batchTracking') || vis.allowsId('expiryAlerts'),
            invoices:
                vis.gates.billing &&
                vis.has(AppPermissions.viewInvoices) &&
                vis.isOpen('invoices'),
            purchaseOrders: vis.allowsId('purchaseOrders'),
            people:
                vis.has(AppPermissions.manageUsers) &&
                vis.isOpen('userManagement'),
          );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<NotificationProvider>().setRelevantTypes(types);
    });
  }

  /// Derives alerts from data the providers already hold. Cheap when nothing
  /// has changed, and silent on failure — an alert scan must never be the
  /// reason the app looks broken.
  void _runAlertScan() {
    if (!mounted) return;
    // By now the sales are here, which say where a shop sells from that never
    // said so itself.
    final user = context.read<AuthProvider>().currentUser;
    if (user != null &&
        user.hasPermission(AppPermissions.manageCompanySettings)) {
      unawaited(context.read<SettingsProvider>().settleMainPlace());
      final places = context.read<PlaceWork>();
      if (places.isNeeded && user.hasPermission(AppPermissions.transfer)) {
        unawaited(places.run(userId: user.uid, userName: user.name));
      }
    }
    final notifications = context.read<NotificationProvider>();
    unawaited(
      notifications.runScan(
        products: context.read<ProductProvider>().analyticsProducts,
        batches: context.read<BatchProvider>().batches,
        invoices: context.read<BillingProvider>().invoices,
        purchaseOrders: context.read<PurchaseOrderProvider>().orders,
        symbol: Money.symbolOf(context, listen: false),
      ),
    );
  }

  /// Whether Firebase has already been initialised, safe to ask before the web
  /// SDK exists.
  ///
  /// This is the Safari bug. `firebase_core_web` only injects the Firebase JS
  /// SDK from inside `initializeApp`, so reading `Firebase.apps` beforehand
  /// calls `firebase_core.getApps()` on a global that is still `undefined`. The
  /// plugin intends to absorb that — it catches the failure and returns an
  /// empty list — but it decides whether to absorb it by string-matching the
  /// browser's error text for `'of undefined'`. That is V8's phrasing.
  /// JavaScriptCore instead says "undefined is not an object (evaluating
  /// 'firebase_core.getApps')" and SpiderMonkey says "firebase_core is
  /// undefined", so on Safari and Firefox the guard misses and the error is
  /// rethrown, straight into the "No connection" screen. Every V8 browser —
  /// Chrome, Edge, Brave, Opera — matched the string and booted fine, which is
  /// exactly why this looked like a network problem on one browser only.
  ///
  /// Treating a throw as "not initialised yet" is correct rather than merely
  /// convenient: the only way an app can exist is for the SDK to have loaded.
  static bool _firebaseAlreadyInitialized() {
    try {
      return Firebase.apps.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// On web, [main] defers [Firebase.initializeApp] so the first frame can paint
  /// before Firebase completes. [AuthProvider] must not be read until this finishes.
  Future<void> _bootstrapWebFirebase() async {
    // Asked alongside, so it costs a normal start nothing. A first visit has
    // nothing to show without internet anyway.
    final siteAnswers = WebDevice.holdsShopData
        ? WebDevice.siteAnswers()
        : Future.value(true);
    try {
      if (!_firebaseAlreadyInitialized()) {
        // The timeout is not belt-and-braces, it is the only way out of a real
        // failure mode. firebase_core_web loads the Firebase JS SDK by injecting
        // a script that `import()`s it from gstatic, and awaits a Completer that
        // only the success callback ever completes. If that import is refused —
        // a content blocker, a network filter, an offline first load — nothing
        // rejects and nothing throws: the future simply never finishes, and the
        // app sits on the splash for good. Timing out converts that into the
        // error screen below, which at least says what happened and offers a
        // retry.
        await Firebase.initializeApp(
          options: DevEmulators.enabled
              ? DevEmulators.options
              : FlavoredFirebaseOptions.currentPlatform,
        ).timeout(
          const Duration(seconds: 20),
          onTimeout: () => throw Exception(
            'The app could not start. An ad blocker or a browser add-on may be '
            'stopping it. Turn it off and try again.',
          ),
        );
      }
      // Before [_initializeApp] reaches Firestore through PlanCatalogProvider.
      FirestoreConfig.apply();
      if (DevEmulators.enabled) await DevEmulators.connect();
      try {
        await WebDevice.clearLeftovers(FirebaseAuth.instance.currentUser?.uid);
      } catch (e) {
        // Held by another tab. It is tried again at the next start.
        debugPrint('Old shop data not wiped yet: $e');
      }
      if (!await siteAnswers && mounted) {
        await context.read<ConnectivityProvider>().startWithoutInternet();
      }
    } catch (e) {
      debugPrint('Firebase web bootstrap failed: $e');
      if (mounted) {
        setState(() {
          _initError = e.toString();
          _initialized = true;
        });
        _scheduleHideHtmlSplash();
      }
      return;
    }
    if (mounted) {
      _initializeApp();
    }
  }

  void _scheduleHideHtmlSplash() {
    if (!kIsWeb) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      hideHtmlLoadingSplash();
    });
  }

  @override
  void dispose() {
    _endEveningWatch?.call();
    _endWidgetWatch?.call();
    _firstScanTimer?.cancel();
    _backgroundProvidersTimer?.cancel();
    if (!kIsWeb) WidgetsBinding.instance.removeObserver(this);
    _animController.dispose();
    super.dispose();
  }

  Future<void> _initializeApp() async {
    // Owned by PlanCatalogProvider now: hydrating the global catalog is only
    // half the job, the other half is telling widgets to rebuild.
    context.read<PlanCatalogProvider>().start();
    context.read<PlatformNewsProvider>().start();
    try {
      setState(() {
        _initError = null;
      });
      final authProvider = context.read<AuthProvider>();
      await authProvider.initialize();

      if (authProvider.isLoggedIn && authProvider.currentUser != null) {
        // Start the platform-admin check now, in parallel with provider
        // startup, and restore the cached answer first so [build] knows whether
        // it may render the normal shell while the read is still in flight.
        final superAdmin = context.read<SuperAdminProvider>();
        final uid = authProvider.currentUser!.uid;
        await superAdmin.primeFromCache(uid);
        unawaited(
          superAdmin.resolveSuperAdmin(
            uid,
            actorName: authProvider.currentUser!.name,
          ),
        );

        if (mounted) {
          if (kIsWeb) {
            // On web, paint the app shell immediately and load provider data in
            // the background. [build] renders Home with skeletons/cached stats
            // while the staggered init runs, so the URL feels instant and is
            // never blocked on the full catalog/analytics.
            setState(() => _initialized = true);
            _scheduleHideHtmlSplash();
            unawaited(
              _initializeProviders(
                authProvider.currentUser!.companyId,
              ).catchError((Object e) {
                if (mounted) {
                  setState(
                    () => _providerInitError = friendlyError(
                      e,
                      fallback: 'Could not load your data. Try again.',
                    ),
                  );
                }
              }),
            );
          } else {
            await _initializeProviders(authProvider.currentUser!.companyId);
          }
        }
      } else if (authProvider.accountUnreachable) {
        // Still signed in; the account just could not be read. This used to
        // sign the person out, so opening the app on a bad line cost them
        // their session.
        throw Exception(authProvider.errorMessage);
      } else if (authProvider.currentUser == null) {
        await authProvider.logout();
      }

      if (mounted) {
        setState(() {
          _initialized = true;
        });
        _scheduleHideHtmlSplash();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _initError = e.toString();
          _initialized = true;
        });
        _scheduleHideHtmlSplash();
      }
    }
  }

  /// Unbinds the company providers, for a session that no longer has a
  /// workspace (signed out, or in no workspace), or a platform admin back on
  /// the console from an inspection ([keepPlatformSession]).
  void _releaseProviders({bool keepPlatformSession = false}) {
    _firstScanTimer?.cancel();
    _backgroundProvidersTimer?.cancel();
    // Called on every build while the platform console is open, and it is built
    // whenever its numbers change. With a new load each time the console started
    // again, and jumped back to its first page under the finger.
    if (!keepPlatformSession) _superAdminLoad = null;
    _companySwitchLoad = null;
    if (_providersBoundCompanyId == null && _activeCompanyId == null) return;
    _providersBoundCompanyId = null;
    _activeCompanyId = null;
    _providerInitError = null;
    _providersInitializing = false;
    _companyRebindPending = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _resetAllProviders(keepPlatformSession: keepPlatformSession);
    });
  }

  static const _sessionExpiredNotice = 'You were signed out. Sign in again.';

  /// Web only: the shop's data is being wiped, and the page starts again after.
  Future<void>? _forgetting;

  /// Why the person was signed out, when the page had to start again for it.
  void _showNoticeFromLastVisit() {
    final notice = WebDevice.takeNotice();
    if (notice == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(notice), duration: const Duration(seconds: 8)),
      );
    });
  }

  /// The [AuthProvider.accessNoticeEpoch] last acted on.
  int _handledAccessNoticeEpoch = 0;

  /// Reacts once to a new [AuthProvider.accessNotice]: the session just lost
  /// the workspace it was using.
  ///
  /// Whatever was open on top of the shell belonged to that workspace, so it
  /// is closed, including dialogs and sheets. Unless [clearAfter] is false
  /// (the workspace-less screen shows the notice itself, until the user acts),
  /// the notice is shown as a snack bar and then dropped.
  bool _followedLink = false;

  /// An invite, or the key of somebody else, that this visit was opened with.
  void _followLink() {
    if (_followedLink) return;
    _followedLink = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(OpenedLink.follow(context));
    });
  }

  void _handleAccessNotice(AuthProvider auth, {required bool clearAfter}) {
    final notice = auth.accessNotice;
    if (notice == null) return;
    final isNew = auth.accessNoticeEpoch != _handledAccessNoticeEpoch;
    _handledAccessNoticeEpoch = auth.accessNoticeEpoch;
    if (!isNew && !clearAfter) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (isNew) {
        StockManagementApp.navigatorKey.currentState?.popUntil(
          (route) => route.isFirst,
        );
      }
      if (!clearAfter) return;
      auth.clearAccessNotice();
      if (!isNew) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(notice), duration: const Duration(seconds: 8)),
      );
    });
  }

  /// [keepPlatformSession] keeps the platform-admin state, which belongs to the
  /// signed-in account rather than to a workspace: a company switch, moving
  /// between inspected workspaces included, keeps it. Clearing it there ended
  /// the inspection and the admin flag mid-switch, which bounced the admin
  /// back to the console with the next workspace's data streaming behind it
  /// and its inspection never logged as ended.
  void _resetAllProviders({bool keepPlatformSession = false}) {
    _firstScanTimer?.cancel();
    _backgroundProvidersTimer?.cancel();
    context.read<SettingsProvider>().reset();
    context.read<CategoryProvider>().reset();
    context.read<StockProvider>().reset();
    context.read<VendorProvider>().reset();
    context.read<ProductProvider>().reset();
    context.read<PurchaseOrderProvider>().reset();
    context.read<SalesOrderProvider>().reset();
    context.read<ReturnProvider>().reset();
    context.read<CustomerProvider>().reset();
    context.read<BatchProvider>().reset();
    context.read<StockTakeProvider>().reset();
    context.read<AuditLogProvider>().reset();
    context.read<NotificationProvider>().reset();
    unawaited(LocalNotificationService.instance.cancelAll());
    context.read<PriceHistoryProvider>().reset();
    context.read<WarehouseZoneProvider>().reset();
    context.read<BillingProvider>().reset();
    context.read<BillingSettingsProvider>().reset();
    context.read<RoleProvider>().reset();
    context.read<FavoritesProvider>().reset();
    context.read<HomeCustomizationProvider>().reset();
    if (!keepPlatformSession) context.read<SuperAdminProvider>().reset();
    context.read<BomProvider>().reset();
    context.read<SerialProvider>().reset();
    context.read<TransferOrderProvider>().reset();
    context.read<SlipProvider>().reset();
    context.read<RequisitionProvider>().reset();
    context.read<RecurringInvoiceProvider>().reset();
    context.read<PriceListProvider>().reset();
    context.read<LandedCostProvider>().reset();
    context.read<QuotationProvider>().reset();
    context.read<ShipmentProvider>().reset();
    context.read<ExpenseProvider>().reset();
    context.read<RegisterSessionProvider>().reset();
    context.read<ShopDayProvider>().reset();
    context.read<CommissionProvider>().reset();
    context.read<BudgetProvider>().reset();
    context.read<ServiceJobProvider>().reset();
    context.read<JobWorkProvider>().reset();
    context.read<PosSyncProvider>().reset();
    context.read<KhataProvider>().reset();
    context.read<GoodsInProvider>().reset();
    context.read<PlatformNewsProvider>().openShop('');
    _providersInitializing = false;
  }

  /// Staggered, web-priority provider startup. Initialization is split into
  /// phases so the Home shell becomes interactive fast and is never blocked on
  /// the full catalog or analytics:
  ///
  ///  * Phase 1 (awaited): RBAC + settings — the minimum needed to resolve
  ///    permissions and gate features for the first paint.
  ///  * Phase 2 (awaited, parallel): categories + stock (streams) and the first
  ///    product *page* (not the full catalog), plus the lightweight local
  ///    favorites/home-customization/billing-toggle reads the Home shell needs.
  ///    [_providersBoundCompanyId] is set at the end of this phase.
  ///  * Phase 3 (background, post-frame): orders, billing data, audit,
  ///    notifications, vendors, warehouse zones, and the full-catalog analytics.
  ///
  /// Every initialization the previous implementation performed still happens
  /// (same companyId scoping + listeners) — only the *timing* is rescheduled.
  Future<void> _initializeProviders(String companyId) async {
    // A workspace-less session has nothing company-scoped to load, and every
    // provider would be pointed at companies/'' (see build).
    if (companyId.isEmpty) return;
    if (_providersInitializing) return;
    _providersInitializing = true;
    if (mounted) setState(() => _providerInitError = null);
    try {
      // ---- Phase 1: auth/RBAC + settings (needed for first paint) ----------
      final authProvider = context.read<AuthProvider>();
      final roleProvider = context.read<RoleProvider>();
      final settingsProvider = context.read<SettingsProvider>();

      roleProvider.initialize(companyId: companyId);
      authProvider.attachRoleProvider(roleProvider);
      await authProvider.ensureRbacReady();

      if (!mounted) return;
      await settingsProvider
          .initialize(companyId)
          .timeout(
            const Duration(seconds: 15),
            onTimeout: () {
              settingsProvider.setWarning(
                'The internet is slow. Some settings may be old.',
              );
            },
          );
      if (!mounted) return;

      // ---- Phase 2: core inventory data (parallel) -------------------------
      final catProvider = context.read<CategoryProvider>();
      final stockProvider = context.read<StockProvider>();
      final productProvider = context.read<ProductProvider>();

      // Streams start immediately and resolve in parallel.
      catProvider.initialize(companyId: companyId);
      stockProvider.initialize(companyId: companyId);
      settingsProvider.learnPlacesFrom(
        history: () => stockProvider.allTransactions,
        goods: () => productProvider.piecesByPlace,
        onNames: productProvider.readPlacesAnew,
      );
      productProvider
        ..removeListener(settingsProvider.lookForNewPlaces)
        ..addListener(settingsProvider.lookForNewPlaces);
      // Billing toggle gates the Home grid, so load it now. [SettingsProvider]
      // has just read `companies/{id}`; hand over that map so this does not
      // read the same document a second time.
      final billingSettings = context.read<BillingSettingsProvider>()
        ..initialize(companyId, companySettings: settingsProvider.rawSettings);
      settingsProvider.onChangedByPlatform = (settings) {
        final billing = settings['billing'];
        if (billing is Map) {
          billingSettings.refresh(Map<String, dynamic>.from(billing));
        }
      };
      // Not the letters of a customer, for a super admin inside a shop.
      final me = context.read<AuthProvider>();
      context.read<PlatformNewsProvider>().openShop(
        companyId,
        uid: me.isInspecting ? '' : me.currentUser?.uid ?? '',
      );

      // First product PAGE only — the full catalog/analytics is deferred to
      // Phase 3 so Home never waits on it.
      await productProvider
          .initialize(companyId: companyId, loadFullCatalog: false)
          .timeout(
            const Duration(seconds: 20),
            onTimeout: () {
              productProvider.setWarning(
                'The internet is slow. Pull down to see the latest products.',
              );
            },
          );
      if (!mounted) return;

      await context.read<HomeCustomizationProvider>().setCompanyId(companyId);
      if (!mounted) return;
      final uid = authProvider.currentUser?.uid ?? '';
      await context.read<FavoritesProvider>().initialize(
        companyId: companyId,
        uid: uid,
      );

      if (mounted) {
        setState(() {
          _providersBoundCompanyId = companyId;
          _activeCompanyId = companyId;
        });
      }

      // ---- Phase 3: everything else, in the background ---------------------
      _startBackgroundProviders(companyId);
    } catch (e) {
      if (mounted) {
        setState(
          () => _providerInitError = friendlyError(
            e,
            fallback: 'Could not load your data. Try again.',
          ),
        );
      }
    } finally {
      _providersInitializing = false;
    }
  }

  /// Phase 3: start the remaining feature providers and the full-catalog
  /// analytics *after* the first frame, so they never compete with the
  /// above-the-fold Home render. All are companyId-scoped stream listeners or
  /// non-blocking fetches; nothing here gates the initial shell.
  void _startBackgroundProviders(String companyId) {
    _backgroundProvidersTimer?.cancel();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _providersBoundCompanyId != companyId) return;
      if (context.read<AuthProvider>() case final auth
          when !auth.isInspecting) {
        unawaited(AppVisit.note(auth.currentUser?.uid ?? ''));
      }
      // Core relational streams start immediately after first paint.
      context.read<VendorProvider>().initialize(companyId: companyId);
      context.read<PurchaseOrderProvider>().initialize(companyId: companyId);
      context.read<SalesOrderProvider>().initialize(companyId: companyId);
      context.read<CustomerProvider>().initialize(companyId: companyId);
      context.read<BillingProvider>().initialize(companyId: companyId);
      context.read<PriceListProvider>().initialize(companyId: companyId);
      final user = context.read<AuthProvider>().currentUser;
      if (user != null) {
        context.read<GoodsInProvider>()
          ..onSent = context.read<ProductProvider>().bringIn
          ..initialize(
            companyId: companyId,
            userId: user.uid,
            userName: user.name,
            mayMakeBills: user.hasPermission(AppPermissions.createInvoices),
            seesCosts: user.seesCosts,
          );
        context.read<KhataProvider>().initialize(
          companyId: companyId,
          userId: user.uid,
          userName: user.name,
        );
        unawaited(
          context.read<PosSyncProvider>().bind(
            companyId: companyId,
            userId: user.uid,
            userName: user.name,
            mayCreateOrders: user.hasPermission(
              AppPermissions.createSalesOrders,
            ),
          ),
        );
      }
      // Secondary listeners and full-catalog analytics yield briefly so the
      // opening frame and first user interactions stay completely fluid.
      _backgroundProvidersTimer = Timer(const Duration(milliseconds: 250), () {
        if (!mounted || _providersBoundCompanyId != companyId) return;
        context.read<ReturnProvider>().initialize(companyId: companyId);
        context.read<SlipProvider>().bind(companyId);
        // What waits to be opened is known on every page, not only in its list.
        if (user?.maySeeParcels ?? false) {
          context.read<TransferOrderProvider>().watchOpen(companyId: companyId);
        }
        context.read<BatchProvider>().initialize(companyId: companyId);
        context.read<StockTakeProvider>().initialize(companyId: companyId);
        context.read<NotificationProvider>().initialize(
          companyId: companyId,
          userId: user?.uid ?? '',
        );
        // Home says whether the day is closed, and what was noted for tomorrow.
        context.read<ShopDayProvider>().ensureLoaded(
          companyId: companyId,
          mayRead:
              user?.hasPermission(AppPermissions.viewRegisterSessions) ?? false,
        );
        context.read<PriceHistoryProvider>().initialize(companyId: companyId);
        context.read<RecurringInvoiceProvider>().initialize(
          companyId: companyId,
        );
        // Full-catalog analytics fills in the dashboard/report numbers; the Home
        // shell already shows cached/first-page stats until this lands.
        context.read<ProductProvider>().loadAnalytics();
      });

      // The scan reads whatever the providers above have streamed in, so it
      // waits for them rather than racing them. Scanning early would look at
      // empty lists and conclude, wrongly, that nothing is wrong.
      _scheduleFirstScan();
    });
  }

  /// Runs the first alert scan once the data streams have had a chance to
  /// deliver. Cancelled if the widget goes away first.
  void _scheduleFirstScan({int waits = 0}) {
    _firstScanTimer?.cancel();
    _firstScanTimer = Timer(const Duration(seconds: 12), () {
      if (!mounted) return;
      // Still loading on a slow line: look again later, or an empty list is
      // taken for "all is well" for the next six hours. Not for ever, though:
      // late invoices are worth telling even if the products never come.
      if (waits < 4 && !context.read<ProductProvider>().isAnalyticsLoaded) {
        _scheduleFirstScan(waits: waits + 1);
        return;
      }
      _runAlertScan();
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_initialized) {
      if (kIsWeb) {
        // Matches the ground of [web/index.html] so the handoff is invisible
        // once the HTML overlay is removed (no second branded loading page).
        return const Scaffold(backgroundColor: AppTheme.peacock);
      }
      final reduced = reduceMotion(context);
      const splashContent = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          RollingElephant(width: 190),
          SizedBox(height: 26),
          Text('SmartShelfKart', style: _splashTitle),
        ],
      );
      return Scaffold(
        backgroundColor: AppTheme.peacock,
        body: Center(
          child: reduced
              ? splashContent
              : FadeTransition(
                  opacity: _fadeAnim,
                  child: ScaleTransition(
                    scale: _scaleAnim,
                    child: splashContent,
                  ),
                ),
        ),
      );
    }

    if (_initError != null) {
      return _ProviderInitErrorScreen(
        title: 'No connection',
        message: 'Could not connect.\nCheck your internet and try again.',
        // The reason was captured and then thrown away, which made every
        // report of this screen unactionable — "connection error" reads the
        // same whether the SDK was blocked, the browser refused storage or the
        // network is genuinely down. Shown collapsed so it costs nothing to
        // anyone who just wants Retry.
        details: _initError,
        onRetry: () {
          setState(() {
            _initialized = false;
            _initError = null;
          });
          if (kIsWeb && !_firebaseAlreadyInitialized()) {
            _bootstrapWebFirebase();
          } else {
            _initializeApp();
          }
        },
      );
    }

    final authProvider = context.watch<AuthProvider>();

    if (authProvider.isLoggedIn) {
      // From here on the browser holds data that has to go at sign-out. For
      // everyone, so also for a platform admin, whose console never reaches
      // [_initializeProviders].
      WebDevice.signedIn(authProvider.currentUser!.uid);
      final currentCompanyId = authProvider.currentUser!.companyId;

      // Platform administrators get the super admin dashboard and nothing
      // else. Decided here, before any company provider is initialised, so a
      // super admin session never streams a tenant's data it has no reason to
      // load.
      final superAdmin = context.watch<SuperAdminProvider>();
      final currentUid = authProvider.currentUser?.uid ?? '';
      if (!superAdmin.isResolvedFor(currentUid)) {
        // Normally already in flight from [_initializeApp]; this covers the
        // sign-in path, which reaches [build] without going through it again.
        // [resolveSuperAdmin] is idempotent per uid, so a second call is free.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          context.read<SuperAdminProvider>().resolveSuperAdmin(
            currentUid,
            actorName: authProvider.currentUser?.name ?? '',
          );
        });
        // Only someone we already know is a platform admin waits here. For
        // everyone else the normal shell renders immediately and the answer —
        // which will be "no" — lands without changing anything. Holding the
        // shell for all users charged a serial Firestore round-trip after auth
        // to spare a handful of admins one frame.
        if (superAdmin.wasSuperAdmin(currentUid)) {
          return Scaffold(
            body: Center(
              child: SizedBox(
                width: 28,
                height: 28,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: AppTheme.primary(context),
                ),
              ),
            ),
          );
        }
      }
      // A platform admin gets the console instead of the app — except while
      // inspecting a workspace, when the ordinary shell renders bound to that
      // tenant (currentUser is the synthetic view-only user, so
      // currentCompanyId above is already the inspected workspace).
      if (superAdmin.isSuperAdmin && !superAdmin.isInspecting) {
        // Back from inspecting a workspace: let go of its data. Its listeners
        // used to keep streaming behind the console.
        _releaseProviders(keepPlatformSession: true);
        if (authProvider.isInspecting) {
          // The console is not inspecting anything, so the session is not.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) context.read<AuthProvider>().endInspection();
          });
        }
        _superAdminLoad ??= super_admin_shell.loadLibrary();
        // The console goes back page by page itself. Popping this route throws
        // the browser off the site.
        return PopScope(
          canPop: false,
          child: DeferredScreenLoader(
            future: _superAdminLoad!,
            builder: (_) => super_admin_shell.SuperAdminShell(),
            onRetry: () => setState(() {
              _superAdminLoad = super_admin_shell.loadLibrary();
            }),
          ),
        );
      }

      // Closed for repairs, or an app too old to be let in. Whoever runs the
      // platform is past this already.
      final news = context.watch<PlatformNewsProvider>();
      if (news.isTooOld) return const TooOldScreen();
      if (news.config.paused && !superAdmin.isSuperAdmin) {
        return PausedScreen(
          note: news.config.pauseNote,
          onSignOut: () => context.read<AuthProvider>().logout(),
        );
      }

      // Signed in, but in no workspace. An admin removed them from the one
      // they were using, they left their last one, or a platform admin purged
      // it. Nothing company-scoped can load, so this offers the ways forward:
      // pick another of their workspaces, join one with a code, create one,
      // or sign out. Home would only have shown permission errors.
      if (currentCompanyId.isEmpty) {
        _releaseProviders();
        _handleAccessNotice(authProvider, clearAfter: false);
        _followLink();
        // Like Home below: this is the root route, and popping it on web
        // throws the user off the site.
        _companySwitchLoad ??= company_switch.loadLibrary();
        return PopScope(
          canPop: false,
          child: DeferredScreenLoader(
            future: _companySwitchLoad!,
            builder: (_) => company_switch.CompanySwitcherScreen(),
            onRetry: () => setState(() {
              _companySwitchLoad = company_switch.loadLibrary();
            }),
          ),
        );
      }
      _handleAccessNotice(authProvider, clearAfter: true);
      _followLink();

      // A genuine company SWITCH (already bound to a *different* company) must
      // hard-reset and reload to avoid showing the previous tenant's data. The
      // *initial* startup (never bound yet) instead renders the Home shell with
      // skeletons/cached stats while the staggered init streams data in.
      final isSwitchingCompany =
          _providersBoundCompanyId != null &&
          _providersBoundCompanyId != currentCompanyId;

      if (isSwitchingCompany) {
        if (_providerInitError != null) {
          return _ProviderInitErrorScreen(
            message: _providerInitError!,
            onRetry: () {
              setState(() => _providerInitError = null);
              _initializeProviders(currentCompanyId).catchError((Object e) {
                if (mounted) {
                  setState(
                    () => _providerInitError = friendlyError(
                      e,
                      fallback: 'Could not load your data.',
                    ),
                  );
                }
              });
            },
          );
        }

        if (!_companyRebindPending) {
          _companyRebindPending = true;
          WidgetsBinding.instance.addPostFrameCallback((_) async {
            if (!mounted) return;
            // Same account, another workspace.
            _resetAllProviders(keepPlatformSession: true);
            try {
              await _initializeProviders(currentCompanyId);
            } finally {
              if (mounted) {
                setState(() {
                  _companyRebindPending = false;
                });
              }
            }
          });
        }

        return Scaffold(
          body: Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const BrandLogo(size: 100),
                const SizedBox(height: 20),
                SizedBox(
                  width: 28,
                  height: 28,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: AppTheme.primary(context),
                  ),
                ),
              ],
            ),
          ),
        );
      }

      final isFullyBound = _providersBoundCompanyId == currentCompanyId;

      if (!isFullyBound) {
        // Initial startup: providers not yet bound. Surface a blocking error
        // (with retry) only if init actually failed; otherwise fall through and
        // render the Home shell now — it shows skeletons/cached stats and
        // reconciles as the staggered init streams data in.
        if (_providerInitError != null) {
          return _ProviderInitErrorScreen(
            message: _providerInitError!,
            onRetry: () {
              setState(() => _providerInitError = null);
              _initializeProviders(currentCompanyId).catchError((Object e) {
                if (mounted) {
                  setState(
                    () => _providerInitError = friendlyError(
                      e,
                      fallback: 'Could not load your data.',
                    ),
                  );
                }
              });
            },
          );
        }
        // Safety net: ensure init is running (e.g. if the initial kick-off was
        // missed). On web it is already started by [_initializeApp].
        if (!_providersInitializing) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted &&
                _providersBoundCompanyId == null &&
                !_providersInitializing &&
                _providerInitError == null) {
              _initializeProviders(currentCompanyId).catchError((Object e) {
                if (mounted) {
                  setState(
                    () => _providerInitError = friendlyError(
                      e,
                      fallback: 'Could not load your data.',
                    ),
                  );
                }
              });
            }
          });
        }
      } else {
        _activeCompanyId = currentCompanyId;
      }

      // A workspace suspended or deleted by a platform admin. The rules
      // already refuse its writes (companyActive), so without this the user
      // would just hit permission errors with no explanation.
      //
      // Support still gets in: to see what is there, and to put it right.
      final workspaceSettings = context.watch<SettingsProvider>();
      if (!workspaceSettings.isWorkspaceUsable &&
          !authProvider.isInspecting &&
          !authProvider.isLeaving) {
        final shops = authProvider.currentUser!.companyMemberships;
        return CompanyClosedScreen(
          status: workspaceSettings.workspaceStatus,
          note: workspaceSettings.workspaceStatusNote,
          onSignOut: () => context.read<AuthProvider>().logout(),
          onOtherShops: shops.any((m) => m.companyId != currentCompanyId)
              ? () => Navigator.pushNamed(context, AppRoutes.companySwitcher)
              : null,
        );
      }

      _syncAlertRelevance(FeatureVisibility.watch(context));

      // PopScope must live on the AuthWrapper route (the actual navigator entry).
      // HomeScreen is only a child widget — its PopScope never ran when the
      // browser back button popped this route, which threw users off the site.
      // Pushed sub-pages (product detail, etc.) still pop first because they
      // sit above this route; only when the stack is [AuthWrapper] do we unwind
      // tabs (Products → Home) and block leaving the SPA on web.
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop || DeskNav.instance.paneTakesBack) return;
          if (GuideLayer.of(context)?.takesBack() ?? false) return;
          HomeScreen.shellKey.currentState?.handleShellBack();
        },
        child: HomeScreen(key: HomeScreen.shellKey),
      );
    } else {
      _releaseProviders();
      if (WebDevice.holdsShopData) {
        _forgetting ??= WebDevice.forgetShopData(
          notice:
              authProvider.accessNotice ??
              (authProvider.sessionExpired ? _sessionExpiredNotice : null),
        );
        return Scaffold(
          body: DecoratedBox(
            decoration: BoxDecoration(gradient: AppTheme.scaffoldGrad(context)),
            child: const Center(child: CircularProgressIndicator()),
          ),
        );
      }
      _handleAccessNotice(authProvider, clearAfter: true);
      _showNoticeFromLastVisit();
      if (authProvider.sessionExpired) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          authProvider.clearSessionExpired();
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(_sessionExpiredNotice),
              duration: Duration(seconds: 4),
            ),
          );
        });
      }
      return const LandingScreen();
    }
  }
}

/// Blocking error screen shown when the initial provider load fails, offering a
/// retry. Extracted so the build method's branches stay readable.
class _ProviderInitErrorScreen extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  final String title;

  /// The raw failure, if there is one worth showing. Collapsed by default and
  /// selectable when opened, so a user hitting this can copy the actual cause
  /// into a support message instead of describing the generic headline.
  final String? details;

  const _ProviderInitErrorScreen({
    required this.message,
    required this.onRetry,
    this.title = 'Could not load this',
    this.details,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.cloud_off_rounded,
                size: 64,
                color: AppTheme.danger(context),
              ),
              const SizedBox(height: 20),
              Text(
                title,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textPri(context),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  color: AppTheme.textTer(context),
                ),
              ),
              const SizedBox(height: 24),
              ElevatedButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh),
                label: const Text('Try again'),
                style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 32,
                    vertical: 14,
                  ),
                ),
              ),
              if (details != null && details!.isNotEmpty) ...[
                const SizedBox(height: 16),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: Theme(
                    // The default divider lines make a single collapsed row
                    // look like an unfinished list.
                    data: Theme.of(
                      context,
                    ).copyWith(dividerColor: Colors.transparent),
                    child: ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      title: Text(
                        'Technical details',
                        style: TextStyle(
                          fontSize: 13,
                          color: AppTheme.textTer(context),
                        ),
                      ),
                      children: [
                        SelectableText(
                          details!,
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.4,
                            color: AppTheme.textSec(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
