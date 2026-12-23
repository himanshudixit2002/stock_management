import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../providers/settings_provider.dart';
import '../../widgets/glass_panel.dart';
import '../ai/widgets/nova_orb.dart';

/// Offers to fit the app to the business, on workspaces that have not said
/// what they do: ones created before setup existed, or whose owner skipped it.
///
/// Goes away once setup is done, or for good on this device when closed; it
/// stays available from All features and Settings.
class SetupInviteCard extends StatefulWidget {
  const SetupInviteCard({super.key, this.bottomGap = 0});

  /// Space below the card, applied only when it shows.
  final double bottomGap;

  @override
  State<SetupInviteCard> createState() => _SetupInviteCardState();
}

class _SetupInviteCardState extends State<SetupInviteCard> {
  /// Null until the saved choice has been read.
  bool? _closed;
  String _companyId = '';

  static String _key(String companyId) => 'setup_invite_closed_$companyId';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final companyId = Provider.of<SettingsProvider>(context).companyId;
    if (companyId == _companyId) return;
    _companyId = companyId;
    _closed = null;
    SharedPreferences.getInstance().then((prefs) {
      if (!mounted || companyId != _companyId) return;
      setState(() => _closed = prefs.getBool(_key(companyId)) ?? false);
    });
  }

  Future<void> _close() async {
    setState(() => _closed = true);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_key(_companyId), true);
  }

  @override
  Widget build(BuildContext context) {
    final ready = context.select<SettingsProvider, bool>(
      (s) => s.isInitialized && s.errorMessage == null,
    );
    if (!ready || _closed != false) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.only(bottom: widget.bottomGap),
      child: GlassPanel(
        useContentVariant: true,
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const NovaOrb(size: 40, showAura: false),
            const SizedBox(width: AppTheme.spacingMD),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Make this app fit your business',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Tell me what you do. I will show what you need and put '
                    'the rest away.',
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.35,
                      color: AppTheme.textSec(context),
                    ),
                  ),
                  const SizedBox(height: AppTheme.spacingMD),
                  ElevatedButton.icon(
                    onPressed: () =>
                        Navigator.pushNamed(context, AppRoutes.onboarding),
                    style: ElevatedButton.styleFrom(
                      minimumSize: const Size(0, 44),
                    ),
                    icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                    label: const Text('Set it up for me'),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Close',
              onPressed: _close,
              icon: Icon(
                Icons.close_rounded,
                size: 18,
                color: AppTheme.iconMute(context),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
