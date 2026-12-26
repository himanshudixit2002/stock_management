import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';

import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/settings_catalog.dart';
import '../../config/theme.dart';
import '../../models/company_plan_model.dart';
import '../../models/user_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/category_provider.dart';
import '../../providers/home_customization_provider.dart';
import '../../providers/notification_provider.dart';
import '../../providers/role_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/theme_provider.dart';
import '../../services/local_notification_service.dart';
import '../../services/notification_engine.dart';
import '../../services/workspace_needs.dart';
import '../../utils/person_key.dart';
import '../../utils/desk.dart';
import '../../utils/responsive.dart';
import '../../widgets/app_bar_title_row.dart';
import '../../widgets/app_list_row.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/confirm_sign_out.dart';
import '../../widgets/desk/record_pane.dart';
import '../../widgets/floating_nav_padding.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/record_card.dart';
import '../../widgets/tab_context_header.dart';
import '../../widgets/guide/guide_face.dart';
import '../../widgets/guide/guide_layer.dart';
import 'manage_list_sheet.dart';
import 'settings_context.dart';
import 'settings_page_shell.dart';
import 'settings_search.dart';
import 'settings_search_field.dart';
import 'settings_summaries.dart';
import 'widgets/shop_card.dart';

/// The Settings hub.
///
/// This screen used to render twelve sections and forty-odd destinations on one
/// scroll. Two things were wrong with that. Finding anything meant scrolling
/// past everything; and the rows said only what they were called —
/// "Appearance", "Notifications" — so answering "is dark mode on?" cost a tap
/// and a trip back.
///
/// It is now a few plainly named rows in three groups, each carrying its own
/// current state, over a
/// search that indexes every setting in the app rather than only the rows that
/// happen to be on screen. Both the rows and the search read
/// [SettingsCatalog], so a setting appears here exactly when it is findable
/// there.
///
/// On a computer it is a list of names at the left with the chosen page beside
/// it, as in the settings of any program there. The first page opens by itself.
class SettingsScreen extends StatefulWidget {
  /// True when this is the Settings tab inside the home shell.
  ///
  /// Explicit rather than inferred from [initialSection]: the tab renders with
  /// no AppBar and reserves room for the floating nav, and a *pushed*
  /// `/settings` that guessed "tab" from a null argument would come up with no
  /// app bar and no way back.
  final bool isTab;

  final String? initialSection;
  const SettingsScreen({super.key, this.isTab = false, this.initialSection});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _searchController = TextEditingController();
  String _query = '';
  String _appVersion = '';

