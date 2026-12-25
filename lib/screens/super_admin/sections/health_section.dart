import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/theme.dart';
import '../../../models/company_model.dart';
import '../../../providers/super_admin_provider.dart';
import '../../../widgets/brand/toy_block.dart';
import '../../../widgets/brand/toy_elephant.dart';
import '../../../widgets/empty_state_widget.dart';
import '../../../widgets/glass_panel.dart';
import '../../../widgets/shimmer_loading.dart';
import '../console_widgets.dart';

/// Data-integrity checks across the estate.
///
/// Everything here is computed from the company list and the global user list
/// already in memory — no extra reads — so it is cheap enough to leave running.
class HealthSection extends StatefulWidget {
  const HealthSection({super.key});

  @override
  State<HealthSection> createState() => _HealthSectionState();
}

class _HealthSectionState extends State<HealthSection> {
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
    final companies = provider.companies;
    final users = provider.globalUsers;

    // Everything below reads as a clean bill of health when the lists are
    // simply empty, so wait until they have arrived.
    if (provider.isLoading || provider.globalUsersLoading) {
      return const ShimmerLoading(layout: ShimmerLayout.detail);
    }
    // And without the companies every user seems to have lost theirs.
    if (companies.isEmpty && provider.errorMessage != null) {
      return EmptyStateWidget(
        icon: Icons.cloud_off_rounded,
        title: 'This did not load',
        subtitle: provider.errorMessage,
        buttonText: 'Try again',
        onButtonPressed: () => loadCompaniesAgain(provider),
      );
    }

    final checks = _checksOf(provider);
    final found = checks.fold<int>(0, (sum, c) => sum + c.items.length);
    final notRun = checks.where((c) => c.notRun != null).length;

