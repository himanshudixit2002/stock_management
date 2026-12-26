import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../config/app_navigation.dart';
import '../../config/business_needs.dart';
import '../../config/feature_map.dart';
import '../../config/feature_visibility.dart';
import '../../config/motion.dart';
import '../../config/routes.dart';
import '../../config/shop_options.dart';
import '../../config/shop_type_presets.dart';
import '../../config/theme.dart';
import '../../models/workspace_setup_plan.dart';
import '../../providers/auth_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/category_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/home_look.dart';
import '../../services/nova_voice_service.dart';
import '../../services/setup_guide.dart';
import '../../services/setup_talk.dart';
import '../../services/shop_settings.dart';
import '../../services/workspace_needs.dart';
import '../../services/workspace_setup_applier.dart';
import '../../services/workspace_setup_service.dart';
import '../../services/workspace_usage_probe.dart';
import '../../utils/signup_defaults.dart';
import '../../widgets/animations.dart';
import '../../widgets/bottom_action_bar.dart';
import '../../widgets/brand/toys.dart';
import '../../widgets/burst.dart';
import '../bills/bill_scan_flow.dart';
import '../setup/scenes/scene_kit.dart';
import '../setup/widgets/need_preview_sheet.dart';
import '../setup/widgets/previews.dart';
import 'widgets/setup_describe_step.dart';
import 'widgets/setup_finish_step.dart';
import 'widgets/setup_review_step.dart';
import 'widgets/setup_road.dart';
import 'widgets/setup_waiting.dart';

enum _Stage { describe, thinking, review, building, done }

