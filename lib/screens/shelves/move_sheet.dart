import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../config/theme.dart';
import '../../models/category_model.dart';
import '../../models/product_model.dart';
import '../../services/shelves.dart';
import '../../utils/desk.dart';
import '../../utils/product_hints.dart';
import '../../utils/product_look.dart';
import '../../utils/same_name.dart';
import '../../widgets/animations.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/show_sheet.dart';
import 'shelf_actions.dart';

/// Asks which shelf [goods] go to. Null when it was closed.
Future<ShelfTarget?> askWhere(
  BuildContext context, {
  required Shelves wall,
  required List<ProductModel> goods,
  required bool mayMake,
  String from = '',
  bool onlyBig = false,
}) => showSheet<ShelfTarget>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => MoveSheet(
    wall: wall,
    goods: goods,
    mayMake: mayMake,
    from: from,
    onlyBig: onlyBig,
  ),
);

/// The picture of a shelf in a list: the toy of a category, the letter of a
/// company.
Widget shelfPicture(ShelfKind kind, String name, {double size = 40}) =>
    kind == ShelfKind.category
    ? ProductAvatar(
        look: ProductLook.named(name, category: name),
        size: size,
      )
    : LetterBlock(name, size: size);

class MoveSheet extends StatefulWidget {
  const MoveSheet({
    super.key,
    required this.wall,
    required this.goods,
    required this.mayMake,
    this.from = '',
    this.onlyBig = false,
  });

  final Shelves wall;
  final List<ProductModel> goods;
  final bool mayMake;

  /// The id of the shelf they stand on, which is not offered.
  final String from;

  /// Asks for the big shelf that [from] is to hang on.
  final bool onlyBig;

  @override
  State<MoveSheet> createState() => _MoveSheetState();
}

class _MoveSheetState extends State<MoveSheet> {
  final _said = TextEditingController();
  final _focus = FocusNode();

  /// A shelf there is that looks like the new name that was typed.
  Shelf? _twin;

  /// Where the new one was to hang when that was asked.
  Shelf? _inside;

  ShelfKind get _kind => widget.wall.kind;

  late final List<Shelf> _others = [
    for (final shelf in widget.onlyBig ? widget.wall.big : widget.wall.all)
      if (shelf.id != widget.from) shelf,
  ];

  /// The big shelf a new small one can hang on: the one that is open.
  late final Shelf? _big = switch (widget.wall[widget.from]) {
    final shelf? when _kind == ShelfKind.category =>
      widget.wall.bigOf(shelf) ?? shelf,
    _ => null,
  };
  late final List<Shelf> _likely = _guess();

