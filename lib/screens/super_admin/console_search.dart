import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../config/feature_map.dart';
import '../../config/theme.dart';
import '../../models/company_model.dart';
import '../../models/company_plan_model.dart';
import '../../utils/desk.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/desk/desk_menu_bar.dart' show KeyHint;
import '../../widgets/desk/search_window.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/show_sheet.dart' show SheetInMiddle;
import 'console_data.dart';
import 'console_scope.dart';
import 'console_widgets.dart' show stateNameOf;

/// Finds a company, a person, a feature or a page: a few letters, Enter, there.
Future<void> showConsoleSearch(
  BuildContext context, {
  required ConsoleData data,
  required ConsoleNav nav,
}) {
  final search = _Search(data: data, nav: nav);
  const settings = RouteSettings(name: 'search');
  return Navigator.of(context, rootNavigator: true).push(
    Desk.of(context)
        ? searchWindow(settings, search)
        : MaterialPageRoute(
            settings: settings,
            fullscreenDialog: true,
            builder: (_) => search,
          ),
  );
}

class _Hit {
  const _Hit({
    required this.group,
    required this.picture,
    required this.title,
    required this.line,
    required this.open,
  });

  final String group;
  final Widget picture;
  final String title;
  final String line;
  final VoidCallback open;
}

class _Search extends StatefulWidget {
  const _Search({required this.data, required this.nav});

  final ConsoleData data;
  final ConsoleNav nav;

  @override
  State<_Search> createState() => _SearchState();
}

class _SearchState extends State<_Search> {
  final _text = TextEditingController();
  final _scroll = ScrollController();
  int _at = 0;

  /// What else a page is looked for by.
  static const _also = {
    ConsolePage.companies: 'shops businesses tenants new company',
    ConsolePage.people: 'users accounts staff owners keys password block',
    ConsolePage.invitations: 'invite code link new shop come in',
    ConsolePage.features:
        'switch off on disable enable hide lock limits billing fast pos nova',
    ConsolePage.plans: 'price limits features locked trial',
    ConsolePage.messages: 'feedback announcement news inbox answer',
    ConsolePage.ai: 'nova money cost limit rupees',
    ConsolePage.health: 'check repair server faults',
    ConsolePage.log: 'audit history who did what',
    ConsolePage.settings:
        'sign up signup invitation free price cost pause break '
        'maintenance support version admin',
  };

