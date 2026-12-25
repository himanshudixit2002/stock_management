import 'dart:async';

import 'package:flutter/material.dart';

import '../../config/motion.dart';
import '../../config/need_guides.dart';
import '../../config/theme.dart';
import '../../guide/guide.dart';
import '../../guide/guide_book.dart';
import '../../screens/setup/scenes/need_scenes.dart';
import '../../screens/setup/scenes/scene_kit.dart';
import '../../screens/setup/widgets/previews.dart' show sceneShopOf;
import '../../services/shop_settings.dart';
import '../chiku/chiku.dart';
import '../show_sheet.dart';
import 'guide_layer.dart';
import 'job_plays.dart';
import 'job_scene.dart';

/// Shows how [topic] works: a few seconds of it, and three short sentences.
///
/// True for "Do it with me".
Future<bool?> showHowItWorks(
  BuildContext context,
  Topic topic,
  GuideLayerState layer,
) => showSheet<bool>(
  context: context,
  isScrollControlled: true,
  constraints: const BoxConstraints(maxWidth: 460),
  backgroundColor: AppTheme.surface(context),
  builder: (_) => HowItWorks(topic: topic, layer: layer),
);

class HowItWorks extends StatefulWidget {
  const HowItWorks({super.key, required this.topic, required this.layer});

  final Topic topic;
  final GuideLayerState layer;

  @override
  State<HowItWorks> createState() => _HowItWorksState();
}

class _HowItWorksState extends State<HowItWorks> {
  static const _again = Say('Show again', 'Phir se');
  static const _together = Say('Do it with me', 'Saath karte hain');
  static const _okay = Say('Okay', 'Theek hai');
  static const _open = Say('Open it', 'Kholiye');
  static const _inStock = Say('in stock', 'stock mein');

  final _edge = GlobalKey();

  /// Rises with "Show again", so that the picture begins anew.
  int _round = 0;
  int _line = 0;
  bool _over = false;
  final List<Timer> _beats = [];

  /// A picture with him in it. The others are those of the setup talk, and he sits
  /// over them.
  late final JobPicture? _own = jobPictures[widget.topic.id];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.layer.showsHimself = _own == null;
      if (_own == null) unawaited(widget.layer.sitOn(_edge));
      _begin();
    });
  }

  /// The three sentences go along with the picture.
  void _begin() {
    for (final beat in _beats) {
      beat.cancel();
    }
    _beats.clear();
    if (_own != null) return;
    if (reduceMotion(context)) {
      setState(() {
        _line = 2;
        _over = true;
      });
      return;
    }
    final third = SceneStage.length ~/ 3;
    for (var i = 1; i < 3; i++) {
      _beats.add(Timer(third * i, () => _at(i)));
    }
    _beats.add(Timer(SceneStage.length, _end));
  }

  void _at(int line) {
    if (mounted) setState(() => _line = line);
  }

  void _end() {
    if (!mounted) return;
    setState(() => _over = true);
    if (_own == null) widget.layer.him.play(Move.clap);
  }

  void _showAgain() {
    setState(() {
      _round++;
      _line = 0;
      _over = false;
    });
    _begin();
  }

  @override
  void dispose() {
    for (final beat in _beats) {
      beat.cancel();
    }
    widget.layer
      ..showsHimself = true
      ..leave(_edge);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final topic = widget.topic, language = widget.layer.tongue.value;
    final lines = _own?.lines ?? topic.steps;
    // He opens the page, and does not go there himself.
    final opens = widget.layer.staysAway(topic);
    final leads = topic.guide != null || opens;
    return ConstrainedBox(
      key: _edge,
      constraints: BoxConstraints(
        maxHeight: widget.layer.roomForSheet(context),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        topic.called(language),
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(context, false),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              KeyedSubtree(key: ValueKey(_round), child: _picture(language)),
              const SizedBox(height: 14),
              for (final (i, line) in lines.indexed)
                _Line(
                  i + 1,
                  line.of(language),
                  now: i == _line,
                  past: i < _line,
                ),
              if (!leads || opens)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    topic.nextTime(language, onDesk: widget.layer.isDesk),
                    style: TextStyle(
                      fontSize: 14,
                      color: AppTheme.textSec(context),
                    ),
                  ),
                ),
              const SizedBox(height: 14),
              Row(
                spacing: 10,
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 50),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      onPressed: _showAgain,
                      child: Text(_again.of(language)),
                    ),
                  ),
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 50),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        backgroundColor: AppTheme.marigold,
                        foregroundColor: AppTheme.toyInk,
                      ),
                      onPressed: () => Navigator.pop(context, leads),
                      child: Text(
                        (opens
                                ? _open
                                : leads
                                ? _together
                                : _okay)
                            .of(language),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _picture(GuideTongue language) {
    final shop = sceneShopOf(ShopSettings.read(context));
    if (_own case final own?) {
      return JobScene(
        picture: own,
        words: JobWords(
          inStock: _inStock.of(language),
          shop: shop.name,
          symbol: shop.symbol,
        ),
        dress: widget.layer.him.dress,
        onLine: _at,
        onEnd: _end,
      );
    }
    final need = widget.topic.needId!;
    return SceneStage(
      scene: needScenes[need]!,
      shop: shop,
      label: NeedGuide.of(need).what,
      play: ScenePlay.once,
    );
  }

  @visibleForTesting
  bool get isOver => _over;
}

class _Line extends StatelessWidget {
  const _Line(this.number, this.text, {required this.now, required this.past});

  final int number;
  final String text;
  final bool now;
  final bool past;

  @override
  Widget build(BuildContext context) {
    final lit = now || past;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            AnimatedContainer(
              duration: reduceMotion(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 200),
              width: 26,
              height: 26,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: now ? AppTheme.marigold : AppTheme.primaryTint(context),
              ),
              child: Text(
                '$number',
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: now ? AppTheme.toyInk : AppTheme.primaryText(context),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                text,
                style: TextStyle(
                  fontSize: 15.5,
                  height: 1.35,
                  fontWeight: now ? FontWeight.w600 : FontWeight.w400,
                  color: lit
                      ? AppTheme.textPri(context)
                      : AppTheme.textSec(context),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
