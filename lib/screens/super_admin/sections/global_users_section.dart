import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/theme.dart';
import '../../../providers/super_admin_provider.dart';
import '../../../utils/responsive.dart';
import '../../../widgets/brand/toy_block.dart';
import '../../../widgets/record_card.dart';
import '../console_widgets.dart';

/// Every user on the platform, across every company.
///
/// This list is the one the console could never show. Users live in the root
/// `/users` collection, which the `companies/{id}/{document=**}` grant cannot
/// reach, so the query was denied and — with no error path — rendered as a
/// permanent spinner. It needs the platform-admin branch on `/users` in
/// firestore.rules to return anything at all.
class GlobalUsersSection extends StatefulWidget {
  const GlobalUsersSection({super.key});

  @override
  State<GlobalUsersSection> createState() => _GlobalUsersSectionState();
}

class _GlobalUsersSectionState extends State<GlobalUsersSection> {
  String _query = '';
  String? _roleFilter;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        context.read<SuperAdminProvider>().startWatchingGlobalUsers();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<SuperAdminProvider>();
    final all = provider.globalUsers;

    final roles =
        all
            .map((u) => (u['role'] as String? ?? '').trim())
            .where((r) => r.isNotEmpty)
            .toSet()
            .toList()
          ..sort();

    final q = _query.toLowerCase();
    final visible = all.where((u) {
      if (_roleFilter != null && u['role'] != _roleFilter) return false;
      if (q.isEmpty) return true;
      return [
        u['name'],
        u['email'],
        u['id'],
        u['uid'],
        u['companyName'],
        u['companyId'],
      ].any((v) => (v as String? ?? '').toLowerCase().contains(q));
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ConsoleSearch<void>(
          hint: 'Search users',
          wideHint: 'Search by name, email, company or id',
          onChanged: (v) => setState(() => _query = v),
          trailing: [
            ConsoleCopyButton(
              onPressed: () => copyRowsAsTsv(
                context,
                headers: const [
                  'Name',
                  'Email',
                  'Uid',
                  'Role',
                  'Company',
                  'Company id',
                ],
                rows: [
                  for (final u in visible)
                    [
                      u['name']?.toString() ?? '',
                      u['email']?.toString() ?? '',
                      u['id']?.toString() ?? '',
                      u['role']?.toString() ?? '',
                      u['companyName']?.toString() ?? '',
                      u['companyId']?.toString() ?? '',
                    ],
                ],
              ),
            ),
          ],
          chips: [
            [
              ChoiceChip(
                label: Text('All (${all.length})'),
                selected: _roleFilter == null,
                onSelected: (_) => setState(() => _roleFilter = null),
              ),
              for (final role in roles)
                ChoiceChip(
                  label: Text(
                    '${plainWords(role)} '
                    '(${all.where((u) => u['role'] == role).length})',
                  ),
                  selected: _roleFilter == role,
                  onSelected: (_) => setState(
                    () => _roleFilter = _roleFilter == role ? null : role,
                  ),
                ),
            ],
          ],
        ),
        // The list is capped, so say so rather than letting it read as the
        // whole platform — several health checks depend on knowing this.
        if (provider.globalUsersTruncated)
          Padding(
            padding: EdgeInsets.fromLTRB(
              Responsive.horizontalPadding(context),
              8,
              Responsive.horizontalPadding(context),
              0,
            ),
            child: ConsoleNote(
              'Only the ${consoleNumber(SuperAdminProvider.globalUsersLimit)} '
              'newest users are here. Older accounts are not in this list.',
              icon: Icons.info_outline_rounded,
              color: AppTheme.infoColor,
            ),
          ),
        Expanded(
          child: ConsoleListState(
            isLoading: provider.globalUsersLoading,
            error: provider.globalUsersError,
            isEmpty: visible.isEmpty,
            emptyIcon: Icons.people_alt_rounded,
            emptyTitle: all.isEmpty ? 'No users found' : 'Nothing found',
            emptySubtitle: all.isEmpty
                ? 'The server sent no users. If there are companies, check '
                      'that the rule that lets platform admins read /users is '
                      'deployed.'
                : 'You can search by name, email, company or id. Or choose '
                      'another role.',
            onRetry: provider.retryGlobalUsers,
            child: ConsoleRecords(
              said: '${howMany(visible.length, 'user', 'users')}, newest first',
              count: visible.length,
              card: (context, i) => _UserCard(visible[i]),
            ),
          ),
        ),
      ],
    );
  }
}

class _UserCard extends StatelessWidget {
  const _UserCard(this.user);

  final Map<String, dynamic> user;

  @override
  Widget build(BuildContext context) {
    final name = (user['name'] as String? ?? '').trim();
    final display = name.isEmpty ? 'No name' : name;
    final email = (user['email'] as String? ?? '').trim();
    final companyName = (user['companyName'] as String? ?? '').trim();
    final company = companyName.isNotEmpty
        ? companyName
        : (user['companyId'] as String? ?? '').trim().isEmpty
        ? 'No company'
        : 'Company name not known';
    final role = (user['role'] as String? ?? '').trim();
    final memberships = user['companyMemberships'];
    final more = memberships is List && memberships.length > 1
        ? ', in ${companiesInWords(memberships.length)}'
        : '';

    return ConsoleDocTile(
      data: user,
      leading: LetterBlock(personNameOf(user) ?? ''),
      title: display,
      subtitle: email,
      below: '$company$more',
      sheetTitle: display,
      badges: [
        if (role.isNotEmpty)
          StatusBadge(plainWords(role), color: AppTheme.primaryColor),
      ],
    );
  }
}
