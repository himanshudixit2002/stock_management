import 'package:flutter/material.dart';

import '../../../config/motion.dart';
import '../../../config/shop_type_presets.dart';
import '../../../config/theme.dart';
import '../../../services/nova_voice_service.dart';
import '../../../widgets/brand/toys.dart';

/// The one question setup asks: what do you sell?
///
/// Answered with one tap on a picture. Whoever wants to say more can type or
/// speak below. The box used to come first, and an empty box is a harder thing
/// to face than eight toys.
class SetupDescribeStep extends StatefulWidget {
  const SetupDescribeStep({
    super.key,
    required this.controller,
    required this.isExisting,
    required this.onSubmit,
    required this.onPickType,
    this.onUseRecords,
    this.createVoice = NovaVoiceService.new,
  });

  final TextEditingController controller;

  /// The workspace is already in use, so this changes a setup.
  final bool isExisting;
  final VoidCallback onSubmit;
  final ValueChanged<ShopTypePreset> onPickType;

  /// Offered when the workspace has records to go by.
  final VoidCallback? onUseRecords;
  final NovaVoiceService Function() createVoice;

  @override
  State<SetupDescribeStep> createState() => _SetupDescribeStepState();
}

class _SetupDescribeStepState extends State<SetupDescribeStep> {
  static const _firstTypes = 7;

  /// Made on the first tap of the mic, so nobody who types is asked for it.
  NovaVoiceService? _voice;
  String _typedBefore = '';
  bool _showAllTypes = false;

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
    _voice
      ?..removeListener(_onVoice)
      ..dispose();
    super.dispose();
  }

  void _rebuild() => setState(() {});

  void _onVoice() {
    if (!mounted) return;
    if (_listening) _show(_voice!.liveTranscript);
    setState(() {});
  }

  /// Spoken words go after whatever was already typed.
  void _show(String spoken) {
    final text = [
      _typedBefore,
      spoken.trim(),
    ].where((part) => part.isNotEmpty).join(' ');
    if (text == widget.controller.text) return;
    widget.controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  Future<void> _toggleMic() async {
    final voice = _voice ??= widget.createVoice()..addListener(_onVoice);
    if (_listening) {
      await _stopMic();
      return;
    }
    FocusScope.of(context).unfocus();
    _typedBefore = widget.controller.text.trim();
    await voice.startListening(
      hold: true,
      listenFor: const Duration(minutes: 2),
    );
  }

  Future<void> _stopMic() async {
    final heard = await _voice?.stopListening() ?? '';
    if (mounted && heard.trim().isNotEmpty) _show(heard);
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    if (_listening) await _stopMic();
    if (mounted && _canSubmit) widget.onSubmit();
  }

  bool get _canSubmit => widget.controller.text.trim().length >= 3;

  @override
  Widget build(BuildContext context) {
    final types = kShopTypePresets.where((p) => p.type != ShopType.other);
    final shown = _showAllTypes ? kShopTypePresets : types.take(_firstTypes);
    final voiceError = _listening ? null : _voice?.error;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          container: true,
          header: true,
          child: Text(
            'What do you sell?',
            style: AppTheme.display(28, color: AppTheme.textPri(context)),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          widget.isExisting
              ? 'I will show only what you need. Your stock, bills and records do '
                    'not change.'
              : 'Pick one. The app sets itself up for it.',
          style: TextStyle(
            fontSize: 15.5,
            color: AppTheme.textSec(context),
            height: 1.4,
          ),
        ),
        const SizedBox(height: AppTheme.spacingLG),
        LayoutBuilder(
          builder: (context, constraints) {
            final cols = constraints.maxWidth >= 520 ? 4 : 2;
            const gap = 10.0;
            final width = (constraints.maxWidth - gap * (cols - 1)) / cols;
            // Beside its toy a name has little room. With big letters, or on
            // the smallest phones, it goes below the toy instead of being cut.
            final letters = MediaQuery.textScalerOf(context).scale(1);
            final upright = cols > 2 || constraints.maxWidth / letters < 300;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final preset in shown)
                  _TypeTile(
                    width: width,
                    upright: upright,
                    toy: toyForShopType(preset.id),
                    label: preset.label,
                    onTap: () => widget.onPickType(preset),
                  ),
                if (!_showAllTypes)
                  _TypeTile(
                    width: width,
                    upright: upright,
                    toy: 'racks',
                    label: 'More',
                    onTap: () => setState(() => _showAllTypes = true),
                  ),
              ],
            );
          },
        ),
        if (widget.onUseRecords case final useRecords?) ...[
          const SizedBox(height: AppTheme.spacingMD),
          OutlinedButton.icon(
            onPressed: useRecords,
            icon: const Icon(Icons.history_rounded, size: 20),
            label: const Text('Skip this, go by what I already use'),
          ),
        ],
        const SizedBox(height: 28),
        Text(
          'Or say it in your own words',
          style: AppTheme.display(
            18,
            weight: FontWeight.w700,
            color: AppTheme.textPri(context),
          ),
        ),
        const SizedBox(height: AppTheme.spacingSM),
        TextField(
          controller: widget.controller,
          minLines: 2,
          maxLines: 6,
          maxLength: 2000,
          textCapitalization: TextCapitalization.sentences,
          // Room for the button below: the keyboard used to cover it.
          scrollPadding: const EdgeInsets.fromLTRB(20, 20, 20, 112),
          decoration: InputDecoration(
            hintText: _listening
                ? 'Listening…'
                : 'Any language. "I run Sharma Medical in Pune. Some customers '
                      'pay later."',
            hintMaxLines: 4,
            counterText: '',
          ),
        ),
        const SizedBox(height: AppTheme.spacingSM),
        Row(
          children: [
            OutlinedButton.icon(
              onPressed: _toggleMic,
              // The theme's buttons fill the row, and this one shares it.
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 52)),
              icon: Icon(
                _listening ? Icons.stop_rounded : Icons.mic_rounded,
                size: 20,
              ),
              label: Text(_listening ? 'Done' : 'Speak'),
            ),
            const SizedBox(width: AppTheme.spacingSM),
            Expanded(
              child: ElevatedButton(
                onPressed: _canSubmit ? _submit : null,
                child: const Text('Set it up for me'),
              ),
            ),
          ],
        ),
        if (voiceError != null) ...[
          const SizedBox(height: AppTheme.spacingSM),
          Text(
            voiceError,
            style: TextStyle(fontSize: 13, color: AppTheme.danger(context)),
          ),
        ],
      ],
    );
  }
}

