import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../config/app_navigation.dart';
import '../../config/business_needs.dart';
import '../../config/feature_visibility.dart';
import '../../config/routes.dart';
import '../../config/shop_type_presets.dart';
import '../../config/theme.dart';
import '../../models/workspace_setup_plan.dart';
import '../../providers/auth_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/category_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/nova_voice_service.dart';
import '../../services/workspace_needs.dart';
import '../../services/workspace_setup_applier.dart';
import '../../services/workspace_setup_service.dart';
import '../../services/workspace_usage_probe.dart';
import '../../utils/responsive.dart';
import '../../utils/signup_defaults.dart';
import '../../widgets/bottom_action_bar.dart';
import '../../widgets/feature_tour.dart';
import '../ai/widgets/nova_orb.dart';
import '../bills/bill_scan_flow.dart';
import 'widgets/setup_describe_step.dart';
import 'widgets/setup_finish_step.dart';
import 'widgets/setup_review_step.dart';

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

  /// In a workspace already in use, keeps everything it has records for and
  /// leaves its own lists alone.
  Future<WorkspaceSetupPlan> _fitToWorkspace(WorkspaceSetupPlan plan) async {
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
      final ok = await _applier.run(step, plan);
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
    // Setup has just explained the app; a tour of it on top is one too many.
    await FeatureTour.markCompleted();
    if (mounted) _go(_Stage.done);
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
        body: Container(
          decoration: BoxDecoration(gradient: AppTheme.scaffoldGrad(context)),
          child: SafeArea(
            bottom: false,
            child: Column(
              children: [
                _topBar(context),
                Expanded(
                  child: SingleChildScrollView(
                    controller: _scroll,
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: EdgeInsets.fromLTRB(
                      20,
                      AppTheme.spacingSM,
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
              ],
            ),
          ),
        ),
        bottomNavigationBar: _bottomBar(context),
      ),
    );
  }

  Widget _topBar(BuildContext context) => SizedBox(
    height: 52,
    child: Row(
      children: [
        if (_stage == _Stage.review)
          IconButton(
            tooltip: 'Back',
            onPressed: () => _go(_Stage.describe),
            icon: const Icon(Icons.arrow_back_rounded),
          ),
        const Spacer(),
        if (_stage == _Stage.describe || _stage == _Stage.review)
          Padding(
            padding: const EdgeInsets.only(right: AppTheme.spacingSM),
            child: TextButton(
              onPressed: _isExisting ? _leave : _skip,
              child: Text(_isExisting ? 'Cancel' : 'Skip for now'),
            ),
          ),
      ],
    ),
  );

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
        maxWidth: 560,
        minimum: const EdgeInsets.fromLTRB(20, 12, 20, 12),
        child: SizedBox(
          width: double.infinity,
          height: 52,
          child: ElevatedButton(
            onPressed: onPressed,
            // The theme's own padding leaves too little of this height for the
            // text, and cut the tails off its letters.
            style: ElevatedButton.styleFrom(padding: EdgeInsets.zero),
            child: Text(label),
          ),
        ),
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
    _Stage.thinking => _Thinking(onCancel: _cancelThinking),
    _Stage.review => SetupReviewStep(
      key: ValueKey(_answer),
      plan: _plan!,
      isExisting: _isExisting,
      onChanged: (plan) => setState(() => _plan = plan),
      onRefine: _refine,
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
      onScanBill: vis.allowsId('aiAssistant')
          ? () => BillScanFlow.start(context)
          : null,
      onImport: () => Navigator.pushNamed(context, AppRoutes.excelImport),
      onScanBarcode: vis.allowsId('barcodeScanner') ? _scanFirstItem : null,
      onType: () => Navigator.pushNamed(context, AppRoutes.addProduct),
    );
  }
}

class _Thinking extends StatelessWidget {
  const _Thinking({required this.onCancel});

  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(
      top: Responsive.isMobile(context) ? 96 : 140,
      bottom: AppTheme.spacingXL,
    ),
    child: Semantics(
      liveRegion: true,
      child: Column(
        children: [
          const NovaOrb(size: 96, mood: NovaMood.thinking),
          const SizedBox(height: AppTheme.spacingXL),
          Text(
            'Working out what you need…',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: AppTheme.spacingLG),
          TextButton(onPressed: onCancel, child: const Text('Cancel')),
        ],
      ),
    ),
  );
}
