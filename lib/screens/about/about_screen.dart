import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import '../../config/theme.dart';
import '../../config/routes.dart';
import '../../utils/responsive.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_list_row.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/page_scaffold.dart';
import '../../config/app_navigation.dart';
import '../settings/settings_page_shell.dart';
import '../../widgets/branded_splash.dart' show BrandLogo;
import 'package:url_launcher/url_launcher.dart';

class AboutScreen extends StatefulWidget {
  const AboutScreen({super.key});

  @override
  State<AboutScreen> createState() => _AboutScreenState();
}

class _AboutScreenState extends State<AboutScreen> {
  static const double _width = PageWidths.one;

  PackageInfo? _packageInfo;

  @override
  void initState() {
    super.initState();
    _loadPackageInfo();
  }

  Future<void> _loadPackageInfo() async {
    final info = await PackageInfo.fromPlatform();
    if (mounted) setState(() => _packageInfo = info);
  }

  @override
  Widget build(BuildContext context) {
    final hPad = Responsive.horizontalPadding(context);

    // The app at one side, what one can do about it at the other.
    if (FormSides.fitsIn(context)) {
      return PageScaffold(
        maxWidth: _width,
        appBar: AppBar(title: const Text('About')),
        body: PageWidth(
          width: _width,
          child: ListView(
            padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 40),
            children: [
              Row(
                spacing: 32,
                children: [
                  Expanded(
                    child: Column(
                      children: [
                        _buildLogoSection(context),
                        const SizedBox(height: 20),
                        _buildFlutterBadge(context),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Column(
                      children: [
                        _buildRateSection(context),
                        const SizedBox(height: 12),
                        _buildLinksSection(context),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }
    return PageScaffold(
      backgroundColor: AppTheme.bg(context),
      maxWidth: Responsive.formMaxWidth(context),
      appBar: AppBar(title: const Text('About')),
      body: Container(
        decoration: BoxDecoration(gradient: AppTheme.scaffoldGrad(context)),
        child: SafeArea(
          bottom: false,
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: Responsive.formMaxWidth(context),
              ),
              child: ListView(
                padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 40),
                children: [
                  FadeSlideIn(child: _buildLogoSection(context)),
                  const SizedBox(height: 24),
                  FadeSlideIn(index: 1, child: _buildRateSection(context)),
                  const SizedBox(height: 12),
                  _buildLinksSection(context),
                  const SizedBox(height: 28),
                  FadeSlideIn(index: 4, child: _buildFlutterBadge(context)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLogoSection(BuildContext context) {
    final info = _packageInfo;
    return Column(
      children: [
        ScaleFadeIn(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(AppTheme.radiusLG),
            child: const BrandLogo(size: 88),
          ),
        ),
        const SizedBox(height: 16),
        // One word: smaller letters rather than a "t" on a line of its own.
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            'SmartShelfKart',
            style: Theme.of(context).textTheme.headlineLarge,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Stock, bills and reports for your shop',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 15, color: AppTheme.textSec(context)),
        ),
        const SizedBox(height: 6),
        Text(
          info == null
              ? ''
              : 'Version ${info.version}, build ${info.buildNumber}',
          style: TextStyle(fontSize: 13, color: AppTheme.textMute(context)),
        ),
      ],
    );
  }

  Widget _buildLinksSection(BuildContext context) {
    return RowPanel(
      children: [
        AppListRow(
          icon: Icons.support_agent_rounded,
          accent: AppTheme.successColor,
          title: 'Ask for help',
          subtitle: 'Or tell us something',
          index: 2,
          onTap: () => context.pushAppRoute(AppRoutes.support),
        ),
        AppListRow(
          icon: Icons.article_rounded,
          accent: AppTheme.indigoColor,
          title: 'Licences',
          subtitle: 'Of the parts this app is made of',
          index: 3,
          onTap: () {
            showLicensePage(
              context: context,
              applicationName: 'SmartShelfKart',
              applicationVersion: _packageInfo?.version,
              applicationIcon: const Padding(
                padding: EdgeInsets.only(top: 8),
                child: BrandLogo(size: 56),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildRateSection(BuildContext context) {
    return GlassPanel(
      useContentVariant: true,
      padding: const EdgeInsets.all(18),
      child: SizedBox(
        width: double.infinity,
        child: Column(
          children: [
            Text(
              'Do you like it?',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text(
              'Rate us on Google Play. It helps other shops find us.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                color: AppTheme.textSec(context),
                height: 1.4,
              ),
            ),
            const SizedBox(height: 14),
            ShimmerButton(
              label: 'Rate us',
              icon: Icons.star_rounded,
              fullWidth: false,
              onPressed: () => launchUrl(
                Uri.parse(
                  'https://play.google.com/store/apps/details'
                  '?id=com.stockmanager.stock_management',
                ),
                mode: LaunchMode.externalApplication,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFlutterBadge(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const FlutterLogo(size: 16),
        const SizedBox(width: 8),
        Text(
          'Made with Flutter',
          style: TextStyle(fontSize: 13, color: AppTheme.textMute(context)),
        ),
      ],
    );
  }
}
