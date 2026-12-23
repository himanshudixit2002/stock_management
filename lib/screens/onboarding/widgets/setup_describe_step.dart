import 'package:flutter/material.dart';

import '../../../config/shop_type_presets.dart';
import '../../../config/theme.dart';
import '../../../services/nova_voice_service.dart';
import '../../ai/widgets/nova_orb.dart';

/// The one question setup asks: what does your business do?
///
/// Typed, spoken, or answered with a single tap on a kind of business.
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
        Center(
          child: NovaOrb(
            size: 72,
            mood: _listening ? NovaMood.listening : NovaMood.idle,
            soundLevel: _voice?.soundLevel ?? 0,
          ),
        ),
        const SizedBox(height: AppTheme.spacingLG),
        Text(
          widget.isExisting
              ? 'What does your business do?'
              : 'Tell me about your business',
          textAlign: TextAlign.center,
          style: Theme.of(
            context,
          ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: AppTheme.spacingSM),
        Text(
          widget.isExisting
              ? 'I will show only what you need. Your stock, bills and records '
                    'stay as they are.'
              : 'Say it in your own words, in any language. I will set up the '
                    'app for you.',
          textAlign: TextAlign.center,
          style: TextStyle(color: AppTheme.textSec(context), height: 1.4),
        ),
        const SizedBox(height: AppTheme.spacingXL),
        TextField(
          controller: widget.controller,
          minLines: 3,
          maxLines: 6,
          maxLength: 2000,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            hintText: _listening
                ? 'Listening…'
                : 'Example: I run Sharma Medical in Pune. We buy from 3 '
                      'suppliers and some customers pay later.',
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
              child: ElevatedButton.icon(
                onPressed: _canSubmit ? _submit : null,
                icon: const Icon(Icons.auto_awesome_rounded, size: 20),
                label: const Text('Set it up for me'),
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
        if (widget.onUseRecords case final useRecords?) ...[
          const SizedBox(height: AppTheme.spacingSM),
          TextButton.icon(
            onPressed: useRecords,
            icon: const Icon(Icons.history_rounded, size: 20),
            label: const Text('Skip typing, go by what I already use'),
          ),
        ],
        const SizedBox(height: AppTheme.spacingXL),
        Text(
          'Or just pick one',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: AppTheme.textPri(context),
          ),
        ),
        const SizedBox(height: AppTheme.spacingSM),
        LayoutBuilder(
          builder: (context, constraints) {
            final cols = constraints.maxWidth >= 480 ? 3 : 2;
            const gap = AppTheme.spacingSM;
            final width = (constraints.maxWidth - gap * (cols - 1)) / cols;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final preset in shown)
                  _TypeTile(
                    width: width,
                    icon: preset.icon,
                    label: preset.label,
                    onTap: () => widget.onPickType(preset),
                  ),
                if (!_showAllTypes)
                  _TypeTile(
                    width: width,
                    icon: Icons.more_horiz_rounded,
                    label: 'More',
                    onTap: () => setState(() => _showAllTypes = true),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _TypeTile extends StatelessWidget {
  const _TypeTile({
    required this.width,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final double width;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    child: Material(
      color: AppTheme.surface(context),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
        side: BorderSide(color: AppTheme.dividerC(context)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                Icon(icon, size: 20, color: AppTheme.primary(context)),
                const SizedBox(width: AppTheme.spacingSM),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.25,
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
    ),
  );
}
