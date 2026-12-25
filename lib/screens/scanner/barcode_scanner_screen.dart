import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../config/motion.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/product_model.dart';
import '../../providers/product_provider.dart';
import '../../utils/product_search.dart';
import '../../utils/responsive.dart';
import '../../utils/slip_words.dart' show slipIdIn;
import '../../widgets/app_bar_title_row.dart';
import '../../widgets/animations.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/record_card.dart';
import '../../widgets/success_check_animation.dart';
import '../../config/app_navigation.dart';
import '../../utils/debouncer.dart';
import '../stock/widgets/slips_here.dart' show slipOfCode;

const _kRecentScansKey = 'barcode_recent_scans';
const _kMaxRecentScans = 10;
const _kScanThrottleMs = 2500;

class BarcodeScannerScreen extends StatefulWidget {
  const BarcodeScannerScreen({super.key, this.captureOnly = false});

  /// When true, pops with the scanned/typed code instead of searching products.
  final bool captureOnly;

  @override
  State<BarcodeScannerScreen> createState() => _BarcodeScannerScreenState();
}

class _BarcodeScannerScreenState extends State<BarcodeScannerScreen> {
  final _controller = TextEditingController();
  final _focusNode = FocusNode();
  MobileScannerController? _scannerController;
  bool _showCamera = !kIsWeb;
  bool _torchOn = false;
  List<ProductModel> _results = [];
  bool _searched = false;
  List<String> _recentScans = [];
  String? _lastScannedValue;
  DateTime? _lastScannedTime;
  final _searchDebounce = Debouncer();

  /// Brief visual success pulse shown over the reticle after a detection.
  bool _detected = false;
  Timer? _pulseTimer;

