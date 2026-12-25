import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/motion.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../providers/auth_provider.dart';
import '../../services/key_service.dart';
import '../../services/keys_on_device.dart';
import '../../utils/person_key.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_list_row.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/brand/toy_key.dart';
import '../../widgets/neumorphic.dart';
import 'widgets/auth_frame.dart';
import 'widgets/digit_pad.dart';
import 'widgets/shop_front.dart';

/// The door for somebody who got a key from the owner: the shop with its name on
/// the board, their own name, and six digits. No email, and no shop of their own
/// by mistake.
///
/// The link on WhatsApp brings [number] along. Without it the page asks which key
/// it is: one that was used on this device before, or the number on it.
class KeyScreen extends StatefulWidget {
  const KeyScreen({super.key, this.number, this.tagOf = KeyService.tagOf});

  final String? number;

  /// Looks up what hangs on a key.
  final Future<KeyTag?> Function(String number) tagOf;

  @override
  State<KeyScreen> createState() => _KeyScreenState();
}

class _KeyScreenState extends State<KeyScreen>
    with SingleTickerProviderStateMixin {
  final _typed = TextEditingController();
  late final AnimationController _shake = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 380),
  );

  List<KeyTag> _here = const [];
  KeyTag? _key;
  String _digits = '';
  String? _error;
  bool _looking = false;
  bool _open = false;

  @override
  void initState() {
    super.initState();
    KeysOnDevice.load().then((tags) {
      if (mounted) setState(() => _here = tags);
    });
    if (widget.number case final number?) _look(number);
  }

  @override
  void dispose() {
    _typed.dispose();
    _shake.dispose();
    super.dispose();
  }

  Future<void> _look(String text) async {
    final number = PersonKey.read(text);
    if (number == null) {
      setState(
        () =>
            _error = 'A key number has 8 letters and numbers, like KX7M 2QPA.',
      );
      return;
    }
    setState(() {
      _looking = true;
      _error = null;
    });
    KeyTag? found;
    String? error;
    try {
      found = await widget.tagOf(number);
      if (found == null) {
        error =
            'This key opens nothing any more. Ask the owner of the shop for a '
            'new one.';
      }
    } catch (_) {
      error = 'No internet. Check it, then try again.';
    }
    if (!mounted) return;
    setState(() {
      _looking = false;
      _key = found;
      _error = error;
    });
    if (found == null && error!.startsWith('This key')) {
      await KeysOnDevice.forget(number);
    }
  }

  Future<void> _type(String digits) async {
    setState(() {
      _digits = digits;
      _error = null;
    });
    if (digits.length < PersonKey.digitCount) return;
    final auth = context.read<AuthProvider>();
    final key = _key!;
    setState(() => _open = true);
    final ok = await auth.loginWithKey(key, digits);
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).popUntil((route) => route.isFirst);
      return;
    }
    HapticFeedback.heavyImpact();
    setState(() {
      _open = false;
      _digits = '';
      _error = auth.errorMessage;
    });
    auth.clearError();
    if (!reduceMotion(context)) _shake.forward(from: 0);
  }

  void _another() => setState(() {
    _key = null;
    _digits = '';
    _error = null;
  });

  Future<void> _scan() async {
    final code = await Navigator.pushNamed(
      context,
      AppRoutes.barcodeScanner,
      arguments: const BarcodeScannerArgs(captureOnly: true),
    );
    if (code is String && mounted) await _look(code);
  }

  @override
  Widget build(BuildContext context) {
    final key = _key;
    return AuthFrame(
      onBack: () {
        if (key != null && widget.number == null) return _another();
        Navigator.pop(context);
      },
      scene: ShopFront(
        name: key?.shop ?? '',
        // It looks away while digits are typed.
        eyesShut: _digits.isNotEmpty && !_open,
        happy: _open,
      ),
      child: key != null
          ? _door(context, key)
          : _looking
          ? _wait(context)
          : _which(context),
    );
  }

  Widget _title(BuildContext context, String title, String line) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Semantics(
        container: true,
        header: true,
        child: Text(
          title,
          style: AppTheme.display(30, color: AppTheme.textPri(context)),
        ),
      ),
      const SizedBox(height: 4),
      Text(
        line,
        style: TextStyle(
          fontSize: 15.5,
          height: 1.4,
          color: AppTheme.textSec(context),
        ),
      ),
    ],
  );

  Widget _wait(BuildContext context) =>
      _title(context, 'One moment', 'Looking which door this key opens.');

  Widget _door(BuildContext context, KeyTag key) {
    final short = AuthFrame.isShort(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _title(
          context,
          'Namaste, ${key.name}',
          _open ? 'The door opens.' : 'Type your six digits.',
        ),
        SizedBox(height: short ? 10 : 18),
        AnimatedBuilder(
          animation: _shake,
          builder: (context, child) => Transform.translate(
            offset: Offset(
              math.sin(_shake.value * math.pi * 5) * (1 - _shake.value) * 9,
              0,
            ),
            child: child,
          ),
          child: Align(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: short ? 236 : 316),
              child: ToyKey(name: key.name, digits: _digits, showDigits: false),
            ),
          ),
        ),
        SizedBox(height: short ? 6 : 12),
        AuthError(_error),
        DigitPad(value: _digits, enabled: !_open, onChanged: _type),
        TextButton(
          onPressed: _open ? null : _another,
          child: Text(
            key.name.length > 22 ? 'Another key' : 'Not ${key.name}?',
          ),
        ),
      ],
    );
  }

  Widget _which(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (_here.isEmpty)
        _title(
          context,
          'You have a key',
          'The owner of the shop sent you a link on WhatsApp. Tap it, and you '
              'are at the right door.',
        )
      else
        _title(context, 'Who is it?', 'These keys were used here before.'),
      const SizedBox(height: 18),
      AuthError(_error),
      if (_here.isNotEmpty) ...[
        RowPanel(
          children: [
            for (final tag in _here)
              AppListRow(
                leading: LetterBlock(tag.name, size: 40),
                title: tag.name,
                subtitle: tag.shop,
                onTap: () => setState(() {
                  _key = tag;
                  _error = null;
                }),
              ),
          ],
        ),
        const SizedBox(height: 18),
      ],
      NeumorphicTextField(
        controller: _typed,
        label: _here.isEmpty ? 'Or the number on your key' : 'Another key',
        hint: 'KX7M 2QPA',
        prefixIcon: Icons.vpn_key_outlined,
        textInputAction: TextInputAction.go,
        onSubmitted: _look,
      ),
      const SizedBox(height: 14),
      ShimmerButton(
        label: 'Go to the door',
        onPressed: () => _look(_typed.text),
      ),
      if (!kIsWeb) ...[
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: _scan,
          icon: const Icon(Icons.qr_code_scanner_rounded, size: 20),
          label: const Text('Scan the key'),
        ),
      ],
      const SizedBox(height: 14),
      Text(
        'No key yet? The owner makes one in the app: Settings, People, "Give a '
        'key".',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 13.5,
          height: 1.45,
          color: AppTheme.textSec(context),
        ),
      ),
    ],
  );
}
