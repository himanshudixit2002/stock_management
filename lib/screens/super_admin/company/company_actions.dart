import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/feature_map.dart';
import '../../../config/theme.dart';
import '../../../models/company_model.dart';
import '../../../models/company_plan_model.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/super_admin_provider.dart';
import '../../../services/company_backup.dart';
import '../../../services/file_helper.dart';
import '../../../services/platform_api.dart';
import '../../../utils/dialogs.dart';
import '../console_scope.dart';
import '../console_widgets.dart';
import '../feature_switches.dart';

// What can be done to a company. The same wherever it is done from: its page,
// the list, or many at once.

String _them(List<CompanyModel> companies) => companies.length == 1
    ? companies.single.displayName
    : companiesInWords(companies.length);

/// Does one thing to each of [companies]. Says how many did not work, and never
/// that all did when one did not. Those are all that is done again.
Future<bool> _each(
  BuildContext context,
  List<CompanyModel> companies,
  Future<bool> Function(SuperAdminProvider admin, CompanyModel company) work, {
  required String Function(List<CompanyModel> companies) done,
}) async {
  final admin = context.read<SuperAdminProvider>();
  final nav = context.consoleNav;
  final failed = <CompanyModel>[];
  String? why;
  await showWorking(context, 'One moment', () async {
    for (final company in companies) {
      if (!await work(admin, company)) {
        failed.add(company);
        why ??= whyNot(admin);
        // It would be the same for all the others, and each waits as long.
        if (admin.nobodyAnswered) {
          failed.addAll(companies.skip(companies.indexOf(company) + 1));
          break;
        }
      }
    }
  });
  final here = context.mounted ? context : nav.inside;
  if (here == null || !here.mounted) return failed.isEmpty;
  if (failed.isEmpty) {
    showSuccessSnackBar(here, done(companies), replaces: true);
  } else {
    showProblem(
      here,
      admin,
      words: companies.length == 1
          ? why
          : '${failed.length} of ${companies.length} did not work. $why',
      again: (context) => _each(context, failed, work, done: done),
    );
  }
  return failed.isEmpty;
}

/// The ones of [companies] that this changes. Says so when it is none.
List<CompanyModel> _onlyThose(
  BuildContext context,
  List<CompanyModel> companies,
  bool Function(CompanyModel company) change, {
  required String none,
}) {
  final those = companies.where(change).toList();
  if (those.isEmpty) showInfoSnackBar(context, none);
  return those;
}

/// Shuts companies for their people, and says to them why.
Future<bool> stopCompanies(
  BuildContext context,
  List<CompanyModel> chosen,
) async {
  final companies = _onlyThose(
    context,
    chosen,
    (c) => c.isActive,
    none: 'None of them is open now.',
  );
  if (companies.isEmpty) return false;
  final why = await showConsoleForm<String>(
    context,
    AskWhy(
      title: 'Stop ${_them(companies)}?',
      message:
          'Its people cannot open it, and nothing new can be saved. The data '
          'stays. You can start it again at any time.',
      label: 'Why. They read this.',
      hint: 'For example: We could not reach you. Please call us.',
      yes: 'Stop',
    ),
  );
  if (why == null || !context.mounted) return false;
  return _each(
    context,
    companies,
    (admin, company) =>
        admin.setStatus(company, CompanyStatus.suspended, note: why),
    done: (companies) => '${_them(companies)} stopped',
  );
}

/// Opens companies again, also deleted ones. What is half gone stays shut: there
/// is no shop left in it.
Future<bool> startCompanies(
  BuildContext context,
  List<CompanyModel> chosen,
) async {
  final companies = _onlyThose(
    context,
    chosen,
    (c) => !c.isActive && !c.erasing,
    none: 'All of them are open already.',
  );
  if (companies.isEmpty) return false;
  if (companies.length > 1) {
    final deleted = companies.where((c) => c.isDeleted).length;
    final sure = await showConfirmDialog(
      context,
      title: 'Start ${_them(companies)} again?',
      message: [
        'Their people can work again at once.',
        if (deleted > 0)
          '$deleted of them ${deleted == 1 ? 'is' : 'are'} deleted now, and '
              '${deleted == 1 ? 'comes' : 'come'} back.',
      ].join(' '),
      confirmLabel: 'Start again',
      icon: Icons.play_arrow_rounded,
      iconColor: AppTheme.warningColor,
    );
    if (!sure || !context.mounted) return false;
  }
  return _each(
    context,
    companies,
    (admin, company) => admin.setStatus(company, CompanyStatus.active),
    done: (companies) => companies.length == 1
        ? '${_them(companies)} is open again'
        : '${_them(companies)} are open again',
  );
}

