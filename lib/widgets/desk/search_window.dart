import 'package:flutter/material.dart';

import '../../config/theme.dart';
import '../show_sheet.dart' show SheetInMiddle;

/// Search as a window over the page of a computer: type, Enter, there.
Route<void> searchWindow(RouteSettings settings, Widget search) =>
    RawDialogRoute<void>(
      settings: settings,
      barrierLabel: 'Close search',
      barrierColor: Colors.black.withValues(alpha: .45),
      transitionDuration: const Duration(milliseconds: 120),
      pageBuilder: (context, _, _) {
        final media = MediaQuery.of(context);
        final size = Size(
          720.0.clamp(0, media.size.width - 48),
          640.0.clamp(0, media.size.height - 100),
        );
        return Align(
          alignment: const Alignment(0, -.5),
          child: SizedBox.fromSize(
            size: size,
            child: Material(
              clipBehavior: Clip.antiAlias,
              elevation: 12,
              borderRadius: BorderRadius.circular(AppTheme.radiusXL),
              child: MediaQuery(
                data: media.copyWith(size: size),
                child: SheetInMiddle(child: search),
              ),
            ),
          ),
        );
      },
    );
