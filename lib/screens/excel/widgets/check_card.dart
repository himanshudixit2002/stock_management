import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../config/theme.dart';
import '../../../models/product_model.dart';
import '../../../widgets/product_visuals.dart';

/// As wide as its words: several answers stand side by side.
const smallAnswer = ButtonStyle(
  minimumSize: WidgetStatePropertyAll(Size(56, 46)),
  padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 16)),
);

/// What the questions under it are about.
class CheckTitle extends StatelessWidget {
  const CheckTitle(this.text, {super.key, this.note});

  final String text;
  final String? note;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          container: true,
          header: true,
          child: Text(
            text,
            style: AppTheme.display(
              20,
              height: 1.2,
              color: AppTheme.textPri(context),
            ),
          ),
        ),
        if (note case final note?)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(
              note,
              style: TextStyle(
                fontSize: 15,
                height: 1.4,
                color: AppTheme.textSec(context),
              ),
            ),
          ),
      ],
    ),
  );
}

/// One thing with its question and the answers under it.
class CheckCard extends StatelessWidget {
  const CheckCard({
    super.key,
    this.product,
    this.picture,
    required this.name,
    this.says,
    this.below = const [],
    required this.answers,
  });

  /// Its toy stands beside the question, unless there is a [picture].
  final ProductModel? product;
  final Widget? picture;
  final String name;
  final String? says;
  final List<Widget> below;
  final List<Widget> answers;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: AppTheme.card(context),
      borderRadius: BorderRadius.circular(AppTheme.radiusLG),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            picture ?? ProductAvatar.of(product!, size: 40),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      height: 1.25,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                  if (says case final says?)
                    Text(
                      says,
                      style: TextStyle(
                        fontSize: 15,
                        height: 1.4,
                        color: AppTheme.textSec(context),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
        ...below,
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: answers,
        ),
      ],
    ),
  );
}

/// A thing of the shop that it could be.
class YourOwn extends StatelessWidget {
  const YourOwn(
    this.product, {
    super.key,
    required this.money,
    required this.onSame,
  });

  final ProductModel product;
  final String Function(double) money;
  final VoidCallback onSame;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Material(
      color: AppTheme.well(context),
      borderRadius: BorderRadius.circular(AppTheme.radiusMD),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    [
                      product.name,
                      if (product.size.isNotEmpty &&
                          !product.name.contains(product.size))
                        product.size,
                    ].join(' '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                  Text(
                    'In your shop, ${money(product.sellingPrice)}',
                    style: TextStyle(
                      fontSize: 14,
                      color: AppTheme.textSec(context),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            SameButton(onSame),
          ],
        ),
      ),
    ),
  );
}

/// "The same": they are one, and not two. With big letters it may not push away
/// what it is about.
class SameButton extends StatelessWidget {
  const SameButton(this.onPressed, {super.key});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 132),
    child: FilledButton(
      style: smallAnswer,
      onPressed: onPressed,
      child: const FittedBox(
        fit: BoxFit.scaleDown,
        child: Text('The same', maxLines: 1),
      ),
    ),
  );
}

/// A number that is typed, with its own tick.
class NumberAnswer extends StatefulWidget {
  const NumberAnswer({
    super.key,
    required this.hint,
    required this.onDone,
    this.decimal = false,
    this.before = '',
  });

  final String hint;
  final ValueChanged<double> onDone;
  final bool decimal;
  final String before;

  @override
  State<NumberAnswer> createState() => _NumberAnswerState();
}

class _NumberAnswerState extends State<NumberAnswer> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _done() {
    final value = double.tryParse(_text.text.trim());
    if (value == null || value <= 0 || value > 9999999) return;
    widget.onDone(value);
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 196,
    child: TextField(
      controller: _text,
      keyboardType: TextInputType.numberWithOptions(decimal: widget.decimal),
      inputFormatters: [
        FilteringTextInputFormatter.allow(
          RegExp(widget.decimal ? r'[\d.]' : r'\d'),
        ),
        LengthLimitingTextInputFormatter(9),
      ],
      textInputAction: TextInputAction.done,
      onSubmitted: (_) => _done(),
      decoration: InputDecoration(
        isDense: true,
        hintText: widget.hint,
        prefixText: widget.before.isEmpty ? null : '${widget.before} ',
        suffixIcon: IconButton(
          tooltip: 'Use it',
          onPressed: _done,
          icon: const Icon(Icons.check_rounded),
        ),
      ),
    ),
  );
}

class TextAnswer extends StatefulWidget {
  const TextAnswer({super.key, required this.hint, required this.onDone});

  final String hint;
  final ValueChanged<String> onDone;

  @override
  State<TextAnswer> createState() => _TextAnswerState();
}

class _TextAnswerState extends State<TextAnswer> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _done() {
    if (_text.text.trim().isNotEmpty) widget.onDone(_text.text.trim());
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 196,
    child: TextField(
      controller: _text,
      textInputAction: TextInputAction.done,
      onSubmitted: (_) => _done(),
      decoration: InputDecoration(
        isDense: true,
        hintText: widget.hint,
        suffixIcon: IconButton(
          tooltip: 'Use it',
          onPressed: _done,
          icon: const Icon(Icons.check_rounded),
        ),
      ),
    ),
  );
}