/// Takes a company away, with all its data kept.
Future<bool> deleteCompany(BuildContext context, CompanyModel company) async {
  final why = await showConsoleForm<String>(
    context,
    AskWhy(
      title: 'Delete ${company.displayName}?',
      message:
          'Its people cannot open it any more. All data is kept, and you can '
          'bring it back. To remove the data too, delete it forever after '
          'this.',
      label: 'Why. They read this.',
      yes: 'Delete',
      takesAway: true,
    ),
  );
  if (why == null || !context.mounted) return false;
  return _each(
    context,
    [company],
    (admin, company) =>
        admin.setStatus(company, CompanyStatus.deleted, note: why),
    done: (companies) => '${_them(companies)} deleted. The data is kept.',
  );
}

/// Switches one feature for several companies: which one, and how they get it.
Future<bool> changeFeatures(
  BuildContext context,
  List<CompanyModel> chosen,
) async {
  final feature = FeatureMap.getById(await chooseFeature(context) ?? '');
  if (feature == null || !context.mounted) return false;
  final to = await showConsoleForm<OwnSetting>(
    context,
    _HowTheyHaveIt(feature: feature, them: _them(chosen)),
  );
  if (to == null || !context.mounted) return false;
  final companies = _onlyThose(
    context,
    chosen,
    (c) => !c.erasing && OwnSetting.of(c.plan, feature.id) != to,
    none: 'They have it like that already.',
  );
  if (companies.isEmpty) return false;
  return _each(
    context,
    companies,
    (admin, company) => admin.setFeatures(company, {feature.id: to.value}),
    done: (companies) => to.done(feature.label, _them(companies)),
  );
}

/// Puts companies on another plan. Their own limits and features stay.
Future<bool> changePlans(
  BuildContext context,
  List<CompanyModel> chosen,
) async {
  final planId = await showConsoleForm<String>(
    context,
    _ChoosePlan(title: 'A plan for ${_them(chosen)}'),
  );
  if (planId == null || !context.mounted) return false;
  // The trial was of the plan before.
  CompanyPlan next(CompanyModel company) => company.plan.copyWith(
    planId: planId,
    status: PlanStatus.active,
    trialEndsAt: () => null,
    afterPlanId: '',
  );
  final companies = _onlyThose(
    context,
    chosen,
    (c) => !c.erasing && '${next(c).toMap()}' != '${c.plan.toMap()}',
    none: 'They have this plan already.',
  );
  if (companies.isEmpty) return false;
  return _each(
    context,
    companies,
    (admin, company) => admin.setPlan(company, next(company)),
    done: (companies) => companies.length == 1
        ? '${_them(companies)} has another plan now'
        : '${_them(companies)} have another plan now',
  );
}

/// Opens the app of a company: to see it as its people do, or with [work] to do
/// something there for them.
Future<void> goInside(
  BuildContext context,
  CompanyModel company, {
  required bool work,
}) async {
  final admin = context.read<SuperAdminProvider>();
  final auth = context.read<AuthProvider>();
  if (work) {
    final sure = await showConfirmDialog(
      context,
      title: 'Work inside ${company.displayName}?',
      message:
          'You get every right its owner has, and what you change there is '
          'real. Its people see "${AuthProvider.supportName}" beside it. A '
          'strip at the top brings you back.',
      confirmLabel: 'Go inside',
      icon: Icons.handyman_rounded,
      iconColor: AppTheme.warningColor,
    );
    if (!sure || !context.mounted) return;
  }
  final opened = await showWorking(
    context,
    'Opening ${company.displayName}',
    () => admin.enterCompany(company, work: work),
  );
  if (!opened) {
    if (!context.mounted) return;
    showProblem(
      context,
      admin,
      again: (context) => goInside(context, company, work: work),
    );
    return;
  }
  // From here on the app stands in the place of the console.
  auth.beginInspection(
    companyId: company.id,
    companyName: company.displayName,
    work: work,
    rename: work ? (name) => admin.api.renameCompany(company.id, name) : null,
  );
}

