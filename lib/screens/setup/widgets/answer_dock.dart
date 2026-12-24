import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../config/shop_options.dart';
import '../../../config/theme.dart';
import '../../../services/shop_settings.dart';
import '../../pos/widgets/pos_ui.dart';
import '../../settings/widgets/setting_rows.dart';

/// The answers to the open question, ready to tap.
///
/// What a question wants decides what is here: two buttons, a few choices, names
/// to tick, or nothing but the box below to type in. One tap is always enough
/// where it can be.
class AnswerDock extends StatelessWidget {
  const AnswerDock({
    super.key,
    required this.option,
    required this.shop,
    required this.busy,
    required this.onAnswer,
    required this.onList,
    required this.onNone,
    required this.onSkip,
    required this.onOpen,
    required this.onType,
    this.listKey,
  });

  final ShopOption option;
  final ShopSettings shop;
  final bool busy;
  final ValueChanged<Object> onAnswer;
  final void Function(List<String> add, List<String> remove) onList;

  /// They have none of it; see [ShopOption.none].
  final VoidCallback onNone;
  final VoidCallback onSkip;
  final ValueChanged<PageOption> onOpen;

  /// Puts the keyboard to work, for "another number".
  final VoidCallback onType;

  /// Reaches the names to tick, so that one typed in the box can join them.
  final GlobalKey<ListAnswersState>? listKey;

  @override
  Widget build(BuildContext context) {
    final option = this.option;
    final Widget answers = switch (option) {
      SwitchOption() => _yesNo(context, option),
      ChoiceOption() => option.long ? _fromList(context, option) : _few(option),
      ListOption() => ListAnswers(
        key: listKey,
        option: option,
        shop: shop,
        busy: busy,
        onDone: onList,
      ),
      PageOption(none: '') => FilledButton.icon(
        style: FilledButton.styleFrom(minimumSize: const Size(0, 50)),
        onPressed: busy ? null : () => onOpen(option),
        icon: Icon(option.icon, size: 20),
        label: Text(option.button),
      ),
      PageOption() => _pair(
        no: option.none,
        onNo: onNone,
        yes: option.button,
        onYes: () => onOpen(option),
      ),
      TextOption() => _typed(context, option),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        answers,
        if (option is! TextOption)
          Row(
            children: [
              if (option is ListOption &&
                  option.none.isNotEmpty &&
                  option.items(shop).isEmpty)
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      key: const Key('answer-none'),
                      onPressed: busy ? null : onNone,
                      child: Text(option.none),
                    ),
                  ),
                )
              else
                const Spacer(),
              _later,
            ],
          ),
      ],
    );
  }

  Widget get _later => TextButton(
    onPressed: busy ? null : onSkip,
    child: const Text('Ask me later'),
  );

  /// Two answers side by side. Yes on the right, under the thumb.
  Widget _pair({
    required String no,
    required VoidCallback onNo,
    required String yes,
    required VoidCallback onYes,
  }) {
    const least = Size(0, 52);
    const padding = EdgeInsets.symmetric(horizontal: 12, vertical: 10);
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Expanded(
            child: OutlinedButton(
              key: const Key('answer-no'),
              style: OutlinedButton.styleFrom(
                minimumSize: least,
                padding: padding,
              ),
              onPressed: busy ? null : onNo,
              child: Text(no, textAlign: TextAlign.center),
            ),
          ),
          Expanded(
            child: FilledButton(
              key: const Key('answer-yes'),
              style: FilledButton.styleFrom(
                minimumSize: least,
                padding: padding,
              ),
              onPressed: busy ? null : onYes,
              child: Text(yes, textAlign: TextAlign.center),
            ),
          ),
        ],
      ),
    );
  }

  Widget _yesNo(BuildContext context, SwitchOption option) {
    final now = option.get(shop);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _pair(
          no: option.no,
          onNo: () => onAnswer(false),
          yes: option.yes,
          onYes: () => onAnswer(true),
        ),
        // Going over it again should not feel like starting from nothing.
        if (shop.settings.guideAnswered.contains(option.id))
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'Now: ${option.say(now, shop)}',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: AppTheme.textSec(context)),
            ),
          ),
      ],
    );
  }

  Widget _few(ChoiceOption option) {
    final now = option.get(shop);
    final own = now != null && !option.choices.containsKey(now);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final MapEntry(:key, :value) in option.choices.entries)
          PosChoice(
            label: value,
            selected: key == now,
            onTap: busy ? () {} : () => onAnswer(key),
          ),
        if (own)
          PosChoice(
            label: option.say(now, shop),
            selected: true,
            onTap: busy ? () {} : () => onAnswer(now),
          ),
        if (option.other != null)
          PosChoice(
            label: 'Another',
            icon: Icons.edit_rounded,
            selected: false,
            onTap: onType,
          ),
      ],
    );
  }

  Widget _fromList(BuildContext context, ChoiceOption option) =>
      OutlinedButton.icon(
        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 50)),
        onPressed: busy
            ? null
            : () => showChoiceSetting<Object>(
                context,
                title: option.title,
                choices: option.choices,
                selected: option.get(shop),
                onSave: (value) async {
                  onAnswer(value);
                  return true;
                },
              ),
        icon: Icon(option.icon, size: 20),
        label: Text(
          option.shown(shop).isEmpty
              ? 'Choose from the list'
              : option.shown(shop),
        ),
      );

  /// Typed in the box below. What is there already can be kept with a tap, and
  /// so can having none.
  Widget _typed(BuildContext context, TextOption option) {
    final now = option.value(shop);
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (now != null)
          PosChoice(
            label: 'Keep ${option.shown(shop)}',
            icon: Icons.check_rounded,
            selected: false,
            onTap: busy ? () {} : () => onAnswer(now),
          ),
        if (option.none.isNotEmpty)
          PosChoice(
            key: const Key('answer-none'),
            label: option.none,
            selected: false,
            onTap: busy ? () {} : onNone,
          ),
        // Alone it still stands on the right, where it is for every question.
        if (now == null && option.none.isEmpty) const SizedBox.shrink(),
        _later,
      ],
    );
  }
}

