import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import '../config/app_navigation.dart';
import '../config/motion.dart';
import '../config/routes.dart';
import '../config/theme.dart';
import '../utils/responsive.dart';
import '../utils/url_helper.dart';
import '../widgets/animated_list_item.dart';
import '../widgets/animations.dart';
import '../widgets/branded_splash.dart';
import '../widgets/glass_panel.dart';
import '../widgets/neumorphic.dart';

const _kGooglePlayListingUrl =
    'https://play.google.com/store/apps/details?id=com.stockmanager.stock_management';

const double _kLandingMaxWidth = 1180;

class LandingScreen extends StatelessWidget {
  const LandingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final screenW = MediaQuery.sizeOf(context).width;
    final isDesktopHero = screenW >= 920;

    return Scaffold(
      backgroundColor: AppTheme.bg(context),
      body: Container(
        decoration: BoxDecoration(gradient: AppTheme.scaffoldGrad(context)),
        child: SafeArea(
          child: SingleChildScrollView(
            child: Column(
              children: [
                _buildTopHeader(context, isDesktopHero),
                _centeredBand(context, _buildHeroSection(context, isDesktopHero)),
                _centeredBand(context, _buildCapabilitiesStrip(context)),
                _centeredBand(context, _buildFeatureCategories(context)),
                _centeredBand(context, _buildHighlightsGrid(context)),
                _centeredBand(context, _buildCtaSection(context)),
                _centeredBand(context, _buildFooter(context)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _centeredBand(BuildContext context, Widget child) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: _kLandingMaxWidth),
      child: child,
    ),
  );

  // --------------- UNIFIED TOP HEADER ---------------
  Widget _buildTopHeader(BuildContext context, bool isWide) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _kLandingMaxWidth),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            Responsive.horizontalPadding(context),
            16,
            Responsive.horizontalPadding(context),
            8,
          ),
          child: Row(
            children: [
              const NeumorphicEmblem(
                outerSize: 42,
                innerSize: 34,
                circular: false,
                darkCore: true,
                child: BrandLogo(size: 26),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'SmartShelfKart',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.textPri(context),
                    letterSpacing: -0.4,
                  ),
                ),
              ),
              if (isWide) ...[
                TextButton(
                  onPressed: () => context.pushAppRoute(AppRoutes.login),
                  style: TextButton.styleFrom(
                    foregroundColor: AppTheme.textSec(context),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                  ),
                  child: const Text('Sign in'),
                ),
                const SizedBox(width: 8),
              ],
              const NeumorphicThemeToggle(),
            ],
          ),
        ),
      ),
    );
  }

  // --------------- HERO ---------------
  Widget _buildHeroSection(BuildContext context, bool isDesktopHero) {
    final hPad = Responsive.horizontalPadding(context);

    if (isDesktopHero) {
      return Padding(
        padding: EdgeInsets.fromLTRB(hPad, 28, hPad, 28),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              flex: 6,
              child: _HeroCopyColumn(
                centered: false,
                onGetStarted: () => context.pushAppRoute(AppRoutes.register),
                onSignIn: () => context.pushAppRoute(AppRoutes.login),
              ),
            ),
            const SizedBox(width: 48),
            const Expanded(flex: 5, child: _HeroControlPreview()),
          ],
        ),
      );
    }

    final isDark = AppTheme.isDark(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 20),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(22, 28, 22, 24),
        decoration: BoxDecoration(
          color: AppTheme.surface(context),
          borderRadius: BorderRadius.circular(AppTheme.radiusCardXL),
          border: Border.all(
            color: isDark
                ? const Color(0xFF233040)
                : const Color(0xFFDCE4EE),
          ),
          boxShadow: AppTheme.neuShadow(context, level: 3),
        ),
        child: _HeroCopyColumn(
          centered: true,
          onGetStarted: () => context.pushAppRoute(AppRoutes.register),
          onSignIn: () => context.pushAppRoute(AppRoutes.login),
        ),
      ),
    );
  }

  // --------------- CAPABILITIES STRIP ---------------
  Widget _buildCapabilitiesStrip(BuildContext context) {
    const items = <(IconData, String)>[
      (Icons.shield_outlined, 'Role security'),
      (Icons.speed_rounded, 'Real-time sync'),
      (Icons.devices_rounded, 'Web & mobile'),
      (Icons.business_outlined, 'Multi-company'),
    ];
    final hPad = Responsive.horizontalPadding(context);

    return Padding(
      padding: EdgeInsets.fromLTRB(hPad, 6, hPad, 8),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Balanced 2x2 grid on narrow phones (no 3+1 orphan), 4-up on wide.
          final cols = constraints.maxWidth >= 680 ? 4 : 2;
          const spacing = 10.0;
          final tileW = (constraints.maxWidth - spacing * (cols - 1)) / cols;
          return Wrap(
            spacing: spacing,
            runSpacing: spacing,
            children: [
              for (final item in items)
                SizedBox(
                  width: tileW,
                  child: _CapBadge(item.$1, item.$2),
                ),
            ],
          );
        },
      ),
    );
  }

  // --------------- FEATURE CATEGORIES ---------------
  Widget _buildFeatureCategories(BuildContext context) {
    final hPad = Responsive.horizontalPadding(context);

    return Padding(
      padding: EdgeInsets.fromLTRB(hPad, 40, hPad, 16),
      child: Column(
        children: [
          Text(
            'One workspace. Every stock workflow.',
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w800,
              color: AppTheme.textPri(context),
              letterSpacing: -0.5,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Text(
              'Inventory moves, orders, billing, analytics, and team permissions aligned in one fast interface.',
              style: TextStyle(
                fontSize: 14.5,
                color: AppTheme.textTer(context),
                height: 1.5,
              ),
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(height: 26),
          LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final cols = width >= 920
                  ? 3
                  : width >= 600
                  ? 2
                  : 1;
              const spacing = 14.0;
              final cardW = (width - spacing * (cols - 1)) / cols;
              return Wrap(
                spacing: spacing,
                runSpacing: spacing,
                children: [
                  for (var i = 0; i < _featureGroups.length; i++)
                    AnimatedListItem(
                      index: i,
                      child: SizedBox(
                        width: cardW,
                        child: _FeatureGroupCard(
                          icon: _featureGroups[i].icon,
                          title: _featureGroups[i].title,
                          items: _featureGroups[i].items,
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  // --------------- HIGHLIGHTS GRID ---------------
  Widget _buildHighlightsGrid(BuildContext context) {
    const highlights = <(IconData, String, String)>[
      (
        Icons.qr_code_scanner_rounded,
        'Barcode Scanner',
        'Scan & look up instantly',
      ),
      (Icons.business_rounded, 'Multi-Company', 'Manage multiple businesses'),
      (Icons.upload_file_rounded, 'Excel Import/Export', 'Bulk data anytime'),
      (
        Icons.notifications_outlined,
        'Smart Alerts',
        'Low stock & expiry',
      ),
      (Icons.favorite_rounded, 'Favorites', 'Pin high-turnover SKUs'),
      (Icons.history_rounded, 'Audit Log', 'Full change traceability'),
    ];
    final hPad = Responsive.horizontalPadding(context);

    return Padding(
      padding: EdgeInsets.fromLTRB(hPad, 28, hPad, 16),
      child: Column(
        children: [
          Text(
            'Built for daily operations',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: AppTheme.textPri(context),
              letterSpacing: -0.2,
            ),
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final cols = width >= 880
                  ? 3
                  : width >= 500
                  ? 2
                  : 1;
              const spacing = 12.0;
              final cardW = (width - spacing * (cols - 1)) / cols;
              return Wrap(
                spacing: spacing,
                runSpacing: spacing,
                children: highlights.asMap().entries.map((e) {
                  final h = e.value;
                  return AnimatedListItem(
                    index: e.key,
                    child: SizedBox(
                      width: cardW,
                      child: _HighlightChip(
                        icon: h.$1,
                        title: h.$2,
                        subtitle: h.$3,
                      ),
                    ),
                  );
                }).toList(),
              );
            },
          ),
        ],
      ),
    );
  }

  // --------------- CTA ---------------
  Widget _buildCtaSection(BuildContext context) {
    final hPad = Responsive.horizontalPadding(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(hPad, 32, hPad, 24),
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.symmetric(
          horizontal: hPad + 16,
          vertical: 38,
        ),
        decoration: BoxDecoration(
          gradient: AppTheme.heroGrad(context),
          borderRadius: BorderRadius.circular(AppTheme.radiusCardXL),
          border: Border.all(
            color: const Color(0xFF22D3EE).withValues(alpha: 0.22),
          ),
          boxShadow: AppTheme.coloredShadow(const Color(0xFF0C5E75)),
        ),
        child: Column(
          children: [
            const Text(
              'Ready to take control of your inventory?',
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w800,
                color: Colors.white,
                letterSpacing: -0.5,
                height: 1.2,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'Full MAX access, free. No credit card required.',
              style: TextStyle(
                fontSize: 14,
                color: Colors.white.withValues(alpha: 0.88),
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 22),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 280),
              child: ElevatedButton(
                onPressed: () => context.pushAppRoute(AppRoutes.register),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: AppTheme.primaryDark,
                  minimumSize: const Size(double.infinity, 50),
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppTheme.radiusMD),
                  ),
                ),
                child: const Text(
                  'Create Free Account',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // --------------- FOOTER ---------------
  Widget _buildFooter(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: Responsive.horizontalPadding(context),
        vertical: 20,
      ),
      child: Column(
        children: [
          Wrap(
            spacing: 18,
            runSpacing: 6,
            alignment: WrapAlignment.center,
            children: [
              _FooterLink(
                label: 'Privacy Policy',
                onTap: () {
                  if (kIsWeb) {
                    openUrl(context, 'https://smartshelfkart.com/privacy-policy');
                  } else {
                    context.pushAppRoute(AppRoutes.privacyPolicy);
                  }
                },
              ),
              _FooterLink(
                label: 'Terms',
                onTap: () {
                  if (kIsWeb) {
                    openUrl(context, 'https://smartshelfkart.com/terms');
                  } else {
                    context.pushAppRoute(AppRoutes.terms);
                  }
                },
              ),
              _FooterLink(
                label: 'Support',
                onTap: () {
                  if (kIsWeb) {
                    openUrl(context, 'https://smartshelfkart.com/support');
                  } else {
                    context.pushAppRoute(AppRoutes.support);
                  }
                },
              ),
              _FooterLink(
                label: 'Data Deletion',
                onTap: () {
                  if (kIsWeb) {
                    openUrl(context, 'https://smartshelfkart.com/data-deletion');
                  } else {
                    context.pushAppRoute(AppRoutes.dataDeletion);
                  }
                },
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '\u00A9 2026 SmartShelfKart. All rights reserved.',
            style: TextStyle(
              fontSize: 12,
              color: AppTheme.textTer(context),
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroCopyColumn extends StatelessWidget {
  final bool centered;
  final VoidCallback onGetStarted;
  final VoidCallback onSignIn;

  const _HeroCopyColumn({
    required this.centered,
    required this.onGetStarted,
    required this.onSignIn,
  });

  @override
  Widget build(BuildContext context) {
    final crossAlign = centered
        ? CrossAxisAlignment.center
        : CrossAxisAlignment.start;
    final textAlign = centered ? TextAlign.center : TextAlign.left;
    final isDark = AppTheme.isDark(context);

    final primaryBtn = ShimmerButton(
      label: 'Get Started Free',
      icon: Icons.arrow_forward_rounded,
      trailingIcon: true,
      fullWidth: true,
      height: 50,
      onPressed: onGetStarted,
    );

    final secondaryBtn = OutlinedButton(
      onPressed: onSignIn,
      style: OutlinedButton.styleFrom(
        foregroundColor: AppTheme.textPri(context),
        backgroundColor: AppTheme.card(context),
        minimumSize: const Size(double.infinity, 50),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
        side: BorderSide(
          color: isDark
              ? const Color(0xFF2D3C4E)
              : const Color(0xFFBFCBD9),
          width: 1.2,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusMD),
        ),
      ),
      child: const Text(
        'Sign in',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      ),
    );

    return Column(
      crossAxisAlignment: crossAlign,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: AppTheme.primaryTint(context),
            borderRadius: BorderRadius.circular(AppTheme.radiusPill),
            border: Border.all(
              color: AppTheme.primary(context).withValues(alpha: 0.25),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.bolt_rounded,
                size: 14,
                color: AppTheme.primaryText(context),
              ),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  'Stock, billing & analytics',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.primaryText(context),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Text(
          centered
              ? 'Inventory built for clarity and speed.'
              : 'Inventory management built for clarity and speed.',
          textAlign: textAlign,
          style: TextStyle(
            fontSize: centered ? 26 : 40,
            fontWeight: FontWeight.w800,
            color: AppTheme.textPri(context),
            letterSpacing: centered ? -0.7 : -1.2,
            height: 1.14,
          ),
        ),
        const SizedBox(height: 12),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Text(
            'Track stock across locations, raise purchase and sales orders, run fast POS billing, and catch low stock before it costs a sale.',
            textAlign: textAlign,
            style: TextStyle(
              fontSize: centered ? 14 : 15.5,
              color: AppTheme.textTer(context),
              height: 1.55,
            ),
          ),
        ),
        const SizedBox(height: 24),
        if (centered) ...[
          primaryBtn,
          const SizedBox(height: 10),
          secondaryBtn,
          if (kIsWeb) ...[
            const SizedBox(height: 12),
            const _WebPlayStoreToggle(),
          ],
        ] else
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(flex: 6, child: primaryBtn),
                    const SizedBox(width: 12),
                    Expanded(flex: 4, child: secondaryBtn),
                  ],
                ),
                if (kIsWeb) ...[
                  const SizedBox(height: 12),
                  const _WebPlayStoreToggle(),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

/// High-tech live-inspired system preview shown beside the desktop hero.
class _HeroControlPreview extends StatelessWidget {
  const _HeroControlPreview();

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final accent = AppTheme.primary(context);

    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: AppTheme.surface(context),
        borderRadius: BorderRadius.circular(AppTheme.radiusCardXL),
        border: Border.all(
          color: isDark
              ? const Color(0xFF233040)
              : const Color(0xFFD5DDE7),
        ),
        boxShadow: AppTheme.neuShadow(context, level: 3),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  color: accent,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'Operations overview',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.textPri(context),
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: AppTheme.primaryTint(context),
                  borderRadius: BorderRadius.circular(AppTheme.radiusPill),
                ),
                child: Text(
                  'Live sync',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.primaryText(context),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: const [
              Expanded(
                child: _PreviewMetric(
                  label: 'Active SKUs',
                  value: '1,248',
                  icon: Icons.inventory_2_outlined,
                ),
              ),
              SizedBox(width: 10),
              Expanded(
                child: _PreviewMetric(
                  label: 'Orders today',
                  value: '46',
                  icon: Icons.receipt_long_outlined,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: const [
              Expanded(
                child: _PreviewMetric(
                  label: 'Locations',
                  value: '4',
                  icon: Icons.location_on_outlined,
                ),
              ),
              SizedBox(width: 10),
              Expanded(
                child: _PreviewMetric(
                  label: 'Reorder alerts',
                  value: '3',
                  icon: Icons.notifications_outlined,
                  highlight: true,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          NeumorphicWell(
            borderRadius: AppTheme.radiusMD,
            padding: const EdgeInsets.all(14),
            depth: 0.6,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Stock velocity',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textSec(context),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 62,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (final h in const [0.38, 0.56, 0.44, 0.72, 0.62, 0.88, 0.76, 1.0])
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 3),
                            child: FractionallySizedBox(
                              heightFactor: h,
                              alignment: Alignment.bottomCenter,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: h >= 0.88
                                        ? [accent, AppTheme.accent(context)]
                                        : [
                                            accent.withValues(alpha: 0.35),
                                            accent.withValues(alpha: 0.16),
                                          ],
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                  ),
                                  borderRadius: BorderRadius.circular(5),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PreviewMetric extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final bool highlight;

  const _PreviewMetric({
    required this.label,
    required this.value,
    required this.icon,
    this.highlight = false,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final accent = highlight
        ? AppTheme.warning(context)
        : AppTheme.primary(context);

    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: AppTheme.card(context),
        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
        border: Border.all(
          color: highlight
              ? accent.withValues(alpha: 0.32)
              : (isDark
                    ? const Color(0xFF233040)
                    : const Color(0xFFDCE4EE)),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: accent),
          const SizedBox(height: 10),
          Text(
            value,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: AppTheme.textPri(context),
              fontFeatures: AppTheme.tabular,
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              color: AppTheme.textTer(context),
            ),
          ),
        ],
      ),
    );
  }
}

class _WebPlayStoreToggle extends StatefulWidget {
  const _WebPlayStoreToggle();

  @override
  State<_WebPlayStoreToggle> createState() => _WebPlayStoreToggleState();
}

class _WebPlayStoreToggleState extends State<_WebPlayStoreToggle> {
  bool _expanded = false;

  Future<void> _openPlayListing() => openUrl(context, _kGooglePlayListingUrl);

  @override
  Widget build(BuildContext context) {
    if (!kIsWeb) return const SizedBox.shrink();
    final isDark = AppTheme.isDark(context);
    final reduce = reduceMotion(context);

    return Container(
      decoration: BoxDecoration(
        color: AppTheme.surface(context),
        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
        border: Border.all(
          color: isDark
              ? const Color(0xFF233040)
              : const Color(0xFFD5DDE7),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: () => setState(() => _expanded = !_expanded),
              borderRadius: BorderRadius.circular(AppTheme.radiusMD),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 46),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.phone_android_rounded,
                        color: AppTheme.primary(context),
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Get the Android app',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.textSec(context),
                          ),
                        ),
                      ),
                      AnimatedRotation(
                        turns: _expanded ? 0.5 : 0,
                        duration: reduce
                            ? Duration.zero
                            : const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                        child: Icon(
                          Icons.expand_more_rounded,
                          color: AppTheme.textTer(context),
                          size: 22,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          AnimatedSize(
            duration: reduce ? Duration.zero : const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            clipBehavior: Clip.hardEdge,
            child: _expanded
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                    child: OutlinedButton(
                      onPressed: _openPlayListing,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppTheme.textPri(context),
                        backgroundColor: AppTheme.card(context),
                        minimumSize: const Size(double.infinity, 48),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        side: BorderSide(
                          color: AppTheme.primary(
                            context,
                          ).withValues(alpha: 0.35),
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(
                            AppTheme.radiusSM,
                          ),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.android_rounded,
                            size: 20,
                            color: AppTheme.primary(context),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Open on Google Play',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.textPri(context),
                              ),
                            ),
                          ),
                          Icon(
                            Icons.open_in_new_rounded,
                            size: 16,
                            color: AppTheme.primaryText(context),
                          ),
                        ],
                      ),
                    ),
                  )
                : const SizedBox(width: double.infinity, height: 0),
          ),
        ],
      ),
    );
  }
}

// ======================================================================
// DATA (unified slate + cyan palette — zero rainbow clutter)
// ======================================================================

class _FeatureGroup {
  final IconData icon;
  final String title;
  final List<String> items;
  const _FeatureGroup(this.icon, this.title, this.items);
}

const _featureGroups = <_FeatureGroup>[
  _FeatureGroup(
    Icons.inventory_2_outlined,
    'Stock Operations',
    [
      'Stock In / Out / Transfer',
      'Adjustments & counting',
      'Multi-location tracking',
      'Warehouse zones',
    ],
  ),
  _FeatureGroup(
    Icons.shopping_cart_outlined,
    'Orders & Returns',
    [
      'Purchase orders',
      'Sales orders',
      'Returns management',
      'Customers & vendors',
    ],
  ),
  _FeatureGroup(
    Icons.analytics_outlined,
    'Analytics & Reports',
    [
      'Live KPI dashboard',
      'Profit & loss, ABC',
      'Valuation & price history',
      'Forecasting & alerts',
    ],
  ),
  _FeatureGroup(
    Icons.shield_outlined,
    'Team & Security',
    [
      'Role-based access',
      'Granular permissions',
      'Multi-company support',
      'Full audit trail',
    ],
  ),
  _FeatureGroup(
    Icons.bolt_rounded,
    'Productivity',
    [
      'Barcode scanner',
      'Excel import & export',
      'Bulk stock-in & edit',
      'Batch & expiry alerts',
    ],
  ),
  _FeatureGroup(
    Icons.receipt_long_outlined,
    'Billing & POS',
    [
      'Counter-speed Fast POS',
      'Tax & GST invoices',
      'Payments & credit notes',
      'Party statements',
    ],
  ),
];

// ======================================================================
// WIDGETS
// ======================================================================

class _CapBadge extends StatelessWidget {
  final IconData icon;
  final String label;
  const _CapBadge(this.icon, this.label);

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppTheme.card(context),
        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
        border: Border.all(
          color: isDark
              ? const Color(0xFF1F2B38)
              : const Color(0xFFDCE4EE),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 16, color: AppTheme.primary(context)),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: AppTheme.textSec(context),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FeatureGroupCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final List<String> items;

  const _FeatureGroupCard({
    required this.icon,
    required this.title,
    required this.items,
  });

  @override
  Widget build(BuildContext context) {
    final accent = AppTheme.primary(context);
    return GlassPanel(
      borderRadius: AppTheme.radiusLG,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: AppTheme.primaryTint(context),
                  borderRadius: BorderRadius.circular(AppTheme.radiusSM),
                ),
                alignment: Alignment.center,
                child: Icon(icon, color: accent, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textPri(context),
                    letterSpacing: -0.2,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          for (final t in items)
            Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: Row(
                children: [
                  Icon(
                    Icons.check_rounded,
                    size: 15,
                    color: accent,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      t,
                      style: TextStyle(
                        fontSize: 13,
                        color: AppTheme.textSec(context),
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _HighlightChip extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;

  const _HighlightChip({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      borderRadius: AppTheme.radiusLG,
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: AppTheme.well(context),
              borderRadius: BorderRadius.circular(AppTheme.radiusSM),
            ),
            alignment: Alignment.center,
            child: Icon(icon, size: 18, color: AppTheme.primary(context)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textPri(context),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: AppTheme.textTer(context),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FooterLink extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const _FooterLink({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTheme.radiusSM),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 6),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                color: AppTheme.primaryText(context),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