Future<void> renameCompany(BuildContext context, CompanyModel company) =>
    showConsoleForm<bool>(context, _Rename(company: company));

/// A new code to join with, or none.
Future<void> changeShopCode(
  BuildContext context,
  CompanyModel company, {
  bool off = false,
}) async {
  final had = company.permanentJoinCode.isNotEmpty;
  final sure =
      !had ||
      await showConfirmDialog(
        context,
        title: off ? 'Switch the shop code off?' : 'Make a new shop code?',
        message: off
            ? 'Nobody can join with a code any more. Whoever is in already '
                  'stays.'
            : 'The old code stops working at once. Whoever is in already '
                  'stays.',
        confirmLabel: off ? 'Switch off' : 'New code',
        icon: Icons.password_rounded,
        iconColor: AppTheme.warningColor,
      );
  if (!sure || !context.mounted) return;
  await act(
    context,
    (admin) => admin.ask((api) => api.companyCode(company.id, off: off)),
    done: off ? 'The shop code is off' : 'There is a new shop code',
  );
}

/// Puts back what a company needs and lacks.
Future<void> repairCompany(BuildContext context, CompanyModel company) async {
  final admin = context.read<SuperAdminProvider>();
  final nav = context.consoleNav;
  var put = const <String>[];
  final ok = await showWorking(
    context,
    'Looking at ${company.displayName}',
    () => admin.ask((api) async => put = await api.repairCompany(company.id)),
  );
  final here = context.mounted ? context : nav.inside;
  if (here == null || !here.mounted) return;
  if (!ok) {
    showProblem(
      here,
      admin,
      again: (context) => repairCompany(context, company),
    );
  } else {
    showSuccessSnackBar(
      here,
      put.isEmpty ? 'Nothing was missing' : 'Put right: ${put.join(', ')}',
    );
  }
}

/// Everything the company has, as a file. Its records leave the app with it, so
/// the log says who took them.
Future<void> downloadBackup(BuildContext context, CompanyModel company) async {
  final admin = context.read<SuperAdminProvider>();
  final noted = await showWorking(
    context,
    'One moment',
    () => admin.change(
      (actor) => admin.service.noteDownload(actor: actor, company: company),
      'Could not begin. Try again.',
    ),
  );
  if (!context.mounted) return;
  if (!noted) {
    showProblem(
      context,
      admin,
      again: (context) => downloadBackup(context, company),
    );
    return;
  }
  final bytes = await showDialog<List<int>>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _Reading(admin: admin, company: company),
  );
  if (bytes == null) return;
  bool? saved;
  try {
    saved = await saveFile(CompanyBackup.fileName(company), bytes);
  } catch (e) {
    debugPrint('The file was not saved: $e');
  }
  if (!context.mounted) return;
  // The next step may be to delete the company, so this has to be true.
  switch (saved) {
    case true:
      showSuccessSnackBar(
        context,
        kIsWeb
            // It asks where to by itself, or not at all, and never tells.
            ? 'Your browser has the file. Look into its downloads.'
            : 'The file is saved',
      );
    case false:
      showInfoSnackBar(context, 'Nothing was saved.');
    case null:
      showErrorSnackBar(context, 'The file could not be saved. Try again.');
  }
}

/// Deletes a company for good. Its page goes with it, so this ends on the list.
Future<void> eraseCompanyForever(
  BuildContext context,
  CompanyModel company,
) async {
  final nav = context.consoleNav;
  final gone = await showConsoleForm<bool>(context, _Erase(company: company));
  if (gone != true) return;
  nav.go(ConsolePage.companies);
  final here = nav.inside;
  if (here == null || !here.mounted) return;
  showSuccessSnackBar(here, '${company.displayName} is deleted forever');
}

// -----------------------------------------------------------------------------
// The questions
// -----------------------------------------------------------------------------

/// Asks for a reason, which may be left out. Null is no.
class AskWhy extends StatefulWidget {
  const AskWhy({
    super.key,
    required this.title,
    required this.message,
    required this.label,
    required this.yes,
    this.hint,
    this.takesAway = false,
  });

  final String title;
  final String message;
  final String label;
  final String? hint;
  final String yes;
  final bool takesAway;

  @override
  State<AskWhy> createState() => _AskWhyState();
}

class _AskWhyState extends State<AskWhy> {
  final _why = TextEditingController();