/// Names to tick, those the shop has first. One that is typed in the box below
/// joins them, ticked.
class ListAnswers extends StatefulWidget {
  const ListAnswers({
    super.key,
    required this.option,
    required this.shop,
    required this.busy,
    required this.onDone,
  });

  final ListOption option;
  final ShopSettings shop;
  final bool busy;
  final void Function(List<String> add, List<String> remove) onDone;

  @override
  State<ListAnswers> createState() => ListAnswersState();
}

class ListAnswersState extends State<ListAnswers> {
  static const _shownAtFirst = 14;

  late List<String> _had;
  late Set<String> _on;
  late List<String> _names;
  bool _all = false;

  @override
  void initState() {
    super.initState();
    _begin();
  }

  @override
  void didUpdateWidget(ListAnswers oldWidget) {
    super.didUpdateWidget(oldWidget);
    // What is ticked belongs to one question.
    if (oldWidget.option.id != widget.option.id) _begin();
  }

  void _begin() {
    _had = widget.option.items(widget.shop);
    _names = [
      ..._had,
      for (final name in widget.option.suggest(widget.shop))
        if (!_had.any((h) => h.toLowerCase() == name.toLowerCase())) name,
    ];
    // With nothing yet, the first that fits this kind of shop to start from.
    _on = {...(_had.isEmpty ? _names.take(1) : _had)};
    _all = false;
  }

  void _toggle(String name) {
    HapticFeedback.selectionClick();
    setState(() => _on.contains(name) ? _on.remove(name) : _on.add(name));
  }

  /// In front, in the order they were said, so that they are seen.
  void addNames(List<String> names) => setState(() {
    final fresh = <String>[];
    for (final name in names) {
      final known = [
        ..._names,
        ...fresh,
      ].where((n) => n.toLowerCase() == name.toLowerCase()).firstOrNull;
      if (known == null) fresh.add(name);
      _on.add(known ?? name);
    }
    _names.insertAll(0, fresh);
  });

  /// Saves what is ticked, when there is something to save.
  void done() {
    if (!widget.busy && (_on.isNotEmpty || _had.isNotEmpty)) _done();
  }

  void _done() => widget.onDone(
    [
      for (final name in _names)
        if (_on.contains(name) && !_had.contains(name)) name,
    ],
    [
      for (final name in _had)
        if (!_on.contains(name)) name,
    ],
  );

  @override
  Widget build(BuildContext context) {
    final shown = _all ? _names : _names.take(_shownAtFirst).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_names.isNotEmpty)
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.2,
            ),
            child: SingleChildScrollView(
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final name in shown)
                    PosChoice(
                      label: name,
                      icon: _on.contains(name)
                          ? Icons.check_rounded
                          : Icons.add_rounded,
                      selected: _on.contains(name),
                      onTap: () => _toggle(name),
                    ),
                  if (!_all && _names.length > shown.length)
                    PosChoice(
                      label: '${_names.length - shown.length} more',
                      selected: false,
                      onTap: () => setState(() => _all = true),
                    ),
                ],
              ),
            ),
          ),
        if (_names.isNotEmpty) const SizedBox(height: 10),
        FilledButton(
          key: const Key('list-done'),
          style: FilledButton.styleFrom(minimumSize: const Size(0, 50)),
          onPressed: widget.busy || (_on.isEmpty && _had.isEmpty)
              ? null
              : _done,
          child: Text(_on.isEmpty ? 'Save' : 'Save ${_on.length} of them'),
        ),
      ],
    );
  }
}
