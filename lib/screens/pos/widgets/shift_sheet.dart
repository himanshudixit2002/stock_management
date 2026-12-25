import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/permissions.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/register_session_provider.dart';
import 'line_editor.dart';
import 'pos_ui.dart';

/// Opens a shift from the counter, so the first sale of the day is counted.
class PosShiftSheet extends StatefulWidget {
  const PosShiftSheet({super.key, required this.symbol});

  final String symbol;

  @override
  State<PosShiftSheet> createState() => _PosShiftSheetState();
}

class _PosShiftSheetState extends State<PosShiftSheet> {
  final _name = TextEditingController(text: 'Main');
  final _float = TextEditingController();
  String? _problem;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _float.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    if (_saving) return;
    final user = context.read<AuthProvider>().currentUser;
    final shifts = context.read<RegisterSessionProvider>();
    setState(() {
      _saving = true;
      _problem = null;
    });
    final opened = await shifts.openSession(
      registerName: _name.text.trim(),
      openingFloat: posAmountOf(_float),
      userId: user?.uid ?? '',
      userName: user?.name ?? '',
    );
    if (!mounted) return;
    if (opened != null) {
      Navigator.pop(context);
      return;
    }
    setState(() {
      _saving = false;
      _problem = shifts.errorMessage ?? 'The shift did not open. Try again.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final allowed =
        context.read<AuthProvider>().currentUser?.hasPermission(
          AppPermissions.manageRegisterSessions,
        ) ??
        false;
    if (!allowed) {
      return const PosPanel(
        title: 'No shift open',
        child: PosNotice(
          "You can still sell, but the sales will not be in the day's cash "
          "count. Ask someone who manages shifts to open one.",
        ),
      );
    }
    return PosPanel(
      title: 'Open a shift',
      footer: FilledButton(
        key: const Key('pos-shift-open'),
        style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
        onPressed: _saving ? null : _open,
        child: Text(_saving ? 'Opening' : 'Open shift'),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const PosNotice(
            'You can sell without a shift too. With one, you see at the end if '
            'the cash of this counter is right.',
          ),
          if (_problem != null) ...[
            const SizedBox(height: 12),
            PosNotice(_problem!, tone: PosTone.danger),
          ],
          const SizedBox(height: 16),
          TextField(
            controller: _name,
            decoration: const InputDecoration(labelText: 'Register'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _float,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: posDecimalInput,
            onSubmitted: (_) => _open(),
            decoration: InputDecoration(
              labelText: 'Cash in the drawer now',
              prefixText: '${widget.symbol} ',
            ),
          ),
        ],
      ),
    );
  }
}