  @override
  void dispose() {
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  List<_Hit> _hits() {
    final q = _text.text.trim().toLowerCase();
    // A phone number or the number of a key, however it was typed.
    final tight = q.replaceAll(RegExp(r'[\s+-]'), '');
    final data = widget.data;
    bool has(Iterable<String> words) => words.any((w) {
      final said = w.toLowerCase();
      return said.contains(q) ||
          (tight.length > 3 && said.replaceAll(' ', '').contains(tight));
    });
    final companies = data.admin.companies;
    bool own(CompanyModel c) => has([c.companyName, c.id, c.permanentJoinCode]);
    _Hit shop(CompanyModel company, {String group = 'Companies'}) => _Hit(
      group: group,
      picture: LetterBlock(company.displayName, size: 36),
      title: company.displayName,
      line: [
        if (!PlanCatalog.freeForAll) company.plan.label,
        if (!company.isActive) stateNameOf(company),
        if (data.ownerOf(company) case final owner?) 'Owner: ${owner.name}',
      ].join(', '),
      open: () => widget.nav.openCompany(company.id),
    );
    return [
      for (final page in ConsolePage.values)
        if (page.isListed &&
            (q.isEmpty || has([page.label, _also[page] ?? ''])))
          _Hit(
            group: 'Pages',
            picture: ToyBlock(
              icon: page.icon,
              color: AppTheme.primaryColor,
              size: 36,
            ),
            title: page.label,
            line: '',
            open: () => widget.nav.go(page),
          ),
      if (q.isNotEmpty) ...[
        for (final company in companies.where(own).take(20)) shop(company),
        for (final person
            in data.people.all
                .where(
                  (p) => has([p.name, p.email, p.signInWords, p.phone, p.uid]),
                )
                .take(20))
          _Hit(
            group: 'People',
            picture: LetterBlock(person.name, size: 36),
            title: person.name,
            line: [
              if (person.name != person.signInWords) person.signInWords,
              if (person.companyName.isNotEmpty) person.companyName,
            ].join(', '),
            open: () => widget.nav.openPerson(person.uid),
          ),
        for (final feature in FeatureMap.lockable.where((f) => has([f.label])))
          _Hit(
            group: 'Features',
            picture: ToyBlock(
              icon: feature.icon,
              color: AppTheme.primaryColor,
              size: 36,
            ),
            title: feature.label,
            line: PlanCatalog.offFeatures.contains(feature.id)
                ? 'Off for all shops'
                : 'On for all shops',
            open: () => widget.nav.openFeature(feature.id),
          ),
        // Whoever types a name means the person first, and then their company.
        for (final company
            in companies
                .where(
                  (c) =>
                      !own(c) &&
                      has([
                        data.ownerOf(c)?.name ?? '',
                        data.ownerOf(c)?.email ?? '',
                        data.ownerOf(c)?.phone ?? '',
                      ]),
                )
                .take(20))
          shop(company, group: 'Their companies'),
      ],
    ];
  }

  void _open(_Hit hit) {
    Navigator.pop(context);
    hit.open();
  }

  void _step(int by, int count) {
    if (count == 0) return;
    setState(() => _at = (_at + by).clamp(0, count - 1));
    // A row is 56 high. Roughly in the middle is enough.
    if (_scroll.hasClients) {
      _scroll.jumpTo(
        (_at * 56.0 - 160).clamp(0, _scroll.position.maxScrollExtent),
      );
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    // Somebody can be quicker than the lists.
    listenable: Listenable.merge([widget.data.admin, widget.data.people]),
    builder: (context, _) => _page(context),
  );

  Widget _page(BuildContext context) {
    final hits = _hits();
    final at = hits.isEmpty ? 0 : _at.clamp(0, hits.length - 1);
    final desk = SheetInMiddle.isHere(context);
    final field = CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
            _step(1, hits.length),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
            _step(-1, hits.length),
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.maybePop(context),
      },
      child: TextField(
        controller: _text,
        autofocus: true,
        textInputAction: TextInputAction.go,
        onChanged: (_) => setState(() => _at = 0),
        onSubmitted: (_) {
          if (hits.isNotEmpty) _open(hits[at]);
        },
        decoration: InputDecoration(
          hintText: 'A company, a person, a page',
          prefixIcon: const Icon(Icons.search_rounded),
          suffixIcon: desk
              ? const Padding(
                  padding: EdgeInsets.only(right: 12),
                  child: KeyHint('Esc'),
                )
              : null,
          suffixIconConstraints: const BoxConstraints(minHeight: 20),
        ),
      ),
    );
    final list = hits.isEmpty
        ? EmptyStateWidget(
            icon: Icons.search_off_rounded,
            title: 'Nothing found',
            subtitle:
                widget.data.admin.companiesKnown && widget.data.people.isKnown
                ? 'Try fewer letters, an email or a shop code.'
                : 'Not everything has loaded yet, so it can still come.',
          )
        : ListView.builder(
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(10, 4, 10, 14),
            itemCount: hits.length,
            itemBuilder: (context, i) {
              final hit = hits[i];
              final begins = i == 0 || hits[i - 1].group != hit.group;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (begins)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 12, 10, 4),
                      child: Text(
                        hit.group,
                        style: AppTheme.display(
                          14,
                          color: AppTheme.textSec(context),
                        ),
                      ),
                    ),
                  _HitRow(
                    hit,
                    chosen: desk && i == at,
                    onTap: () => _open(hit),
                  ),
                ],
              );
            },
          );
    if (!desk) {
      return Scaffold(
        backgroundColor: AppTheme.bg(context),
        appBar: AppBar(titleSpacing: 0, title: field),
        body: list,
      );
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
          child: field,
        ),
        Expanded(child: list),
      ],
    );
  }
}

class _HitRow extends StatelessWidget {
  const _HitRow(this.hit, {required this.chosen, required this.onTap});

  final _Hit hit;
  final bool chosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: chosen ? AppTheme.primaryTint(context) : Colors.transparent,
    borderRadius: BorderRadius.circular(12),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Row(
          children: [
            hit.picture,
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    hit.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                  if (hit.line.isNotEmpty)
                    Text(
                      hit.line,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        color: AppTheme.textSec(context),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
