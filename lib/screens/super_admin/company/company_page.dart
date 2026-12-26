import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/theme.dart';
import '../../../models/company_model.dart';
import '../../../models/company_plan_model.dart';
import '../../../providers/super_admin_provider.dart';
import '../../../utils/date_formats.dart';
import '../../../utils/desk.dart';
import '../../../utils/person_key.dart';
import '../../../widgets/app_list_row.dart';
import '../../../widgets/brand/toy_block.dart';
import '../../../widgets/record_card.dart';
import '../announcement_form.dart';
import '../company_filters.dart';
import '../console_data.dart';
import '../console_parts.dart';
import '../console_scope.dart';
import '../console_widgets.dart';
import 'company_actions.dart';
import 'company_data.dart';
import 'company_features.dart';
import 'company_people.dart';
import 'company_records.dart';
import 'company_settings.dart';

/// One company: how it is, who is in it, what it may use, what it has.
class CompanyPage extends StatefulWidget {
  const CompanyPage({
    super.key,
    required this.companyId,
    this.tab = CompanyTab.overview,
  });

  final String companyId;
  final CompanyTab tab;

  @override
  State<CompanyPage> createState() => _CompanyPageState();
}

class _CompanyPageState extends State<CompanyPage>
    with SingleTickerProviderStateMixin {
  late final ConsoleData _console = context.console;
  late final CompanyData _data = CompanyData(
    _console.admin.service,
    widget.companyId,
  );
  late final _tabs = TabController(
    length: CompanyTab.values.length,
    initialIndex: widget.tab.index,
    vsync: this,
  );

  CompanyStats? _counted;

  /// It made something, and was counted again. So what it has is counted here as well.
  void _onAdmin() {
    final now = _console.admin.statsFor(widget.companyId);
    final before = _counted;
    _counted = now;
    if (before != null && now != null && !identical(before, now)) {
      unawaited(_data.counts.again());
    }
  }

  @override
  void initState() {
    super.initState();
    _console.admin.addListener(_onAdmin);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _console.people.start();
      _console.invitations.start();
      unawaited(_console.admin.loadStats(widget.companyId));
      unawaited(_data.counts.start());
    });
  }

  @override
  void dispose() {
    _console.admin.removeListener(_onAdmin);
    _tabs.dispose();
    _data.dispose();
    super.dispose();
  }

  void _show(CompanyTab tab) => _tabs.animateTo(tab.index);

  @override
  Widget build(BuildContext context) {
    final admin = context.watch<SuperAdminProvider>();
    final company = admin.companyById(widget.companyId);
    if (company == null) {
      return ConsoleFrame(
        title: 'Company',
        body: ConsoleListState(
          isLoading: admin.isLoading,
          error: admin.companiesKnown ? null : admin.companiesError,
          onRetry: admin.startWatching,
          isEmpty: true,
          emptyIcon: Icons.storefront_rounded,
          emptyTitle: 'Not here any more',
          emptySubtitle: 'This company was deleted forever.',
          child: const SizedBox.shrink(),
        ),
      );
    }
    final mayChange = admin.mayChange;
    final desk = Desk.of(context);
    return ConsoleFrame(
      title: company.displayName,
      subtitle: ListenableBuilder(
        // Its people come after it.
        listenable: _console.people,
        builder: (context, _) => Text(
          [
            // On every tab, for on most of them nothing else says so.
            if (!company.isActive) stateNameOf(company),
            switch (_console.ownerOf(company)) {
              null => 'Shop code ${company.permanentJoinCode}',
              final owner => 'Owner: ${owner.name}',
            },
          ].join('. '),
        ),
      ),
      actions: [
        // On a phone both ways inside are on the first page, with their names.
        if (desk && !company.erasing)
          ConsoleHeadButton(
            icon: Icons.visibility_rounded,
            label: 'Look inside',
            onPressed: () => goInside(context, company, work: false),
          ),
      ],
      button: desk && mayChange && !company.isDeleted
          ? FloatingActionButton(
              tooltip: 'Work inside',
              onPressed: () => goInside(context, company, work: true),
              child: const Icon(Icons.handyman_rounded),
            )
          : null,
      bottom: TabBar(
        controller: _tabs,
        isScrollable: true,
        tabAlignment: TabAlignment.start,
        tabs: [for (final tab in CompanyTab.values) Tab(text: tab.label)],
      ),
      body: TabBarView(
        controller: _tabs,
        children: [
          for (final tab in CompanyTab.values)
            switch (tab) {
              CompanyTab.overview => _Overview(
                company: company,
                data: _data,
                onShow: _show,
              ),
              CompanyTab.people => CompanyPeople(company: company, data: _data),
              CompanyTab.features => CompanyFeaturesTab(
                company: company,
                data: _data,
              ),
              CompanyTab.settings => CompanySettingsTab(
                company: company,
                data: _data,
              ),
              CompanyTab.records => CompanyRecords(
                company: company,
                data: _data,
              ),
              CompanyTab.log => CompanyLog(company: company),
            },
        ],
      ),
    );
  }
}

