import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../config/motion.dart';
import '../../../config/theme.dart';
import '../../../models/product_model.dart';
import '../../../models/stock_take_model.dart';
import '../../../services/count_sheet.dart';
import '../../../utils/product_look.dart';
import '../../../widgets/glass_panel.dart';
import '../../../widgets/goods_table.dart' show ScanCatcher;
import '../../../widgets/product_visuals.dart';
import 'count_table.dart' show BoxesAndLoose, countNote, differenceOf;

/// One product of a count on a phone.
///
/// Closed it is as low as it can be, so that one finds the next thing on the
/// shelf quickly: a tick says that the number is right, and that is it for most.
/// Only the one that is being counted is open, with a field to type in.
class CountLine extends StatelessWidget {
  const CountLine({
    super.key,
    required this.sheet,
    required this.item,
    required this.product,
    required this.open,
    required this.controller,
    required this.focus,
    required this.onOpen,
    required this.onTyped,
    required this.onNext,
    required this.onCode,
    this.stuck,
  });

  final CountSheet sheet;
  final StockTakeItem item;
  final ProductModel? product;
  final bool open;

  /// The number that is typed, in single pieces.
  final TextEditingController controller;
  final FocusNode focus;
  final VoidCallback onOpen;
  final VoidCallback onTyped;

  /// Done with this one.
  final VoidCallback onNext;

  /// A scanner typed a code into the number.
  final ValueChanged<String> onCode;

  /// Why this number could not be saved.
  final String? stuck;

  String _amount(int count) =>
      product == null ? '$count' : product!.formatQuantity(count);

  void _write(int count) {
    HapticFeedback.selectionClick();
    controller.text = '$count';
    onTyped();
  }

  @override
  Widget build(BuildContext context) {
    final should = sheet.shouldBe(item);
    // Halfway through "5 box 8" it would say ten are missing.
    final judged = item.counted && !open;
    final (said, tone) = differenceOf(context, item.difference);
    final color = judged ? tone : AppTheme.textPri(context);
    final note = countNote(sheet, item);
    final name = item.productName.isEmpty ? 'No name' : item.productName;
    final quiet = TextStyle(
      fontSize: 13,
      height: 1.35,
      color: AppTheme.textSec(context),
    );
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          name,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 15,
            height: 1.25,
            fontWeight: FontWeight.w600,
            color: AppTheme.textPri(context),
          ),
        ),
        const SizedBox(height: 2),
        if (judged)
          Text(
            item.isWrong ? '$said, should be ${_amount(should)}' : said,
            style: quiet.copyWith(fontWeight: FontWeight.w600, color: color),
          )
        else
          Text('${_amount(should)} should be here', style: quiet),
        if (note.isNotEmpty)
          Text(
            '${note[0].toUpperCase()}${note.substring(1)}',
            style: quiet.copyWith(color: AppTheme.textTer(context)),
          ),
        if (stuck case final why?)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              why,
              style: quiet.copyWith(
                fontWeight: FontWeight.w600,
                color: AppTheme.danger(context),
              ),
            ),
          ),
      ],
    );

    return DecoratedBox(
      // Always there, also without a frame: a field that moves in the tree when
      // the first digit is typed loses the keyboard.
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppTheme.radiusLG),
        border: open
            ? Border.all(color: AppTheme.primary(context), width: 2)
            : null,
      ),
      child: GlassCard(
        onTap: open ? null : onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  product == null
                      ? ProductAvatar(
                          look: ProductLook.named(item.productName),
                          size: 42,
                        )
                      : ProductAvatar.of(product!, size: 42),
                  const SizedBox(width: 12),
                  Expanded(child: words),
                  const SizedBox(width: 8),
                  AnimatedSwitcher(
                    duration: reduceMotion(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 220),
                    transitionBuilder: (child, run) => ScaleTransition(
                      scale: run,
                      child: FadeTransition(opacity: run, child: child),
                    ),
                    child: item.counted
                        ? _Counted(
                            key: ValueKey(item.countedQty),
                            item.countedQty,
                            color: color,
                            right: judged && !item.isWrong,
                          )
                        : open
                        ? const SizedBox.shrink()
                        : _RightButton(
                            says: '${_amount(should)} is right, $name',
                            onTap: () => _write(should),
                          ),
                  ),
                ],
              ),
              if (open) ...[
                const SizedBox(height: 10),
                _Fields(
                  key: ValueKey(product?.unitsPerPack ?? 1),
                  name: name,
                  product: product,
                  controller: controller,
                  focus: focus,
                  counted: item.counted,
                  onTyped: onTyped,
                  onNone: () {
                    _write(0);
                    onNext();
                  },
                  onNext: onNext,
                  onCode: onCode,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The number that was counted, with a tick when it is right.
class _Counted extends StatelessWidget {
  const _Counted(
    this.count, {
    super.key,
    required this.color,
    required this.right,
  });

  final int count;
  final Color color;
  final bool right;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minWidth: 52, maxWidth: 110),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerRight,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$count',
            style: AppTheme.display(20, weight: FontWeight.w700, color: color),
          ),
          if (right) ...[
            const SizedBox(width: 4),
            Icon(Icons.check_rounded, size: 20, color: color),
          ],
        ],
      ),
    ),
  );
}

