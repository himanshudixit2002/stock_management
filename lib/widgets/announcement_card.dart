import 'package:flutter/material.dart';

import '../config/theme.dart';
import '../models/announcement_model.dart';
import 'brand/toy_block.dart';
import 'glass_panel.dart';

/// Something the platform tells a shop, as its people see it on Home.
class AnnouncementCard extends StatelessWidget {
  const AnnouncementCard({
    super.key,
    required this.message,
    this.onPutAway,
    this.action,
  });

  final Announcement message;

  /// Buttons under the words.
  final Widget? action;

  /// Null for one that cannot be put away.
  final VoidCallback? onPutAway;

  static (IconData, Color) lookOf(AnnouncementTone tone) => switch (tone) {
    AnnouncementTone.info => (Icons.campaign_rounded, AppTheme.primaryColor),
    AnnouncementTone.good => (Icons.celebration_rounded, AppTheme.successColor),
    AnnouncementTone.important => (
      Icons.priority_high_rounded,
      AppTheme.dangerColor,
    ),
  };

  @override
  Widget build(BuildContext context) {
    final (icon, color) = lookOf(message.tone);
    return Semantics(
      container: true,
      child: GlassPanel(
        useContentVariant: true,
        child: Padding(
          padding: EdgeInsets.fromLTRB(14, 12, onPutAway == null ? 14 : 4, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ToyBlock(icon: icon, color: color),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      message.title,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    if (message.text.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          message.text,
                          style: TextStyle(
                            fontSize: 13.5,
                            height: 1.45,
                            color: AppTheme.textSec(context),
                          ),
                        ),
                      ),
                    ?action,
                  ],
                ),
              ),
              if (onPutAway case final onPutAway?)
                IconButton(
                  tooltip: 'Close this message',
                  onPressed: onPutAway,
                  icon: const Icon(Icons.close_rounded, size: 20),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
