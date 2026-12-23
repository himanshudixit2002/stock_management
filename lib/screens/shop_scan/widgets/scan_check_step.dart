import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../config/motion.dart';
import '../../../config/shop_scan_words.dart';
import '../../../config/theme.dart';
import '../../../models/product_model.dart';
import '../../../models/shop_scan_item.dart';
import '../../../services/nova_voice_service.dart';
import '../../../services/shop_scan/shop_scan_controller.dart';
import '../../../services/shop_scan/spoken_value.dart';
import '../../../widgets/glass_panel.dart';
import '../../ai/actions/nova_yes_no.dart';
import '../scan_talk.dart';
import 'scan_details_sheet.dart';
import 'scan_keypad.dart';
import 'scan_ready_page.dart';
import 'scan_visuals.dart';

enum _Field { name, price, stock, cost }

/// One product at a time: is this right, and what is missing?
///
/// On a computer the whole list stands beside the card, and the number keys,
/// Enter and Delete do what the buttons do.
class ScanCheckStep extends StatefulWidget {
  const ScanCheckStep({
    super.key,
    required this.controller,
    required this.words,
    required this.productById,
    required this.onFinished,
    required this.createVoice,
  });

  final ShopScanController controller;
  final ShopScanWords words;
  final ProductModel? Function(String id) productById;

  /// Nothing is waiting and nothing is still being read.
  final VoidCallback onFinished;
  final NovaVoiceService Function() createVoice;

  @override
  State<ScanCheckStep> createState() => _ScanCheckStepState();
}

class _ScanCheckStepState extends State<ScanCheckStep> {
  final _keys = FocusNode(debugLabel: 'shop scan card');
  final _name = TextEditingController();

  String? _id;

  /// Opened by a tap. Otherwise the first thing still to be asked.
  _Field? _opened;

  /// Existing products are left alone unless the owner wants stock added.
  bool _adding = false;
  String _typed = '';
  bool _forward = true;

  NovaVoiceService? _voice;
  bool _hearing = false;
  bool _talking = false;
  String _note = '';

  ShopScanController get _scan => widget.controller;
  ShopScanWords get _w => widget.words;

  @override
  void initState() {
    super.initState();
    _scan.addListener(_follow);
    _show(_scan.waiting.firstOrNull);
  }

  @override
  void dispose() {
    _scan.removeListener(_follow);
    _talking = false;
    _voice?.dispose();
    _keys.dispose();
    _name.dispose();
    super.dispose();
  }

