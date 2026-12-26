import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/theme.dart';
import '../../providers/auth_provider.dart';
import '../../providers/super_admin_provider.dart';
import '../../utils/dialogs.dart';
import '../../utils/responsive.dart';

/// A strip above the whole app while a super admin is inside a company.
///
/// Sits in the MaterialApp builder so it cannot be navigated away from: whoever
/// is inside must never lose track of whose shop it is, and whether what they
/// press counts.
class InspectionBanner extends StatefulWidget {
  const InspectionBanner({
    super.key,
    required this.child,
    required this.navigatorKey,
  });

  final Widget child;

  /// The app's navigator, which [child] is. The banner sits above it, so
  /// `Navigator.of(context)` finds nothing here: it threw, and the way back
  /// never got as far as ending the inspection.
  final GlobalKey<NavigatorState> navigatorKey;

  @override
  State<InspectionBanner> createState() => _InspectionBannerState();
}

class _InspectionBannerState extends State<InspectionBanner> {
  bool _wasInside = false;
  bool _opening = false;

  /// Says it when the time is over, also while nobody presses anything.
  Timer? _whenItCloses;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final admin = Provider.of<SuperAdminProvider>(context);
    final until = admin.doorOpenUntil;
    _whenItCloses?.cancel();
    _whenItCloses = until == null
        ? null
        : Timer(until.difference(DateTime.now()), () => setState(() {}));
    final inside = admin.isSuperAdmin && admin.isInspecting;
    if (_wasInside && !inside) {
      // Not only by the way back: somebody can take super admin away meanwhile.
      WidgetsBinding.instance.addPostFrameCallback((_) => _endInspection());
    }
    _wasInside = inside;
  }

  @override
  void dispose() {
    _whenItCloses?.cancel();
    super.dispose();
  }

  /// Back to the first page, so that the console is not drawn underneath a stack
  /// of the company's pages.
  void _endInspection() {
    if (!mounted) return;
    widget.navigatorKey.currentState?.popUntil((route) => route.isFirst);
    context.read<AuthProvider>().endInspection();
  }

  /// Why nothing is saved any more in the company somebody works in, or null
  /// while it is.
  static String? _whyShut(SuperAdminProvider admin) {
    if (!admin.isWorkingInside) return null;
    if (!admin.mayChange) return 'You may only look now.';
    if (admin.doorOpenUntil != null) return null;
    return switch (admin.door) {
      null => 'You left it in another tab.',
      final door when door.companyId != admin.inspectCompanyId =>
        'You went into another company in another tab.',
      _ => 'The time is over.',
    };
  }

  Future<void> _openAgain(SuperAdminProvider admin) async {
    setState(() => _opening = true);
    final open = await admin.openDoorAgain();
    if (!mounted) return;
    setState(() => _opening = false);
    if (!open) {
      showErrorSnackBar(
        context,
        admin.errorMessage ?? 'That did not work. Try again.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final admin = context.watch<SuperAdminProvider>();
    return Column(
      children: [
        if (admin.isSuperAdmin && admin.isInspecting)
          _Strip(
            companyName: admin.inspectCompanyName ?? '',
            works: admin.isWorkingInside,
            shut: _whyShut(admin),
            onOpen: _opening || !admin.mayChange
                ? null
                : () => _openAgain(admin),
            onLeave: () {
              _endInspection();
              admin.leaveCompany();
            },
          ),
        // The app keeps this one place in the tree whether or not the banner
        // shows, so starting or ending an inspection never moves it.
        //
        // A semantics container of its own: every page route blocks the
        // semantics of whatever was painted before it in its container, which
        // took the banner, with the way back, out of the accessibility tree.
        Expanded(
          key: const ValueKey('inspected-app'),
          child: Semantics(container: true, child: widget.child),
        ),
      ],
    );
  }
}

/// Whose company it is, whether one can change things, and the way out.
class _Strip extends StatelessWidget {
  const _Strip({
    required this.companyName,
    required this.works,
    required this.shut,
    required this.onOpen,
    required this.onLeave,
  });

  final String companyName;

  /// What is done here counts. Else one can only look.
  final bool works;

  /// Why it does not count any more. Null while it does.
  final String? shut;
  final VoidCallback? onOpen;
  final VoidCallback onLeave;

  @override
  Widget build(BuildContext context) {
    final shut = this.shut;
    // Grounds that cannot be mixed up: calm for looking, loud for working, red
    // when the work is not saved.
    final (ground, ink, icon) = shut != null
        ? (AppTheme.dangerColor, Colors.white, Icons.lock_rounded)
        : works
        ? (
            AppTheme.warning(context),
            AppTheme.onWarning(context),
            Icons.handyman_rounded,
          )
        : (AppTheme.peacock, Colors.white, Icons.visibility_rounded);
    final words = Row(
      children: [
        Icon(icon, size: 20, color: ink),
        const SizedBox(width: 10),
        Expanded(
          child: MergeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  works && shut == null
                      ? 'You work inside $companyName'
                      : 'Inside $companyName',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.3,
                    fontWeight: FontWeight.w700,
                    color: ink,
                  ),
                ),
                // On a line of its own, where a long name cannot push it out.
                Text(
                  shut != null
                      ? '$shut Nothing is saved here now.'
                      : works
                      ? 'What you change is real.'
                      : 'You can only look.',
                  style: TextStyle(fontSize: 12.5, height: 1.3, color: ink),
                ),
              ],
            ),
          ),
        ),
      ],
    );
    final style = TextButton.styleFrom(
      foregroundColor: ink,
      disabledForegroundColor: ink.withValues(alpha: .6),
      // Not `compact`: that shrank the only way out below the 44px minimum
      // touch target.
      minimumSize: const Size(
        Responsive.minTouchTargetSize,
        Responsive.minTouchTargetSize,
      ),
    );
    final ways = Wrap(
      alignment: WrapAlignment.end,
      children: [
        if (shut != null)
          TextButton(
            style: style,
            onPressed: onOpen,
            child: const Text('Open it again'),
          ),
        TextButton(
          style: style,
          onPressed: onLeave,
          child: const Text('Back to super admin'),
        ),
      ],
    );
    return Material(
      color: ground,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
          child: LayoutBuilder(
            builder: (context, box) =>
                box.maxWidth <
                    MediaQuery.textScalerOf(
                      context,
                    ).scale(shut == null ? 330 : 560)
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [const SizedBox(height: 4), words, ways],
                  )
                : Row(
                    children: [
                      Expanded(child: words),
                      ways,
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
