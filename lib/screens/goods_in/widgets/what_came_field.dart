import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../config/theme.dart';
import '../../../models/product_model.dart';
import '../../../widgets/desk/desk_menu_bar.dart' show KeyHint;
import 'goods_rows.dart';

/// Where everything that came goes in on a computer: a name, a code from the
/// scanner, "parle g 10 box 480", or a whole list out of WhatsApp or Excel.
class WhatCameField extends StatefulWidget {
  const WhatCameField({
    super.key,
    required this.focusNode,
    required this.find,
    required this.onPicked,
    required this.onCode,
    required this.onWords,
    required this.onNew,
    required this.nameIn,
    required this.mayAdd,
    this.lookedForAgain = false,
    this.onEmptyEnter,
    this.onUndo,
    this.onUp,
  });

  final FocusNode focusNode;
  final List<ProductModel> Function(String words) find;
  final ValueChanged<ProductModel> onPicked;

  /// Gives back false when it is no code of this shop.
  final bool Function(String code) onCode;

  /// Several lines, or one that says how many as well. False when it says
  /// nothing the list can use.
  final bool Function(String text) onWords;
  final ValueChanged<String> onNew;

  /// "Sugar" in "sugar 10 pcs 420".
  final String Function(String words) nameIn;

  /// Without the right to add products it is written down for the owner.
  final bool mayAdd;

  /// Some products are not here yet, see [NewThingRow.lookedForAgain].
  final bool lookedForAgain;
  final VoidCallback? onEmptyEnter;
  final VoidCallback? onUndo;

  /// To the line above, while nothing is typed.
  final VoidCallback? onUp;

  @override
  State<WhatCameField> createState() => _WhatCameFieldState();
}

class _WhatCameFieldState extends State<WhatCameField> {
  final _text = TextEditingController();

  /// Each pick gets a new field. The old one still has the last ones in its list,
  /// and showed them when the cursor came back.
  int _picks = 0;

  @override
  void initState() {
    super.initState();
    widget.focusNode.onKeyEvent = _onKey;
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent || _text.text.isNotEmpty) {
      return KeyEventResult.ignored;
    }
    final keys = HardwareKeyboard.instance;
    if (event.logicalKey == LogicalKeyboardKey.keyZ &&
        (keys.isControlPressed || keys.isMetaPressed)) {
      widget.onUndo?.call();
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
      widget.onUp?.call();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _clear() {
    setState(() {
      _text.clear();
      _picks++;
    });
    // The new field gets the cursor of the old one, and is told so by nobody. The
    // next name would be typed into nothing.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.focusNode.hasPrimaryFocus) return;
      widget.focusNode.context
          ?.findAncestorStateOfType<EditableTextState>()
          ?.requestKeyboard();
    });
  }

  void _choose(Object choice) {
    _clear();
    choice is ProductModel
        ? widget.onPicked(choice)
        : widget.onNew(choice as String);
  }

  /// The found ones open on the side of the field with more room, and right beside
  /// it.
  bool _opensUp = false;

  void _onChanged(String text) {
    final box = context.findRenderObject();
    if (box is RenderBox && box.hasSize) {
      final top = box.localToGlobal(Offset.zero).dy;
      final below = MediaQuery.sizeOf(context).height - top - box.size.height;
      final up = below < 380 && top > below;
      if (up != _opensUp) setState(() => _opensUp = up);
    }
    // More than one line was pasted: it is a list.
    if (!text.trim().contains('\n')) return;
    if (widget.onWords(text)) _clear();
  }

  void _submit(VoidCallback pick) {
    final words = _text.text.trim();
    if (words.isEmpty) {
      widget.onEmptyEnter?.call();
      return;
    }
    // A scanner types the whole code and Enter faster than anybody can look.
    if (widget.onCode(words) || widget.onWords(words)) {
      _clear();
      return;
    }
    // A code nobody knows here. The choices below are not drawn as fast as a
    // scanner says Enter, so there would be nothing to pick yet.
    if (RegExp(r'^\d{8,14}$').hasMatch(words) && widget.find(words).isEmpty) {
      _clear();
      widget.onNew(words);
      return;
    }
    pick();
    if (_text.text.isNotEmpty) widget.focusNode.requestFocus();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => RawAutocomplete<Object>(
      key: ValueKey(_picks),
      textEditingController: _text,
      focusNode: widget.focusNode,
      optionsViewOpenDirection: _opensUp
          ? OptionsViewOpenDirection.up
          : OptionsViewOpenDirection.down,
      displayStringForOption: (one) => one is ProductModel ? one.name : '$one',
      optionsBuilder: (typed) {
        final words = typed.text.trim();
        if (words.isEmpty || words.contains('\n')) return const [];
        return [...widget.find(words), words];
      },
      onSelected: _choose,
      fieldViewBuilder: (context, controller, focus, submit) => TextField(
        key: const Key('what-came'),
        controller: controller,
        focusNode: focus,
        autofocus: _picks == 0,
        // One line to look at, but the lines of a pasted list stay apart.
        minLines: 1,
        maxLines: 4,
        keyboardType: TextInputType.multiline,
        textInputAction: TextInputAction.done,
        onEditingComplete: () {},
        onSubmitted: (_) => _submit(submit),
        onChanged: _onChanged,
        decoration: const InputDecoration(
          hintText: 'What came? Type a name, scan it, or paste a list',
          prefixIcon: Icon(Icons.search_rounded),
          isDense: true,
          contentPadding: EdgeInsets.symmetric(vertical: 14),
        ),
      ),
      optionsViewBuilder: (context, choose, found) => Align(
        alignment: _opensUp
            ? AlignmentDirectional.bottomStart
            : AlignmentDirectional.topStart,
        child: Material(
          elevation: 8,
          color: AppTheme.card(context),
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusMD),
            side: BorderSide(color: AppTheme.dividerC(context)),
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: box.maxWidth, maxHeight: 360),
            child: ListView(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              children: [
                for (final (i, one) in found.indexed)
                  _choice(
                    context,
                    chosen: AutocompleteHighlightedOption.of(context) == i,
                    child: one is ProductModel
                        ? FoundRow(product: one, onTap: () => choose(one))
                        : NewThingRow(
                            name: widget.nameIn('$one'),
                            mayAdd: widget.mayAdd,
                            lookedForAgain: widget.lookedForAgain,
                            onTap: () => choose(one),
                          ),
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _choice(
    BuildContext context, {
    required bool chosen,
    required Widget child,
  }) => DecoratedBox(
    decoration: BoxDecoration(
      color: chosen ? AppTheme.primaryTint(context) : null,
    ),
    child: Stack(
      children: [
        child,
        if (chosen)
          const Positioned(right: 44, top: 0, bottom: 0, child: _EnterHint()),
      ],
    ),
  );
}

class _EnterHint extends StatelessWidget {
  const _EnterHint();

  @override
  Widget build(BuildContext context) => const Center(child: KeyHint('Enter'));
}
