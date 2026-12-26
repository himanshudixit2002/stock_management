import 'dart:async';

import 'package:barcode/barcode.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/motion.dart';
import '../../config/theme.dart';
import '../../providers/auth_provider.dart';
import '../../services/key_service.dart';
import '../../utils/desk.dart';
import '../../utils/dialogs.dart';
import '../../utils/person_key.dart';
import '../../utils/whatsapp_share.dart';
import '../../widgets/animations.dart';
import '../../widgets/barcode_view.dart';
import '../../widgets/brand/toy_key.dart';

/// Somebody's key, and how it gets into their hands: the link on WhatsApp, the
/// six digits from mouth to ear.
///
/// Without [held] it is a blank with the name on its tag, for the moment before
/// it is cut.
class KeyPanel extends StatefulWidget {
  const KeyPanel({
    super.key,
    required this.name,
    this.line = '',
    this.held,
    this.fresh = false,
    this.onChanged,
  });

  final String name;

  /// What they do: "At the counter".
  final String line;
  final HelperKey? held;

  /// It was made a moment ago, so one sees it being cut.
  final bool fresh;

  /// There are new digits. Null when they cannot be changed here.
  final ValueChanged<HelperKey>? onChanged;

  @override
  State<KeyPanel> createState() => _KeyPanelState();
}

class _KeyPanelState extends State<KeyPanel> {
  Timer? _cutting;
  int _cut = 0;
  bool _showCode = false;
  bool _changing = false;

  String get _digits => widget.held?.digits ?? '';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_cut == 0 && _cutting == null) _begin(cut: widget.fresh);
  }

  @override
  void didUpdateWidget(KeyPanel old) {
    super.didUpdateWidget(old);
    if (old.held?.digits != widget.held?.digits) _begin(cut: true);
  }

  void _begin({required bool cut}) {
    _cutting?.cancel();
    _cutting = null;
    if (!cut || _digits.isEmpty || reduceMotion(context)) {
      _cut = _digits.length;
      return;
    }
    _cut = 0;
    _cutting = Timer.periodic(const Duration(milliseconds: 150), (timer) {
      if (!mounted) return timer.cancel();
      HapticFeedback.selectionClick();
      setState(() => _cut++);
      if (_cut >= _digits.length) timer.cancel();
    });
  }

  @override
  void dispose() {
    _cutting?.cancel();
    super.dispose();
  }

  Uri get _link => PersonKey.linkFor(widget.held!.number);

  /// Their name inside a sentence. A very long one says it worse than "them".
  String get _them {
    final name = widget.name.trim();
    return name.isEmpty || name.length > 22 ? 'them' : name;
  }

  Future<void> _send() async {
    final me = context.read<AuthProvider>().currentUser;
    final sent = await WhatsAppShare.shareText(
      phone: '',
      message: WhatsAppShare.buildKeyMessage(
        name: widget.name,
        shop: me?.companyName ?? '',
        owner: me?.name ?? '',
        link: _link,
      ),
    );
    if (!sent && mounted) {
      showErrorSnackBar(context, 'WhatsApp did not open. Copy the link.');
    }
  }

  void _copy() {
    Clipboard.setData(ClipboardData(text: '$_link'));
    showSuccessSnackBar(context, 'Link copied');
  }

  Future<void> _newDigits() async {
    final sure = await showConfirmDialog(
      context,
      title: 'New digits for ${widget.name}?',
      message:
          'The old ones open nothing any more. A phone that uses this key will '
          'ask for the new ones.',
      confirmLabel: 'New digits',
      icon: Icons.vpn_key_rounded,
    );
    if (!sure || !mounted) return;
    setState(() => _changing = true);
    final auth = context.read<AuthProvider>();
    final key = await auth.newDigits(widget.held!);
    if (!mounted) return;
    setState(() => _changing = false);
    if (key == null) {
      showErrorSnackBar(
        context,
        auth.errorMessage ?? 'The digits were not changed.',
      );
      return;
    }
    widget.onChanged!(key);
  }

  @override
  Widget build(BuildContext context) {
    final held = widget.held;
    final name = widget.name.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
          decoration: BoxDecoration(
            color: AppTheme.peacock,
            borderRadius: BorderRadius.circular(AppTheme.radiusLG),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              KeyTagBoard(
                name: name.isEmpty ? 'Who is it?' : name,
                line: widget.line,
              ),
              ToyKey(
                name: name,
                digits: _digits.substring(0, _cut.clamp(0, _digits.length)),
              ),
            ],
          ),
        ),
        if (held != null) ...[
          const SizedBox(height: 18),
          _step(context, '1', 'Send $_them the link'),
          const SizedBox(height: 10),
          ShimmerButton(label: 'Send on WhatsApp', onPressed: _send),
          const SizedBox(height: 4),
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              TextButton(onPressed: _copy, child: const Text('Copy the link')),
              if (!Desk.of(context))
                TextButton(
                  onPressed: () => setState(() => _showCode = !_showCode),
                  child: Text(
                    _showCode ? 'Hide the code' : 'Show a code to scan',
                  ),
                ),
            ],
          ),
          if (_showCode || Desk.of(context)) _code(context),
          const SizedBox(height: 14),
          _step(
            context,
            '2',
            'Tell $_them the six digits yourself',
            'In person or on a call. Do not write them on WhatsApp: whoever '
                'reads both is in your shop.',
          ),
          const SizedBox(height: 10),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Key number ${PersonKey.shown(held.number)}',
                style: TextStyle(
                  fontSize: 13,
                  color: AppTheme.textSec(context),
                  fontFeatures: AppTheme.tabular,
                ),
              ),
              if (widget.onChanged != null)
                TextButton(
                  onPressed: _changing ? null : _newDigits,
                  child: Text(_changing ? 'Changing…' : 'New digits'),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _step(
    BuildContext context,
    String number,
    String title, [
    String? line,
  ]) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      ExcludeSemantics(
        child: Container(
          width: 28,
          height: 28,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: AppTheme.well(context),
            borderRadius: BorderRadius.circular(AppTheme.radiusSM),
          ),
          child: Text(
            number,
            textScaler: TextScaler.noScaling,
            style: AppTheme.display(15, color: AppTheme.textPri(context)),
          ),
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                title,
                style: AppTheme.display(17, color: AppTheme.textPri(context)),
              ),
            ),
            if (line != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  line,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.45,
                    color: AppTheme.textSec(context),
                  ),
                ),
              ),
          ],
        ),
      ),
    ],
  );

  /// White at night too: a camera needs it.
  Widget _code(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Align(
      child: Semantics(
        image: true,
        label: 'A code with the link, for the camera of their phone',
        child: Column(
          children: [
            Container(
              width: 178,
              height: 178,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(AppTheme.radiusMD),
                border: Border.all(color: AppTheme.dividerC(context)),
              ),
              child: CustomPaint(
                painter: BarcodePainter(Barcode.qrCode(), '$_link'),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _them == 'them'
                  ? 'Or they point the camera at this'
                  : 'Or $_them points the camera at this',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: AppTheme.textSec(context)),
            ),
          ],
        ),
      ),
    ),
  );
}
