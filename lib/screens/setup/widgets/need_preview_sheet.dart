import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../config/business_needs.dart';
import '../../../config/feature_map.dart';
import '../../../config/feature_visibility.dart';
import '../../../config/need_guides.dart';
import '../../../config/theme.dart';
import '../../../services/home_look.dart';
import '../../../services/shop_settings.dart';
import '../../ai/actions/nova_open.dart';
import '../../pos/widgets/pos_ui.dart';
import '../scenes/need_scenes.dart';
import '../scenes/scene_kit.dart';
import 'previews.dart';
import 'unsent_line.dart';

/// Shows what one thing the app can do is: a moving picture, how it is used,
/// where it is, and the switch for it.
///
/// [onChanged] saves a change and says whether it worked. Null shows it to
/// somebody who may look but not change. [canOpen] is false while setup is not
/// saved yet and there is nothing to open.
Future<void> showNeedPreview(
  BuildContext context,
  BusinessNeed need, {
  required bool on,
  required SceneShop shop,
  required Set<String> needs,
  Future<bool> Function(bool on)? onChanged,
  bool canOpen = true,
}) => showPosPanel<void>(
  context,
  maxWidth: 520,
  builder: (_) => _NeedPreview(
    need: need,
    on: on,
    shop: shop,
    needs: needs,
    onChanged: onChanged,
    canOpen: canOpen,
  ),
);

class _NeedPreview extends StatefulWidget {
  const _NeedPreview({
    required this.need,
    required this.on,
    required this.shop,
    required this.needs,
    required this.onChanged,
    required this.canOpen,
  });

  final BusinessNeed need;
  final bool on;
  final SceneShop shop;
  final Set<String> needs;
  final Future<bool> Function(bool on)? onChanged;
  final bool canOpen;

  @override
  State<_NeedPreview> createState() => _NeedPreviewState();
}

class _NeedPreviewState extends State<_NeedPreview> {
  late bool _on = widget.on;
  bool _saving = false;

  /// The last tap did not save. Said in here: a message at the bottom of the
  /// page would be under this sheet.
  bool _failed = false;

  Future<void> _set(bool on) async {
    if (_saving) return;
    HapticFeedback.selectionClick();
    setState(() {
      _on = on;
      _saving = true;
      _failed = false;
    });
    final ok = await widget.onChanged!(on);
    if (!mounted) return;
    setState(() {
      _saving = false;
      _failed = !ok;
      if (!ok) _on = !on;
    });
  }

  @override
  Widget build(BuildContext context) {
    final need = widget.need;
    final guide = NeedGuide.of(need.id);
    final feature = FeatureMap.getById(guide.opens)!;
    // With it on, whether it is yet or not.
    final where = WhereItIs.of(
      feature.id,
      onHome: HomeLook.of(
        ShopSettings.read(context),
        needs: BusinessNeeds.withRequirements({...widget.needs, need.id}),
      ).ids,
    );
    final needsOthers = [
      for (final id in need.requires)
        if (!widget.needs.contains(id)) BusinessNeeds.byId(id)!.title,
    ];
    final mayOpen =
        widget.canOpen &&
        _on &&
        !_saving &&
        NovaOpen.blocked(
              NovaOpen.byId(feature.id)!,
              FeatureVisibility.watch(context),
            ) ==
            null;
    return PosPanel(
      title: need.title,
      footer: widget.onChanged == null
          ? null
          : Row(
              spacing: 10,
              children: [
                Expanded(
                  child: _on
                      ? OutlinedButton(
                          onPressed: _saving ? null : () => _set(false),
                          child: const Text('Turn it off'),
                        )
                      : FilledButton(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 50),
                          ),
                          onPressed: _saving ? null : () => _set(true),
                          child: const Text('Turn it on'),
                        ),
                ),
                if (mayOpen)
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 50),
                      ),
                      onPressed: () {
                        final navigator = Navigator.of(context)..pop();
                        navigator.pushNamed(feature.route);
                      },
                      child: const Text('Open it'),
                    ),
                  ),
              ],
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const UnsentLine(
            padding: EdgeInsets.only(bottom: AppTheme.spacingMD),
          ),
          if (_failed)
            const Padding(
              padding: EdgeInsets.only(bottom: AppTheme.spacingMD),
              child: PosNotice(
                'Not saved. Check your internet, and try again.',
                tone: PosTone.danger,
              ),
            ),
          // Said in words right under it.
          ExcludeSemantics(
            child: SceneStage(
              scene: needScenes[need.id]!,
              shop: widget.shop,
              label: guide.what,
            ),
          ),
          const SizedBox(height: AppTheme.spacingLG),
          Text(
            guide.what,
            style: TextStyle(
              fontSize: 15.5,
              height: 1.45,
              color: AppTheme.textPri(context),
            ),
          ),
          const SizedBox(height: AppTheme.spacingLG),
          NeedSteps(guide.steps),
          const SizedBox(height: AppTheme.spacingLG),
          WhereLine(where, lead: _on ? 'Where it is' : 'Where it will be'),
          if (!_on && needsOthers.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: AppTheme.spacingMD),
              child: Text(
                'This also turns on: ${needsOthers.join(', ')}.',
                style: TextStyle(
                  fontSize: 13.5,
                  color: AppTheme.textSec(context),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// How a thing is used, in order.
class NeedSteps extends StatelessWidget {
  const NeedSteps(this.steps, {super.key});

  final List<String> steps;

  @override
  Widget build(BuildContext context) => Column(
    spacing: 10,
    children: [
      for (final (i, step) in steps.indexed)
        MergeSemantics(
          child: Row(
            children: [
              CircleAvatar(
                radius: 13,
                backgroundColor: AppTheme.primaryTint(context),
                child: Text(
                  '${i + 1}',
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.primaryText(context),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  step,
                  style: TextStyle(
                    fontSize: 14.5,
                    color: AppTheme.textPri(context),
                  ),
                ),
              ),
            ],
          ),
        ),
    ],
  );
}
