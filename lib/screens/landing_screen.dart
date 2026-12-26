import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config/app_navigation.dart';
import '../config/routes.dart';
import '../config/theme.dart';
import '../models/platform_config_model.dart';
import '../providers/platform_news_provider.dart';
import '../services/key_service.dart';
import '../services/keys_on_device.dart';
import '../utils/url_helper.dart';
import '../widgets/animations.dart';
import 'auth/opened_link.dart';
import 'auth/widgets/auth_frame.dart';
import 'auth/widgets/shop_front.dart';
import 'company/unsent_bills.dart';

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

  /// Keys that were used on this device before.
  List<KeyTag> _keys = const [];

  /// Bills somebody made here without internet, who is not in the shop any more
  /// or logged out before they were sent.
  UnsentBills _unsent = const UnsentBills([]);

  @override
  void initState() {
    super.initState();
    KeysOnDevice.load().then((keys) {
      if (mounted) setState(() => _keys = keys);
    });
    UnsentBills.load(mine: const {}).then((unsent) {
      if (mounted) setState(() => _unsent = unsent);
    });
    if (OpenedLink.takeKey() case final number?) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) context.pushAppRoute(AppRoutes.openWithKey, extra: number);
      });
      return;
    }
    if (!kIsWeb || _followedLink) return;
    _followedLink = true;
    final route = switch (Uri.base.queryParameters['go']) {
      'start' => AppRoutes.register,
      'signin' => AppRoutes.login,
      // Somebody who was invited into a shop has an account already.
      _ when OpenedLink.hasJoin => AppRoutes.login,
      _ when OpenedLink.invitation != null => AppRoutes.register,
      _ => null,
    };
    if (route == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.pushAppRoute(route);
    });
  }

  void _newShop() => context.pushAppRoute(AppRoutes.register);

  void _withKey() => context.pushAppRoute(
    AppRoutes.openWithKey,
    extra: _keys.length == 1 ? _keys.single.number : null,
  );

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    final news = context.watch<PlatformNewsProvider?>();
    final platform = news?.config ?? const PlatformConfig();
    final free = platform.freeForAll;
    return AuthFrame(
      sceneHeight: (height * .5).clamp(250, 600),
      scene: const ShopFront(),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            container: true,
            header: true,
            child: Text(
              'You sell.\nWe keep count.',
              style: AppTheme.display(
                AuthFrame.isWide(context) ? 44 : 28,
                color: AppTheme.textPri(context),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Bills, stock and profit, done while you sell.',
            style: TextStyle(
              fontSize: 17,
              height: 1.4,
              color: AppTheme.textSec(context),
            ),
          ),
          SizedBox(height: free ? 14 : 22),
          // Said once it is known. Its place is kept until then, or the buttons
          // would move away from under a thumb.
          if (free)
            Visibility(
              visible: news?.isKnown ?? true,
              maintainSize: true,
              maintainAnimation: true,
              maintainState: true,
              child: AuthTag(
                platform.hasEverything
                    ? 'Free for everyone, with every feature'
                    : 'Free for everyone',
              ),
            ),
          // A phone that a key was used on is a helper's, or stands at the
          // counter. They come in again far more often than somebody new.
          if (_keys.isNotEmpty)
            ShimmerButton(
              label: switch (_keys) {
                [final key] when key.name.length <= 18 => 'Open as ${key.name}',
                _ => 'Open with my key',
              },
              onPressed: _withKey,
            )
          else
            ShimmerButton(label: 'Open my shop', onPressed: _newShop),
          const SizedBox(height: 10),
          OutlinedButton(
            onPressed: () => context.pushAppRoute(AppRoutes.login),
            child: const Text('Sign in'),
          ),
          const SizedBox(height: 4),
          TextButton(
            onPressed: _keys.isEmpty ? _withKey : _newShop,
            child: Text(_keys.isEmpty ? 'I have a key' : 'Open a new shop'),
          ),
          if (!_unsent.isEmpty)
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: AppTheme.danger(context),
              ),
              onPressed: () => showUnsentBills(context, _unsent),
              child: Text(
                _unsent.bills.length == 1
                    ? '1 bill made here was not sent'
                    : '${_unsent.bills.length} bills made here were not sent',
              ),
            ),
          const SizedBox(height: 4),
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
        fontWeight: FontWeight.w400,
      ),
    ),
    child: Text(label),
  );
}