  @override
  void initState() {
    super.initState();
    _loadVersion();
    // Deep entry from Stock In / Transfer / Adjustment, which send someone here
    // when a product has no locations to pick from. In initState rather than
    // build: a side effect in build runs again on every rebuild, and only a
    // one-shot bool was stopping it opening the sheet twice.
    final section = widget.initialSection;
    if (section != null && ManageListAction.all.contains(section)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) showManageListAction(context, section);
      });
    }
  }

  Future<void> _loadVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (mounted) setState(() => _appVersion = info.version);
    } catch (_) {
      // The Help row falls back to a static description without it.
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // On a computer
  // ---------------------------------------------------------------------------

  static const double _listWidth = 340;

  /// Whether the first page has opened by itself since somebody came here. Once
  /// is enough: closing it shows this page as wide as it was before.
  bool _begun = false;

  /// Opens a page beside the list, or over it where there is no room for two.
  Future<void> _open(String route, {String? anchor, required String id}) async {
    final host = context.findAncestorStateOfType<RecordPaneHostState>();
    if (host == null ||
        !host.hasRoom ||
        host.widget.wholePage(route) ||
        // The guide is a page of its own, without the menu.
        route.startsWith(AppRoutes.setupGuide)) {
      Navigator.pushNamed(context, route, arguments: anchor);
      return;
    }
    // Closed first, so that a click on the open one starts it again. It may be
    // several pages deep by now, or at another setting.
    if (!await host.closePane() || !mounted) return;
    openRecord(
      context,
      route,
      arguments: anchor,
      id: id,
      listWidth: _listWidth,
      stays: true,
    );
  }

  void _openCategory(SettingsCategory category) => _open(
    // Somebody may be allowed to change the jobs, and not to see the people. And the
    // people can be switched off in super admin.
    category.id == SettingsCategoryId.people &&
            !FeatureVisibility.read(context).allowsId('userManagement')
        ? AppRoutes.roles
        : category.route,
    id: category.id.name,
  );

  void _openLeaf(SettingsLeaf leaf) {
    final destination = leaf.destination;
    final route = routeOf(destination);
    // The law pages of the web, and what is here already.
    if (destination is LinkTarget || route == AppRoutes.settings) {
      openSetting(context, leaf);
    } else {
      _open(route, anchor: anchorOf(destination), id: leaf.id);
    }
  }

  /// Whether the page beside the list belongs to [id]. One found with the search
  /// has a name of its own.
  bool _isOpen(SettingsCategoryId id) =>
      isOpenBeside(context, id.name) ||
      SettingsCatalog.leaves.any(
        (leaf) => leaf.category == id && isOpenBeside(context, leaf.id),
      );

  /// The names at the left of the open page.
  Widget _sideList(
    BuildContext context,
    SettingsVisibilityContext ctx,
    UserModel user,
  ) {
    final categories = SettingsCatalog.hubRowCategories(ctx);
    final setup = SettingsCatalog.leafById('features.setup')!;
    final query = _query.trim();
    final hits = query.isEmpty
        ? const <SettingsSearchHit>[]
        : searchSettings(query, ctx: ctx);

    final order = <(String, VoidCallback)>[
      if (query.isNotEmpty)
        for (final hit in hits) (hit.leaf.id, () => _openLeaf(hit.leaf))
      else ...[
        (
          SettingsCategoryId.account.name,
          () => _open(AppRoutes.profile, id: SettingsCategoryId.account.name),
        ),
        for (final group in SettingsHubGroup.values)
          for (final category in categories)
            if (category.group == group)
              (category.id.name, () => _openCategory(category)),
      ],
    ];
    // Up and down go through them.
    context.findAncestorStateOfType<RecordPaneHostState>()?.inOrder(order);

    return Material(
      type: MaterialType.transparency,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 14),
            child: Semantics(
              container: true,
              header: true,
              child: Text(
                'Settings',
                style: AppTheme.display(24, color: AppTheme.textPri(context)),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SettingsSearchField(
              controller: _searchController,
              onChanged: (v) => setState(() => _query = v),
              onSubmitted: hits.isEmpty
                  ? null
                  : () => _openLeaf(hits.first.leaf),
            ),
          ),
          Expanded(
            child: ListView(
              primary: false,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              children: [
                if (query.isNotEmpty) ...[
                  for (final hit in hits)
                    _Line(
                      key: ValueKey(hit.leaf.id),
                      picture: ToyBlock(
                        icon: hit.leaf.icon,
                        color: hit.leaf.accent,
                        size: 32,
                      ),
                      title: hit.leaf.title,
                      line: hit.breadcrumb,
                      open: isOpenBeside(context, hit.leaf.id),
                      onTap: () => _openLeaf(hit.leaf),
                    ),
                  if (hits.isEmpty) SettingsNoMatches(query: query),
                ] else ...[
                  _Line(
                    picture: LetterBlock(user.name, size: 32),
                    title: user.name.trim().isEmpty
                        ? 'Your account'
                        : user.name,
                    line: _summaryFor(SettingsCategoryId.account, user),
                    open: _isOpen(SettingsCategoryId.account),
                    onTap: order.first.$2,
                  ),
                  ShopCard(
                    onOpen: (anchor) => _open(
                      AppRoutes.billingSettings,
                      anchor: anchor,
                      id: SettingsCategoryId.billing.name,
                    ),
                  ),
                  for (final group in SettingsHubGroup.values) ...[
                    if (categories.any((c) => c.group == group))
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 14, 10, 6),
                        child: Semantics(
                          container: true,
                          header: true,
                          child: Text(
                            group.title,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.textTer(context),
                            ),
                          ),
                        ),
                      ),
                    if (group == SettingsHubGroup.business &&
                        isSettingVisible(setup, ctx))
                      _Line(
                        picture: ToyBlock(
                          icon: setup.icon,
                          color: setup.accent,
                          size: 32,
                        ),
                        title: setup.title,
                        line: setup.subtitle,
                        onTap: () => _openLeaf(setup),
                      ),
                    for (final category in categories)
                      if (category.group == group)
                        _Line(
                          key: ValueKey(category.id),
                          picture: ToyBlock(
                            icon: category.icon,
                            color: category.accent,
                            size: 32,
                          ),
                          title: category.title,
                          line: _summaryFor(category.id, user),
                          open: _isOpen(category.id),
                          onTap: () => _openCategory(category),
                        ),
                  ],
                  const SizedBox(height: 14),
                  _LogoutButton(onPressed: () => _confirmLogout(context)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Row summaries
  // ---------------------------------------------------------------------------

  /// The live second line for [id].
  ///
  /// This is what makes a hub of nine rows better than a list of forty rather
  /// than merely shorter: the row answers the question without being opened.
  /// Each case reads only the providers its own category depends on, and passes
  /// a `loaded` flag, so a row shows a plain description until its data is real
  /// instead of flashing a default it is about to correct.
  String _summaryFor(SettingsCategoryId id, UserModel user) {
    final settings = context.watch<SettingsProvider>();

    switch (id) {
      case SettingsCategoryId.account:
        // No role here: the profile card shows it as a badge, and appending it
        // to a long email only pushed it past the ellipsis.
        return accountSummary(
          email: PersonKey.signInWords(user.email),
          roleLabel: '',
        );

      case SettingsCategoryId.appearance:
        final home = context.watch<HomeCustomizationProvider>();
        return appearanceSummary(
          mode: context.watch<ThemeProvider>().themeMode,
          // Counted as Home shows them: a staff member whose role lacks one of
          // the defaults sees five cards, and this used to say six.
          quickActionCount: home
              .visibleActions(FeatureVisibility.watch(context))
              .length,
          loaded: home.isLoaded,
        );

      case SettingsCategoryId.notifications:
        final notifications = context.watch<NotificationProvider>();
        final prefs = notifications.prefs;
        // Counted over the kinds this member can act on, as the
        // notification settings page now lists them.
        final relevant = AlertType.all.where(notifications.isTypeRelevant);
        return notificationsSummary(
          enabled: relevant.where(prefs.enabledTypes.contains).length,
          total: relevant.length,
          expiryDays: prefs.expiryWarningDays,
          trayAvailable: LocalNotificationService.instance.isSupported,
        );

      case SettingsCategoryId.features:
        return featuresSummary(
          businessLabel: settings.businessLabel,
          on: WorkspaceNeeds(
            settings,
            context.watch<BillingSettingsProvider>(),
          ).active.length,
          loaded: settings.isInitialized,
        );

      case SettingsCategoryId.billing:
        final billing = context.watch<BillingSettingsProvider>();
        final b = billing.settings;
        return billingSummary(
          loaded: billing.isInitialized,
          currencySymbol: b.currencySymbol,
          taxLabel: b.taxLabel,
          taxRate: b.defaultTaxRate,
          enableTax: b.enableTax,
          invoicePrefix: b.invoicePrefix,
          nextInvoiceNumber: b.nextInvoiceNumber,
        );

      case SettingsCategoryId.catalog:
        return catalogSummary(
          categories: context.watch<CategoryProvider>().categories.length,
          companies: settings.companies.length,
          subCategories: settings.sizes.length,
          locations: settings.locations.length,
          loaded: settings.isInitialized,
        );

      case SettingsCategoryId.people:
        return 'Who works here, and what each may do';

      case SettingsCategoryId.team:
        return settings.vendorsEnabled
            ? 'Who buys from you, and who you buy from'
            : 'Who buys from you';

      case SettingsCategoryId.data:
        return dataSummary(
          canImport: user.hasPermission(AppPermissions.importData),
          canExport: user.hasPermission(AppPermissions.exportData),
          canDataHealth: user.hasPermission(
            AppPermissions.manageCompanySettings,
          ),
        );

      case SettingsCategoryId.plan:
        return planSummary(
          planLabel: settings.plan.label,
          usable: settings.isWorkspaceUsable,
          statusNote: settings.workspaceStatusNote,
          loaded: settings.isInitialized,
          free: PlanCatalog.freeForAll,
        );

      case SettingsCategoryId.help:
        return helpSummary(appVersion: _appVersion);
    }
  }

  /// The hub's rows under their headings. Which categories qualify is
  /// [SettingsCatalog.hubRowCategories]; this only renders them.
  List<Widget> _groups(
    BuildContext context,
    SettingsVisibilityContext ctx,
    UserModel user,
  ) {
    final categories = SettingsCatalog.hubRowCategories(ctx);
    final setup = SettingsCatalog.leafById('features.setup')!;
    return [
      for (final group in SettingsHubGroup.values)
        SettingsGroup(
          title: group.title,
          children: [
            if (group == SettingsHubGroup.business &&
                isSettingVisible(setup, ctx))
              AppListRow(
                icon: setup.icon,
                accent: setup.accent,
                title: setup.title,
                subtitle: setup.subtitle,
                onTap: () => _openLeaf(setup),
              ),
            for (final category in categories)
              if (category.group == group)
                AppListRow(
                  key: ValueKey(category.id),
                  icon: category.icon,
                  accent: category.accent,
                  title: category.title,
                  subtitle: _summaryFor(category.id, user),
                  onTap: () => _openCategory(category),
                ),
          ],
        ),
    ];
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().currentUser;
    if (user == null) return const SizedBox.shrink();

    final ctx = settingsVisibilityContext(context);
    final query = _query.trim();
    final searching = query.isNotEmpty;

    // Only reserve space for the floating nav when this screen is the Settings
    // tab in the shell (no pushed AppBar). When opened as a sub-route there is
    // no floating nav, and there is none while the keyboard is up either.
    final isTabShell = widget.isTab;
    final navInset = isTabShell ? floatingNavContentInset(context) : 0.0;
    final horizontal = Responsive.horizontalPadding(context);

    final width = MediaQuery.sizeOf(context).width;
    // This tab stays alive behind the others. Its first page waits until
    // somebody looks at it.
    if (!Visibility.of(context)) _begun = false;
    final begins =
        !_begun &&
        Visibility.of(context) &&
        Desk.hasMenu(context) &&
        width >= Desk.paneFrom &&
        context.findAncestorStateOfType<RecordPaneHostState>() != null;
    if (begins) {
      _begun = true;
      final first = _firstPage(ctx);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openCategory(first);
      });
    }
    if (begins || Desk.hasMenu(context) && width <= _listWidth) {
      final list = DecoratedBox(
        decoration: BoxDecoration(color: AppTheme.bg(context)),
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: _listWidth,
            child: _sideList(context, ctx, user),
          ),
        ),
      );
      return isTabShell ? list : Scaffold(body: list);
    }

    final body = SafeArea(
      bottom: false,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: Responsive.contentMaxWidth(context),
          ),
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.fromLTRB(
              horizontal,
              AppTheme.spacingMD,
              horizontal,
              40 + navInset,
            ),
            children: [
              // On a phone the other tabs have their name and Chiku's door at the
              // top, too.
              if (isTabShell &&
                  !Responsive.isWide(context) &&
                  GuideLayer.of(context) != null)
                const _PhoneHead(),
              if (isTabShell && Responsive.isWide(context))
                const Padding(
                  padding: EdgeInsets.only(bottom: AppTheme.spacingMD),
                  child: CompactTabHeader(
                    icon: Icons.settings_rounded,
                    title: 'Settings and account',
                    subtitle: 'Your choices, features, data and team',
                    initiallyExpanded: true,
                    padding: EdgeInsets.zero,
                  ),
                ),
              _ProfileCard(
                user: user,
                summary: _summaryFor(SettingsCategoryId.account, user),
                onTap: () => _open(
                  AppRoutes.profile,
                  id: SettingsCategoryId.account.name,
                ),
              ),
              // Its place stays while somebody searches. Without it the field below
              // was built again after the first letter, and lost the cursor.
              if (searching)
                const SizedBox.shrink()
              else
                ShopCard(
                  onOpen: (anchor) => _open(
                    AppRoutes.billingSettings,
                    anchor: anchor,
                    id: SettingsCategoryId.billing.name,
                  ),
                ),
              const SizedBox(height: AppTheme.spacingMD),
              SettingsSearchField(
                controller: _searchController,
                onChanged: (v) => setState(() => _query = v),
              ),
              if (searching)
                SettingsSearchResults(
                  hits: searchSettings(query, ctx: ctx),
                  query: query,
                  onOpen: _openLeaf,
                )
              else ...[
                // Built here rather than above the ListView so a keystroke
                // does not also rebuild nine rows, each of which watches
                // several providers to compose its summary.
                _HubGroups(groups: _groups(context, ctx, user)),
                const SizedBox(height: AppTheme.spacingSM),
                _LogoutButton(onPressed: () => _confirmLogout(context)),
              ],
            ],
          ),
        ),
      ),
    );

    // The same gradient ground on both paths. This screen renders either as a
    // shell tab or as a pushed sub-route, and only the pushed one used to get
    // the gradient — so Settings looked different depending on how you reached
    // it.
    final grounded = Container(
      decoration: BoxDecoration(gradient: AppTheme.scaffoldGrad(context)),
      child: body,
    );

    if (!isTabShell) {
      return PageScaffold(
        backgroundColor: AppTheme.bg(context),
        appBar: AppBar(
          title: AppBarTitleRow(
            icon: Icons.settings_rounded,
            color: AppTheme.primary(context),
            title: 'Settings',
          ),
        ),
        body: grounded,
      );
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    // Was SystemUiOverlayStyle.light/.dark, whose presets carry an opaque black
    // systemNavigationBarColor -- that painted a black gesture bar on this
    // screen alone while every other screen stayed transparent.
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: AppTheme.systemBars(isDark),
      child: grounded,
    );
  }

  /// The first one of the list, or the one with the list somebody was sent here
  /// to change.
  SettingsCategory _firstPage(SettingsVisibilityContext ctx) {
    final categories = SettingsCatalog.hubRowCategories(ctx);
    if (ManageListAction.all.contains(widget.initialSection)) {
      final lists = categories
          .where((c) => c.id == SettingsCategoryId.catalog)
          .firstOrNull;
      if (lists != null) return lists;
    }
    return [
      for (final group in SettingsHubGroup.values)
        ...categories.where((c) => c.group == group),
    ].first;
  }

  void _confirmLogout(BuildContext context) async {
    final confirmed = await confirmSignOut(context);
    if (confirmed && context.mounted) {
      await context.read<AuthProvider>().logout();
      if (context.mounted) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    }
  }
}

