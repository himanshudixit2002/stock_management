import 'dart:async';

import 'package:flutter/material.dart';

import '../../../config/business_needs.dart';
import '../../../config/motion.dart';
import '../../../config/need_guides.dart';
import '../../../config/theme.dart';
import '../../../utils/responsive.dart';
import '../../ai/widgets/nova_orb.dart';
import '../../setup/scenes/need_scenes.dart';
import '../../setup/scenes/scene_kit.dart';

/// The wait while the assistant reads what was said.
///
/// It is the first quiet moment a new owner has, so it shows a few things the
/// app can do instead of a spinner.
class SetupWaiting extends StatefulWidget {
  const SetupWaiting({super.key, required this.onCancel});

  final VoidCallback onCancel;

  @override
  State<SetupWaiting> createState() => _SetupWaitingState();
}

class _SetupWaitingState extends State<SetupWaiting> {
  static const _shown = ['billing', 'credit', 'expiry', 'profit', 'barcode'];
  static final _shop = SceneShop.of(kind: 'other', name: '');

  int _at = 0;
  Timer? _turn;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _turn?.cancel();
    _turn = reduceMotion(context)
        ? null
        : Timer.periodic(
            SceneStage.length + const Duration(milliseconds: 900),
            (_) => setState(() => _at = (_at + 1) % _shown.length),
          );
  }

  @override
  void dispose() {
    _turn?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final need = BusinessNeeds.byId(_shown[_at])!;
    return Padding(
      padding: EdgeInsets.only(
        top: Responsive.isMobile(context) ? 24 : 48,
        bottom: AppTheme.spacingXL,
      ),
      child: Column(
        children: [
          const NovaOrb(size: 72, mood: NovaMood.thinking),
          const SizedBox(height: AppTheme.spacingLG),
          Semantics(
            liveRegion: true,
            child: Text(
              'Working out what you need…',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          const SizedBox(height: AppTheme.spacingXL),
          AnimatedSwitcher(
            duration: reduceMotion(context)
                ? Duration.zero
                : const Duration(milliseconds: 320),
            child: ConstrainedBox(
              key: ValueKey(need.id),
              constraints: const BoxConstraints(maxWidth: 400),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SceneStage(
                    scene: needScenes[need.id]!,
                    shop: _shop,
                    label: need.title,
                    play: ScenePlay.once,
                  ),
                  const SizedBox(height: AppTheme.spacingMD),
                  Text(
                    need.title,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    NeedGuide.of(need.id).what,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.45,
                      color: AppTheme.textSec(context),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppTheme.spacingLG),
          TextButton(onPressed: widget.onCancel, child: const Text('Cancel')),
        ],
      ),
    );
  }
}