    return ConsolePageList(
      maxWidth: 760,
      children: [
        _Summary(
          found: found,
          notRun: notRun,
          companies: companies.length,
          users: users.length,
        ),
        const ConsoleSectionTitle(title: 'What was checked'),
        GlassPanel(
          useContentVariant: true,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(AppTheme.radiusLG),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, check) in checks.indexed) ...[
                  // From where the words begin, past the picture.
                  if (i > 0) const Divider(indent: 52),
                  _CheckRow(check, key: ValueKey(check.title)),
                ],
              ],
            ),
          ),
        ),
        const ConsoleSectionTitle(title: 'What was counted'),
        GlassPanel(
          useContentVariant: true,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'The counts of ${consoleNumber(provider.statsLoadedCount)} of '
                '${companiesInWords(companies.length)} are here, and '
                '${howMany(users.length, 'user', 'users')}.',
                style: consoleQuiet(context),
              ),
              const SizedBox(height: 14),
              OutlinedButton.icon(
                // reloadAllStats, not loadAllStats: the latter skips anything
                // already cached, which made this button inert.
                onPressed: provider.reloadAllStats,
                icon: const Icon(Icons.refresh_rounded, size: 20),
                label: const Text('Count everything again'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  static List<_Check> _checksOf(SuperAdminProvider provider) {
    final companies = provider.companies;
    final users = provider.globalUsers;
    final companyIds = companies.map((c) => c.id).toSet();

    // Without the users nothing can be said about them. "Nothing found" would
    // be a false all-clear.
    final noUsers = provider.globalUsersError == null
        ? null
        : 'Not checked. ${provider.globalUsersError}';
    // One check is only sound against the *whole* user list. Past the cap,
    // "this owner has no user document" really means "their document is on a
    // page we never read", so the check is withheld rather than guessed at.
    final usersComplete = !provider.globalUsersTruncated;

    // A user whose companyId names a company that no longer exists. They reach
    // a shell bound to nothing, which reads as an app that will not load.
    final orphaned = users.where((u) {
      final companyId = (u['companyId'] as String? ?? '').trim();
      return companyId.isNotEmpty && !companyIds.contains(companyId);
    });

    // Users with no companyId at all — a registration that never completed.
    final unbound = users.where(
      (u) => (u['companyId'] as String? ?? '').trim().isEmpty,
    );

    // Two companies advertising the same join code: whoever redeems it lands in
    // whichever one joinCodeIndex happens to point at.
    final byCode = <String, List<CompanyModel>>{};
    for (final c in companies) {
      final code = c.permanentJoinCode.trim();
      if (code.isEmpty) continue;
      byCode.putIfAbsent(code, () => []).add(c);
    }
    final duplicateCodes = byCode.entries.where((e) => e.value.length > 1);

    // A company whose owner has no user document at all.
    final userIds = users.map((u) => u['id'] as String? ?? '').toSet();
    final ownerless = users.isEmpty || !usersComplete
        ? const <CompanyModel>[]
        : companies
              .where(
                (c) => c.adminUid.isNotEmpty && !userIds.contains(c.adminUid),
              )
              .toList();

    return [
      _Check(
        title: 'Users of a company that is gone',
        detail:
            'Their company does not exist any more, so the app opens with '
            'nothing in it.',
        items: [
          for (final u in orphaned)
            '${u['email'] ?? u['id']}, company id ${u['companyId']}',
        ],
        notRun: noUsers,
      ),
      _Check(
        title: 'Users without a company',
        detail:
            'They are in no company. They never joined one, or were taken out.',
        items: [for (final u in unbound) '${u['email'] ?? u['id']}'],
        notRun: noUsers,
      ),
      _Check(
        title: 'Two companies with one code',
        detail: 'Whoever uses the code gets into only one of them.',
        items: [
          for (final entry in duplicateCodes)
            '${entry.key}: '
                '${entry.value.map((c) => c.displayName).join(', ')}',
        ],
      ),
      _Check(
        title: 'Companies without an owner',
        detail: 'The user who owns it does not exist, so nobody can manage it.',
        items: [
          for (final c in ownerless) '${c.displayName}, owner id ${c.adminUid}',
        ],
        notRun:
            noUsers ??
            (usersComplete
                ? null
                : 'Not checked. Only the '
                      '${consoleNumber(SuperAdminProvider.globalUsersLimit)} '
                      'newest users are read, so an older owner would be shown '
                      'here by mistake.'),
      ),
      _Check(
        title: 'Deleted, but the data is still here',
        detail:
            'Bring them back, or delete them forever. Both are on the page of '
            'the company.',
        items: [
          for (final c in companies)
            if (c.isDeleted) c.displayName,
        ],
      ),
    ];
  }
}

/// One thing that was looked for.
class _Check {
  const _Check({
    required this.title,
    required this.detail,
    required this.items,
    this.notRun,
  });

  final String title;

  /// What it means when something is found.
  final String detail;
  final List<String> items;

  /// Why it could not be checked soundly. It is then neither good nor bad, and
  /// a tick would be a false all-clear.
  final String? notRun;
}

class _Summary extends StatelessWidget {
  const _Summary({
    required this.found,
    required this.notRun,
    required this.companies,
    required this.users,
  });

  final int found;

  /// How many checks could not run.
  final int notRun;
  final int companies;
  final int users;

  @override
  Widget build(BuildContext context) {
    final clean = found == 0 && notRun == 0;
    return GlassPanel(
      useContentVariant: true,
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          if (clean)
            const ToyElephant(width: 92, happy: true)
          else
            ToyBlock(
              icon: found > 0
                  ? Icons.priority_high_rounded
                  : Icons.question_mark_rounded,
              color: found > 0 ? AppTheme.warningColor : AppTheme.infoColor,
              size: 52,
            ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  container: true,
                  header: true,
                  child: Text(
                    found > 0
                        ? '${howMany(found, 'problem', 'problems')} found'
                        : clean
                        ? 'No problems found'
                        : 'Nothing found so far',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  [
                    'Checked ${companiesInWords(companies)} and '
                        '${howMany(users, 'user', 'users')}.',
                    if (notRun > 0)
                      '${howMany(notRun, 'check', 'checks')} could not run.',
                  ].join(' '),
                  style: consoleQuiet(context).copyWith(fontSize: 14),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CheckRow extends StatelessWidget {
  const _CheckRow(this.check, {super.key});

  final _Check check;

  @override
  Widget build(BuildContext context) {
    final notRun = check.notRun;
    final clean = check.items.isEmpty;
    final (icon, color) = notRun != null
        ? (Icons.help_rounded, AppTheme.textTer(context))
        : clean
        ? (Icons.check_circle_rounded, AppTheme.success(context))
        : (Icons.error_rounded, AppTheme.warning(context));

    return ConsoleRow(
      leading: Icon(icon, size: 24, color: color),
      title: check.title,
      detail: notRun ?? (clean ? 'Nothing found.' : check.detail),
      trailing: notRun != null || clean
          ? null
          : Text(
              consoleNumber(check.items.length),
              semanticsLabel: '${check.items.length} found',
              style: AppTheme.display(20, color: color),
            ),
      more: notRun != null || clean
          ? null
          : Padding(
              // Under the words, past the picture.
              padding: const EdgeInsets.only(left: 36),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [
                  for (final item in check.items)
                    SelectableText(
                      item,
                      style: consoleQuiet(
                        context,
                      ).copyWith(color: AppTheme.textPri(context)),
                    ),
                ],
              ),
            ),
    );
  }
}
