import 'dart:async';

import 'package:flutter/material.dart';

import '../../config/business_needs.dart';
import '../../config/routes.dart';
import '../../config/shop_options.dart';
import '../../config/theme.dart';
import '../../services/home_look.dart';
import '../../services/setup_guide.dart';
import '../../services/shop_settings.dart';
import '../../utils/responsive.dart';
import '../../widgets/animations.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/brand/toy_road.dart';
import '../../widgets/brand/toys.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/guide/guide_face.dart';
import '../../widgets/shimmer_loading.dart';
import '../ai/widgets/nova_orb.dart';
import 'scenes/need_scenes.dart';
import 'scenes/scene_kit.dart';
import 'widgets/previews.dart';
import 'widgets/unsent_line.dart';

/// Where setup stands: what is done, what comes next, and the way to every
/// part of it.
///
/// Setup used to be one sitting that was gone once it was closed. This is the
/// place to come back to. It is filled in from what the shop really has, so it
/// is right on any phone and after a change made anywhere else.
class SetupHomeScreen extends StatefulWidget {
  const SetupHomeScreen({super.key});

  static void talk(BuildContext context, SetupTalkArgs args) =>
      Navigator.pushNamed(context, AppRoutes.setupTalk, arguments: args);

  @override
  State<SetupHomeScreen> createState() => _SetupHomeScreenState();
}

class _SetupHomeScreenState extends State<SetupHomeScreen> {
  @override
  void initState() {
    super.initState();
    unawaited(ShopSettings.read(context).refresh());
  }

