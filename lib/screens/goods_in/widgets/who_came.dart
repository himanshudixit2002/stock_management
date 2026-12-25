import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../models/vendor_model.dart';
import '../../../utils/desk.dart';
import '../../../widgets/brand/toy_block.dart';
import '../../pos/widgets/pos_ui.dart';

/// Whoever probably stands at the door, as blocks to tap.
class WhoCame extends StatelessWidget {
  const WhoCame({
    super.key,
    required this.suppliers,
    required this.onPick,
    required this.onOther,
    this.most = 4,
    this.beside,
  });

  /// The likeliest first.
  final List<VendorModel> suppliers;
  final ValueChanged<VendorModel> onPick;
  final VoidCallback onOther;
  final int most;

  /// At the end of the heading, where there is room: the place.
  final Widget? beside;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Expanded(
            child: Semantics(
              container: true,
              header: true,
              child: Text(
                'Who came?',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
          ),
          ?beside,
        ],
      ),
      const SizedBox(height: 8),
      LayoutBuilder(
        builder: (context, box) {
          final room = box.maxWidth / MediaQuery.textScalerOf(context).scale(1);
          final columns = room < 300
              ? 1
              : room < 620
              ? 2
              : 3;
          final blocks = [
            for (final vendor in suppliers.take(most))
              _Block(
                onTap: () => onPick(vendor),
                picture: LetterBlock(vendor.name, size: 34),
                words: vendor.name,
              ),
            _Block(
              onTap: onOther,
              picture: const ToyBlock(
                icon: Icons.person_add_alt_1_rounded,
                color: AppTheme.primaryColor,
                size: 34,
              ),
              words: suppliers.isEmpty ? 'Write their name' : 'Somebody else',
            ),
          ];
          return Column(
            spacing: 8,
            children: [
              for (var i = 0; i < blocks.length; i += columns)
                IntrinsicHeight(
                  child: Row(
                    spacing: 8,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var j = i; j < i + columns; j++)
                        Expanded(
                          child: j < blocks.length
                              ? blocks[j]
                              : const SizedBox.shrink(),
                        ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    ],
  );
}

class _Block extends StatelessWidget {
  const _Block({
    required this.onTap,
    required this.picture,
    required this.words,
  });

  final VoidCallback onTap;
  final Widget picture;
  final String words;

  @override
  Widget build(BuildContext context) => Material(
    color: AppTheme.card(context),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppTheme.radiusMD),
      side: BorderSide(color: AppTheme.dividerC(context)),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(9, 8, 8, 8),
          child: Row(
            children: [
              picture,
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  words,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.2,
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
  );
}

/// All suppliers to choose from. Gives back a [VendorModel], a typed name of
/// somebody new, or an empty text for nobody.
Future<Object?> showWhoCame(
  BuildContext context, {
  required List<VendorModel> suppliers,
  String chosenId = '',
  String title = 'Who came?',
}) => showPosPanel<Object>(
  context,
  builder: (context) =>
      _WhoSheet(suppliers: suppliers, chosenId: chosenId, title: title),
);

class _WhoSheet extends StatefulWidget {
  const _WhoSheet({
    required this.suppliers,
    required this.chosenId,
    required this.title,
  });

  final List<VendorModel> suppliers;
  final String chosenId;
  final String title;

  @override
  State<_WhoSheet> createState() => _WhoSheetState();
}

class _WhoSheetState extends State<_WhoSheet> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  /// "ravi soap wala", on a keyboard that makes no capitals.
  static String _asName(String typed) => typed != typed.toLowerCase()
      ? typed
      : [
          for (final word in typed.split(' '))
            if (word.isNotEmpty) word[0].toUpperCase() + word.substring(1),
        ].join(' ');

  @override
  Widget build(BuildContext context) {
    final typed = _asName(_name.text.trim());
    final words = typed.toLowerCase();
    final found = [
      for (final v in widget.suppliers)
        if (words.isEmpty ||
            v.name.toLowerCase().contains(words) ||
            v.phone.contains(words))
          v,
    ];
    final isNew =
        typed.length > 1 &&
        !widget.suppliers.any((v) => v.name.toLowerCase() == words);
    return PosPanel(
      title: widget.title,
      scrolls: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _name,
            // On a phone its keyboard would cover the names.
            autofocus:
                Desk.of(context) ||
                widget.suppliers.length > 6 ||
                widget.suppliers.isEmpty,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              hintText: 'Type their name',
              prefixIcon: Icon(Icons.search_rounded),
              isDense: true,
            ),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) {
              if (found.length == 1) {
                Navigator.pop(context, found.single);
              } else if (isNew) {
                Navigator.pop(context, typed);
              }
            },
          ),
          const SizedBox(height: 10),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                if (isNew)
                  _row(
                    leading: LetterBlock(typed, size: 36),
                    title: 'Add "$typed"',
                    line: 'Their phone number can come later',
                    onTap: () => Navigator.pop(context, typed),
                  ),
                for (final vendor in found)
                  _row(
                    leading: LetterBlock(vendor.name, size: 36),
                    title: vendor.name,
                    line: vendor.phone,
                    chosen: vendor.id == widget.chosenId,
                    onTap: () => Navigator.pop(context, vendor),
                  ),
                if (widget.chosenId.isNotEmpty && typed.isEmpty)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      style: AppTheme.flushText,
                      onPressed: () => Navigator.pop(context, ''),
                      child: const Text('Leave it open'),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _row({
    required Widget leading,
    required String title,
    required String line,
    required VoidCallback onTap,
    bool chosen = false,
  }) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(AppTheme.radiusSM),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
      child: Row(
        children: [
          leading,
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                if (line.isNotEmpty)
                  Text(
                    line,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: AppTheme.textTer(context),
                    ),
                  ),
              ],
            ),
          ),
          if (chosen)
            Icon(Icons.check_rounded, color: AppTheme.primary(context)),
        ],
      ),
    ),
  );
}
