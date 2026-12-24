import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../config/app_navigation.dart';
import '../config/routes.dart';
import '../config/theme.dart';
import '../utils/url_helper.dart';
import '../widgets/animations.dart';
import 'auth/widgets/auth_frame.dart';
import 'auth/widgets/shop_front.dart';

const _kGooglePlayListingUrl =
    'https://play.google.com/store/apps/details?id=com.stockmanager.stock_management';

/// The first page of the app for somebody who is not signed in.
///
/// It was a second website: a hero, a made-up dashboard, nine feature cards.
/// People arrive here from the real one, or from the Play Store, and have
/// already read all that. So: one line, two buttons.
class LandingScreen extends StatefulWidget {
  const LandingScreen({super.key});

  @override
  State<LandingScreen> createState() => _LandingScreenState();
}

class _LandingScreenState extends State<LandingScreen> {
  /// The website's buttons say where they lead: `/app?go=start` to sign-up and
  /// `/app?go=signin` to sign-in. Followed once, so that "Back" and signing out
  /// come to this page and stay.
  static bool _followedLink = false;

  @override
  void initState() {
    super.initState();
    if (!kIsWeb || _followedLink) return;
    _followedLink = true;
    final route = switch (Uri.base.queryParameters['go']) {
      'start' => AppRoutes.register,
      'signin' => AppRoutes.login,
      _ => null,
    };
    if (route == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.pushAppRoute(route);
    });
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    return AuthFrame(
      sceneHeight: (height * .57).clamp(250, 640),
      scene: const ShopFront(),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              'You sell.\nWe keep count.',
              style: AppTheme.display(
                AuthFrame.isWide(context) ? 46 : 32,
                color: AppTheme.textPri(context),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Bills, stock and profit, done while you sell.',
            style: TextStyle(
              fontSize: 16.5,
              height: 1.4,
              color: AppTheme.textSec(context),
            ),
          ),
          const SizedBox(height: 22),
          ShimmerButton(
            label: 'Open my shop',
            onPressed: () => context.pushAppRoute(AppRoutes.register),
          ),
          const SizedBox(height: 10),
          OutlinedButton(
            onPressed: () => context.pushAppRoute(AppRoutes.login),
            child: const Text('Sign in'),
          ),
          const SizedBox(height: 14),
          const _SmallLinks(),
        ],
      ),
    );
  }
}

class _SmallLinks extends StatelessWidget {
  const _SmallLinks();

  @override
  Widget build(BuildContext context) {
    void open(String page, String route) => kIsWeb
        ? openUrl(context, 'https://smartshelfkart.com/$page')
        : context.pushAppRoute(route);

    return Wrap(
      alignment: WrapAlignment.center,
      children: [
        if (kIsWeb)
          _SmallLink(
            'Android app',
            () => openUrl(context, _kGooglePlayListingUrl),
          ),
        _SmallLink(
          'Privacy',
          () => open('privacy-policy', AppRoutes.privacyPolicy),
        ),
        _SmallLink('Terms', () => open('terms', AppRoutes.terms)),
        _SmallLink('Help', () => open('support', AppRoutes.support)),
        _SmallLink(
          'Delete my data',
          () => open('data-deletion', AppRoutes.dataDeletion),
        ),
      ],
    );
  }
}

class _SmallLink extends StatelessWidget {
  const _SmallLink(this.label, this.onTap);

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onTap,
    style: TextButton.styleFrom(
      foregroundColor: AppTheme.textTer(context),
      minimumSize: const Size(0, 44),
      padding: const EdgeInsets.symmetric(horizontal: 9),
      textStyle: const TextStyle(
        fontFamily: AppTheme.fontFamily,
        fontSize: 13,
        fontWeight: FontWeight.w500,
      ),
    ),
    child: Text(label),
  );
}
