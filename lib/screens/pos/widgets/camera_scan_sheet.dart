import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../config/theme.dart';
import 'pos_ui.dart';

/// What the counter made of a scanned code.
class PosScanReply {
  const PosScanReply(this.message, {required this.added});

  final String message;
  final bool added;
}

/// Decides when a code in front of the camera counts as another item.
///
/// The camera reads one packet many times a second, so the same code counts
/// again only once it has been out of sight for a moment. A different code
/// always counts.
class PosScanGate {
  static const away = Duration(milliseconds: 1500);

  String _code = '';
  DateTime _seen = DateTime.fromMillisecondsSinceEpoch(0);

  bool lets(String code, DateTime now) {
    final again = code == _code && now.difference(_seen) < away;
    _code = code;
    // Every sighting, counted or not: a packet left in view stays one item.
    _seen = now;
    return !again;
  }
}

/// The camera, left open so a whole basket can be scanned in one go.
class PosCameraScan extends StatefulWidget {
  const PosCameraScan({super.key, required this.onCode, required this.summary});

  /// Rings up a code and says what happened.
  final Future<PosScanReply> Function(String code) onCode;

  /// The bill so far, such as `3 items, ₹398.67`.
  final String Function() summary;

  @override
  State<PosCameraScan> createState() => _PosCameraScanState();
}

class _PosCameraScanState extends State<PosCameraScan> {
  final _camera = MobileScannerController(
    detectionSpeed: DetectionSpeed.normal,
    detectionTimeoutMs: 250,
  );
  final _gate = PosScanGate();
  bool _working = false;
  PosScanReply? _reply;

  @override
  void dispose() {
    _camera.dispose();
    super.dispose();
  }

  Future<void> _seen(BarcodeCapture capture) async {
    final code = capture.barcodes.firstOrNull?.rawValue?.trim() ?? '';
    if (code.isEmpty || _working) return;
    if (!_gate.lets(code, DateTime.now())) return;
    _working = true;
    try {
      final reply = await widget.onCode(code);
      if (mounted) setState(() => _reply = reply);
    } finally {
      _working = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final reply = _reply;
    return PosPanel(
      title: 'Scan items',
      scrolls: false,
      trailing: ValueListenableBuilder(
        valueListenable: _camera,
        builder: (context, state, _) =>
            state.torchState == TorchState.unavailable
            ? const SizedBox.shrink()
            : IconButton(
                tooltip: state.torchState == TorchState.on
                    ? 'Turn the light off'
                    : 'Turn the light on',
                onPressed: _camera.toggleTorch,
                icon: Icon(
                  state.torchState == TorchState.on
                      ? Icons.flash_on_rounded
                      : Icons.flash_off_rounded,
                ),
              ),
      ),
      footer: FilledButton(
        style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
        onPressed: () => Navigator.pop(context),
        child: Text('Done, ${widget.summary()}'),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppTheme.radiusMD),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 360),
                child: AspectRatio(
                  aspectRatio: 4 / 3,
                  child: MobileScanner(
                    controller: _camera,
                    onDetect: _seen,
                    errorBuilder: (context, error) => _CameraTrouble(error),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (reply == null)
            Text(
              'Point the camera at a barcode. Keep going until the basket is '
              'done.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13.5,
                color: AppTheme.textSec(context),
              ),
            )
          else
            PosNotice(
              reply.message,
              tone: reply.added ? PosTone.success : PosTone.warning,
            ),
        ],
      ),
    );
  }
}

class _CameraTrouble extends StatelessWidget {
  const _CameraTrouble(this.error);

  final MobileScannerException error;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: AppTheme.well(context),
    child: Center(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Text(
          error.errorCode == MobileScannerErrorCode.permissionDenied
              ? 'The camera is blocked. Allow it for this app in your '
                    'settings, or type the code in the search box.'
              : 'The camera could not start. Type the code in the search box '
                    'instead.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 14,
            height: 1.45,
            color: AppTheme.textPri(context),
          ),
        ),
      ),
    ),
  );
}
