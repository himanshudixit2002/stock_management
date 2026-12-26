import 'package:flutter/material.dart';

import '../../../config/need_guides.dart';
import '../../../config/shop_options.dart';
import '../../../config/theme.dart';
import '../../../services/setup_guide.dart';
import '../../../services/setup_talk.dart';
import '../../../services/shop_settings.dart';
import '../../../widgets/glass_panel.dart';
import '../../settings/widgets/setting_rows.dart';
import '../scenes/need_scenes.dart';
import '../scenes/scene_kit.dart';
import '../setup_talk_controller.dart';
import 'previews.dart';

/// A line from Nova. The open question stands out from what was said before.
class NovaBubble extends StatelessWidget {
  const NovaBubble(this.turn, {super.key, this.current = false});

  final NovaSays turn;
  final bool current;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: Semantics(
      // Read out by itself to somebody who cannot see it: the question, and what
      // was wrong with an answer.
      liveRegion: current || turn.wrong,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 13),
        decoration: BoxDecoration(
          color: AppTheme.surface(context),
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(4),
            topRight: Radius.circular(AppTheme.radiusLG),
            bottomLeft: Radius.circular(AppTheme.radiusLG),
            bottomRight: Radius.circular(AppTheme.radiusLG),
          ),
          border: Border.all(
            color: turn.wrong
                ? AppTheme.warning(context)
                : AppTheme.dividerC(context),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              turn.text,
              style: current
                  ? AppTheme.display(
                      20,
                      height: 1.25,
                      color: AppTheme.textPri(context),
                    )
                  : TextStyle(
                      fontSize: 15,
                      height: 1.35,
                      fontWeight: FontWeight.w400,
                      color: AppTheme.textPri(context),
                    ),
            ),
            if (turn.more.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                turn.more,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.45,
                  color: AppTheme.textSec(context),
                ),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

/// What the owner said, with a way to change it when it was an answer.
class YourBubble extends StatelessWidget {
  const YourBubble(this.turn, {super.key, this.onChange});

  final YouSaid turn;
  final VoidCallback? onChange;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.end,
    children: [
      if (onChange != null)
        IconButton(
          tooltip: 'Change this answer',
          onPressed: onChange,
          icon: Icon(
            Icons.edit_rounded,
            size: 18,
            color: AppTheme.iconMute(context),
          ),
        ),
      Flexible(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          decoration: BoxDecoration(
            // The same in both modes: white words need a deep ground.
            color: AppTheme.primaryDark,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(AppTheme.radiusLG),
              topRight: Radius.circular(AppTheme.radiusLG),
              bottomLeft: Radius.circular(AppTheme.radiusLG),
              bottomRight: Radius.circular(4),
            ),
          ),
          child: Text(
            turn.text,
            style: const TextStyle(
              fontSize: 15,
              height: 1.35,
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
        ),
      ),
    ],
  );
}

/// What the shop has already, each with a picture a tap away.
class HasAlready extends StatelessWidget {
  const HasAlready(this.options, {super.key, required this.onTap});

  final List<NeedOption> options;
  final ValueChanged<NeedOption> onTap;

  @override
  Widget build(BuildContext context) => GlassPanel(
    useContentVariant: true,
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'You have these already. Tap one to see it.',
          style: TextStyle(fontSize: 14, color: AppTheme.textSec(context)),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final option in options)
              ActionChip(
                avatar: Icon(
                  option.icon,
                  size: 18,
                  color: AppTheme.primary(context),
                ),
                label: Text(option.title),
                onPressed: () => onTap(option),
              ),
          ],
        ),
      ],
    ),
  );
}

/// Something is on now: what, and where to find it.
class PlacedCard extends StatelessWidget {
  const PlacedCard({
    super.key,
    required this.option,
    required this.where,
    this.onOpen,
  });

