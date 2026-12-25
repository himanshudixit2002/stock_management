import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../config/theme.dart';
import '../../../utils/desk.dart';
import '../../../widgets/animations.dart';
import '../../pos/widgets/pos_ui.dart';

/// Asks for a list from somewhere else: a message of the supplier, or a column out
/// of a sheet. Null when they thought better of it.
Future<String?> askList(BuildContext context) => showPosPanel<String>(
  context,
  maxWidth: 560,
  builder: (context) => const _PasteList(),
);

class _PasteList extends StatefulWidget {
  const _PasteList();

  @override
  State<_PasteList> createState() => _PasteListState();
}

class _PasteListState extends State<_PasteList> {
  final _text = TextEditingController();
  bool _nothingCopied = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  /// Holding a finger on a field until "Paste" shows is a trick not everybody
  /// knows.
  Future<void> _fromClipboard() async {
    var copied = '';
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      copied = data?.text ?? '';
    } catch (_) {
      // A browser may refuse it. The field still takes it.
    }
    if (!mounted) return;
    setState(() {
      _nothingCopied = copied.trim().isEmpty;
      if (!_nothingCopied) _text.text = copied;
    });
  }

  @override
  Widget build(BuildContext context) => PosPanel(
    title: 'Paste a list',
    footer: ShimmerButton(
      label: 'Read it',
      height: 50,
      onPressed: _text.text.trim().isEmpty
          ? null
          : () => Navigator.pop(context, _text.text),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Copy the message of your supplier, or lines out of a sheet. One thing on '
          'each line: its name, how many, and what it costs.',
          style: TextStyle(
            fontSize: 14,
            height: 1.4,
            color: AppTheme.textSec(context),
          ),
        ),
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: _fromClipboard,
            icon: const Icon(Icons.content_paste_rounded, size: 20),
            label: const Text('Paste what I copied'),
          ),
        ),
        if (_nothingCopied)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'There is nothing to paste. Copy the message first.',
              style: TextStyle(fontSize: 14, color: AppTheme.warning(context)),
            ),
          ),
        const SizedBox(height: 10),
        TextField(
          controller: _text,
          // On a phone its keyboard would cover the button.
          autofocus: Desk.of(context),
          minLines: 6,
          maxLines: 12,
          keyboardType: TextInputType.multiline,
          decoration: const InputDecoration(
            hintText: 'Parle G 10 box 960\nTata salt 50 pcs @ 22',
          ),
          onChanged: (_) => setState(() {}),
        ),
      ],
    ),
  );
}