class _RightButton extends StatelessWidget {
  const _RightButton({required this.says, required this.onTap});

  final String says;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    // A button of its own for whoever hears the page: it was read as part of
    // the line, and a tap opened the line.
    container: true,
    button: true,
    label: says,
    onTap: onTap,
    excludeSemantics: true,
    child: OutlinedButton(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(56, 46),
        padding: EdgeInsets.zero,
      ),
      onPressed: onTap,
      child: const Icon(Icons.check_rounded, size: 24),
    ),
  );
}

class _Fields extends StatefulWidget {
  const _Fields({
    super.key,
    required this.name,
    required this.product,
    required this.controller,
    required this.focus,
    required this.counted,
    required this.onTyped,
    required this.onNone,
    required this.onNext,
    required this.onCode,
  });

  final String name;
  final ProductModel? product;
  final TextEditingController controller;
  final FocusNode focus;
  final bool counted;
  final VoidCallback onTyped;
  final VoidCallback onNone;
  final VoidCallback onNext;
  final ValueChanged<String> onCode;

  @override
  State<_Fields> createState() => _FieldsState();
}

class _FieldsState extends State<_Fields> {
  late final BoxesAndLoose? _parts = widget.product?.hasPackUnit ?? false
      ? BoxesAndLoose(widget.controller, widget.product!.unitsPerPack)
      : null;
  final _scan = ScanCatcher();
  final _looseScan = ScanCatcher();

  @override
  void initState() {
    super.initState();
    widget.focus.addListener(_marked);
    _parts?.looseFocus.addListener(_looseMarked);
  }

  @override
  void dispose() {
    widget.focus.removeListener(_marked);
    _parts?.dispose();
    super.dispose();
  }

  TextEditingController get _first => _parts?.boxes ?? widget.controller;

  /// Coming to a field marks what is in it, so that typing replaces it.
  void _mark(FocusNode field, TextEditingController text, ScanCatcher scan) {
    if (!field.hasFocus) return;
    scan.begin(text.text);
    text.selection = TextSelection(
      baseOffset: 0,
      extentOffset: text.text.length,
    );
  }

  void _marked() => _mark(widget.focus, _first, _scan);
  void _looseMarked() => _mark(_parts!.looseFocus, _parts.loose, _looseScan);

  void _typed() {
    _parts?.typed();
    widget.onTyped();
  }

  void _done(ScanCatcher scan, TextEditingController text, VoidCallback next) {
    final code = scan.caught;
    if (code == null) return next();
    scan.begin(text.text);
    widget.onCode(code);
  }

  Widget _field(
    TextEditingController text,
    FocusNode focus,
    ScanCatcher scan,
    String label,
    String? unit,
    VoidCallback next,
  ) => TextField(
    controller: text,
    focusNode: focus,
    keyboardType: TextInputType.number,
    textInputAction: TextInputAction.next,
    inputFormatters: [FilteringTextInputFormatter.digitsOnly, scan],
    // Not the next field on the page, which is somewhere up there: the next
    // product.
    onEditingComplete: () {},
    onSubmitted: (_) => _done(scan, text, next),
    onChanged: (_) => _typed(),
    style: AppTheme.display(
      22,
      weight: FontWeight.w700,
      color: AppTheme.textPri(context),
    ),
    decoration: InputDecoration(
      isDense: true,
      labelText: label,
      floatingLabelBehavior: FloatingLabelBehavior.always,
      suffixText: unit,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final product = widget.product;
    final parts = _parts;
    final small = TextButton.styleFrom(
      minimumSize: const Size(0, 46),
      padding: const EdgeInsets.symmetric(horizontal: 12),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (parts == null)
          _field(
            widget.controller,
            widget.focus,
            _scan,
            'How many are there?',
            product?.baseUnit,
            widget.onNext,
          )
        else
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: _field(
                  parts.boxes,
                  widget.focus,
                  _scan,
                  'Full ones',
                  product!.packUnit,
                  parts.looseFocus.requestFocus,
                ),
              ),
              Expanded(
                child: _field(
                  parts.loose,
                  parts.looseFocus,
                  _looseScan,
                  'And loose',
                  product.baseUnit,
                  widget.onNext,
                ),
              ),
            ],
          ),
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(
              child: Wrap(
                children: [
                  TextButton(
                    style: small,
                    onPressed: widget.onNone,
                    child: const Text('None left'),
                  ),
                  if (widget.counted)
                    TextButton(
                      style: small,
                      onPressed: () {
                        widget.controller.text = '';
                        widget.onTyped();
                      },
                      child: const Text('Not counted'),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(84, 46)),
              onPressed: widget.onNext,
              child: const Text('Next', maxLines: 1),
            ),
          ],
        ),
      ],
    );
  }
}