  @override
  void dispose() {
    _why.dispose();
    super.dispose();
  }

  void _yes() => Navigator.pop(context, _why.text.trim());

  @override
  Widget build(BuildContext context) => ConsoleEditor(
    title: widget.title,
    saveLabel: widget.yes,
    takesAway: widget.takesAway,
    onSave: _yes,
    children: [
      Text(widget.message, style: consoleQuiet(context)),
      const SizedBox(height: 16),
      ConsoleField(
        _why,
        label: widget.label,
        hint: widget.hint,
        lines: 2,
        most: PlatformLengths.reason,
        autofocus: true,
      ),
    ],
  );
}

/// How a few companies shall have one feature.
class _HowTheyHaveIt extends StatefulWidget {
  const _HowTheyHaveIt({required this.feature, required this.them});

  final FeatureEntry feature;
  final String them;

  @override
  State<_HowTheyHaveIt> createState() => _HowTheyHaveItState();
}

class _HowTheyHaveItState extends State<_HowTheyHaveIt> {
  OwnSetting? _to;

  @override
  Widget build(BuildContext context) => ConsoleEditor(
    title: '${widget.feature.label} for ${widget.them}',
    saveLabel: 'Save',
    changed: _to != null,
    onSave: _to == null ? null : () => Navigator.pop(context, _to),
    children: [
      Text(
        'It counts at once in every open shop. What they have saved stays.',
        style: consoleQuiet(context),
      ),
      const SizedBox(height: 8),
      RadioGroup<OwnSetting>(
        groupValue: _to,
        onChanged: (to) => setState(() => _to = to),
        child: Column(
          children: [
            for (final one in OwnSetting.values)
              RadioListTile<OwnSetting>(
                value: one,
                contentPadding: EdgeInsets.zero,
                title: Text(one.label),
              ),
          ],
        ),
      ),
    ],
  );
}

/// The plans that can be given, one to choose.
class _ChoosePlan extends StatefulWidget {
  const _ChoosePlan({required this.title});

  final String title;

  @override
  State<_ChoosePlan> createState() => _ChoosePlanState();
}

class _ChoosePlanState extends State<_ChoosePlan> {
  String? _planId;

  @override
  Widget build(BuildContext context) => ConsoleEditor(
    title: widget.title,
    saveLabel: 'Change plan',
    changed: _planId != null,
    onSave: _planId == null ? null : () => Navigator.pop(context, _planId),
    children: [
      Text(
        'It counts at once, and as paid. A trial ends with it.',
        style: consoleQuiet(context),
      ),
      const SizedBox(height: 8),
      PlanChoices(
        chosen: _planId,
        onChosen: (id) => setState(() => _planId = id),
      ),
    ],
  );
}

/// The plans to choose from, each with its price and its limits.
class PlanChoices extends StatelessWidget {
  const PlanChoices({
    super.key,
    required this.chosen,
    required this.onChosen,
    this.enabled = true,
  });

  final String? chosen;
  final ValueChanged<String> onChosen;
  final bool enabled;

  @override
  Widget build(BuildContext context) => RadioGroup<String>(
    groupValue: chosen == null ? null : PlanCatalog.byId(chosen!).id,
    onChanged: (id) {
      if (id != null) onChosen(id);
    },
    child: Column(
      children: [
        for (final plan in PlanCatalog.choicesWith(chosen ?? ''))
          RadioListTile<String>(
            value: plan.id,
            enabled: enabled,
            contentPadding: EdgeInsets.zero,
            title: Text(
              plan.label,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            subtitle: Text(planInWords(plan), style: consoleQuiet(context)),
          ),
      ],
    ),
  );
}

class _Rename extends StatefulWidget {
  const _Rename({required this.company});

  final CompanyModel company;

  @override
  State<_Rename> createState() => _RenameState();
}

class _RenameState extends State<_Rename> {
  late final _name = TextEditingController(text: widget.company.companyName);
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Write a name.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final admin = context.read<SuperAdminProvider>();
    final ok = await admin.ask(
      (api) => api.renameCompany(widget.company.id, name),
    );
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        _saving = false;
        _error = whyNot(admin);
      });
    }
  }

  @override
  Widget build(BuildContext context) => ConsoleEditor(
    title: 'Another name for ${widget.company.displayName}',
    saveLabel: 'Save',
    saving: _saving,
    error: _error,
    onSave: _save,
    children: [
      Text(
        'All its people see the new name, and it is on the shop code and the '
        'keys. The name on its bills is a setting of its own.',
        style: consoleQuiet(context),
      ),
      const SizedBox(height: 16),
      ConsoleField(
        _name,
        label: 'Name',
        enabled: !_saving,
        most: PlatformLengths.name,
        autofocus: true,
        onDone: _save,
      ),
    ],
  );
}

