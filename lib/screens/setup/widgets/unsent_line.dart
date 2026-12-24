import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../services/unsent_changes.dart';

/// Said while answers wait for the internet, so that nobody thinks they are
/// lost, or that the app has stopped. Takes no room when there is nothing to
/// say.
class UnsentLine extends StatelessWidget {
  const UnsentLine({super.key, this.padding = EdgeInsets.zero});

  /// Around the line, only while it shows.
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
    valueListenable: UnsentChanges.instance,
    builder: (context, count, _) => count == 0
        ? const SizedBox.shrink()
        : Semantics(
            liveRegion: true,
            child: Padding(
              padding: padding,
              child: Row(
                children: [
                  Icon(
                    Icons.cloud_off_rounded,
                    size: 20,
                    color: AppTheme.warning(context),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'No internet now. I keep this here and save it when it '
                      'is back.',
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.35,
                        color: AppTheme.textPri(context),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
  );
}

/// The same at the bottom of a page.
class UnsentBar extends StatelessWidget {
  const UnsentBar({super.key});

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: AppTheme.surface(context),
    child: const SafeArea(
      top: false,
      child: UnsentLine(padding: EdgeInsets.fromLTRB(20, 12, 20, 12)),
    ),
  );
}
