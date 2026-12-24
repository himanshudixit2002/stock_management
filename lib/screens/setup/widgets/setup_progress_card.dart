import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../config/routes.dart';
import '../../../providers/billing_settings_provider.dart';
import '../../../providers/settings_provider.dart';
import '../../../services/setup_guide.dart';
import '../../../services/shop_settings.dart';
import '../../../widgets/brand/nova_says.dart';

/// On Home, for a shop whose setup is begun and not finished: what comes next,
/// and one button that goes on from there.
///
/// Gone once everything is answered, or for good on this phone when it is
/// closed. Settings and All features keep the way in.
class SetupProgressCard extends StatefulWidget {
  const SetupProgressCard({super.key, this.topGap = 0});

  /// Space above the card, applied only when it shows.
  final double topGap;

  @override
  State<SetupProgressCard> createState() => _SetupProgressCardState();
}

class _SetupProgressCardState extends State<SetupProgressCard> {
  /// Null until the saved choice has been read.
  bool? _closed;
  String _companyId = '';

  static String _key(String companyId) => 'setup_progress_closed_$companyId';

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
    // Only these two decide how much is done.
    final settings = context.watch<SettingsProvider>();
    final billing = context.watch<BillingSettingsProvider>();
    if (_closed != false ||
        !settings.isInitialized ||
        settings.errorMessage != null ||
        !billing.isInitialized) {
      return const SizedBox.shrink();
    }
    final guide = SetupGuide(ShopSettings.read(context));
    final next = guide.nextPart;
    if (next == null) return const SizedBox.shrink();
    final left = guide.progressOf(next).left;
    return Padding(
      padding: EdgeInsets.only(top: widget.topGap),
      child: NovaSays(
        title: 'Your setup is ${guide.progress.percent}% done',
        text:
            'Next: ${next.title.toLowerCase()}. $left short '
            '${left == 1 ? 'question' : 'questions'}, with pictures.',
        onClose: _close,
        action: Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            ElevatedButton(
              key: const Key('setup-card-go-on'),
              onPressed: () => Navigator.pushNamed(
                context,
                AppRoutes.setupTalk,
                arguments: SetupTalkArgs(part: next.name),
              ),
              style: ElevatedButton.styleFrom(
                minimumSize: const Size(0, 44),
                padding: const EdgeInsets.symmetric(horizontal: 20),
              ),
              child: const Text('Go on'),
            ),
            TextButton(
              onPressed: () =>
                  Navigator.pushNamed(context, AppRoutes.setupGuide),
              child: const Text('See all'),
            ),
          ],
        ),
      ),
    );
  }
}
