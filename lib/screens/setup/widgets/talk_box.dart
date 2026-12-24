import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../config/shop_options.dart';
import '../../../config/theme.dart';
import '../../../services/nova_voice_service.dart';

/// The one box to type or speak in. It takes the answer to a question about a
/// name or a number, and anything else somebody wants to say.
class TalkBox extends StatefulWidget {
  const TalkBox({
    super.key,
    required this.controller,
    required this.focus,
    required this.asking,
    required this.busy,
    required this.onSend,
    required this.voice,
    this.hint,
  });

  /// In place of the one that goes with [asking].
  final String? hint;

  final TextEditingController controller;
  final FocusNode focus;
  final ShopOption? asking;
  final bool busy;
  final ValueChanged<String> onSend;

  /// Made on the first tap of the mic, so nobody who types is asked for it.
  final NovaVoiceService Function() voice;

  @override
  State<TalkBox> createState() => _TalkBoxState();
}

class _TalkBoxState extends State<TalkBox> {
  NovaVoiceService? _voice;

  bool get _listening =>
      (_voice?.isListening ?? false) || (_voice?.isPreparing ?? false);

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_rebuild);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_rebuild);
    _voice?.removeListener(_onVoice);
    super.dispose();
  }

  void _rebuild() => setState(() {});

  void _onVoice() {
    if (!mounted) return;
    final heard = _voice!.liveTranscript;
    if (_voice!.isListening && heard.isNotEmpty) _put(heard);
    setState(() {});
  }

  void _put(String text) => widget.controller.value = TextEditingValue(
    text: text,
    selection: TextSelection.collapsed(offset: text.length),
  );

  Future<void> _mic() async {
    HapticFeedback.lightImpact();
    final voice = _voice ??= widget.voice()..addListener(_onVoice);
    if (_listening) {
      _heard(await voice.stopListening());
      return;
    }
    widget.focus.unfocus();
    await voice.startListening(
      onFinalResult: () => _heard(voice.liveTranscript),
    );
  }

  /// "Yes" is sent at once. A name waits in the box to be looked at: it is
  /// about to be printed on every bill.
  void _heard(String words) {
    final said = words.trim();
    if (!mounted || said.isEmpty) return;
    _put(said);
    final asking = widget.asking;
    if (asking is! TextOption && asking is! ListOption) _send();
  }

  void _send() {
    final text = widget.controller.text.trim();
    if (text.isEmpty || widget.busy) return;
    widget.controller.clear();
    widget.onSend(text);
  }

  @override
  Widget build(BuildContext context) {
    final asking = widget.asking;
    final text = asking is TextOption ? asking : null;
    final hint = _listening
        ? 'Listening…'
        : widget.hint ??
              switch (asking) {
                final TextOption o when o.hint.isNotEmpty => o.hint,
                final TextOption o => o.title,
                final ListOption o => 'Another ${o.one}',
                final ChoiceOption o when o.otherHint.isNotEmpty => o.otherHint,
                _ => 'Or just tell me…',
              };
    final empty = widget.controller.text.trim().isEmpty;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      spacing: 8,
      children: [
        Expanded(
          child: TextField(
            key: const Key('talk-box'),
            controller: widget.controller,
            focusNode: widget.focus,
            minLines: 1,
            maxLines: 4,
            keyboardType: switch (text?.keyboard) {
              // Words must stay possible: "what is this?" at a phone number.
              TextInputType.number ||
              TextInputType.phone ||
              null => TextInputType.text,
              final k => k,
            },
            textCapitalization: text?.capitals ?? TextCapitalization.sentences,
            textInputAction: TextInputAction.send,
            onSubmitted: (_) => _send(),
            // Left alone, the keyboard would close with every line that is
            // sent. The talk closes it when the next answer is a tap.
            onEditingComplete: () {},
            decoration: InputDecoration(
              isDense: true,
              hintText: hint,
              contentPadding: const EdgeInsets.fromLTRB(16, 14, 4, 14),
              suffixIcon: IconButton(
                tooltip: _listening ? 'Done speaking' : 'Speak',
                onPressed: widget.busy ? null : _mic,
                icon: Icon(
                  _listening ? Icons.stop_circle_rounded : Icons.mic_rounded,
                  color: _listening
                      ? AppTheme.danger(context)
                      : AppTheme.primary(context),
                ),
              ),
            ),
          ),
        ),
        // Part of the box: a tap on it is not a tap away from the box, which on
        // the web would close the keyboard after every line.
        TextFieldTapRegion(
          child: SizedBox.square(
            dimension: 50,
            child: IconButton.filled(
              key: const Key('talk-send'),
              tooltip: 'Send',
              // The theme's own colour for icons is for one on a page, and
              // cannot be seen on a filled button.
              style: IconButton.styleFrom(
                foregroundColor: AppTheme.onPrimary(context),
                disabledForegroundColor: AppTheme.textTer(context),
              ),
              onPressed: empty || widget.busy ? null : _send,
              icon: const Icon(Icons.arrow_upward_rounded),
            ),
          ),
        ),
      ],
    );
  }
}