/// A kind of shop, as a toy on a white block.
class _TypeTile extends StatefulWidget {
  const _TypeTile({
    required this.width,
    required this.upright,
    required this.toy,
    required this.label,
    required this.onTap,
  });

  final double width;

  /// The toy above its name instead of beside it.
  final bool upright;
  final String toy;
  final String label;
  final VoidCallback onTap;

  @override
  State<_TypeTile> createState() => _TypeTileState();
}

class _TypeTileState extends State<_TypeTile> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final name = Text(
      widget.label,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      textAlign: widget.upright ? TextAlign.center : TextAlign.start,
      style: TextStyle(
        fontSize: 14,
        height: 1.2,
        fontWeight: FontWeight.w600,
        color: AppTheme.textPri(context),
      ),
    );
    // The toy jumps up a little when it is touched, as if to be picked.
    final toy = AnimatedSlide(
      offset: Offset(0, _down ? -.14 : 0),
      duration: reduceMotion(context)
          ? Duration.zero
          : const Duration(milliseconds: 140),
      curve: Curves.easeOutBack,
      child: ToyView(widget.toy, height: widget.upright ? 58 : 46),
    );
    return SizedBox(
      width: widget.width,
      child: Material(
        color: AppTheme.card(context),
        borderRadius: BorderRadius.circular(AppTheme.radiusLG),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: widget.onTap,
          onHighlightChanged: (down) => setState(() => _down = down),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: widget.upright ? 124 : 72),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: widget.upright
                  ? Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [toy, const SizedBox(height: 10), name],
                    )
                  : Row(
                      children: [
                        SizedBox(width: 46, child: Center(child: toy)),
                        const SizedBox(width: 10),
                        Expanded(child: name),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
