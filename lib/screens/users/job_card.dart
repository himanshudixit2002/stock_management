import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../config/shop_rooms.dart';
import '../../config/theme.dart';
import '../../models/role_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/role_provider.dart';
import '../../widgets/brand/shop_house.dart';

/// One thing somebody can be given to do, as a picture: a room, or the whole
/// house with its lights.
class JobChoice {
  const JobChoice({
    required this.roleId,
    required this.name,
    required this.line,
    this.room,
    this.rights = const {},
    this.newRole,
  });

  final String roleId;
  final String name;
  final String line;

  /// The room that stands for it. Null shows the house with the lights of
  /// [rights].
  final String? room;
  final Map<String, bool> rights;

  /// The role, when the shop does not have it yet.
  final RoleModel? newRole;

  /// It opens what is only the owner's: what goods cost and what they earn.
  bool get opensCupboard =>
      ShopRooms.cupboard.core.any((right) => rights[right] ?? false);

  /// Everything a shop with [roles] can give, the usual ones first, then those
  /// the owner made.
  static List<JobChoice> of(List<RoleModel> roles, String companyId) {
    final byId = {for (final role in roles) role.id: role};
    return [
      for (final job in ShopRooms.jobs)
        if ((byId[job.roleId] ?? job.roleIn(companyId)) case final role?)
          JobChoice(
            roleId: job.roleId,
            name: ShopRooms.nameOf(role.id, role.name),
            line: job.line,
            room: switch (job.roleId) {
              'job_counter' => 'counter',
              'job_godown' => 'godown',
              'job_accountant' => 'khata',
              RoleModel.viewerRoleId => 'looks',
              _ => null,
            },
            rights: role.permissions,
            newRole: byId.containsKey(job.roleId) ? null : role,
          ),
      for (final role in roles)
        if (!role.isSystem &&
            !role.isOwnKey &&
            ShopRooms.jobOf(role.id) == null)
          JobChoice(
            roleId: role.id,
            name: role.name,
            line: role.description,
            rights: role.permissions,
          ),
    ];
  }

  /// What whoever holds the phone can give. A helper who may add people, but not
  /// change the jobs, cannot bring one along that the shop does not have.
  static List<JobChoice> toGive(BuildContext context) {
    final me = context.watch<AuthProvider>().currentUser;
    final mayMake = me?.hasPermission(AppPermissions.manageRoles) ?? false;
    return [
      for (final job in of(
        context.watch<RoleProvider>().roles,
        me?.companyId ?? '',
      ))
        if (mayMake || job.newRole == null) job,
    ];
  }

  /// Everything the owner can do. No role of a helper, so it is not in [of].
  static final secondOwner = JobChoice(
    roleId: RoleModel.adminRoleId,
    name: ShopRooms.nameOf(RoleModel.adminRoleId, ''),
    line: 'Everything you can do. They sign in with an email.',
    rights: AppPermissions.allTrue(),
  );
}

/// A [JobChoice] to press.
class JobCard extends StatelessWidget {
  const JobCard({
    super.key,
    required this.job,
    required this.onTap,
    this.busy = false,
    this.chosen = false,
  });

  final JobChoice job;
  final VoidCallback? onTap;
  final bool busy;
  final bool chosen;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(AppTheme.radiusLG);
    return Semantics(
      button: true,
      selected: chosen,
      label: '${job.name}. ${job.line}',
      excludeSemantics: true,
      onTap: onTap,
      child: Opacity(
        opacity: onTap == null && !busy && !chosen ? .5 : 1,
        child: Material(
          color: AppTheme.surface(context),
          shape: RoundedRectangleBorder(
            borderRadius: radius,
            side: BorderSide(
              color: chosen
                  ? AppTheme.primary(context)
                  : AppTheme.dividerC(context),
              width: chosen ? 2 : 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // A lit room, by day and by night.
                Container(
                  height: 84,
                  color: const Color(0xFFFFEFCF),
                  alignment: Alignment.center,
                  child: busy
                      ? const SizedBox.square(
                          dimension: 26,
                          child: CircularProgressIndicator(
                            strokeWidth: 3,
                            color: AppTheme.peacock,
                          ),
                        )
                      : job.room == null
                      ? TinyHouse(
                          rooms: ShopRooms.all,
                          lightOf: (room) =>
                              ShopRooms.lightOf(room, job.rights),
                          scale: 1.3,
                        )
                      : RoomPicture(job.room!, width: 96),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 9, 12, 11),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        job.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppTheme.display(
                          16,
                          height: 1.2,
                          color: AppTheme.textPri(context),
                        ),
                      ),
                      if (job.line.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          job.line,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.35,
                            color: AppTheme.textSec(context),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Cards next to each other, as many as there is room for. Every row is as high
/// as its highest card.
class JobGrid extends StatelessWidget {
  const JobGrid({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final letters = MediaQuery.textScalerOf(context).scale(1);
      final across = (box.maxWidth / (158 * (letters > 1.5 ? 1.6 : 1)))
          .floor()
          .clamp(1, 4);
      return Column(
        children: [
          for (var at = 0; at < children.length; at += across)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 10,
                  children: [
                    for (var i = at; i < at + across; i++)
                      Expanded(
                        child: i < children.length
                            ? children[i]
                            : const SizedBox.shrink(),
                      ),
                  ],
                ),
              ),
            ),
        ],
      );
    },
  );
}
