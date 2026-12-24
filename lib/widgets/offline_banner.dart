import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:provider/provider.dart';
import '../providers/connectivity_provider.dart';
import '../services/offline_queue_service.dart';
import '../config/motion.dart';
import '../config/theme.dart';
import 'animations.dart';

class OfflineBanner extends StatelessWidget {
  const OfflineBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final isOffline = context.select<ConnectivityProvider, bool>(
      (p) => p.isOffline,
    );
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
                    final queued = snap.data?.length ?? 0;
                    final label = queued > 0
                        ? 'No internet. $queued ${queued == 1 ? 'bill' : 'bills'} '
                              'will be sent when it is back'
                        : 'No internet. You can still look and sell';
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
