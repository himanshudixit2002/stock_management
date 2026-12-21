import 'package:flutter/material.dart';

import '../config/theme.dart';
import '../utils/responsive.dart';
import 'shimmer_loading.dart';

/// Shows a sleek skeleton placeholder while a `deferred` library downloads,
/// then builds the screen.
///
/// Used by every deferred route so heavy, rarely-opened screens (Excel import,
/// the barcode scanner, POS, the AI assistant, reports) stay out of the initial
/// bundle. Lives here rather than in the router so non-route callers — the
/// Ask-AI launcher, the reports export sheet — can reuse it.
class DeferredScreenLoader extends StatelessWidget {
  final Future<void> future;
  final WidgetBuilder builder;
  final VoidCallback? onRetry;
  const DeferredScreenLoader({
    super.key,
    required this.future,
    required this.builder,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<void>(
      future: future,
      builder: (ctx, snap) {
        if (snap.hasError) {
          debugPrint('DeferredScreenLoader failed: ${snap.error}');
          return Scaffold(
            backgroundColor: AppTheme.bg(ctx),
            appBar: AppBar(),
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.error_outline_rounded,
                      size: 48,
                      color: AppTheme.danger(ctx),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Could not load this screen',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textPri(ctx),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'If the app was just updated, refresh the page and try again.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AppTheme.textSec(ctx)),
                    ),
                    if (onRetry != null) ...[
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: onRetry,
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: const Text('Retry'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        }
        if (snap.connectionState != ConnectionState.done) {
          return Scaffold(
            backgroundColor: AppTheme.bg(ctx),
            appBar: AppBar(backgroundColor: Colors.transparent),
            body: Container(
              decoration: BoxDecoration(gradient: AppTheme.scaffoldGrad(ctx)),
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: Responsive.contentMaxWidth(ctx),
                  ),
                  child: const SingleChildScrollView(
                    physics: NeverScrollableScrollPhysics(),
                    child: ShimmerLoading(
                      itemCount: 3,
                      layout: ShimmerLayout.detail,
                    ),
                  ),
                ),
              ),
            ),
          );
        }
        return builder(ctx);
      },
    );
  }
}

/// Stateful wrapper around [DeferredScreenLoader] that calls [loadLibrary] once
/// and wires a working Retry button when a deferred chunk fails to download.
class DeferredLibraryLoader extends StatefulWidget {
  final Future<void> Function() loadLibrary;
  final WidgetBuilder builder;

  const DeferredLibraryLoader({
    super.key,
    required this.loadLibrary,
    required this.builder,
  });

  @override
  State<DeferredLibraryLoader> createState() => _DeferredLibraryLoaderState();
}

class _DeferredLibraryLoaderState extends State<DeferredLibraryLoader> {
  late Future<void> _future = widget.loadLibrary();

  void _retry() {
    setState(() {
      _future = widget.loadLibrary();
    });
  }

  @override
  Widget build(BuildContext context) {
    return DeferredScreenLoader(
      future: _future,
      builder: widget.builder,
      onRetry: _retry,
    );
  }
}
