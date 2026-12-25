import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../providers/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/feature_usage.dart';
import '../../widgets/app_list_row.dart';
import '../../widgets/glass_panel.dart';
import '../ai/ask_ai_launcher.dart';
import 'getting_started_card.dart';
import 'new_names_sheet.dart';

/// Shows a shop that is already up and running what the app has learned to do.
///
/// A new shop meets these while it is being set up. Everyone else had no way to
/// know: an update changes nothing they already look at. Each line goes once it
/// has been tried, and closing the card is for good on this device.
class WhatsNewCard extends StatefulWidget {
  const WhatsNewCard({super.key, this.topGap = 0});

  /// Space above the card, applied only when it shows.
  final double topGap;

  @override
  State<WhatsNewCard> createState() => _WhatsNewCardState();
}

class _WhatsNewCardState extends State<WhatsNewCard> {
  /// Which news this is. A later release with its own uses another name, so
  /// that closing one does not close the next.
  static const _edition = '2026_12';
  static const _video = 'video';
  static const _sales = 'sales';
  static const _names = 'names';

  /// Null until the saved choice has been read.
  Set<String>? _seen;
  String _companyId = '';

  String get _key => 'whats_new_${_edition}_$_companyId';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final companyId = Provider.of<SettingsProvider>(context).companyId;
    if (companyId == _companyId) return;
    _companyId = companyId;
    _seen = null;
    SharedPreferences.getInstance().then((prefs) {
      if (!mounted || companyId != _companyId) return;
      setState(() => _seen = {...?prefs.getStringList(_key)});
    });
  }

  Future<void> _done(Iterable<String> ids) async {
    final seen = {...?_seen, ...ids};
    setState(() => _seen = seen);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_key, seen.toList());
  }

  @override
  Widget build(BuildContext context) {
    final seen = _seen;
    final running = context.select<ProductProvider, bool>(
      // With only a few products the shop is still being set up, and "Get
      // started" above already says to add them.
      (p) => p.totalProducts >= GettingStartedCard.enoughProducts,
    );
    // Who came later has never known the old names.
    final knowsOldNames = context.select<ProductProvider, bool>(
      (p) => p.allProducts.any((x) => x.createdAt.isBefore(namesChanged)),
    );
    if (seen == null) return const SizedBox.shrink();
    final vis = FeatureVisibility.watch(context);
    final names =
        knowsOldNames &&
        !seen.contains(_names) &&
        pagesWithNewNames(vis).isNotEmpty;
    // Not news to somebody who has just used it, however they got there.
    final video =
        running &&
        !seen.contains(_video) &&
        !FeatureUsage.instance.hasOpened('shopScan') &&
        vis.allowsId('shopScan');
    final sales =
        running &&
        !seen.contains(_sales) &&
        vis.allowsId('aiAssistant') &&
        vis.has(AppPermissions.viewReports) &&
        vis.has(AppPermissions.viewInvoices);
    if (!names && !video && !sales) return const SizedBox.shrink();

    return Padding(
      padding: EdgeInsets.only(top: widget.topGap),
      child: GlassPanel(
        useContentVariant: true,
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 14),
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      container: true,
                      header: true,
                      child: Text(
                        'New for you',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => _done(const [_names, _video, _sales]),
                    icon: Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: AppTheme.iconMute(context),
                    ),
                  ),
                ],
              ),
            ),
            if (names)
              AppListRow(
                inPanel: true,
                icon: Icons.signpost_rounded,
                title: 'Some pages have new names',
                subtitle: '"Stock In" is now "Goods came in". See them all',
                onTap: () {
                  showNewNames(context);
                  _done(const [_names]);
                },
              ),
            if (video)
              AppListRow(
                inPanel: true,
                icon: Icons.videocam_rounded,
                title: 'Add products by video',
                subtitle: 'Show your shelves and say the prices',
                onTap: () {
                  Navigator.pushNamed(context, AppRoutes.shopScan);
                  _done(const [_video]);
                },
              ),
            if (sales)
              AppListRow(
                inPanel: true,
                icon: Icons.currency_rupee_rounded,
                title: 'Aaj kitni bikri hui?',
                subtitle: 'Ask Nova. She tells you the sale of any day',
                onTap: () {
                  openAskAi(context, initialPrompt: 'Aaj kitni bikri hui?');
                  _done(const [_sales]);
                },
              ),
          ],
        ),
      ),
    );
  }
}
