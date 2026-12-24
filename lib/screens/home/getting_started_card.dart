import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/feature_visibility.dart';
import '../../config/motion.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/user_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/billing_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/product_provider.dart';
import '../../services/getting_started_cache.dart';
import '../../utils/dialogs.dart';
import '../../widgets/animations.dart';
import '../../widgets/burst.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/product_visuals.dart';
import '../products/widgets/add_products_ways.dart';

/// The first steps of a new shop, on top of Home until they are done.
///
/// Three things turn an empty app into a useful one: enough products, the first
/// sale, and the shop's own name on its bills. Each is ticked off by what is
/// really there, never by hand:
///   * Add products   → [GettingStartedCard.enoughProducts] of them
///   * First sale     → a bill exists (only while billing is on)
///   * Shop details   → a business name is saved (only while billing is on)
///
/// Inviting somebody is offered but not counted: most small shops are one
/// person, and theirs used to stay at "3 of 4 done" for ever.
///
/// Only the *dismissed* flag is persisted (per company, via
/// [GettingStartedCache]). It can be folded, and goes for good once done.
class GettingStartedCard extends StatefulWidget {
  const GettingStartedCard({super.key, this.bottomGap = 0});

  /// From here on a shop is running and not just trying things out.
  static const enoughProducts = 10;

  /// Space below the card, applied only when it shows; once every step is
  /// done it renders nothing, and a fixed gap left an empty band on Home.
  final double bottomGap;

  @override
  State<GettingStartedCard> createState() => _GettingStartedCardState();
}

class _GettingStartedCardState extends State<GettingStartedCard> {
  final GettingStartedCache _cache = GettingStartedCache();

  bool _loaded = false;
  bool _dismissed = false;
  bool _expanded = true;