class _Overview extends StatelessWidget {
  const _Overview({
    required this.company,
    required this.data,
    required this.onShow,
  });

  final CompanyModel company;
  final CompanyData data;
  final ValueChanged<CompanyTab> onShow;

  @override
  Widget build(BuildContext context) {
    final console = context.console;
    final admin = context.watch<SuperAdminProvider>();
    return ListenableBuilder(
      listenable: Listenable.merge([console.people, data.counts]),
      builder: (context, _) => ConsolePageList(
        children: [
          if (_warnings(context, console) case final warnings
              when warnings.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(spacing: 8, children: warnings),
            ),
          ConsolePair(
            first: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                _about(context, console, admin.mayChange),
                _holds(context),
              ],
            ),
            second: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (admin.mayChange) ...[
                  _deeds(context),
                  const SizedBox(height: 12),
                ],
                NoteCard(
                  id: company.id,
                  about: 'company',
                  name: company.displayName,
                ),
                DoneHere(companyId: company.id, limit: 5),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// What is not as it should be, each with the way to change it.
  List<Widget> _warnings(BuildContext context, ConsoleData console) {
    final plan = company.plan;
    TextButton to(CompanyTab tab, String label) =>
        TextButton(onPressed: () => onShow(tab), child: Text(label));
    return [
      if (company.erasing)
        const ConsoleNote(
          'Half deleted. Deleting it forever broke off in the middle: its people '
          'and some of its records are gone. Delete it forever once more to '
          'finish.',
          icon: Icons.delete_sweep_rounded,
          color: AppTheme.dangerColor,
        )
      else if (!company.isActive)
        ConsoleNote(
          [
            company.isSuspended
                ? 'Stopped. Its people cannot open it.'
                : 'Deleted. Its people cannot open it, and all data is still '
                      'here.',
            if (company.statusChangedAt case final day?)
              'Since ${AppDates.day.format(day)}.',
            if (company.statusNote.isNotEmpty)
              'They read: ${company.statusNote}',
          ].join(' '),
          icon: company.isSuspended
              ? Icons.pause_rounded
              : Icons.delete_rounded,
          color: company.isSuspended
              ? AppTheme.warningColor
              : AppTheme.dangerColor,
        ),
      if (CompanyFilter.noOwner.matches(company, console))
        ConsoleNote(
          'Nobody owns it. Make one of its people the owner.',
          icon: Icons.person_off_rounded,
          color: AppTheme.dangerColor,
          action: to(CompanyTab.people, 'Its people'),
        ),
      if (switch (plan.status) {
            PlanStatus.cancelled => 'The plan was cancelled.',
            PlanStatus.pastDue => 'The plan is not paid.',
            PlanStatus.active when plan.isUndecided =>
              'The trial ended on ${AppDates.day.format(plan.trialEndsAt!)}, '
                  'and nobody said which plan comes after it.',
            _ => null,
          }
          case final words? when !company.isDeleted && !PlanCatalog.freeForAll)
        ConsoleNote(
          '$words It has ${plan.label} now.',
          icon: Icons.hourglass_bottom_rounded,
          color: AppTheme.warningColor,
          action: to(CompanyTab.features, 'Its plan'),
        ),
      for (final full in CompanyFilter.limitsReached(company, console))
        ConsoleNote(
          '${full.label}: ${consoleNumber(full.current)} of '
          '${consoleNumber(full.limit!)}. They cannot add more.',
          icon: Icons.speed_rounded,
          color: AppTheme.dangerColor,
          action: to(CompanyTab.features, 'Give more'),
        ),
    ];
  }

  /// Whom the invitation was for, once that is known, and its code.
  static String _invitationOf(ConsoleData console, CompanyModel company) {
    final code = InvitationCode.shown(company.invitation);
    final name = console.invitations.value
        ?.where((one) => one.code == company.invitation)
        .firstOrNull
        ?.name;
    return name == null || name.isEmpty
        ? 'Invitation $code'
        : 'Invitation $code, for $name';
  }

  Widget _about(BuildContext context, ConsoleData console, bool mayChange) {
    final owner = console.ownerOf(company);
    final code = company.permanentJoinCode;
    return ConsoleCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              LetterBlock(company.displayName, size: 56),
              const SizedBox(width: 14),
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: switch (companyBadges(company)) {
                    [] => [
                      StatusBadge(
                        stateNameOf(company),
                        color: statusColorOf(company.status),
                      ),
                    ],
                    final badges => badges,
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (owner == null)
            ConsoleFact(
              'Owner',
              console.hasNoOwner(company) ? 'Nobody' : notKnown,
            )
          else ...[
            ConsoleRow(
              side: 0,
              leading: LetterBlock(owner.name, size: 36),
              title: owner.name,
              detail: ['Owner', owner.signInWords].join(', '),
              onTap: () => context.consoleNav.openPerson(owner.uid),
            ),
            if (owner.phone.isNotEmpty)
              ConsoleFact('Phone', owner.phone, copyAs: 'Phone'),
          ],
          if (!Desk.of(context) && !company.erasing) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (mayChange && !company.isDeleted)
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 46),
                      backgroundColor: AppTheme.marigold,
                      foregroundColor: AppTheme.toyInk,
                    ),
                    onPressed: () => goInside(context, company, work: true),
                    icon: const Icon(Icons.handyman_rounded, size: 20),
                    label: const Text('Work inside'),
                  ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 46),
                  ),
                  onPressed: () => goInside(context, company, work: false),
                  icon: const Icon(Icons.visibility_rounded, size: 20),
                  label: const Text('Look inside'),
                ),
              ],
            ),
            const SizedBox(height: 10),
          ],
          ConsoleFact('Last used', lastUsedInWords(console, company)),
          if (company.createdAt case final day?)
            ConsoleFact('Since', AppDates.day.format(day)),
          if (company.invitation.isNotEmpty)
            ConsoleFact('Came with', _invitationOf(console, company)),
          ConsoleFact(
            'Shop code',
            code.isEmpty ? 'Off' : code,
            copyAs: code.isEmpty ? null : 'Shop code',
          ),
          ConsoleFact('Id', company.id, copyAs: 'Company id'),
        ],
      ),
    );
  }

  Widget _holds(BuildContext context) {
    final counts = data.counts.value;
    int? many(List<String> names) {
      var sum = 0;
      for (final name in names) {
        final count = counts?[name];
        if (count == null) return null;
        sum += count;
      }
      return sum;
    }

    return ConsoleCard(
      title: 'What it has',
      trailing: TextButton(
        onPressed: () => onShow(CompanyTab.records),
        child: const Text('Look at them'),
      ),
      child: counts == null
          ? Text(data.counts.error ?? 'Counting', style: consoleQuiet(context))
          : ConsoleFigures([
              ('people', many(['members'])),
              ('products', many(['products'])),
              ('bills', many(['invoices'])),
              ('orders', many(['salesOrders', 'purchaseOrders'])),
              ('customers', many(['customers'])),
              ('suppliers', many(['vendors'])),
              ('stock moves', many(['transactions'])),
              ('khatas', many(['khata'])),
            ]),
    );
  }

  Widget _deeds(BuildContext context) => RowPanel(
    children: [
      // There is no shop left in a half deleted one to do these for.
      if (!company.erasing) ...[
        ConsoleDeed(
          icon: Icons.campaign_rounded,
          title: 'Send a message',
          detail: company.isActive
              ? 'Its people see it on their Home page'
              : 'Its people see it once the company is open again',
          onTap: () => showAnnouncementForm(context, to: company),
        ),
        ConsoleDeed(
          icon: Icons.edit_rounded,
          title: 'Rename',
          detail: 'The name its people see',
          onTap: () => renameCompany(context, company),
        ),
        ConsoleDeed(
          icon: Icons.password_rounded,
          title: company.permanentJoinCode.isEmpty
              ? 'Make a shop code'
              : 'New shop code',
          detail: 'With it people join by themselves',
          onTap: () => changeShopCode(context, company),
        ),
        if (company.permanentJoinCode.isNotEmpty)
          ConsoleDeed(
            icon: Icons.no_accounts_rounded,
            title: 'Switch the shop code off',
            detail: 'Then nobody can join by themselves',
            onTap: () => changeShopCode(context, company, off: true),
          ),
        ConsoleDeed(
          icon: Icons.build_rounded,
          title: 'Repair',
          detail: 'Puts back missing jobs and people, and counts again',
          onTap: () async {
            await repairCompany(context, company);
            await data.counts.again();
          },
        ),
        ConsoleDeed(
          icon: Icons.download_rounded,
          title: 'Download everything',
          detail: 'All records as one file, to keep',
          onTap: () => downloadBackup(context, company),
        ),
      ],
      if (company.isActive)
        ConsoleDeed(
          icon: Icons.pause_rounded,
          color: AppTheme.warningColor,
          title: 'Stop',
          detail: 'Its people cannot open it. The data stays',
          onTap: () => stopCompanies(context, [company]),
        )
      else if (!company.erasing)
        ConsoleDeed(
          icon: Icons.play_arrow_rounded,
          color: AppTheme.successColor,
          title: company.isDeleted ? 'Bring back' : 'Start again',
          detail: 'Its people can work again at once',
          onTap: () => startCompanies(context, [company]),
        ),
      if (company.isDeleted)
        ConsoleDeed(
          icon: Icons.delete_forever_rounded,
          color: AppTheme.dangerColor,
          title: 'Delete forever',
          detail: 'Everything goes. Nobody can bring it back',
          onTap: () => eraseCompanyForever(context, company),
        )
      else
        ConsoleDeed(
          icon: Icons.delete_rounded,
          color: AppTheme.dangerColor,
          title: 'Delete',
          detail: 'Takes it away. The data is kept until you delete it forever',
          onTap: () => deleteCompany(context, company),
        ),
    ],
  );
}
