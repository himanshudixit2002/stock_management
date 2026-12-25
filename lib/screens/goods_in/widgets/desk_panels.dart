import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../models/goods_draft.dart';
import '../../../services/goods_sums.dart';
import '../../../widgets/animations.dart';
import '../../../widgets/desk/desk_menu_bar.dart' show KeyHint;
import '../../pos/widgets/pos_ui.dart';
import '../line_keys.dart';
import 'figure_field.dart';

/// What the typed price is for: one, a box, or all of the line.
class PerButton extends StatelessWidget {
  const PerButton({super.key, required this.line, required this.onPer});

  final DraftLine line;
  final ValueChanged<PriceFor> onPer;

  String _word(PriceFor per) => switch (per) {
    PriceFor.piece => 'each',
    PriceFor.box => 'a ${line.boxUnit}',
    PriceFor.all => 'for all',
  };

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 66,
    child: PopupMenuButton<PriceFor>(
      tooltip: 'What the price is for',
      initialValue: line.per,
      onSelected: onPer,
      itemBuilder: (context) => [
        for (final per in PriceFor.values)
          if (per != PriceFor.box || line.hasBox)
            PopupMenuItem(value: per, child: Text(_word(per))),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            Flexible(
              child: Text(
                _word(line.per),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  color: AppTheme.textSec(context),
                ),
              ),
            ),
            Icon(
              Icons.expand_more_rounded,
              size: 16,
              color: AppTheme.iconMute(context),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Broken ones, and ones that stand on the bill and were not in the cart.
class NotAllOk extends StatelessWidget {
  const NotAllOk({super.key, required this.line, required this.onChanged});

  final DraftLine line;
  final ValueChanged<DraftLine> onChanged;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Not all OK?',
    visualDensity: VisualDensity.compact,
    onPressed: () => showPosPanel<void>(
      context,
      maxWidth: 420,
      builder: (context) => _NotAllOkPanel(line: line, onChanged: onChanged),
    ),
    icon: Icon(
      Icons.report_gmailerrorred_rounded,
      size: 19,
      color: line.broken.isZero && line.missing.isZero
          ? AppTheme.iconMute(context)
          : AppTheme.danger(context),
    ),
  );
}

class _NotAllOkPanel extends StatefulWidget {
  const _NotAllOkPanel({required this.line, required this.onChanged});

  final DraftLine line;
  final ValueChanged<DraftLine> onChanged;

  @override
  State<_NotAllOkPanel> createState() => _NotAllOkPanelState();
}

class _NotAllOkPanelState extends State<_NotAllOkPanel> {
  late DraftLine _line = widget.line;
  final _broken = FocusNode();
  final _missing = FocusNode();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _broken.requestFocus();
    });
  }

  @override
  void dispose() {
    _broken.dispose();
    _missing.dispose();
    super.dispose();
  }

  void _done() {
    if (LineKeys(_line).problem != null) return;
    widget.onChanged(_line);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final problem = LineKeys(_line).problem;
    Widget field(
      String label,
      Count count,
      FocusNode focus,
      DraftLine Function(Count count) next,
      VoidCallback onEnter,
    ) => Row(
      children: [
        Expanded(
          child: Text(label, style: Theme.of(context).textTheme.titleSmall),
        ),
        SizedBox(
          width: 120,
          child: FigureField(
            text: count.isZero ? '' : '${count.pieces(_line.inBox)}',
            label: label,
            unit: _line.unit,
            focusNode: focus,
            onChanged: (text) => setState(
              () => _line = next(Count(loose: int.tryParse(text) ?? 0)),
            ),
            onEnter: onEnter,
          ),
        ),
      ],
    );
    return PosPanel(
      title: _line.name,
      footer: ShimmerButton(
        label: 'Done',
        height: 50,
        onPressed: problem == null ? _done : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          field(
            'Broken',
            _line.broken,
            _broken,
            (count) => _line.copyWith(broken: count),
            _missing.requestFocus,
          ),
          const SizedBox(height: 10),
          field(
            'On the bill, not here',
            _line.missing,
            _missing,
            (count) => _line.copyWith(missing: count),
            _done,
          ),
          if (problem != null) ...[
            const SizedBox(height: 10),
            PosNotice(problem, tone: PosTone.danger),
          ],
        ],
      ),
    );
  }
}

/// The few keys worth knowing, quietly.
class KeysOfTheTable extends StatelessWidget {
  const KeysOfTheTable({super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Wrap(
      spacing: 16,
      runSpacing: 8,
      children: [
        for (final (keys, does) in const [
          ('Enter', 'next'),
          ('10+1', 'one of them free'),
          ('Ctrl Z', 'back'),
        ])
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              KeyHint(keys),
              const SizedBox(width: 6),
              Text(
                does,
                style: TextStyle(
                  fontSize: 12.5,
                  color: AppTheme.textTer(context),
                ),
              ),
            ],
          ),
      ],
    ),
  );
}
