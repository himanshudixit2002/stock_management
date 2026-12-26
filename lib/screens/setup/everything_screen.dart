import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../config/business_needs.dart';
import '../../config/feature_visibility.dart';
import '../../config/need_guides.dart';
import '../../config/theme.dart';
import '../../services/shop_settings.dart';
import '../../services/unsent_changes.dart';
import '../../utils/dialogs.dart';
import '../../utils/responsive.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/guide/guide_face.dart';
import '../settings/settings_search_field.dart';
import 'scenes/need_scenes.dart';
import 'scenes/scene_kit.dart';
import 'widgets/need_preview_sheet.dart';
import 'widgets/previews.dart';
import 'widgets/unsent_line.dart';

/// Everything the app can do, as pictures with a switch on each.
///
/// Nobody can ask for something they do not know exists. A list of names does
/// not help either: "Job work" says nothing to somebody who has never seen it.
class EverythingScreen extends StatefulWidget {
  const EverythingScreen({super.key});

  @override
  State<EverythingScreen> createState() => _EverythingScreenState();
}

class _EverythingScreenState extends State<EverythingScreen> {
  final _search = TextEditingController();
  String _query = '';

  /// Being saved right now, so a switch cannot be hit twice.
  String? _saving;

  @override
  void initState() {
    super.initState();
    unawaited(ShopSettings.read(context).refresh());
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool _matches(BusinessNeed need) {
    if (_query.isEmpty) return true;
    final guide = NeedGuide.of(need.id);
    return [
      need.title,
      need.question,
      guide.what,
      ...guide.words,
    ].any((t) => t.toLowerCase().contains(_query));
  }

  Future<bool> _set(BusinessNeed need, bool on) async {
    if (_saving != null) return false;
    setState(() => _saving = need.id);
    final shop = ShopSettings.read(context);
    final ok = await UnsentChanges.instance.keep(shop.needs.set(need.id, on));
    if (ok) unawaited(shop.settings.markGuideAnswered([need.id]));
    if (mounted) setState(() => _saving = null);
    return ok;
  }

  Future<void> _tapSwitch(BusinessNeed need, bool on) async {
    HapticFeedback.selectionClick();
    if (!await _set(need, on) && mounted) {
      showErrorSnackBar(context, 'Not saved. Check your internet, try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final shop = ShopSettings.watch(context);
    final canChange =
        FeatureVisibility.watch(context).has(kSetupPermission) &&
        !shop.auth.isOnlyLooking;
    final active = shop.needs.active;
    final scene = sceneShopOf(shop);
    final side = Responsive.horizontalPadding(context);
    final groups = [
      for (final group in NeedGroup.values)
        (
          group,
          [
            for (final need in BusinessNeeds.all)
              if (need.group == group &&
                  need.features.any(
                    (id) => shop.visibility.plan?.allowsFeature(id) ?? true,
                  ) &&
                  _matches(need))
                need,
          ],
        ),
    ];
    return Scaffold(
      backgroundColor: AppTheme.bg(context),
      appBar: GuideFace.inBar(
        context,
        AppBar(title: const Text('Everything the app can do')),
      ),
      bottomNavigationBar: const UnsentBar(),
      body: DecoratedBox(
        decoration: BoxDecoration(gradient: AppTheme.scaffoldGrad(context)),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1180),
            child: CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(side, 12, side, 0),
                  sliver: SliverToBoxAdapter(
                    child: SettingsSearchField(
                      controller: _search,
                      hintText: 'Search: udhaar, expiry, repair',
                      onChanged: (v) =>
                          setState(() => _query = v.trim().toLowerCase()),
                    ),
                  ),
                ),
                for (final (group, needs) in groups)
                  if (needs.isNotEmpty) ...[
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(side + 4, 12, side, 10),
                      sliver: SliverToBoxAdapter(
                        child: Semantics(
                          container: true,
                          header: true,
                          child: Text(
                            group.title,
                            style: AppTheme.display(
                              20,
                              color: AppTheme.textPri(context),
                            ),
                          ),
                        ),
                      ),
                    ),
                    SliverPadding(
                      padding: EdgeInsets.symmetric(horizontal: side),
                      sliver: SliverLayoutBuilder(
                        builder: (context, box) {
                          final columns = (box.crossAxisExtent / 340)
                              .floor()
                              .clamp(1, 3);
                          final rows = (needs.length / columns).ceil();
                          return SliverList.builder(
                            itemCount: rows,
                            itemBuilder: (context, row) => Padding(
                              padding: const EdgeInsets.only(bottom: 14),
                              child: IntrinsicHeight(
                                child: Row(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  spacing: 14,
                                  children: [
                                    for (var c = 0; c < columns; c++)
                                      Expanded(
                                        child: () {
                                          final i = row * columns + c;
                                          if (i >= needs.length) {
                                            return const SizedBox.shrink();
                                          }
                                          final need = needs[i];
                                          return _NeedCard(
                                            key: ValueKey('need-${need.id}'),
                                            need: need,
                                            shop: scene,
                                            on: active.contains(need.id),
                                            saving: _saving == need.id,
                                            onSwitch: canChange
                                                ? (on) => _tapSwitch(need, on)
                                                : null,
                                            onOpen: () => showNeedPreview(
                                              context,
                                              need,
                                              on: active.contains(need.id),
                                              shop: scene,
                                              needs: active,
                                              onChanged: canChange
                                                  ? (on) => _set(need, on)
                                                  : null,
                                            ),
                                          );
                                        }(),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                if (groups.every((g) => g.$2.isEmpty))
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.all(48),
                      child: Text(
                        'Nothing here is called "${_search.text.trim()}".',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: AppTheme.textSec(context)),
                      ),
                    ),
                  ),
                const SliverToBoxAdapter(child: SizedBox(height: 40)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One thing the app can do. Its picture plays once when it comes into view,
/// and again under a mouse.
class _NeedCard extends StatefulWidget {
  const _NeedCard({
    super.key,
    required this.need,
    required this.shop,
    required this.on,
    required this.saving,
    required this.onSwitch,
    required this.onOpen,
  });

  final BusinessNeed need;
  final SceneShop shop;
  final bool on;
  final bool saving;
  final ValueChanged<bool>? onSwitch;
  final VoidCallback onOpen;

  @override
  State<_NeedCard> createState() => _NeedCardState();
}

class _NeedCardState extends State<_NeedCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final need = widget.need;
    final guide = NeedGuide.of(need.id);
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GlassPanel(
        useContentVariant: true,
        padding: EdgeInsets.zero,
        child: Material(
          type: MaterialType.transparency,
          child: Semantics(
            button: true,
            child: InkWell(
              borderRadius: BorderRadius.circular(AppTheme.radiusLG),
              onTap: widget.onOpen,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Its name is right under it.
                    ExcludeSemantics(
                      child: SceneStage(
                        scene: needScenes[need.id]!,
                        shop: widget.shop,
                        label: need.title,
                        play: _hover ? ScenePlay.loop : ScenePlay.once,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            need.title,
                            style: TextStyle(
                              fontSize: 16,
                              height: 1.3,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.textPri(context),
                            ),
                          ),
                        ),
                        if (widget.saving)
                          const Padding(
                            padding: EdgeInsets.all(14),
                            child: SizedBox.square(
                              dimension: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.4,
                              ),
                            ),
                          )
                        else
                          Semantics(
                            label: need.title,
                            child: Switch(
                              value: widget.on,
                              onChanged: widget.onSwitch,
                            ),
                          ),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
                      child: Text(
                        guide.what,
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.45,
                          color: AppTheme.textSec(context),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