  @override
  Widget build(BuildContext context) {
    final shop = ShopSettings.watch(context);
    final ready = shop.settings.isInitialized && shop.billing.isInitialized;
    final side = Responsive.horizontalPadding(context);
    return Scaffold(
      backgroundColor: AppTheme.bg(context),
      appBar: GuideFace.inBar(
        context,
        AppBar(title: const Text('Set up your shop')),
      ),
      bottomNavigationBar: const UnsentBar(),
      body: DecoratedBox(
        decoration: BoxDecoration(gradient: AppTheme.scaffoldGrad(context)),
        child: !ready
            ? Padding(
                padding: EdgeInsets.all(side),
                child: const ShimmerLoading(layout: ShimmerLayout.detail),
              )
            : LayoutBuilder(
                builder: (context, box) {
                  final wide = box.maxWidth >= 940;
                  final guide = SetupGuide(shop);
                  final main = Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 16,
                    children: [
                      _Standing(guide: guide),
                      const _JustTellMe(),
                      _Parts(guide: guide),
                      _Everything(shop: shop),
                      const _StartAgain(),
                    ],
                  );
                  if (!wide) {
                    return SingleChildScrollView(
                      padding: EdgeInsets.fromLTRB(side, 12, side, 40),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 600),
                          child: main,
                        ),
                      ),
                    );
                  }
                  return Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1080),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: SingleChildScrollView(
                              padding: EdgeInsets.fromLTRB(side, 12, 24, 40),
                              child: main,
                            ),
                          ),
                          SizedBox(
                            width: 330,
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.fromLTRB(
                                20,
                                20,
                                28,
                                40,
                              ),
                              child: Column(
                                children: [
                                  HomePreview(
                                    look: HomeLook.of(shop),
                                    sells: shop.hasNeed('billing'),
                                    shop: sceneShopOf(shop),
                                    width: 260,
                                  ),
                                  const SizedBox(height: 14),
                                  Text(
                                    'Your Home as it is now',
                                    style: TextStyle(
                                      fontSize: 14,
                                      color: AppTheme.textSec(context),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }
}

/// How far it has got, and the one button that goes on from there.
class _Standing extends StatelessWidget {
  const _Standing({required this.guide});

  final SetupGuide guide;

  @override
  Widget build(BuildContext context) {
    final progress = guide.progress;
    final next = guide.nextPart;
    final isNew = !guide.shop.settings.isSetUp;
    final name = guide.shop.bill.businessName.trim();
    final goods = goodsForShopType(guide.shop.settings.shopType);
    return GlassPanel(
      useContentVariant: true,
      padding: EdgeInsets.zero,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppTheme.radiusLG),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // How far the elephant has rolled is how much is done, and there is
            // something in its crate for every quarter of the way.
            Semantics(
              label: 'Setup, ${progress.percent} percent done',
              child: ToyRoad(
                height: 148,
                progress: progress.percent / 100,
                name: name,
                stops: 5,
                goods: goods.take(progress.percent * 4 ~/ 100).toList(),
                arrived: next == null,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    next == null
                        ? '${name.isEmpty ? 'Your shop' : name} is all set up'
                        : isNew
                        ? 'Let us set up your shop'
                        : '${progress.left} short '
                              '${progress.left == 1 ? 'question' : 'questions'}'
                              ' left',
                    style: AppTheme.display(
                      20,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    next == null
                        ? 'You can change any of it here, any time.'
                        : 'I show you each thing as we go. Stop any time, '
                              'every answer is kept.',
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.4,
                      color: AppTheme.textSec(context),
                    ),
                  ),
                  if (isNew || next != null) ...[
                    const SizedBox(height: 16),
                    ShimmerButton(
                      key: const Key('setup-go-on'),
                      label: isNew
                          ? 'Tell me about your shop'
                          : 'Go on: ${next!.title}',
                      onPressed: () => isNew
                          ? Navigator.pushNamed(context, AppRoutes.onboarding)
                          : SetupHomeScreen.talk(
                              context,
                              SetupTalkArgs(part: next!.name),
                            ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The shortest way to change something: say it.
class _JustTellMe extends StatefulWidget {
  const _JustTellMe();

  @override
  State<_JustTellMe> createState() => _JustTellMeState();
}

class _JustTellMeState extends State<_JustTellMe> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _go() {
    final said = _text.text.trim();
    _text.clear();
    FocusScope.of(context).unfocus();
    SetupHomeScreen.talk(
      context,
      SetupTalkArgs(say: said.isEmpty ? null : said),
    );
  }

  @override
  Widget build(BuildContext context) => TextField(
    key: const Key('setup-tell-me'),
    controller: _text,
    textInputAction: TextInputAction.send,
    textCapitalization: TextCapitalization.sentences,
    onSubmitted: (_) => _go(),
    decoration: InputDecoration(
      prefixIcon: const Padding(
        padding: EdgeInsets.all(12),
        child: NovaOrb(size: 24, showAura: false),
      ),
      // Short enough to be read whole on a small phone.
      hintText: 'Tell me: "GST 18%"',
      suffixIcon: IconButton(
        tooltip: 'Go',
        onPressed: _go,
        icon: const Icon(Icons.arrow_forward_rounded),
      ),
    ),
  );
}

/// The parts, joined by a line that fills as they are done.
class _Parts extends StatelessWidget {
  const _Parts({required this.guide});

  final SetupGuide guide;

  @override
  Widget build(BuildContext context) {
    final parts = guide.parts;
    final next = guide.nextPart;
    return GlassPanel(
      useContentVariant: true,
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          children: [
            for (final (i, part) in parts.indexed)
              _PartRow(
                part: part,
                progress: guide.progressOf(part),
                isNext: part == next,
                first: i == 0,
                last: i == parts.length - 1,
                doneBefore: i > 0 && guide.progressOf(parts[i - 1]).isDone,
              ),
          ],
        ),
      ),
    );
  }
}

class _PartRow extends StatelessWidget {
  const _PartRow({
    required this.part,
    required this.progress,
    required this.isNext,
    required this.first,
    required this.last,
    required this.doneBefore,
  });

  final SetupPart part;
  final SetupProgress progress;
  final bool isNext;
  final bool first;
  final bool last;
  final bool doneBefore;

  static const Map<SetupPart, Color> _paint = {
    SetupPart.shop: AppTheme.primaryColor,
    SetupPart.selling: AppTheme.warningColor,
    SetupPart.bills: AppTheme.pinkColor,
    SetupPart.stock: AppTheme.indigoColor,
    SetupPart.buying: AppTheme.infoColor,
    SetupPart.money: AppTheme.successColor,
    SetupPart.phone: AppTheme.violetColor,
    SetupPart.helpers: AppTheme.cyanColor,
    SetupPart.products: AppTheme.warningColor,
  };

  @override
  Widget build(BuildContext context) {
    final done = progress.isDone;
    final status = done ? 'Done' : '${progress.left} left';
    Widget line(bool filled, bool hidden) => Expanded(
      child: Container(
        width: 2.5,
        color: hidden
            ? Colors.transparent
            : filled
            ? AppTheme.primary(context)
            : AppTheme.dividerStrongC(context),
      ),
    );
    return Semantics(
      button: true,
      child: InkWell(
        key: ValueKey('part-${part.name}'),
        onTap: () =>
            SetupHomeScreen.talk(context, SetupTalkArgs(part: part.name)),
        child: IntrinsicHeight(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                SizedBox(
                  width: 40,
                  child: Column(
                    children: [
                      line(doneBefore, first),
                      Stack(
                        clipBehavior: Clip.none,
                        children: [
                          ToyBlock(
                            icon: part.icon,
                            color: _paint[part]!,
                            size: 40,
                          ),
                          if (done)
                            Positioned(
                              right: -5,
                              bottom: -4,
                              child: CircleAvatar(
                                radius: 9,
                                backgroundColor: AppTheme.surface(context),
                                child: Icon(
                                  Icons.check_circle_rounded,
                                  size: 18,
                                  color: AppTheme.success(context),
                                ),
                              ),
                            ),
                        ],
                      ),
                      line(done, last),
                    ],
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          part.title,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: isNext
                                ? FontWeight.w600
                                : FontWeight.w400,
                            color: AppTheme.textPri(context),
                          ),
                        ),
                        Text(
                          part.subtitle,
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.35,
                            color: AppTheme.textSec(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  status,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: done
                        ? AppTheme.success(context)
                        : isNext
                        ? AppTheme.primaryText(context)
                        : AppTheme.textTer(context),
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 24,
                  color: AppTheme.iconMute(context),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The door to the page with every feature. It shows one the shop does not use
/// yet, because that is what the page is for.
class _Everything extends StatelessWidget {
  const _Everything({required this.shop});

  final ShopSettings shop;

  @override
  Widget build(BuildContext context) {
    final active = shop.needs.active;
    final more = [
      for (final need in BusinessNeeds.all)
        if (!active.contains(need.id) && need.isOpenIn(shop.visibility.plan))
          need,
    ];
    final off = more.length;
    final shown = more.firstOrNull ?? BusinessNeeds.all.first;
    return GlassPanel(
      useContentVariant: true,
      padding: EdgeInsets.zero,
      child: Material(
        type: MaterialType.transparency,
        child: Semantics(
          button: true,
          child: InkWell(
            key: const Key('setup-everything'),
            borderRadius: BorderRadius.circular(AppTheme.radiusLG),
            onTap: () =>
                Navigator.pushNamed(context, AppRoutes.setupEverything),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  SizedBox(
                    width: 132,
                    // One example of many, and not what this leads to.
                    child: ExcludeSemantics(
                      child: SceneStage(
                        scene: needScenes[shown.id]!,
                        shop: sceneShopOf(shop),
                        label: shown.title,
                        play: ScenePlay.once,
                        radius: 10,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'See everything the app can do',
                          style: TextStyle(
                            fontSize: 15,
                            height: 1.3,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.textPri(context),
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          off == 0
                              ? 'You use all of it'
                              : 'You use ${active.length}. $off more to look at',
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.35,
                            color: AppTheme.textSec(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: AppTheme.iconMute(context),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StartAgain extends StatelessWidget {
  const _StartAgain();

  @override
  Widget build(BuildContext context) => Center(
    child: TextButton.icon(
      onPressed: () => Navigator.pushNamed(context, AppRoutes.onboarding),
      icon: const Icon(Icons.restart_alt_rounded, size: 20),
      label: const Text('My business changed, choose for me again'),
    ),
  );
}
