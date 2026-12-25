import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/role_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/role_provider.dart';
import '../../utils/responsive.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/shimmer_loading.dart';
import '../settings/settings_page_shell.dart';
import 'job_card.dart';

/// What people do in this shop, as pictures. A job opens the same rooms for
/// everybody who has it, so it is changed once for all of them.
class JobsScreen extends StatelessWidget {
  const JobsScreen({super.key});

  @override
  Widget build(BuildContext context) => PermissionGate(
    permission: AppPermissions.manageRoles,
    featureName: 'the jobs',
    child: Builder(
      builder: (context) {
        final provider = context.watch<RoleProvider>();
        final companyId =
            context.watch<AuthProvider>().currentUser?.companyId ?? '';
        final roles = {for (final role in provider.roles) role.id: role};
        final side = Responsive.horizontalPadding(context);
        return AppScreenScaffold(
          icon: Icons.badge_rounded,
          title: 'What people do',
          constrainWidth: false,
          maxWidth: settingsWidth,
          isLoading: provider.isLoading && roles.isEmpty,
          shimmerLayout: ShimmerLayout.listTile,
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => Navigator.pushNamed(context, AppRoutes.roleEditor),
            icon: const Icon(Icons.add_rounded),
            label: const Text('New job'),
          ),
          body: PageWidth(
            width: FormSides.fitsIn(context)
                ? settingsWidth
                : Responsive.formMaxWidth(context),
            child: ListView(
              padding: EdgeInsets.fromLTRB(side, 4, side, 96),
              children: [
                Text(
                  'A job opens the same rooms for everybody who has it. Tap one '
                  'to look at it or change it.',
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.45,
                    color: AppTheme.textSec(context),
                  ),
                ),
                const SizedBox(height: 14),
                JobGrid(
                  children: [
                    for (final job in [
                      ...JobChoice.of(provider.roles, companyId),
                      JobChoice.secondOwner,
                    ])
                      JobCard(
                        job: job,
                        onTap: () => Navigator.pushNamed(
                          context,
                          AppRoutes.roleEditor,
                          // One that nobody has yet is made when it is saved.
                          arguments: roles[job.roleId] ?? job.newRole ?? _full,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    ),
  );

  static RoleModel get _full => RoleModel.defaultRoles(
    '',
  ).firstWhere((role) => role.id == RoleModel.adminRoleId);
}
