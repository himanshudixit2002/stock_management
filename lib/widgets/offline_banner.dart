import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:provider/provider.dart';
import '../providers/connectivity_provider.dart';
import '../providers/goods_in_provider.dart';
import '../providers/khata_provider.dart';
import '../providers/pos_sync_provider.dart';
import '../providers/transfer_order_provider.dart';
import '../services/offline_queue_service.dart';
import '../config/motion.dart';
import '../config/theme.dart';
import 'animations.dart';

/// What waits on this device, by its name: "2 bills and 1 delivery". Everything
/// used to be called a bill.
String waitingWords(Iterable<QueuedMutation> waiting) {
  String some(int n, String one, String more) => '$n ${n == 1 ? one : more}';
  final kinds = <String, int>{};
  for (final item in waiting) {
    kinds[item.operation] = (kinds[item.operation] ?? 0) + 1;
  }
  final words = [
    for (final MapEntry(key: kind, value: n) in kinds.entries)
      switch (kind) {
        PosSyncProvider.operation => some(n, 'bill', 'bills'),
        GoodsInProvider.operation => some(n, 'delivery', 'deliveries'),
        KhataProvider.operation => some(n, 'payment', 'payments'),
        TransferOrderProvider.operation => some(n, 'parcel', 'parcels'),
        _ => some(n, 'change', 'changes'),
      },
  ];
  return words.length < 2
      ? words.join()
      : '${words.take(words.length - 1).join(', ')} and ${words.last}';
}

class OfflineBanner extends StatelessWidget {
  const OfflineBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final isOffline = context.select<ConnectivityProvider, bool>(
      (p) => p.isOffline,
    );
    // What is made while the band stands there is counted too.
    context.watch<PosSyncProvider?>();
    context.watch<GoodsInProvider?>();
    context.watch<KhataProvider?>();
    context.watch<TransferOrderProvider?>();
    // Near-black on the amber, as everywhere else that fill is used: white on
    // it is about 3:1, short of what 13 px text needs.
    final fg = AppTheme.onWarning(context);
    // It sits above the Scaffold, and text with no Material above it is drawn
    // with yellow lines under it.
    final banner = Material(
      color: AppTheme.warningColor,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              PulsingDot(color: fg, size: 7),
              const SizedBox(width: 8),
              Icon(Icons.cloud_off_rounded, size: 16, color: fg),
              const SizedBox(width: 8),
              Expanded(
                child: FutureBuilder<List<QueuedMutation>>(
                  future: isOffline
                      ? OfflineQueueService().loadAll()
                      : Future.value(const []),
                  builder: (context, snap) {
                    final waiting = waitingWords(snap.data ?? const []);
                    final label = waiting.isEmpty
                        ? 'No internet. You can still look and sell'
                        : 'No internet. $waiting will be sent when it is back';
                    return Text(
                      label,
                      style: TextStyle(
                        color: fg,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return AnimatedSize(
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeInOut,
      child: !isOffline
          ? const SizedBox.shrink()
          : (reduceMotion(context)
                ? banner
                : banner
                      .animate()
                      .fadeIn(duration: const Duration(milliseconds: 250))
                      .moveY(
                        begin: -16,
                        end: 0,
                        duration: const Duration(milliseconds: 280),
                        curve: Curves.easeOut,
                      )),
    );
  }
}