  @override
  void initState() {
    super.initState();
    if (!kIsWeb) {
      _scannerController = MobileScannerController(
        detectionSpeed: DetectionSpeed.normal,
        facing: CameraFacing.back,
        torchEnabled: false,
      );
    }
    if (widget.captureOnly) {
      _showCamera = !kIsWeb;
    }
    _loadRecentScans();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.captureOnly) {
        if (kIsWeb) _focusNode.requestFocus();
      } else {
        context.read<ProductProvider>().loadAnalytics();
        if (!_showCamera) _focusNode.requestFocus();
      }
    });
  }

  Future<void> _loadRecentScans() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kRecentScansKey);
    if (raw != null) {
      try {
        final list = jsonDecode(raw) as List<dynamic>;
        if (mounted) {
          setState(() => _recentScans = list.map((e) => e.toString()).toList());
        }
      } catch (_) {}
    }
  }

  Future<void> _saveRecentScans(List<String> scans) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kRecentScansKey, jsonEncode(scans));
  }

  void _removeRecentScan(String query) {
    setState(() => _recentScans.remove(query));
    _saveRecentScans(_recentScans);
  }

  void _lookupByQuery(String query) {
    if (query.isEmpty) {
      setState(() {
        _results = [];
        _searched = false;
      });
      return;
    }

    final products = context.read<ProductProvider>().analyticsProducts;
    final matches = productsMatchingBarcodeOrName(products, query);
    _applyLookupState(query, matches);
  }

  void _applyLookupState(String rawQuery, List<ProductModel> matches) {
    final trimmed = rawQuery.trim();
    var nextRecent = _recentScans;
    if (matches.isNotEmpty && trimmed.isNotEmpty) {
      nextRecent = List<String>.from(_recentScans);
      nextRecent.remove(trimmed);
      nextRecent.insert(0, trimmed);
      if (nextRecent.length > _kMaxRecentScans) {
        nextRecent = nextRecent.sublist(0, _kMaxRecentScans);
      }
    }

    if (!mounted) return;
    setState(() {
      _results = matches;
      _searched = true;
      if (trimmed.isNotEmpty) {
        // Not while it is typed: setting the same text again throws the cursor
        // out, and the next letter lands in front of the word.
        if (_controller.text.trim() != trimmed) {
          _controller.value = TextEditingValue(
            text: rawQuery,
            selection: TextSelection.collapsed(offset: rawQuery.length),
          );
        }
        if (matches.length != 1) {
          _showCamera = false;
        }
      }
      if (matches.isNotEmpty && trimmed.isNotEmpty) {
        _recentScans = nextRecent;
      }
    });
    if (matches.isNotEmpty && trimmed.isNotEmpty) {
      _saveRecentScans(nextRecent);
    }
  }

  void _lookup() {
    final query = _controller.text.trim();
    if (query.isEmpty || _openedSlip(query)) return;
    _lookupByQuery(query);
  }

  /// Opens what is tied up, when [code] is the tag of a bundle or the number on it.
  /// A product with the same code comes first.
  bool _openedSlip(String code) {
    final slip = slipOfCode(context, code);
    final id = slip?.id ?? slipIdIn(code);
    if (id == null) return false;
    if (slipIdIn(code) == null &&
        productsMatchingBarcodeOrName(
          context.read<ProductProvider>().analyticsProducts,
          code,
        ).isNotEmpty) {
      return false;
    }
    if (ModalRoute.of(context)?.isCurrent ?? false) {
      context.pushAppRoute(AppRoutes.nameSlip, extra: id);
    }
    return true;
  }

  void _onSearchChanged(String value) {
    _searchDebounce.run(() => _lookupByQuery(value.trim()));
  }

  void _onBarcodeDetected(BarcodeCapture capture) {
    final barcode = capture.barcodes.firstOrNull;
    final rawValue = barcode?.rawValue?.trim();
    if (rawValue == null || rawValue.isEmpty) return;

    final now = DateTime.now();
    if (_lastScannedValue == rawValue &&
        _lastScannedTime != null &&
        now.difference(_lastScannedTime!).inMilliseconds < _kScanThrottleMs) {
      return;
    }
    _lastScannedValue = rawValue;
    _lastScannedTime = now;

    HapticFeedback.mediumImpact();

    if (widget.captureOnly) {
      if (!mounted) return;
      Navigator.maybePop(context, rawValue);
      return;
    }

    _triggerDetectPulse();
    if (_openedSlip(rawValue)) return;

    final products = context.read<ProductProvider>().analyticsProducts;
    final matches = productsMatchingBarcodeOrName(products, rawValue);

    if (!mounted) return;
    _applyLookupState(rawValue, matches);

    if (!mounted) return;
    if (matches.length == 1 && (ModalRoute.of(context)?.isCurrent ?? false)) {
      context.pushAppRoute(AppRoutes.productDetail, extra: matches.first);
    }
  }

  void _toggleTorch() {
    _scannerController?.toggleTorch();
    setState(() => _torchOn = !_torchOn);
  }

  /// Shows a short-lived success checkmark over the reticle as purely visual
  /// feedback. Does not affect detection/return behavior. Skipped under
  /// reduce-motion (the haptic still fires).
  void _triggerDetectPulse() {
    if (!mounted || reduceMotion(context)) return;
    setState(() => _detected = true);
    _pulseTimer?.cancel();
    _pulseTimer = Timer(const Duration(milliseconds: 1000), () {
      if (mounted) setState(() => _detected = false);
    });
  }

  void _onRecentScanTap(String query) {
    _controller.text = query;
    _controller.selection = TextSelection.collapsed(offset: query.length);
    _lookup();
  }

  @override
  void dispose() {
    _searchDebounce.cancel();
    _pulseTimer?.cancel();
    _scannerController?.dispose();
    _scannerController = null;
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _popCaptureIfValid() {
    final v = _controller.text.trim();
    if (v.isEmpty) return;
    Navigator.maybePop(context, v);
  }

  Widget _buildCaptureManualScaffold(
    BuildContext context, {
    required String title,
    required String subtitle,
    bool showOpenCamera = false,
  }) {
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        leading: IconButton(
          tooltip: 'Close scanner',
          icon: const Icon(Icons.close_rounded),
          onPressed: () => Navigator.maybePop(context),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(subtitle, style: Theme.of(context).textTheme.bodyMedium),
                const SizedBox(height: 16),
                TextField(
                  controller: _controller,
                  focusNode: _focusNode,
                  autofocus: true,
                  decoration: const InputDecoration(
                    hintText: 'Barcode or product code',
                  ),
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _popCaptureIfValid(),
                ),
                const SizedBox(height: 16),
                ShimmerButton(
                  label: 'Use this code',
                  onPressed: _popCaptureIfValid,
                ),
                if (showOpenCamera) ...[
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () => setState(() => _showCamera = true),
                    icon: const Icon(Icons.qr_code_scanner_rounded),
                    label: const Text('Use camera'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.captureOnly && kIsWeb) {
      return _buildCaptureManualScaffold(
        context,
        title: 'Enter barcode',
        subtitle:
            'You cannot scan with the camera here. Type or paste the code.',
      );
    }
    if (widget.captureOnly && !kIsWeb && !_showCamera) {
      return _buildCaptureManualScaffold(
        context,
        title: 'Enter barcode',
        subtitle: 'Type the code or open the camera to scan.',
        showOpenCamera: true,
      );
    }

    final isLoading = context.watch<ProductProvider>().isLoadingAnalytics;

    if (_showCamera && _scannerController != null) {
      // A Material and not only a black ground: words outside of one are drawn
      // in typewriter letters with yellow lines under them.
      return Material(
        color: Colors.black,
        child: Stack(
          fit: StackFit.expand,
          children: [
            MobileScanner(
              controller: _scannerController!,
              onDetect: _onBarcodeDetected,
              errorBuilder: (context, error) {
                return Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(
                        Icons.camera_alt_rounded,
                        size: 64,
                        color: Colors.white38,
                      ),
                      const SizedBox(height: 16),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: Text(
                          error.errorDetails?.message ??
                              'The camera is not working. Type it instead.',
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 14,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                      const SizedBox(height: 24),
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 16,
                        children: [
                          TextButton.icon(
                            onPressed: () {
                              _scannerController?.stop();
                              _scannerController?.start();
                            },
                            icon: const Icon(
                              Icons.refresh_rounded,
                              color: Colors.white70,
                            ),
                            label: const Text(
                              'Try again',
                              style: TextStyle(color: Colors.white70),
                            ),
                          ),
                          TextButton.icon(
                            onPressed: () =>
                                setState(() => _showCamera = false),
                            icon: const Icon(
                              Icons.keyboard_rounded,
                              color: Colors.white70,
                            ),
                            label: const Text(
                              'Type instead',
                              style: TextStyle(color: Colors.white70),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
            const _ViewfinderOverlay(),
            if (_detected)
              Center(
                child: SuccessCheckAnimation(
                  size: 76,
                  color: AppTheme.primaryLight,
                ),
              ),
            SafeArea(
              child: Column(
                children: [
                  AppBar(
                    backgroundColor: Colors.transparent,
                    elevation: 0,
                    automaticallyImplyLeading: !widget.captureOnly,
                    leading: widget.captureOnly
                        ? IconButton(
                            tooltip: 'Close scanner',
                            icon: const Icon(
                              Icons.close_rounded,
                              color: Colors.white70,
                            ),
                            onPressed: () => Navigator.maybePop(context),
                          )
                        : null,
                    iconTheme: const IconThemeData(color: Colors.white),
                    title: const Text(
                      'Scan barcode',
                      style: TextStyle(color: Colors.white),
                    ),
                    actions: [
                      IconButton(
                        icon: Icon(
                          _torchOn
                              ? Icons.flash_on_rounded
                              : Icons.flash_off_rounded,
                          color: _torchOn ? AppTheme.marigold : Colors.white70,
                        ),
                        tooltip: _torchOn
                            ? 'Turn the torch off'
                            : 'Turn the torch on',
                        onPressed: _toggleTorch,
                      ),
                      IconButton(
                        icon: const Icon(
                          Icons.keyboard_rounded,
                          color: Colors.white70,
                        ),
                        tooltip: 'Type instead',
                        onPressed: () => setState(() => _showCamera = false),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Positioned(
              bottom: 48,
              left: 0,
              right: 0,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.qr_code_scanner_rounded,
                        size: 16,
                        color: AppTheme.primaryLight,
                      ),
                      const SizedBox(width: 8),
                      const Flexible(
                        child: Text(
                          'Point camera at a barcode',
                          style: TextStyle(color: Colors.white, fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const AppBarTitleRow(
          icon: Icons.qr_code_scanner_rounded,
          color: AppTheme.primaryColor,
          title: 'Scan a code',
        ),
        actions: [
          if (!kIsWeb)
            IconButton(
              icon: const Icon(Icons.qr_code_scanner_rounded),
              tooltip: 'Scan with camera',
              onPressed: () {
                _scannerController ??= MobileScannerController(
                  detectionSpeed: DetectionSpeed.normal,
                  facing: CameraFacing.back,
                  torchEnabled: false,
                );
                setState(() => _showCamera = true);
              },
            ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, box) {
          final side = math.max(
            Responsive.horizontalPadding(context),
            (box.maxWidth - 760) / 2,
          );
          return ListView(
            padding: EdgeInsets.fromLTRB(
              side,
              8,
              side,
              32 + MediaQuery.paddingOf(context).bottom,
            ),
            children: [
              GlassPanel(
                useContentVariant: true,
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (kIsWeb) ...[
                      Text(
                        'The camera scans on a phone. Here, use a USB scanner, '
                        'or type the code or the name.',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 12),
                    ],
                    TextField(
                      controller: _controller,
                      focusNode: _focusNode,
                      autofocus: !_showCamera,
                      decoration: InputDecoration(
                        hintText: 'Enter barcode or product name...',
                        prefixIcon: const Icon(Icons.search_rounded),
                        suffixIcon: _controller.text.isNotEmpty
                            ? IconButton(
                                tooltip: 'Clear search',
                                icon: const Icon(Icons.clear_rounded, size: 18),
                                onPressed: () {
                                  _searchDebounce.cancel();
                                  _controller.clear();
                                  setState(() {
                                    _results = [];
                                    _searched = false;
                                  });
                                },
                              )
                            : null,
                      ),
                      textInputAction: TextInputAction.search,
                      onChanged: _onSearchChanged,
                      onSubmitted: (_) => _lookup(),
                    ),
                    const SizedBox(height: 12),
                    ElevatedButton(
                      onPressed: isLoading ? null : _lookup,
                      child: Text(isLoading ? 'Loading products...' : 'Search'),
                    ),
                  ],
                ),
              ),
              if (_recentScans.isNotEmpty) ...[
                const SizedBox(height: 20),
                Text(
                  'Scanned lately',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  children: _recentScans.map((query) {
                    return Dismissible(
                      key: ValueKey(query),
                      direction: DismissDirection.up,
                      onDismissed: (_) => _removeRecentScan(query),
                      child: ActionChip(
                        label: Text(query),
                        onPressed: () => _onRecentScanTap(query),
                      ),
                    );
                  }).toList(),
                ),
              ],
              if (_searched && _results.isEmpty)
                const EmptyStateWidget(
                  icon: Icons.search_off_rounded,
                  title: 'No Products Found',
                  subtitle: 'Try another barcode or name.',
                ),
              if (_results.isNotEmpty) ...[
                const SizedBox(height: 20),
                Text(
                  _results.length == 1
                      ? '1 product found'
                      : '${_results.length} products found',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 10),
                for (final (i, product) in _results.indexed)
                  FadeSlideIn(
                    index: i,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: RecordCard(
                        leading: ProductAvatar.of(product),
                        title: product.name,
                        subtitle: [
                          if (product.categoryName.isNotEmpty)
                            product.categoryName,
                          if (product.barcode.isNotEmpty)
                            'barcode ${product.barcode}',
                          // Without it "30 pcs, out of stock" makes no sense.
                          if (product.heldQuantity > 0)
                            '${product.formatQuantity(product.heldQuantity)} '
                                'kept aside',
                        ].join(', '),
                        amount: product.formatQuantity(product.quantity),
                        amountColor: product.stockLevel.color(context),
                        note: product.stockLevel.label,
                        onTap: () => context.pushAppRoute(
                          AppRoutes.productDetail,
                          extra: product,
                        ),
                      ),
                    ),
                  ),
              ],
            ],
          );
        },
      ),
    );
  }
}

/// Animated viewfinder overlay for the camera scanning mode.
class _ViewfinderOverlay extends StatefulWidget {
  const _ViewfinderOverlay();

  @override
  State<_ViewfinderOverlay> createState() => _ViewfinderOverlayState();
}

class _ViewfinderOverlayState extends State<_ViewfinderOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Static reticle under reduce-motion; gentle sweep otherwise.
    if (reduceMotion(context)) {
      _anim.stop();
      _anim.value = 0.5;
    } else if (!_anim.isAnimating) {
      _anim.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final scanArea = math.min(size.width, size.height) * 0.65;

    if (reduceMotion(context)) {
      return Center(
        child: CustomPaint(
          size: Size(scanArea, scanArea),
          painter: _ViewfinderPainter(cornerOpacity: 0.85, scanPos: 0.5),
        ),
      );
    }

    return Center(
      child: AnimatedBuilder(
        animation: _anim,
        builder: (context, child) {
          return CustomPaint(
            size: Size(scanArea, scanArea),
            painter: _ViewfinderPainter(
              cornerOpacity: 0.5 + (_anim.value * 0.45),
              scanPos: _anim.value,
            ),
          );
        },
      ),
    );
  }
}

class _ViewfinderPainter extends CustomPainter {
  final double cornerOpacity;

  /// Vertical position of the scan line within the reticle (0 = top, 1 = bottom).
  final double scanPos;

  _ViewfinderPainter({required this.cornerOpacity, required this.scanPos});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: cornerOpacity)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;

    const cornerLen = 28.0;
    const r = 14.0;

    // Clear of the round corners at both ends of its way.
    const inset = 14.0;
    final y = scanPos.clamp(0.0, 1.0) * size.height;
    canvas.drawLine(
      Offset(inset, y),
      Offset(size.width - inset, y),
      Paint()
        ..color = AppTheme.primaryLight
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round,
    );

    // Top-left corner
    canvas.drawPath(
      Path()
        ..moveTo(0, cornerLen)
        ..lineTo(0, r)
        ..quadraticBezierTo(0, 0, r, 0)
        ..lineTo(cornerLen, 0),
      paint,
    );

    // Top-right corner
    canvas.drawPath(
      Path()
        ..moveTo(size.width - cornerLen, 0)
        ..lineTo(size.width - r, 0)
        ..quadraticBezierTo(size.width, 0, size.width, r)
        ..lineTo(size.width, cornerLen),
      paint,
    );

    // Bottom-left corner
    canvas.drawPath(
      Path()
        ..moveTo(0, size.height - cornerLen)
        ..lineTo(0, size.height - r)
        ..quadraticBezierTo(0, size.height, r, size.height)
        ..lineTo(cornerLen, size.height),
      paint,
    );

    // Bottom-right corner
    canvas.drawPath(
      Path()
        ..moveTo(size.width - cornerLen, size.height)
        ..lineTo(size.width - r, size.height)
        ..quadraticBezierTo(
          size.width,
          size.height,
          size.width,
          size.height - r,
        )
        ..lineTo(size.width, size.height - cornerLen),
      paint,
    );
  }

  @override
  bool shouldRepaint(_ViewfinderPainter old) =>
      old.cornerOpacity != cornerOpacity || old.scanPos != scanPos;
}