  /// The list changed: more products arrived, or this one was settled.
  void _follow() {
    if (!mounted) return;
    final shown = _id == null ? null : _scan.item(_id!);
    if (shown == null || shown.status != ScanStatus.waiting) {
      final next = _scan.waiting.firstOrNull;
      _show(next);
      if (next == null && !_scan.isReading) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _scan.waiting.isEmpty) widget.onFinished();
        });
      }
    }
    setState(() {});
  }

  void _show(ShopScanItem? item) {
    _id = item?.id;
    _opened = null;
    _adding = false;
    _typed = '';
    _note = '';
    _name.text = item?.name ?? '';
  }

  _Field? _fieldOf(ShopScanItem item) {
    if (_opened != null) return _opened;
    if (item.isExisting) {
      return _adding && item.stock == null ? _Field.stock : null;
    }
    return switch (item.asks.firstOrNull) {
      ScanAsk.name => _Field.name,
      ScanAsk.price => _Field.price,
      ScanAsk.stock => _Field.stock,
      null => null,
    };
  }

  static bool _isNumber(_Field? field) => field != null && field != _Field.name;

  // ---------------------------------------------------------------------------
  // What the buttons do
  // ---------------------------------------------------------------------------

  void _open(_Field field) => setState(() {
    _opened = field;
    _typed = '';
    _note = '';
  });

  /// Keeps what was typed and moves to the next question.
  bool _commit(ShopScanItem item, _Field field) {
    if (field == _Field.name) {
      if (_name.text.trim().isEmpty) return false;
      _scan.setName(item.id, _name.text);
    } else if (_typed.isNotEmpty) {
      final value = double.tryParse(_typed);
      if (value == null) return false;
      switch (field) {
        case _Field.price when value > 0:
          _scan.setPrice(item.id, value);
        case _Field.cost when value > 0:
          _scan.setCost(item.id, value);
        case _Field.stock:
          _scan.setStock(item.id, value.round());
        default:
          return false;
      }
    } else if (switch (field) {
      _Field.price => item.price == null || item.priceChoices.length > 1,
      _Field.stock => item.stock == null || item.stockChoices.length > 1,
      _ => false,
    }) {
      return false;
    } else if (field == _Field.price && item.price != null) {
      // Seen and accepted as it stands.
      _scan.setPrice(item.id, item.price!.value);
    } else if (field == _Field.stock && item.stock != null) {
      _scan.setStock(item.id, item.stock!.value);
    }
    setState(() {
      _opened = null;
      _typed = '';
      _note = '';
    });
    return true;
  }

  void _primary() {
    final item = _id == null ? null : _scan.item(_id!);
    if (item == null) return;
    final field = _fieldOf(item);
    if (field != null) {
      if (!_commit(item, field)) HapticFeedback.heavyImpact();
      return;
    }
    if (item.isExisting && !_adding) return _skip();
    HapticFeedback.lightImpact();
    _forward = true;
    _scan.confirm(item.id);
  }

  void _skip() {
    if (_id == null) return;
    HapticFeedback.selectionClick();
    _forward = false;
    _scan.skip(_id!);
  }

  void _undo() {
    final back = _scan.undo();
    if (back != null) setState(() => _show(_scan.item(back)));
  }

  void _press(String key) => setState(() {
    _typed = ScanKeypad.press(_typed, key);
  });

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    final item = _id == null ? null : _scan.item(_id!);
    if (event is KeyUpEvent || item == null) return KeyEventResult.ignored;
    final field = _fieldOf(item);
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      _primary();
      return KeyEventResult.handled;
    }
    // The name is typed into a box of its own.
    if (field == _Field.name) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.delete) {
      _skip();
    } else if (key == LogicalKeyboardKey.backspace && field != null) {
      _press(ScanKeypad.erase);
    } else if (key == LogicalKeyboardKey.keyZ &&
        (HardwareKeyboard.instance.isControlPressed ||
            HardwareKeyboard.instance.isMetaPressed)) {
      _undo();
    } else if (key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowUp) {
      final list = _scan.waiting;
      final at = list.indexWhere((i) => i.id == _id);
      final to = at + (key == LogicalKeyboardKey.arrowDown ? 1 : -1);
      if (to >= 0 && to < list.length) setState(() => _show(list[to]));
    } else {
      final typed = event.character ?? '';
      final isNumber = RegExp(r'^\d$').hasMatch(typed);
      if (field == null ||
          !(isNumber || typed == '.' && field != _Field.stock)) {
        return KeyEventResult.ignored;
      }
      _press(typed);
    }
    return KeyEventResult.handled;
  }

  // ---------------------------------------------------------------------------
  // Speaking
  // ---------------------------------------------------------------------------

  ScanTalk get _talk => ScanTalk(_voice ??= widget.createVoice());

  /// One spoken answer to the question on the card.
  Future<void> _speakOnce() async {
    if (_hearing || _talking) return;
    HapticFeedback.mediumImpact();
    setState(() {
      _hearing = true;
      _note = '';
    });
    final said = await _talk.hear(_w.language.voice);
    if (!mounted) return;
    final item = _id == null ? null : _scan.item(_id!);
    setState(() => _hearing = false);
    if (item == null) return;
    if (_voice?.error != null && said.isEmpty) {
      setState(() => _note = _w.noMic);
    } else if (!_take(item, said)) {
      setState(() => _note = _w.didNotCatch);
    }
  }

  /// Uses the first of [said] that makes sense here. False if none does.
  bool _take(ShopScanItem item, List<String> said) {
    final field = _fieldOf(item);
    if (field == _Field.name) {
      if (said.isEmpty) return false;
      if (novaSaidYes(said.first)) return _commit(item, _Field.name);
      _scan.setName(item.id, said.first);
      _name.text = said.first;
      setState(() => _opened = null);
      return true;
    }
    for (final words in said) {
      final reply = readSpoken(
        words,
        asking: switch (field) {
          _Field.stock => SpokenField.count,
          _Field.cost => SpokenField.cost,
          _ => SpokenField.price,
        },
      );
      if (reply.price != null) _scan.setPrice(item.id, reply.price!);
      if (reply.count != null) _scan.setStock(item.id, reply.count!);
      if (reply.cost != null) _scan.setCost(item.id, reply.cost!);
      if (reply.dontKnow && field == _Field.stock) _scan.setStock(item.id, 0);
      if (!reply.isEmpty) {
        setState(() {
          _opened = null;
          _typed = '';
        });
        return true;
      }
    }
    final first = said.firstOrNull ?? '';
    if (novaSaidYes(first)) {
      if (field != null) return _commit(item, field);
      _primary();
      return true;
    }
    if (novaSaidNo(first)) {
      // Something on the card is wrong; start with what is wrong most often.
      _open(_Field.price);
      return true;
    }
    return false;
  }

  /// Goes through the products by voice, hands free, until stopped.
  Future<void> _converse() async {
    if (_talking) {
      setState(() => _talking = false);
      return _talk.stop();
    }
    setState(() {
      _talking = true;
      _note = '';
    });
    var missed = 0;
    String? introduced;
    while (mounted && _talking) {
      final item = _id == null ? null : _scan.item(_id!);
      if (item == null) break;
      final field = _fieldOf(item);
      final fresh = introduced != item.id;
      introduced = item.id;
      await _talk.say(
        _w.aloud((w) => _spokenQuestion(w, item, field, whole: fresh)),
      );
      if (!mounted || !_talking || _id != item.id) continue;
      setState(() => _hearing = true);
      final said = await _talk.hear(_w.language.voice);
      if (!mounted) return;
      setState(() => _hearing = false);
      if (!_talking) break;
      if (_id != item.id) continue;
      if (_take(item, said)) {
        missed = 0;
        setState(() => _note = '');
      } else if (++missed >= 3) {
        // Nobody there, or too loud a street. The buttons still work.
        setState(() {
          _talking = false;
          _note = _voice?.error != null ? _w.noMic : _w.didNotCatch;
        });
      }
    }
    if (mounted && _talking) setState(() => _talking = false);
  }

  static String _spokenQuestion(
    ShopScanWords w,
    ShopScanItem item,
    _Field? field, {
    required bool whole,
  }) {
    final question = switch (field) {
      _Field.name => w.askName,
      _Field.price => w.askPrice(item.unit),
      _Field.stock => w.askStock(item.unit),
      _Field.cost => w.askCost,
      null => w.isThisRight,
    };
    if (field == null) {
      return '${w.readOut(item.title, item.price?.value, item.stock?.value)}. '
          '$question';
    }
    return whole ? '${item.title}. $question' : question;
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  Future<void> _checkTogether() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => ScanReadyPage(controller: _scan, words: _w),
      ),
    );
    if (mounted) _keys.requestFocus();
  }

  Future<void> _details(ShopScanItem item) async {
    await showScanDetails(context, controller: _scan, item: item, words: _w);
    if (!mounted) return;
    _name.text = _scan.item(item.id)?.name ?? _name.text;
    _keys.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final wide = size.width >= 900;
    final item = _id == null ? null : _scan.item(_id!);
    final card = item == null ? _StillComing(words: _w) : _card(context, item);
    return Focus(
      focusNode: _keys,
      autofocus: true,
      onKeyEvent: _onKey,
      child: Column(
        children: [
          _progress(context, typing: item != null && _isNumber(_fieldOf(item))),
          Expanded(
            child: wide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 340,
                        child: _SideList(
                          controller: _scan,
                          words: _w,
                          shown: _id,
                          onPick: (i) => setState(() => _show(i)),
                        ),
                      ),
                      const SizedBox(width: 24),
                      Expanded(child: card),
                    ],
                  )
                : card,
          ),
        ],
      ),
    );
  }

  Widget _progress(BuildContext context, {required bool typing}) {
    final all = _scan.items.length;
    final done = all - _scan.waiting.length;
    final ready = _scan.ready.length;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: all == 0 ? 0 : done / all),
              duration: reduceMotion(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 350),
              curve: Curves.easeOutCubic,
              builder: (_, value, _) => LinearProgressIndicator(
                value: value,
                minHeight: 7,
                backgroundColor: AppTheme.well(context),
                color: AppTheme.success(context),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: _talkButton(context),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                _w.progressOf(done, all),
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontFeatures: AppTheme.tabular,
                  color: AppTheme.textSec(context),
                ),
              ),
              IconButton(
                tooltip: _w.undo,
                onPressed: _scan.canUndo ? _undo : null,
                icon: const Icon(Icons.undo_rounded),
              ),
            ],
          ),
          // On a short screen the number pad needs this row more.
          if (ready >= 3 &&
              (!typing || MediaQuery.sizeOf(context).height > 740))
            SizedBox(
              width: double.infinity,
              height: 40,
              child: FilledButton.tonalIcon(
                onPressed: _checkTogether,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: const Icon(Icons.done_all_rounded),
                label: Text(
                  _w.readyTogether(ready),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Hands-free checking, always within reach: it is most use exactly when
  /// there is something to answer.
  Widget _talkButton(BuildContext context) => FilledButton.tonalIcon(
    onPressed: _converse,
    style: FilledButton.styleFrom(
      minimumSize: const Size(0, 44),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      shape: const StadiumBorder(),
      backgroundColor: _talking
          ? AppTheme.danger(context)
          : AppTheme.primaryTint(context),
      foregroundColor: _talking
          ? (AppTheme.isDark(context) ? Colors.black : Colors.white)
          : AppTheme.primaryText(context),
    ),
    icon: Icon(
      !_talking
          ? Icons.record_voice_over_rounded
          : _hearing
          ? Icons.graphic_eq_rounded
          : Icons.stop_rounded,
      size: 20,
    ),
    label: Text(
      !_talking
          ? _w.talkToMe
          : _hearing
          ? _w.listening
          : _w.stopTalking,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
  );

  Widget _card(BuildContext context, ShopScanItem item) {
    final field = _fieldOf(item);
    final typing = _isNumber(field);
    final still = reduceMotion(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Column(
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, room) => AnimatedSwitcher(
                  duration: still
                      ? Duration.zero
                      : const Duration(milliseconds: 300),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  layoutBuilder: (child, leaving) => Stack(
                    alignment: Alignment.topCenter,
                    children: [...leaving, ?child],
                  ),
                  transitionBuilder: (child, t) {
                    final entering = child.key == ValueKey(item.id);
                    final from = entering
                        ? const Offset(0, 0.06)
                        : Offset(_forward ? 1.1 : -1.1, 0);
                    return SlideTransition(
                      position: Tween(begin: from, end: Offset.zero).animate(t),
                      child: FadeTransition(opacity: t, child: child),
                    );
                  },
                  child: SingleChildScrollView(
                    key: ValueKey(item.id),
                    padding: const EdgeInsets.only(bottom: 8),
                    child: GlassPanel(
                      useContentVariant: true,
                      borderRadius: AppTheme.radiusXL,
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (typing)
                            _heading(context, item)
                          else ...[
                            SizedBox(
                              // Whatever the rest of the card leaves free.
                              height: (room.maxHeight - 270).clamp(140, 340),
                              child: PackPicture(
                                photo: _scan.photo(item.photoId),
                                box: item.box,
                              ),
                            ),
                            const SizedBox(height: 12),
                            ..._about(context, item, field),
                          ],
                          SizedBox(height: typing ? 10 : 12),
                          _tiles(context, item, field),
                          for (final warning in item.warnings)
                            _Notice(
                              text: switch (warning) {
                                ScanWarning.aboveMrp => _w.aboveMrp,
                                ScanWarning.belowCost => _w.belowCost,
                              },
                            ),
                          if (_hasQuote(item, typing, room.maxHeight))
                            _said(context, item.said, lines: typing ? 1 : 2),
                          if (typing) ...[
                            const SizedBox(height: 10),
                            _question(
                              context,
                              item,
                              field!,
                              keyHeight: _keyHeight(
                                context,
                                room.maxHeight,
                                hasQuote: _hasQuote(
                                  item,
                                  typing,
                                  room.maxHeight,
                                ),
                                warnings: item.warnings.length,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            _buttons(context, item, field),
          ],
        ),
      ),
    );
  }

  List<Widget> _about(BuildContext context, ShopScanItem item, _Field? field) {
    final muted = TextStyle(fontSize: 14, color: AppTheme.textTer(context));
    if (field == _Field.name) {
      return [
        Text(_w.askName, style: _questionStyle(context)),
        const SizedBox(height: 8),
        TextField(
          controller: _name,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _primary(),
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
          decoration: InputDecoration(
            suffixIcon: IconButton(
              tooltip: _w.speak,
              onPressed: _speakOnce,
              icon: Icon(
                _hearing ? Icons.graphic_eq_rounded : Icons.mic_rounded,
              ),
            ),
          ),
        ),
        if (_note.isNotEmpty) _Notice(text: _note),
      ];
    }
    final known = item.isExisting ? widget.productById(item.existingId) : null;
    return [
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 21,
                    height: 1.2,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.textPri(context),
                  ),
                ),
                if (item.brand.isNotEmpty || item.category.isNotEmpty)
                  Text(
                    [
                      item.brand,
                      item.category,
                    ].where((s) => s.isNotEmpty).join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: muted,
                  ),
              ],
            ),
          ),
          IconButton(
            tooltip: _w.details,
            onPressed: () => _details(item),
            icon: const Icon(Icons.edit_rounded, size: 21),
          ),
        ],
      ),
      if (known != null) ...[
        const SizedBox(height: 6),
        _Notice(
          icon: Icons.inventory_rounded,
          colour: AppTheme.info(context),
          text: _w.alreadyListed(known.formatQuantity(known.quantity)),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => _scan.isDifferentProduct(item.id),
            child: Text(_w.isDifferent),
          ),
        ),
      ],
    ];
  }

  TextStyle _questionStyle(BuildContext context) => TextStyle(
    fontSize: 18,
    fontWeight: FontWeight.w700,
    color: AppTheme.textPri(context),
  );

  String _sourceOf(ScanValue<num>? value, {required bool choose}) =>
      value == null
      ? _w.tellMe
      : choose
      ? _w.which
      : switch (value.source) {
          ScanSource.pack => _w.fromPack,
          ScanSource.said => value.sure ? _w.youSaid : _w.isThisRight,
          ScanSource.owner => _w.youTyped,
        };

  Widget _tiles(BuildContext context, ShopScanItem item, _Field? field) {
    if (item.isExisting && !_adding) return const SizedBox.shrink();
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!item.isExisting) ...[
            Expanded(
              child: _Tile(
                label: _w.price,
                value: item.price == null ? '—' : _w.money(item.price!.value),
                source: _sourceOf(
                  item.price,
                  choose: item.priceChoices.length > 1,
                ),
                isOpen: field == _Field.price,
                isMissing: item.asks.contains(ScanAsk.price),
                typed: field == _Field.price ? _typed : '',
                onTap: () => _open(_Field.price),
              ),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: _Tile(
              label: _w.stock,
              value: item.stock == null
                  ? '—'
                  : ShopScanWords.count(item.stock!.value, item.unit),
              source: _sourceOf(
                item.stock,
                choose: item.stockChoices.length > 1,
              ),
              isOpen: field == _Field.stock,
              isMissing: item.asks.contains(ScanAsk.stock),
              typed: field == _Field.stock ? _typed : '',
              onTap: () => _open(_Field.stock),
            ),
          ),
          if (!item.isExisting &&
              (item.cost != null || field == null || field == _Field.cost)) ...[
            const SizedBox(width: 10),
            Expanded(
              child: _Tile(
                label: _w.cost,
                value: item.cost == null ? '—' : _w.money(item.cost!.value),
                source: item.cost == null
                    ? _w.optional
                    : _sourceOf(item.cost, choose: false),
                isOpen: field == _Field.cost,
                isMissing: false,
                typed: field == _Field.cost ? _typed : '',
                onTap: () => _open(_Field.cost),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// What was said is worth showing, but not at the cost of a row of keys.
  static bool _hasQuote(ShopScanItem item, bool typing, double room) =>
      item.said.isNotEmpty && (!typing || room >= 540);

  /// Keys as tall as they can be with all four rows in view: having to scroll
  /// for a 7 is where someone new to this gives up.
  double _keyHeight(
    BuildContext context,
    double room, {
    required bool hasQuote,
    required int warnings,
  }) {
    final text = MediaQuery.textScalerOf(context).scale(1);
    final rest =
        // Card edges, heading, tiles, question and quick answers.
        (36 + 78 + 10 + 22 + 66 * text + 10 + 46 + 54 + 6) +
        (hasQuote ? 10 + 20 * text : 0) +
        warnings * (28 + 20 * text);
    return ((room - rest) / 4 - 6).clamp(38, 54);
  }

  /// The product in one line, leaving the room to the number pad.
  Widget _heading(BuildContext context, ShopScanItem item) => SizedBox(
    height: 78,
    child: Row(
      children: [
        SizedBox(
          width: 104,
          child: PackPicture(photo: _scan.photo(item.photoId), box: item.box),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            item.title,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 18,
              height: 1.2,
              fontWeight: FontWeight.w800,
              color: AppTheme.textPri(context),
            ),
          ),
        ),
        IconButton(
          tooltip: _w.details,
          onPressed: () => _details(item),
          icon: const Icon(Icons.edit_rounded, size: 21),
        ),
      ],
    ),
  );

  Widget _said(BuildContext context, String said, {required int lines}) =>
      Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.format_quote_rounded,
              size: 18,
              color: AppTheme.textTer(context),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                said,
                maxLines: lines,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontStyle: FontStyle.italic,
                  color: AppTheme.textSec(context),
                ),
              ),
            ),
          ],
        ),
      );

  Widget _question(
    BuildContext context,
    ShopScanItem item,
    _Field field, {
    required double keyHeight,
  }) {
    final isStock = field == _Field.stock;
    final picks = <(String, VoidCallback)>[
      if (field == _Field.price) ...[
        for (final p in {
          ...item.priceChoices,
          if (item.price != null && !item.price!.sure) item.price!.value,
        })
          (_w.money(p), () => _pick(() => _scan.setPrice(item.id, p))),
        if (item.mrp != null && !item.priceChoices.contains(item.mrp))
          (
            _w.onPack(item.mrp!),
            () => _pick(() => _scan.setPrice(item.id, item.mrp!)),
          ),
      ],
      if (isStock) ...[
        for (final n in {
          ...item.stockChoices,
          if (item.stock != null && !item.stock!.sure) item.stock!.value,
        })
          ('$n', () => _pick(() => _scan.setStock(item.id, n))),
        if (item.visible > 0)
          (
            _w.iCanSee(item.visible),
            () => _pick(() => _scan.setStock(item.id, item.visible)),
          ),
        (_w.countLater, () => _pick(() => _scan.setStock(item.id, 0))),
      ],
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(switch (field) {
                _Field.stock => _w.askStock(item.unit),
                _Field.cost => _w.askCost,
                _ => _w.askPrice(item.unit),
              }, style: _questionStyle(context)),
            ),
            const SizedBox(width: 8),
            _MicButton(
              isOn: _hearing,
              label: _hearing ? _w.listening : _w.speak,
              onTap: _speakOnce,
            ),
          ],
        ),
        if (_note.isNotEmpty) _Notice(text: _note),
        if (picks.isNotEmpty)
          SizedBox(
            height: 54,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: picks.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, n) => Center(
                child: ActionChip(
                  label: Text(picks[n].$1),
                  onPressed: picks[n].$2,
                  materialTapTargetSize: MaterialTapTargetSize.padded,
                  labelStyle: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AppTheme.primaryText(context),
                  ),
                ),
              ),
            ),
          ),
        const SizedBox(height: 6),
        ScanKeypad(onKey: _press, allowPoint: !isStock, keyHeight: keyHeight),
      ],
    );
  }

  void _pick(VoidCallback set) {
    HapticFeedback.selectionClick();
    set();
    setState(() {
      _opened = null;
      _typed = '';
      _note = '';
    });
  }

  Widget _buttons(BuildContext context, ShopScanItem item, _Field? field) {
    final existing = item.isExisting && !_adding;
    final canNext = switch (field) {
      null => true,
      _Field.name => true,
      _Field.price =>
        _typed.isNotEmpty || item.price != null && item.priceChoices.length < 2,
      _Field.stock =>
        _typed.isNotEmpty || item.stock != null && item.stockChoices.length < 2,
      _Field.cost => true,
    };
    return Column(
      children: [
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              flex: 4,
              child: SizedBox(
                height: 58,
                child: OutlinedButton(
                  onPressed: existing
                      ? () => setState(() => _adding = true)
                      : _skip,
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    foregroundColor: existing ? null : AppTheme.danger(context),
                  ),
                  child: _ButtonText(existing ? _w.addStock : _w.no),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 6,
              child: SizedBox(
                height: 58,
                child: FilledButton(
                  onPressed: canNext ? _primary : null,
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    backgroundColor: field == null && !existing
                        ? AppTheme.success(context)
                        : null,
                    foregroundColor: field == null && !existing
                        ? (AppTheme.isDark(context)
                              ? Colors.black
                              : Colors.white)
                        : null,
                  ),
                  child: _ButtonText(
                    existing
                        ? _w.leaveIt
                        : field != null
                        ? _w.next
                        : _w.yes,
                    icon: field == null && !existing
                        ? Icons.check_rounded
                        : null,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
      ],
    );
  }
}

class _ButtonText extends StatelessWidget {
  const _ButtonText(this.text, {this.icon});

  final String text;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    child: Row(
      children: [
        if (icon != null) ...[Icon(icon, size: 24), const SizedBox(width: 6)],
        Text(
          text,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
        ),
      ],
    ),
  );
}

/// One value, and where it came from. Tapping it changes it.
class _Tile extends StatelessWidget {
  const _Tile({
    required this.label,
    required this.value,
    required this.source,
    required this.isOpen,
    required this.isMissing,
    required this.typed,
    required this.onTap,
  });

  final String label;
  final String value;
  final String source;
  final bool isOpen;
  final bool isMissing;
  final String typed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final edge = isOpen
        ? AppTheme.primary(context)
        : isMissing
        ? AppTheme.warning(context)
        : AppTheme.dividerC(context);
    return Semantics(
      button: true,
      label: '$label, ${typed.isEmpty ? value : typed}, $source',
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(AppTheme.radiusMD),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.fromLTRB(12, 9, 8, 9),
            decoration: BoxDecoration(
              color: isOpen
                  ? AppTheme.primaryTint(context)
                  : AppTheme.surface(context),
              borderRadius: BorderRadius.circular(AppTheme.radiusMD),
              border: Border.all(color: edge, width: isOpen ? 2 : 1.3),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textSec(context),
                  ),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    typed.isEmpty ? value : typed,
                    style: TextStyle(
                      fontSize: 24,
                      height: 1.3,
                      fontWeight: FontWeight.w800,
                      fontFeatures: AppTheme.tabular,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                ),
                Text(
                  source,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: isMissing
                        ? AppTheme.warning(context)
                        : AppTheme.textTer(context),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({
    required this.text,
    this.icon = Icons.info_outline_rounded,
    this.colour,
  });

  final String text;
  final IconData icon;
  final Color? colour;

  @override
  Widget build(BuildContext context) {
    final tone = colour ?? AppTheme.warning(context);
    return Semantics(
      liveRegion: true,
      child: Container(
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: AppTheme.tint(context, tone),
          borderRadius: BorderRadius.circular(AppTheme.radiusSM),
        ),
        child: Row(
          children: [
            Icon(icon, size: 19, color: tone),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text,
                style: TextStyle(color: AppTheme.textPri(context), height: 1.3),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MicButton extends StatelessWidget {
  const _MicButton({
    required this.isOn,
    required this.label,
    required this.onTap,
  });

  final bool isOn;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => AnimatedScale(
    scale: isOn ? 1.06 : 1,
    duration: const Duration(milliseconds: 160),
    child: FilledButton.icon(
      onPressed: onTap,
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 46),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        shape: const StadiumBorder(),
        backgroundColor: isOn ? const Color(0xFFDC2626) : null,
        foregroundColor: isOn ? Colors.white : null,
      ),
      icon: Icon(isOn ? Icons.graphic_eq_rounded : Icons.mic_rounded, size: 21),
      label: Text(label),
    ),
  );
}

/// Everything found so far, beside the card on a wide screen.
class _SideList extends StatelessWidget {
  const _SideList({
    required this.controller,
    required this.words,
    required this.shown,
    required this.onPick,
  });

  final ShopScanController controller;
  final ShopScanWords words;
  final String? shown;
  final ValueChanged<ShopScanItem> onPick;

  @override
  Widget build(BuildContext context) {
    final items = controller.items;
    return GlassPanel(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppTheme.radiusLG),
        child: ListView.builder(
          padding: const EdgeInsets.all(8),
          itemCount: items.length,
          itemExtent: 66,
          itemBuilder: (context, n) {
            final item = items[n];
            final done = item.status != ScanStatus.waiting;
            final (icon, colour) = switch (item.status) {
              ScanStatus.confirmed => (
                Icons.check_circle_rounded,
                AppTheme.success(context),
              ),
              ScanStatus.skipped => (
                Icons.remove_circle_outline_rounded,
                AppTheme.iconMute(context),
              ),
              ScanStatus.waiting => (
                item.isComplete
                    ? Icons.circle_outlined
                    : Icons.help_outline_rounded,
                item.isComplete
                    ? AppTheme.iconMute(context)
                    : AppTheme.warning(context),
              ),
            };
            return Material(
              color: item.id == shown
                  ? AppTheme.primaryTint(context)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(AppTheme.radiusSM),
              child: InkWell(
                borderRadius: BorderRadius.circular(AppTheme.radiusSM),
                onTap: done ? null : () => onPick(item),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    children: [
                      SizedBox.square(
                        dimension: 48,
                        child: PackPicture(
                          photo: controller.photo(item.photoId),
                          box: item.box,
                          radius: 8,
                          outline: false,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                color: done
                                    ? AppTheme.textTer(context)
                                    : AppTheme.textPri(context),
                              ),
                            ),
                            Text(
                              [
                                if (item.price != null)
                                  words.money(item.price!.value),
                                if (item.stock != null)
                                  '× ${ShopScanWords.count(item.stock!.value, item.unit)}',
                              ].join('  '),
                              maxLines: 1,
                              style: TextStyle(
                                fontSize: 13,
                                color: AppTheme.textTer(context),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(icon, size: 21, color: colour),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _StillComing extends StatelessWidget {
  const _StillComing({required this.words});

  final ShopScanWords words;

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const CircularProgressIndicator(),
        const SizedBox(height: 16),
        Text(
          words.stillReading,
          style: TextStyle(fontSize: 16, color: AppTheme.textSec(context)),
        ),
      ],
    ),
  );
}