  @override
  void dispose() {
    _said.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// Where goods like these stand already.
  List<Shelf> _guess() {
    if (_kind != ShelfKind.category || widget.onlyBig) return const [];
    final guess = ShelfGuess(
      [for (final shelf in _others) ...shelf.own],
      [
        for (final shelf in _others)
          CategoryModel(
            id: shelf.id,
            name: shelf.name,
            createdAt: DateTime(2026),
          ),
      ],
    );
    final votes = <String, int>{};
    for (final p in widget.goods.take(60)) {
      final first = guess.likely(p.name, limit: 1).firstOrNull;
      if (first != null) votes[first.id] = (votes[first.id] ?? 0) + 1;
    }
    final best = votes.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return [
      for (final MapEntry(key: id) in best.take(2))
        _others.firstWhere((s) => s.id == id),
    ];
  }

  /// The whole of a very long name would leave no room for the shelves.
  static String _short(String name) => name.characters.length <= 44
      ? name
      : '${name.characters.take(42).string.trimRight()}…';

  void _go(ShelfTarget to) {
    HapticFeedback.lightImpact();
    Navigator.pop(context, to);
  }

  /// Makes a shelf of what was typed, unless there is one like it. [inside]: a
  /// small one there.
  void _make({bool sure = false, Shelf? inside}) {
    final name = _said.text.trim();
    if (name.isEmpty) return;
    final there = ShelfActions.twinOf(widget.wall, name);
    if (there != null && sameLetters(there.name, name)) {
      if (there.id != widget.from) _go(ShelfTarget.on(there));
      return;
    }
    if (there != null && !sure) {
      setState(() {
        _twin = there;
        _inside = inside;
      });
      return;
    }
    _go(ShelfTarget.fresh(name, inside: inside));
  }

  @override
  Widget build(BuildContext context) {
    final said = _said.text.trim();
    final words = said.toLowerCase();
    final found = [
      if (words.isEmpty) ..._likely,
      for (final shelf in _others)
        if (words.isEmpty
            ? !_likely.contains(shelf)
            : shelf.name.toLowerCase().contains(words))
          shelf,
    ];
    final n = widget.goods.length;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SlideUpSheet(
        title: widget.onlyBig
            ? 'Which shelf does it hang on?'
            : n == 1
            ? 'Where does it go?'
            : 'Where do they go?',
        subtitle: widget.onlyBig
            ? _short(widget.wall[widget.from]?.name ?? '')
            : n == 1
            ? _short(widget.goods.single.name)
            : ShelfActions.goodsSaid(n),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: math.max(
              260,
              MediaQuery.sizeOf(context).height * .72 -
                  MediaQuery.viewInsetsOf(context).bottom,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 6),
                child: TextField(
                  key: const Key('shelf-name'),
                  controller: _said,
                  focusNode: _focus,
                  autofocus: Desk.of(context),
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.done,
                  decoration: InputDecoration(
                    hintText: widget.mayMake
                        ? 'Find a shelf, or write a new one'
                        : 'Find a shelf',
                    prefixIcon: const Icon(Icons.search_rounded),
                  ),
                  onChanged: (_) => setState(() => _twin = null),
                  onSubmitted: (_) {
                    if (found.length == 1 && _twin == null) {
                      _go(ShelfTarget.on(found.single));
                    } else if (widget.mayMake) {
                      _make();
                    }
                  },
                ),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(12, 2, 12, 18),
                  children: [
                    if (_twin case final twin?)
                      _TwinQuestion(
                        said: said,
                        twin: twin.name,
                        onSame: twin.id == widget.from
                            ? null
                            : () => _go(ShelfTarget.on(twin)),
                        onOther: () => _make(sure: true, inside: _inside),
                      )
                    else if (widget.mayMake &&
                        (said.isEmpty ||
                            !_others.any(
                              (s) => sameLetters(s.name, said),
                            ))) ...[
                      _Row(
                        key: const Key('new-shelf'),
                        picture: const ToyBlock(
                          icon: Icons.add_rounded,
                          color: AppTheme.leaf,
                        ),
                        name: said.isEmpty
                            ? 'A new shelf'
                            : 'New shelf "$said"',
                        onTap: said.isEmpty ? _focus.requestFocus : _make,
                      ),
                      if (_big case final big? when said.isNotEmpty)
                        _Row(
                          key: const Key('new-small-shelf'),
                          picture: const ToyBlock(
                            icon: Icons.subdirectory_arrow_right_rounded,
                            color: AppTheme.leaf,
                          ),
                          name: 'Small shelf "$said"',
                          line: 'It stays with ${big.name}',
                          onTap: () => _make(inside: big),
                        ),
                    ],
                    for (final shelf in found)
                      _Row(
                        picture: shelfPicture(_kind, shelf.name),
                        // Behind its big one, a little to the right of it.
                        indent: shelf.isSmall && !_likely.contains(shelf),
                        name: shelf.name,
                        line: [
                          if (widget.wall.bigOf(shelf) case final big?
                              when words.isNotEmpty || _likely.contains(shelf))
                            'On ${big.name}',
                          if (words.isEmpty && _likely.contains(shelf))
                            'Things like these stand here',
                        ].join('. '),
                        count: shelf.goods.length,
                        onTap: () => _go(ShelfTarget.on(shelf)),
                      ),
                    if (found.isEmpty && !widget.mayMake)
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          'No shelf has "$said" in its name.',
                          style: TextStyle(color: AppTheme.textSec(context)),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.picture,
    required this.name,
    required this.onTap,
    this.line = '',
    this.count,
    this.indent = false,
  });

  final Widget picture;
  final String name;
  final String line;
  final int? count;
  final bool indent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(AppTheme.radiusMD),
    onTap: onTap,
    child: Padding(
      padding: EdgeInsets.fromLTRB(indent ? 36 : 8, 8, 8, 8),
      child: Row(
        children: [
          picture,
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15.5,
                    height: 1.25,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textPri(context),
                  ),
                ),
                if (line.isNotEmpty)
                  Text(
                    line,
                    style: TextStyle(
                      fontSize: 13,
                      color: AppTheme.textSec(context),
                    ),
                  ),
              ],
            ),
          ),
          if (count case final count?) ...[
            const SizedBox(width: 10),
            Text(
              '$count',
              style: TextStyle(
                fontSize: 14,
                fontFeatures: AppTheme.tabular,
                color: AppTheme.textSec(context),
              ),
            ),
          ],
        ],
      ),
    ),
  );
}

/// "You have Biscuits already."
class _TwinQuestion extends StatelessWidget {
  const _TwinQuestion({
    required this.said,
    required this.twin,
    required this.onSame,
    required this.onOther,
  });

  final String said;
  final String twin;
  final VoidCallback? onSame;
  final VoidCallback onOther;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 10, 8, 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'You have $twin already. Is it the same?',
          style: TextStyle(
            fontSize: 15.5,
            height: 1.35,
            fontWeight: FontWeight.w600,
            color: AppTheme.textPri(context),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            if (onSame != null)
              ShimmerButton(
                fullWidth: false,
                label: 'Yes, on $twin',
                onPressed: onSame,
              ),
            OutlinedButton(onPressed: onOther, child: Text('No, make "$said"')),
          ],
        ),
      ],
    ),
  );
}