  /// It was there with something left to do, so finishing is news.
  bool _wasOpen = false;
  String _loadedForCompany = '';
  Stream<List<UserModel>>? _usersStream;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadDismissed());
  }

  Future<void> _loadDismissed() async {
    final companyId = context.read<AuthProvider>().currentUser?.companyId ?? '';
    final dismissed = await _cache.isDismissed(companyId);
    if (!mounted) return;
    setState(() {
      _loaded = true;
      _dismissed = dismissed;
      _loadedForCompany = companyId;
    });
  }

  Future<void> _dismiss(String companyId) async {
    HapticFeedback.selectionClick();
    setState(() => _dismissed = true);
    await _cache.setDismissed(companyId, true);
  }

  void _toggleExpanded() {
    HapticFeedback.selectionClick();
    setState(() => _expanded = !_expanded);
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().currentUser;
    if (user == null) return const SizedBox.shrink();

    // Re-check dismissed state if the active company changed under us.
    if (_loaded && _loadedForCompany != user.companyId) {
      _loaded = false;
      _usersStream = null;
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadDismissed());
    }

    // Setup tasks (invite team, enable billing) are admin/owner concerns.
    if (!user.isAdmin || !_loaded || _dismissed) {
      return const SizedBox.shrink();
    }

    final products = context.select<ProductProvider, int>(
      (p) => p.totalProducts,
    );
    final (billsLoaded, hasSold) = context
        .select<BillingProvider, (bool, bool)>(
          (b) => (
            b.hasLoaded,
            b.invoices.any((i) => i.isSales && !i.isDraft && !i.isCancelled),
          ),
        );
    final (billingEnabled, billingProfileDone) = context
        .select<BillingSettingsProvider, (bool, bool)>(
          (b) => (b.billingEnabled, b.settings.businessName.trim().isNotEmpty),
        );
    final vis = FeatureVisibility.watch(context);
    // Until the bills are here nobody knows whether there was a sale, and an
    // old shop must not see this card flash by.
    if (billingEnabled && !billsLoaded) return const SizedBox.shrink();

    _usersStream ??= context.read<AuthProvider>().getAllUsers();

    const enough = GettingStartedCard.enoughProducts;
    final steps = <_ChecklistStep>[
      _ChecklistStep(
        label: products == 0 ? 'Add your products' : 'Add $enough products',
        detail: products == 0
            ? 'By video, photo, Excel or typing'
            : '$products of $enough so far',
        icon: Icons.inventory_2_outlined,
        done: products >= enough,
        open: (context) => showAddProductsSheet(context),
      ),
      if (billingEnabled) ...[
        _ChecklistStep(
          label: 'Make your first sale',
          detail: 'Tap a product, take the money, done',
          icon: Icons.point_of_sale_outlined,
          done: hasSold,
          open: (context) => Navigator.pushNamed(
            context,
            vis.allowsId('fastPos')
                ? AppRoutes.fastPos
                : AppRoutes.createInvoice,
          ),
        ),
        _ChecklistStep(
          label: 'Put your shop\'s name on bills',
          detail: 'Name, phone and UPI',
          icon: Icons.storefront_outlined,
          done: billingProfileDone,
          open: (context) =>
              Navigator.pushNamed(context, AppRoutes.billingSettings),
        ),
      ],
    ];

    final completed = steps.where((s) => s.done).length;
    // Never nag a shop that is up and running.
    if (completed == steps.length) {
      if (_wasOpen) {
        _wasOpen = false;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          showBurst(this.context);
          showSuccessSnackBar(this.context, 'Your shop is up and running!');
        });
      }
      return const SizedBox.shrink();
    }
    _wasOpen = true;
    final next = steps.firstWhere((s) => !s.done);

    return Padding(
      padding: EdgeInsets.only(bottom: widget.bottomGap),
      child: FadeSlideIn(
        child: GlassPanel(
          useContentVariant: true,
          padding: const EdgeInsets.fromLTRB(14, 8, 6, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildHeader(context, completed, steps.length, user.companyId),
              AnimatedCrossFade(
                firstChild: const SizedBox(width: double.infinity, height: 0),
                secondChild: Padding(
                  padding: const EdgeInsets.only(top: 6, right: 8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // What is done needs no more attention; the ring above
                      // already gives the credit for it.
                      for (final step in steps)
                        if (!step.done)
                          _StepRow(step: step, first: identical(step, next)),
                      if (vis.has(AppPermissions.manageUsers))
                        StreamBuilder<List<UserModel>>(
                          stream: _usersStream,
                          builder: (context, snapshot) =>
                              (snapshot.data?.length ?? 2) > 1
                              ? const SizedBox.shrink()
                              : _StepRow(
                                  step: _ChecklistStep(
                                    label: 'Invite a helper',
                                    detail: 'Only if somebody works with you',
                                    icon: Icons.group_add_outlined,
                                    done: false,
                                    open: (context) => Navigator.pushNamed(
                                      context,
                                      AppRoutes.userManagement,
                                    ),
                                  ),
                                ),
                        ),
                    ],
                  ),
                ),
                crossFadeState: _expanded
                    ? CrossFadeState.showSecond
                    : CrossFadeState.showFirst,
                duration: reduceMotion(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 220),
                sizeCurve: Curves.easeOutCubic,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(
    BuildContext context,
    int completed,
    int total,
    String companyId,
  ) {
    return Row(
      children: [
        ProgressRing(
          percent: (completed * 100 / total).round(),
          size: 40,
          stroke: 4,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Get your shop going',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.textPri(context),
                ),
              ),
              Text(
                '$completed of $total done',
                style: TextStyle(
                  fontSize: 12,
                  color: AppTheme.textSec(context),
                ),
              ),
            ],
          ),
        ),
        IconButton(
          onPressed: _toggleExpanded,
          tooltip: _expanded ? 'Collapse' : 'Expand',
          visualDensity: VisualDensity.compact,
          icon: AnimatedRotation(
            turns: _expanded ? 0.5 : 0,
            duration: reduceMotion(context)
                ? Duration.zero
                : const Duration(milliseconds: 200),
            child: Icon(
              Icons.keyboard_arrow_down_rounded,
              color: AppTheme.iconMute(context),
            ),
          ),
        ),
        IconButton(
          onPressed: () => _dismiss(companyId),
          tooltip: 'Dismiss',
          visualDensity: VisualDensity.compact,
          icon: Icon(
            Icons.close_rounded,
            size: 18,
            color: AppTheme.iconMute(context),
          ),
        ),
      ],
    );
  }
}

class _ChecklistStep {
  final String label;
  final String detail;
  final IconData icon;
  final bool done;
  final void Function(BuildContext context) open;

  const _ChecklistStep({
    required this.label,
    required this.detail,
    required this.icon,
    required this.done,
    required this.open,
  });
}

/// One step still to do. The [first] is the one to take now, and looks it.
class _StepRow extends StatelessWidget {
  final _ChecklistStep step;
  final bool first;
  const _StepRow({required this.step, this.first = false});

  @override
  Widget build(BuildContext context) {
    final strong = AppTheme.primaryText(context);
    return Semantics(
      button: true,
      label: '${step.label}. ${step.detail}',
      excludeSemantics: true,
      child: Material(
        color: first ? AppTheme.primaryTint(context) : Colors.transparent,
        borderRadius: BorderRadius.circular(AppTheme.radiusSM),
        child: InkWell(
          onTap: () => step.open(context),
          borderRadius: BorderRadius.circular(AppTheme.radiusSM),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            child: Row(
              children: [
                Icon(step.icon, size: 22, color: strong),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        step.label,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: first ? FontWeight.w700 : FontWeight.w600,
                          color: first ? strong : AppTheme.textPri(context),
                        ),
                      ),
                      Text(
                        step.detail,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: AppTheme.textSec(context),
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.arrow_forward_ios_rounded,
                  size: 13,
                  color: AppTheme.iconMute(context),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
