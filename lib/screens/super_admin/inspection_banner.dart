import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/theme.dart';
import '../../models/company_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/super_admin_provider.dart';
import '../../utils/responsive.dart';

/// Enters [company] as a read-only observer and returns to the app shell.
///
/// Two pieces of state move together: the console records the inspection (and
/// audits it), and AuthProvider swaps in a synthetic view-only user bound to
/// that workspace. `app.dart` reads the first to decide what to render and the
/// second to decide which company to bind providers to.
void enterWorkspaceInspection(BuildContext context, CompanyModel company) {
  context.read<AuthProvider>().beginInspection(
    companyId: company.id,
    companyName: company.displayName,
  );
  context.read<SuperAdminProvider>().enterWorkspace(company);
}

void exitWorkspaceInspection(BuildContext context) {
  context.read<SuperAdminProvider>().exitWorkspace();
  context.read<AuthProvider>().endInspection();
}

/// A persistent strip shown above the whole app while inspecting a workspace.
///
/// Sits in the MaterialApp builder so it cannot be navigated away from — a
/// platform admin must never lose track of whose data they are looking at.
class InspectionBanner extends StatelessWidget {
  const InspectionBanner({
    super.key,
    required this.child,
    required this.navigatorKey,
  });

  final Widget child;

  /// The app's navigator, which [child] is. The banner sits above it, so
  /// `Navigator.of(context)` finds nothing here: it threw, and "Return to
  /// console" never got as far as ending the inspection.
  final GlobalKey<NavigatorState> navigatorKey;

  @override
  Widget build(BuildContext context) {
    final superAdmin = context.watch<SuperAdminProvider>();
    final inspecting = superAdmin.isSuperAdmin && superAdmin.isInspecting;

    return Column(
      children: [
        if (inspecting)
          _Strip(
            companyName: superAdmin.inspectCompanyName ?? '',
            onLeave: () {
              // Pop back to the root so the console is not rendered underneath
              // a stack of the tenant's routes.
              navigatorKey.currentState?.popUntil((route) => route.isFirst);
              exitWorkspaceInspection(context);
            },
          ),
        // The app keeps this one place in the tree whether or not the banner
        // shows, so starting or ending an inspection never moves it.
        //
        // A semantics container of its own: every page route blocks the
        // semantics of whatever was painted before it in its container, which
        // took the banner, "Return to console" included, out of the
        // accessibility tree.
        Expanded(
          key: const ValueKey('inspected-app'),
          child: Semantics(container: true, child: child),
        ),
      ],
    );
  }
}

/// Whose company it is, that nothing can be changed, and the way out.
class _Strip extends StatelessWidget {
  const _Strip({required this.companyName, required this.onLeave});

  final String companyName;
  final VoidCallback onLeave;

  @override
  Widget build(BuildContext context) {
    final ink = AppTheme.onWarning(context);
    final words = Row(
      children: [
        Icon(Icons.visibility_rounded, size: 20, color: ink),
        const SizedBox(width: 10),
        Expanded(
          child: MergeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Inside $companyName',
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
                  'You can only look.',
                  style: TextStyle(fontSize: 12.5, height: 1.3, color: ink),
                ),
              ],
            ),
          ),
        ),
      ],
    );
    final leave = TextButton(
      style: TextButton.styleFrom(
        foregroundColor: ink,
        // Not `compact`: that shrank the only way out of inspection mode below
        // the 44px minimum touch target.
        minimumSize: const Size(
          Responsive.minTouchTargetSize,
          Responsive.minTouchTargetSize,
        ),
      ),
      onPressed: onLeave,
      child: const Text('Return to console'),
    );
    return Material(
      color: AppTheme.warning(context),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
          child: LayoutBuilder(
            builder: (context, box) =>
                box.maxWidth < MediaQuery.textScalerOf(context).scale(330)
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [const SizedBox(height: 4), words, leave],
                  )
                : Row(
                    children: [
                      Expanded(child: words),
                      leave,
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