/// Sets the app up for a business from a description of it.
///
/// A new owner lands here after signing up, and anyone who may change settings
/// can come back from Home or Settings when the business changes. The owner
/// describes the business, checks what was understood, and the app is built
/// around that: which screens exist, the lists products are described by, GST
/// and billing details, and any products they named.
///
/// Nothing is saved before the review is approved.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({
    super.key,
    this.service,
    this.probe,
    this.createVoice = NovaVoiceService.new,
  });

  /// Injected in tests; the real ones are made on first use.
  final WorkspaceSetupService? service;
  final WorkspaceUsageProbe? probe;
  final NovaVoiceService Function() createVoice;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  late final WorkspaceSetupService _service =
      widget.service ?? WorkspaceSetupService();
  final _description = TextEditingController();
  final _scroll = ScrollController();

  _Stage _stage = _Stage.describe;

  /// The last answer, and what the owner has made of it since.
  WorkspaceSetupPlan? _proposed;
  WorkspaceSetupPlan? _plan;

  /// Rises with each answer, so the review rebuilds its fields from it.
  int _answer = 0;

  /// Rises to abandon a question that is still being worked out.
  int _asking = 0;

  /// Needs the workspace has records for. Read once, in the background.
  Future<Set<String>>? _inUse;

  late final WorkspaceSetupApplier _applier;
  Map<SetupStep, SetupStepState> _steps = const {};

  /// Fixed when the screen opens: setup itself adds categories and products,
  /// and must not start treating a new workspace as an old one half way.
  late final bool _isExisting;

  @override
  void initState() {
    super.initState();
    final settings = context.read<SettingsProvider>();
    final billing = context.read<BillingSettingsProvider>();
    final categories = context.read<CategoryProvider>();
    final products = context.read<ProductProvider>();
    _isExisting =
        settings.isSetUp ||
        settings.locations.isNotEmpty ||
        categories.categories.isNotEmpty ||
        products.totalProducts > 0;
    _applier = WorkspaceSetupApplier(
      auth: context.read<AuthProvider>(),
      settings: settings,
      billing: billing,
      categories: categories,
      products: products,
      isNewWorkspace: !_isExisting,
      shop: () => ShopSettings.read(context),
    );
    if (_isExisting && settings.companyId.isNotEmpty) {
      _inUse = (widget.probe ?? WorkspaceUsageProbe())
          .needsInUse(
            settings.companyId,
            current: WorkspaceNeeds(settings, billing).active,
          )
          .then(
            (found) => {
              ...found,
              if (settings.locations.length > 1) 'locations',
            },
          );
    }
    _service.wake();
  }

  @override
  void dispose() {
    _description.dispose();
    _scroll.dispose();
    if (widget.service == null) _service.dispose();
    super.dispose();
  }

  void _go(_Stage stage) {
    setState(() => _stage = stage);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  // ---------------------------------------------------------------------------
  // Working out a setup
  // ---------------------------------------------------------------------------

  Future<void> _propose(Future<WorkspaceSetupPlan> Function() work) async {
    final asking = ++_asking;
    final back = _stage;
    _go(_Stage.thinking);
    final WorkspaceSetupPlan fresh;
    try {
      fresh = await work();
    } catch (_) {
      if (mounted && asking == _asking) _go(back);
      return;
    }
    if (!mounted || asking != _asking) return;
    final (proposed, edited) = (_proposed, _plan);
    setState(() {
      _proposed = fresh;
      _plan = proposed == null || edited == null
          ? fresh
          : fresh.carryingEdits(proposed: proposed, edited: edited);
      _answer++;
    });
    _go(_Stage.review);
  }

  void _cancelThinking() {
    _asking++;
    _go(_plan == null ? _Stage.describe : _Stage.review);
  }

  Future<void> _describe() => _propose(
    () async => _fitToWorkspace(
      await _service.propose(_description.text, businessName: _knownName),
    ),
  );

  Future<void> _pickType(ShopTypePreset preset) => _propose(
    () => _fitToWorkspace(
      WorkspaceSetupPlan.fromPreset(preset, details: _knownDetails()),
    ),
  );

  Future<void> _useRecords() => _propose(() async {
    final settings = context.read<SettingsProvider>();
    final preset =
        shopTypePresetById(settings.shopType) ?? shopTypePresetById('other')!;
    return WorkspaceSetupPlan.fromPreset(
      preset,
      source: SetupSource.records,
      details: _knownDetails(),
      needs: await _inUse,
      ask: const [],
    ).withoutStarterLists().withTaxRate(_knownTaxRate);
  });

  /// Adds a correction to what was already said and asks again.
  Future<void> _refine(String change) {
    final said = _description.text.trim();
    _description.text = said.isEmpty
        ? '${_plan!.label}. $change'
        : '$said\n$change';
    return _describe();
  }

  /// Settings the description plainly names, read on the phone, with what the
  /// assistant found on top. The details and the needs have their own places in
  /// the plan.
  ///
  /// A description is about a shop, not about an app: "we sell light fittings"
  /// is no wish for light colours, and "we do not have fixed prices" none for
  /// hiding them. So the phone takes a number or a name from it, and never a
  /// switch, or anything that belongs to one phone.
  Map<String, Object> _settingsIn(WorkspaceSetupPlan plan) {
    const elsewhere = {
      'shop.name', 'shop.phone', 'shop.address', 'shop.email', 'shop.state', //
      'gst.number', 'gst.rate', 'pay.upi', 'stock.categories', 'stock.units',
      'stock.places', 'stock.brands', 'stock.sizes',
    };
    bool isExtra(ShopOption? option) =>
        option != null &&
        option is! NeedOption &&
        !elsewhere.contains(option.id);
    bool isPlain(SetupChange change) =>
        isExtra(change.option) &&
        change.option is! SwitchOption &&
        !change.option.onThisPhone;
    final shop = ShopSettings.read(context);
    final talk = SetupTalk(shop);
    return {
      for (final line in _description.text.split(RegExp(r'[.!\n]\s*')))
        for (final change in talk.changesIn(line))
          if (isPlain(change) &&
              !SetupTalk.isAlready(change.option, change.value, shop))
            change.option.id: change.value,
      for (final MapEntry(:key, :value) in plan.settings.entries)
        if (ShopOptions.byId(key) case final option?
            when isExtra(option) &&
                !option.onThisPhone &&
                option.id != 'money.prices')
          if (SetupTalk.changeOf(key, value, shop) case final change?)
            key: change.value,
    };
  }

  /// In a workspace already in use, keeps everything it has records for and
  /// leaves its own lists alone.
  Future<WorkspaceSetupPlan> _fitToWorkspace(WorkspaceSetupPlan given) async {
    final plan = given.copyWith(settings: _settingsIn(given));
    final known = _knownDetails();
    final named =
        (plan.details.businessName.isEmpty
                ? plan.copyWith(
                    details: plan.details.copyWith(
                      businessName: known.businessName,
                    ),
                  )
                : plan)
            .withTaxRate(plan.taxRate ?? _knownTaxRate);
    final inUse = await _inUse;
    if (inUse == null) return named;
    final needs = BusinessNeeds.withRequirements({...named.needs, ...inUse});
    return named
        .copyWith(
          needs: needs,
          ask: [
            for (final id in named.ask)
              if (!needs.contains(id)) id,
          ],
        )
        .withoutStarterLists();
  }

  /// The name given at signup, unless it is the stand-in for no name.
  String get _knownName {
    final saved = context.read<BillingSettingsProvider>().settings.businessName;
    if (saved.trim().isNotEmpty) return saved.trim();
    final name = context.read<AuthProvider>().currentUser?.companyName ?? '';
    return name == kDefaultSignupCompanyName ? '' : name;
  }

  double? get _knownTaxRate {
    final rate = context
        .read<BillingSettingsProvider>()
        .settings
        .defaultTaxRate;
    return rate > 0 ? rate : null;
  }

  SetupDetails _knownDetails() {
    final b = context.read<BillingSettingsProvider>().settings;
    return SetupDetails(
      businessName: _knownName,
      phone: b.businessPhone,
      email: b.businessEmail,
      address: b.businessAddress,
      state: b.businessState,
      gstin: b.taxId,
      upiId: b.upiId,
    );
  }

  // ---------------------------------------------------------------------------
  // Carrying it out
  // ---------------------------------------------------------------------------

  Future<void> _build() async {
    final plan = _plan!;
    FocusScope.of(context).unfocus();
    if (_steps.isEmpty) {
      _steps = {
        for (final step in WorkspaceSetupApplier.stepsFor(plan))
          step: SetupStepState.waiting,
      };
    }
    _go(_Stage.building);
    for (final step in _steps.keys.toList()) {
      if (_steps[step] == SetupStepState.done) continue;
      _mark(step, SetupStepState.running);
      // On a good line all of it is over in a blink. A beat for each step lets
      // the owner see what was set up, and the elephant pick it up.
      final beat = reduceMotion(context)
          ? Duration.zero
          : const Duration(milliseconds: 520);
      final (ok, _) = await (
        _applier.run(step, plan),
        Future<void>.delayed(beat),
      ).wait;
      if (!mounted) return;
      _mark(step, ok ? SetupStepState.done : SetupStepState.failed);
    }
    if (_steps.values.any((s) => s != SetupStepState.done)) return;
    await _finished();
  }

  void _mark(SetupStep step, SetupStepState state) =>
      setState(() => _steps = {..._steps, step: state});

  Future<void> _finished() async {
    await _markComplete();
    if (!mounted) return;
    // What was agreed or refused here is answered; the talk goes on from there.
    // Not when it did not save: then it still has to be asked.
    final (proposed, plan) = (_proposed!, _plan!);
    if (_steps[SetupStep.screens] == SetupStepState.done) {
      unawaited(
        context.read<SettingsProvider>().markGuideAnswered({
          ...plan.needs,
          ...proposed.needs.difference(plan.needs),
          ...proposed.ask.toSet().difference(plan.ask.toSet()),
        }),
      );
    }
    _go(_Stage.done);
    showBurst(context);
  }

  Future<void> _markComplete() async {
    final user = context.read<AuthProvider>().currentUser;
    if (user == null) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('onboarding_completed_${user.companyId}', true);
  }

  /// Back to the app. The shell is usually underneath, already loaded.
  void _leave() {
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.popUntil((route) => route.isFirst);
    } else {
      context.goAppRoute(AppRoutes.home);
    }
  }

  Future<void> _skip() async {
    await _markComplete();
    if (mounted) _leave();
  }

  /// On to the talk, in place of this screen: Back from it goes to where setup
  /// stands, and from there Home. That page may be underneath already, when
  /// somebody came from it.
  void _goOn() {
    // Without the talk the shop is ready as it is.
    if (!FeatureVisibility.read(context).allowsId('setupGuide')) {
      return _leave();
    }
    final next = SetupGuide(ShopSettings.read(context)).nextPart;
    final navigator = Navigator.of(context);
    var isThere = false;
    if (navigator.canPop()) {
      navigator
        ..pop()
        ..popUntil((route) {
          isThere = route.settings.name == AppRoutes.setupGuide;
          return true;
        });
      if (!isThere) navigator.pushNamed(AppRoutes.setupGuide);
    } else {
      navigator.pushReplacementNamed(AppRoutes.setupGuide);
    }
    navigator.pushNamed(
      AppRoutes.setupTalk,
      arguments: SetupTalkArgs(part: next?.name),
    );
  }

  /// Back to where somebody came from, with nothing changed.
  void _cancel() {
    final navigator = Navigator.of(context);
    navigator.canPop() ? navigator.pop() : _leave();
  }

  /// Nothing is saved yet, so the pictures go by what was just said.
  SceneShop _scene() {
    final plan = _plan!;
    return SceneShop.of(
      kind: plan.preset.id,
      name: plan.details.businessName,
      own: [
        for (final item in plan.items)
          if (item.price case final price? when price > 0) (item.name, price),
      ],
      symbol: sceneShopOf(ShopSettings.read(context)).symbol,
    );
  }

  void _look(BusinessNeed need) => showNeedPreview(
    context,
    need,
    on: _plan!.needs.contains(need.id),
    shop: _scene(),
    needs: _plan!.needs,
    canOpen: false,
    onChanged: (on) async {
      setState(() => _plan = _plan!.withNeed(need.id, on));
      return true;
    },
  );

  Future<void> _scanFirstItem() async {
    final code = await Navigator.pushNamed(
      context,
      AppRoutes.barcodeScanner,
      arguments: const BarcodeScannerArgs(captureOnly: true),
    );
    if (!mounted) return;
    if (code is String && code.trim().isNotEmpty) {
      await Navigator.pushNamed(
        context,
        AppRoutes.addProduct,
        arguments: code.trim(),
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final busy = _stage == _Stage.building;
    return PopScope(
      // Leaving half way through saving would hide whether it worked.
      canPop: !busy && _stage != _Stage.review && _stage != _Stage.thinking,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_stage == _Stage.thinking) _cancelThinking();
        if (_stage == _Stage.review) _go(_Stage.describe);
      },
      child: Scaffold(
        backgroundColor: AppTheme.bg(context),
        body: Column(
          children: [
            _road(context),
            Expanded(
              child: _besideHome(
                context,
                SingleChildScrollView(
                  controller: _scroll,
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.fromLTRB(
                    20,
                    AppTheme.spacingXL,
                    20,
                    AppTheme.spacingXL + MediaQuery.paddingOf(context).bottom,
                  ),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 560),
                      child: _body(context),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        bottomNavigationBar: _bottomBar(context),
      ),
    );
  }

  /// While checking the setup, Home as it will be stands beside it where there
  /// is room, and changes with every line that is put in or taken out.
  Widget _besideHome(BuildContext context, Widget page) {
    final room = MediaQuery.sizeOf(context);
    if ((_stage != _Stage.review && _stage != _Stage.done) ||
        room.width < 940 ||
        room.height < 640) {
      return page;
    }
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1000),
        child: Row(
          children: [
            Expanded(child: page),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 20, 32, 20),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(
                    child: HomePreview(
                      look: HomeLook.of(
                        ShopSettings.read(context),
                        needs: _plan!.needs,
                      ),
                      sells: _plan!.needs.contains('billing'),
                      shop: _scene(),
                      width: 230,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _stage == _Stage.done
                        ? 'This is your Home now'
                        : 'Your Home will look like this',
                    style: TextStyle(color: AppTheme.textSec(context)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// What this kind of shop sells, for the elephant to carry.
  List<String> get _goods =>
      goodsForShopType(_plan?.preset.id ?? 'other').toList();

  Widget _road(BuildContext context) {
    final done = _steps.values.where((s) => s == SetupStepState.done).length;
    final white = TextButton.styleFrom(foregroundColor: Colors.white);
    return SetupRoad(
      progress: switch (_stage) {
        _Stage.describe => 0,
        _Stage.thinking => .28,
        _Stage.review => .5,
        _Stage.building => .5 + .42 * done / _steps.length,
        _Stage.done => 1,
      },
      name: _plan?.details.businessName ?? _knownName,
      // One thing in the crate for every step that has really been done.
      goods: switch (_stage) {
        _Stage.building => _goods.take(done).toList(),
        _Stage.done => _goods,
        _ => const [],
      },
      arrived: _stage == _Stage.done,
      leading: _stage == _Stage.review
          ? IconButton(
              tooltip: 'Back',
              color: Colors.white,
              onPressed: () => _go(_Stage.describe),
              icon: const Icon(Icons.arrow_back_rounded),
            )
          : null,
      trailing: _stage == _Stage.describe || _stage == _Stage.review
          ? TextButton(
              style: white,
              onPressed: _isExisting ? _cancel : _skip,
              child: Text(_isExisting ? 'Cancel' : 'Skip for now'),
            )
          : null,
    );
  }

  Widget? _bottomBar(BuildContext context) {
    final (label, onPressed) = switch (_stage) {
      _Stage.review => ('Looks good, set it up', _build),
      _Stage.done => ('Go to Home', _leave),
      _ => (null, null),
    };
    if (label == null) return null;
    return ColoredBox(
      color: AppTheme.surface(context),
      child: BottomActionBar(
        maxWidth: 600,
        child: ShimmerButton(label: label, onPressed: onPressed),
      ),
    );
  }

  Widget _body(BuildContext context) => switch (_stage) {
    _Stage.describe => SetupDescribeStep(
      controller: _description,
      isExisting: _isExisting,
      onSubmit: _describe,
      onPickType: _pickType,
      onUseRecords: _inUse == null ? null : _useRecords,
      createVoice: widget.createVoice,
    ),
    _Stage.thinking => SetupWaiting(onCancel: _cancelThinking),
    _Stage.review => SetupReviewStep(
      key: ValueKey(_answer),
      plan: _plan!,
      isExisting: _isExisting,
      onChanged: (plan) => setState(() => _plan = plan),
      onRefine: _refine,
      onLook: _look,
      settings: [
        for (final MapEntry(:key, :value) in _plan!.settings.entries)
          if (ShopOptions.byId(key) case final option?)
            if (option.need == null || _plan!.needs.contains(option.need))
              SetupChange(option, value),
      ],
    ),
    _Stage.building => SetupBuildingStep(
      steps: _steps,
      onRetry: _build,
      onContinue: _finished,
    ),
    _Stage.done => _done(context),
  };

  Widget _done(BuildContext context) {
    final vis = FeatureVisibility.watch(context);
    return SetupDoneStep(
      businessName: _plan!.details.businessName,
      isExisting: _isExisting,
      productCount: context.select<ProductProvider, int>(
        (p) => p.totalProducts,
      ),
      onFilmShop: vis.allowsId('shopScan')
          ? () => Navigator.pushNamed(context, AppRoutes.shopScan)
          : null,
      onScanBill: vis.allowsId(FeatureMap.billPhotos)
          ? () => BillScanFlow.start(context)
          : null,
      onImport: vis.isOpen('excelImport')
          ? () => Navigator.pushNamed(context, AppRoutes.excelImport)
          : null,
      onScanBarcode: vis.allowsId('barcodeScanner') ? _scanFirstItem : null,
      onType: () => Navigator.pushNamed(context, AppRoutes.addProduct),
      questionsLeft: SetupGuide(ShopSettings.watch(context)).progress.left,
      onGoOn: _goOn,
    );
  }
}