/// Reads everything a company has, and says how far it is.
class _Reading extends StatefulWidget {
  const _Reading({required this.admin, required this.company});

  final SuperAdminProvider admin;
  final CompanyModel company;

  @override
  State<_Reading> createState() => _ReadingState();
}

class _ReadingState extends State<_Reading> {
  int _records = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    try {
      final backup = await CompanyBackup.read(
        widget.admin.service,
        widget.company,
        onProgress: (records) {
          if (mounted) setState(() => _records = records);
        },
      );
      // Somebody may have pressed "Cancel" just now.
      if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) {
        Navigator.pop(context, CompanyBackup.bytes(backup));
      }
    } catch (e) {
      debugPrint('The backup did not work: $e');
      if (mounted) {
        setState(() => _error = 'Not everything could be read. Try again.');
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Everything of ${widget.company.displayName}'),
    content: Row(
      children: [
        if (_error == null)
          const SizedBox.square(
            dimension: 22,
            child: CircularProgressIndicator(strokeWidth: 2.5),
          )
        else
          Icon(Icons.error_outline_rounded, color: AppTheme.danger(context)),
        const SizedBox(width: 16),
        Expanded(
          child: Text(
            _error ?? '${howMany(_records, 'record', 'records')} so far',
          ),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(_error == null ? 'Cancel' : 'Close'),
      ),
    ],
  );
}

/// The last question before a company is gone, and how far it is.
class _Erase extends StatefulWidget {
  const _Erase({required this.company});

  final CompanyModel company;

  @override
  State<_Erase> createState() => _EraseState();
}

class _EraseState extends State<_Erase> {
  final _name = TextEditingController();
  bool _accounts = false;
  bool _erasing = false;
  int _gone = 0;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  bool get _named => _name.text.trim() == widget.company.displayName;

  Future<void> _erase() async {
    if (!_named || _erasing) return;
    setState(() {
      _erasing = true;
      _error = null;
    });
    final admin = context.read<SuperAdminProvider>();
    final ok = await admin.eraseCompany(
      widget.company,
      withAccounts: _accounts,
      onProgress: (gone) {
        if (mounted) {
          setState(() => _gone = gone.values.fold(0, (sum, n) => sum + n));
        }
      },
    );
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        _erasing = false;
        _error = '${whyNot(admin)} What is left can be deleted again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.company.displayName;
    // What was chosen the first time holds until it is gone.
    final begun = widget.company.erasing;
    return ConsoleEditor(
      title: 'Delete $name forever?',
      saveLabel: 'Delete forever',
      takesAway: true,
      saving: _erasing,
      error: _error,
      onSave: _named ? _erase : null,
      children: [
        Text(
          begun
              ? 'It is half gone already. This takes the rest away.'
              : 'Every product, bill and customer of it goes. Nobody can bring '
                    'it back, and neither can you. Download everything first if '
                    'you are not sure.',
          style: consoleQuiet(context).copyWith(
            fontWeight: FontWeight.w600,
            color: AppTheme.danger(context),
          ),
        ),
        const SizedBox(height: 8),
        if (!begun)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _accounts,
            onChanged: _erasing
                ? null
                : (on) => setState(() => _accounts = on ?? false),
            title: const Text('Delete the accounts of its people too'),
            subtitle: const Text(
              'Only of those who are in no other company. Without this they can '
              'still sign in and open a new one.',
            ),
          ),
        const SizedBox(height: 12),
        ConsoleField(
          _name,
          label: 'Write the name to go on',
          hint: name,
          enabled: !_erasing,
          onChanged: (_) => setState(() {}),
          onDone: _erase,
        ),
        if (_erasing)
          Text(
            [
              if (_gone > 0)
                '${howMany(_gone, 'record', 'records')} deleted so far.',
              'This can take some minutes. Leave this page open until it is '
                  'done.',
            ].join(' '),
            style: consoleQuiet(context),
          ),
      ],
    );
  }
}