/// The hub's groups: one column on phones, two on a wide desktop, where the
/// business group stands beside the others.
class _HubGroups extends StatelessWidget {
  const _HubGroups({required this.groups});

  final List<Widget> groups;

  @override
  Widget build(BuildContext context) {
    Widget column(Iterable<Widget> children) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: children.toList(),
    );
    final wide = kIsWeb && Responsive.isDesktop(context);
    if (!wide && !Desk.hasMenu(context)) return column(groups);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: column(groups.take(1))),
        const SizedBox(width: AppTheme.spacingLG),
        Expanded(child: column(groups.skip(1))),
      ],
    );
  }
}

/// One name in the list at the left of a computer. It says what it is set to,
/// and is painted while its page is open.
class _Line extends StatelessWidget {
  const _Line({
    super.key,
    required this.picture,
    required this.title,
    required this.onTap,
    this.line,
    this.open = false,
  });

  final Widget picture;
  final String title;
  final String? line;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 2),
    child: Semantics(
      button: true,
      selected: open,
      child: Material(
        color: open ? AppTheme.primaryTint(context) : Colors.transparent,
        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppTheme.radiusMD),
          hoverColor: AppTheme.hoverTint(context),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(
              children: [
                picture,
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.3,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.textPri(context),
                        ),
                      ),
                      if (line case final line?)
                        Text(
                          line,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.35,
                            color: AppTheme.textSec(context),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// The signed-in user, and the way into their account.
class _ProfileCard extends StatelessWidget {
  const _ProfileCard({
    required this.user,
    required this.summary,
    required this.onTap,
  });

  final UserModel user;
  final String summary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      borderRadius: AppTheme.radiusMD,
      useContentVariant: true,
      padding: EdgeInsets.zero,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            // The full account screen, rather than the three bottom sheets
            // Settings used to carry its own copies of.
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppTheme.spacingLG,
                vertical: AppTheme.spacingMD,
              ),
              child: Row(
                children: [
                  LetterBlock(user.name),
                  const SizedBox(width: AppTheme.spacingMD),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          user.name.trim().isEmpty ? 'Your account' : user.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          summary,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: AppTheme.textSec(context)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppTheme.spacingSM),
                  // Capped: a long custom role name squeezed the user's own
                  // name down to an ellipsis.
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 140),
                    child: _RoleBadge(user: user),
                  ),
                  const SizedBox(width: AppTheme.spacingXS),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: AppTheme.iconMute(context),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The signed-in user's role.
///
/// A badge rather than another clause on the summary line: appended to a long
/// email it was the first thing the ellipsis ate.
class _RoleBadge extends StatelessWidget {
  const _RoleBadge({required this.user});

  final UserModel user;

  @override
  Widget build(BuildContext context) {
    final role = context.watch<RoleProvider>().nameOf(
      user.roleId,
      role: user.role,
    );
    if (role.isEmpty) return const SizedBox.shrink();
    return StatusBadge(role, color: AppTheme.primaryColor);
  }
}

/// "Settings", and Chiku's round door at the end of it.
class _PhoneHead extends StatelessWidget {
  const _PhoneHead();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              'Settings',
              style: AppTheme.display(20, color: AppTheme.textPri(context)),
            ),
          ),
        ),
        const GuideFace(room: 0),
      ],
    ),
  );
}

class _LogoutButton extends StatelessWidget {
  const _LogoutButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    // Quiet on purpose. It was a solid red bar, the loudest thing on a screen
    // people open to change something else.
    final btn = OutlinedButton.icon(
      onPressed: onPressed,
      icon: const Icon(Icons.logout_rounded, size: 20),
      label: const Text('Log out'),
      style: OutlinedButton.styleFrom(
        foregroundColor: AppTheme.danger(context),
        side: BorderSide(color: AppTheme.dividerC(context)),
        minimumSize: const Size(double.infinity, 50),
      ),
    );
    if (!Responsive.isDesktop(context)) return btn;
    return Align(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: btn,
      ),
    );
  }
}