  final NeedOption option;
  final WhereItIs where;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) => GlassPanel(
    useContentVariant: true,
    padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
    child: Row(
      children: [
        Expanded(
          child: WhereLine(where, lead: 'It is on now. You find it here'),
        ),
        if (onOpen != null)
          TextButton(onPressed: onOpen, child: const Text('Open')),
      ],
    ),
  );
}

/// Changes that were not the answer to a question: shown, then made.
class OfferCard extends StatelessWidget {
  const OfferCard({
    super.key,
    required this.offer,
    required this.shop,
    required this.onYes,
    required this.onNo,
    required this.onUndo,
  });

  final NovaOffers offer;
  final ShopSettings shop;
  final VoidCallback onYes;
  final VoidCallback onNo;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    final state = offer.state;
    final settled =
        state == OfferState.refused ||
        state == OfferState.done ||
        state == OfferState.undone;
    final (title, icon) = switch (state) {
      OfferState.open || OfferState.saving => ('Shall I change this?', null),
      OfferState.done => ('Changed', Icons.check_circle_rounded),
      OfferState.refused => ('Left as it was', Icons.block_rounded),
      OfferState.undone => ('Put back as it was', Icons.undo_rounded),
    };
    return GlassPanel(
      useContentVariant: true,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (icon != null) ...[
                Icon(
                  icon,
                  size: 20,
                  color: state == OfferState.done
                      ? AppTheme.success(context)
                      : AppTheme.textTer(context),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                ),
              ),
              if (state == OfferState.done && offer.made.canUndo)
                TextButton.icon(
                  onPressed: onUndo,
                  icon: const Icon(Icons.undo_rounded, size: 18),
                  label: const Text('Undo'),
                ),
            ],
          ),
          const SizedBox(height: 8),
          for (final (i, change) in offer.changes.indexed)
            _line(
              context,
              change,
              offer.made.before[i],
              faded: settled && state != OfferState.done,
            ),
          // Asked for in the same breath, with nothing to change about it.
          for (final change in offer.already)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  Icon(
                    Icons.check_rounded,
                    size: 20,
                    color: AppTheme.iconMute(context),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      '${change.option.title}: '
                      '${change.option.shown(shop)} already',
                      style: TextStyle(
                        fontSize: 15,
                        height: 1.4,
                        color: AppTheme.textSec(context),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (offer.missed.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                NovaOffers.notGot(offer.missed),
                style: TextStyle(
                  fontSize: 14,
                  height: 1.4,
                  color: AppTheme.warning(context),
                ),
              ),
            ),
          if (!settled && offer.changes.any((c) => !c.option.canGoBack))
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'Look at it well. This number can only go up afterwards.',
                style: TextStyle(
                  fontSize: 14,
                  height: 1.4,
                  color: AppTheme.warning(context),
                ),
              ),
            ),
          if (!settled) ...[
            const SizedBox(height: 12),
            Row(
              spacing: 10,
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: state == OfferState.saving ? null : onNo,
                    child: const Text('Leave it'),
                  ),
                ),
                Expanded(
                  child: FilledButton(
                    key: const Key('offer-yes'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 50),
                    ),
                    onPressed: state == OfferState.saving ? null : onYes,
                    child: state == OfferState.saving
                        ? const SizedBox.square(
                            dimension: 20,
                            child: CircularProgressIndicator(strokeWidth: 2.4),
                          )
                        : const Text('Change it'),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _line(
    BuildContext context,
    SetupChange change,
    Object? before, {
    required bool faded,
  }) {
    final option = change.option;
    final list = option is ListOption;
    final was = option.say(before, shop);
    final next = option.say(change.value, shop);
    return Opacity(
      opacity: faded ? 0.6 : 1,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            Icon(option.icon, size: 20, color: AppTheme.primary(context)),
            const SizedBox(width: 12),
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: '${option.title}: '),
                    if (!list && was.isNotEmpty) ...[
                      TextSpan(
                        text: was,
                        style: TextStyle(color: AppTheme.textSec(context)),
                      ),
                      const TextSpan(text: ' to '),
                    ],
                    if (list) const TextSpan(text: 'add '),
                    TextSpan(
                      text: next,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
                style: TextStyle(
                  fontSize: 15,
                  height: 1.4,
                  color: AppTheme.textPri(context),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The end of a part: everything that was chosen, and what else there is.
class FinishedCard extends StatelessWidget {
  const FinishedCard({
    super.key,
    required this.part,
    required this.shop,
    required this.onChange,
    required this.onSwitch,
    required this.onLook,
  });

  final SetupPart part;
  final ShopSettings shop;
  final ValueChanged<ShopOption> onChange;
  final void Function(SwitchOption option, bool on) onSwitch;
  final ValueChanged<NeedOption> onLook;

  @override
  Widget build(BuildContext context) {
    final guide = SetupGuide(shop);
    final asks = guide.asksIn(part);
    final extras = guide.extrasIn(part);
    final also = guide.alsoIn(part);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        SettingCard(
          title: part.title,
          hint: 'Tap any line to change it.',
          children: [for (final option in asks) _row(option)],
        ),
        if (also.isNotEmpty) _AlsoLike(also, shop: shop, onTap: onLook),
        if (extras.isNotEmpty)
          _Extras(
            count: extras.length,
            children: [for (final option in extras) _row(option)],
          ),
      ],
    );
  }

  bool _saidNone(ShopOption option) =>
      option.none.isNotEmpty && shop.settings.guideAnswered.contains(option.id);

  Widget _row(ShopOption option) => option is SwitchOption
      ? SettingSwitch(
          key: ValueKey('row-${option.id}'),
          icon: option.icon,
          title: option.title,
          subtitle: option is NeedOption ? null : option.why,
          value: option.get(shop),
          onChanged: (on) => onSwitch(option, on),
        )
      : SettingRow(
          key: ValueKey('row-${option.id}'),
          icon: option.icon,
          title: option.title,
          value: option.shown(shop),
          // Somebody who said they have none is not reminded of it.
          empty: _saidNone(option) ? option.noneShown : 'Not added yet',
          calm: !option.asked || option is PageOption || _saidNone(option),
          onTap: () => onChange(option),
        );
}

/// What this kind of shop seldom does, as pictures to come across rather than
/// questions to get through.
class _AlsoLike extends StatelessWidget {
  const _AlsoLike(this.options, {required this.shop, required this.onTap});

  final List<NeedOption> options;
  final ShopSettings shop;
  final ValueChanged<NeedOption> onTap;

  @override
  Widget build(BuildContext context) {
    final scene = sceneShopOf(shop);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
          child: Text(
            'The app can also do this. Tap one to look.',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: AppTheme.textPri(context),
            ),
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 10,
            children: [
              for (final option in options)
                SizedBox(
                  width: 190,
                  child: Semantics(
                    button: true,
                    child: InkWell(
                      key: ValueKey('also-${option.id}'),
                      borderRadius: BorderRadius.circular(AppTheme.radiusMD),
                      onTap: () => onTap(option),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Its name is right under it.
                          ExcludeSemantics(
                            child: SceneStage(
                              scene: needScenes[option.id]!,
                              shop: scene,
                              label: option.title,
                              play: ScenePlay.once,
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(4, 7, 4, 4),
                            child: Text(
                              option.title,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.textPri(context),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The small things nobody is asked about, folded away.
class _Extras extends StatefulWidget {
  const _Extras({required this.count, required this.children});

  final int count;
  final List<Widget> children;

  @override
  State<_Extras> createState() => _ExtrasState();
}

class _ExtrasState extends State<_Extras> {
  bool _open = false;

  @override
  Widget build(BuildContext context) => _open
      ? SettingCard(title: 'More choices', children: widget.children)
      : OutlinedButton.icon(
          onPressed: () => setState(() => _open = true),
          icon: const Icon(Icons.tune_rounded, size: 20),
          label: Text(
            '${widget.count} more ${widget.count == 1 ? 'choice' : 'choices'}',
          ),
        );
}
