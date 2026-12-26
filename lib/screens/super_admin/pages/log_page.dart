import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../utils/date_formats.dart';
import '../../../utils/desk.dart';
import '../../../widgets/admin_search_bar.dart';
import '../../../widgets/brand/toy_block.dart';
import '../../../widgets/record_card.dart';
import '../../../widgets/records.dart';
import '../console_data.dart';
import '../console_parts.dart';
import '../console_scope.dart';
import '../console_widgets.dart';
import '../platform_log_words.dart';

/// Who did what, to whom, and when. Nobody can change a line of it.
class LogPage extends StatefulWidget {
  const LogPage({super.key});

  @override
  State<LogPage> createState() => _LogPageState();
}

class _LogPageState extends State<LogPage> {
  /// How many lines more each time.
  static const _step = 300;

  late final ConsoleData _data = context.console;
  int _limit = _step;
  LogKind? _kind;
  String? _companyId;
  String _query = '';

  late Live<List<Map<String, dynamic>>> _live = _read();

  /// What came last. It stays on the page while more of it is on the way, so that
  /// nobody has to find their place again.
  List<Map<String, dynamic>>? _rows;

  @override
  void initState() {
    super.initState();
    _live.start();
  }

  @override
  void dispose() {
    _live.dispose();
    super.dispose();
  }

  Live<List<Map<String, dynamic>>> _read() => Live(
    () => _data.admin.service.watchPlatformAuditLogs(
      limit: _limit,
      companyId: _companyId,
    ),
    fallback: 'Could not load the log.',
  )..addListener(() => setState(() => _rows = _live.value ?? _rows));

  void _readAgain() {
    _live.dispose();
    _live = _read()..start();
  }

  void _older() => setState(() {
    _limit += _step;
    _readAgain();
  });

  /// Only what was done to one company, or null for all of them.
  void _only(String? companyId) => setState(() {
    _companyId = companyId;
    _limit = _step;
    _rows = null;
    _readAgain();
  });

  void _open(PlatformLogLine line) =>
      showConsoleSheet<void>(context, _LineSheet(line: line));

  List<PlatformLogLine> _lines(List<Map<String, dynamic>> rows) {
    final q = _query.toLowerCase();
    return [
      for (final row in rows)
        if (PlatformLogLine(row) case final line
            when (_kind == null || line.kind == _kind) &&
                (q.isEmpty || _finds(line, q)))
          line,
    ];
  }

  bool _finds(PlatformLogLine line, String q) => [
    line.words,
    line.actorEmail,
    whoDid(_data, line),
    _data.companyName(line.companyId),
    for (final change in line.changes) ...[
      change.name,
      change.was ?? '',
      change.now ?? '',
    ],
  ].any((words) => words.toLowerCase().contains(q));

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    // The names in it come from the two lists.
    listenable: Listenable.merge([_data.people, _data.admin]),
    builder: (context, _) {
      final rows = _rows ?? const <Map<String, dynamic>>[];
      final lines = _lines(rows);
      final hasMore = rows.length >= _limit;
      return ConsoleFrame(
        title: 'Log',
        subtitle: 'What super admins did. Nobody can change a line',
        actions: [
          if (lines.isNotEmpty)
            ConsoleHeadButton(
              icon: Icons.copy_all_rounded,
              label: 'Copy this list',
              onPressed: () => _copy(lines),
            ),
        ],
        body: Column(
          children: [
            _tools(context),
            Expanded(
              child: ConsoleListState(
                isLoading: lines.isEmpty && _live.loading,
                error: _rows == null ? _live.error : null,
                onRetry: _live.again,
                isEmpty: lines.isEmpty,
                emptyIcon: rows.isEmpty
                    ? Icons.history_rounded
                    : Icons.search_off_rounded,
                emptyTitle: rows.isEmpty ? 'Nothing yet' : 'Nothing found',
                emptySubtitle: rows.isEmpty
                    ? 'Whatever is changed in this console gets a line here.'
                    : hasMore
                    ? 'It is not in the newest ${consoleNumber(rows.length)} '
                          'lines. Look in the older ones, or try another word.'
                    : 'Try another word, or all kinds.',
                emptyButton: hasMore ? ('Older ones', _older) : null,
                child: _list(lines, hasMore: hasMore),
              ),
            ),
          ],
        ),
      );
    },
  );

  Widget _tools(BuildContext context) => ListTools(
    search: AdminSearchBar<void, void>(
      hintText: Desk.of(context)
          ? 'A name, an email, a word'
          : 'Search the log',
      onChanged: (words) => setState(() => _query = words),
    ),
    chips: [
      ChoiceChip(
        label: const Text('All'),
        selected: _kind == null,
        onSelected: (_) => setState(() => _kind = null),
      ),
      for (final kind in LogKind.values)
        ChoiceChip(
          label: Text(kind.label),
          selected: kind == _kind,
          onSelected: (_) =>
              setState(() => _kind = kind == _kind ? null : kind),
        ),
    ],
    end: ConstrainedBox(
      // A long name would push the kinds off the page.
      constraints: const BoxConstraints(maxWidth: 240),
      child: _companyId == null
          ? OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40)),
              onPressed: () async {
                final id = await chooseCompany(context);
                if (id != null && mounted) _only(id);
              },
              icon: const Icon(Icons.storefront_rounded, size: 18),
              label: const Text('One company'),
            )
          : InputChip(
              label: Text(
                _data.companyName(_companyId!),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              onDeleted: () => _only(null),
              deleteButtonTooltipMessage: 'All companies',
            ),
    ),
  );

  Widget _list(List<PlatformLogLine> lines, {required bool hasMore}) =>
      Records<PlatformLogLine>(
        records: lines,
        idOf: (line) => line.id,
        onOpen: _open,
        groupOf: (line) => _dayOf(line.at),
        foot: !hasMore && _live.value != null
            ? null
            : Center(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 24),
                  child: _live.loading
                      ? Text('Loading', style: consoleQuiet(context))
                      : TextButton(
                          onPressed: _live.error == null ? _older : _live.again,
                          child: Text(
                            _live.error == null
                                ? 'Older ones'
                                : '${_live.error} Try again',
                          ),
                        ),
                ),
              ),
        card: (context, line) => RecordCard(
          leading: ToyBlock(icon: line.icon, color: line.color),
          title: line.words,
          subtitle: [
            whoDid(_data, line),
            if (line.at case final at?) AppDates.time.format(at),
          ].join(', '),
          badges: [
            if (line.trouble case final trouble?)
              StatusBadge(trouble, color: AppTheme.dangerColor),
          ],
          onTap: () => _open(line),
        ),
        columns: [
          RecordColumn(
            'What',
            flex: 4,
            cell: (_, line) => NameCell(
              line.words,
              // What broke off is marked, and says so under it.
              picture: Badge(
                isLabelVisible: line.trouble != null,
                backgroundColor: AppTheme.dangerColor,
                textColor: Colors.white,
                label: const Text('!'),
                child: ToyBlock(icon: line.icon, color: line.color, size: 34),
              ),
              line: _shortly(line),
            ),
          ),
          RecordColumn(
            'Company',
            from: 900,
            by: (line) => _company(line).toLowerCase(),
            cell: (_, line) => TextCell(_company(line)),
          ),
          RecordColumn(
            'Who',
            from: 700,
            by: (line) => whoDid(_data, line),
            cell: (_, line) => TextCell(whoDid(_data, line)),
          ),
          RecordColumn(
            'When',
            width: 90,
            by: (line) => line.at,
            cell: (_, line) =>
                TextCell(line.at == null ? '' : AppDates.time.format(line.at!)),
          ),
        ],
      );

  String _company(PlatformLogLine line) {
    final name = _data.companyName(line.companyId);
    // Under "What" already.
    return name == line.name ? '' : name;
  }

  static String _dayOf(DateTime? at) {
    if (at == null) return 'Just now';
    return switch (-AppDates.daysUntil(at, now: DateTime.now())) {
      0 => 'Today',
      1 => 'Yesterday',
      _ => AppDates.of('EEEE, d MMM yyyy').format(at),
    };
  }

  /// The first thing that changed, on the line itself.
  static String? _shortly(PlatformLogLine line) {
    final trouble = line.trouble;
    if (trouble != null) return trouble;
    final changes = line.changes;
    if (changes.isEmpty) return null;
    final first = changes.first;
    final was = first.was == null || first.now == null ? '' : '${first.was} → ';
    return [
      '${first.name}: $was${first.now ?? first.was}',
      if (changes.length > 1) '${changes.length - 1} more',
    ].join(', ');
  }

  Future<void> _copy(List<PlatformLogLine> lines) => copyRowsAsTsv(
    context,
    headers: const ['When', 'Who', 'What', 'Company', 'Changed'],
    rows: [
      for (final line in lines)
        [
          if (line.at case final at?) AppDates.dayTime.format(at) else '',
          whoDid(_data, line),
          line.words,
          _data.companyName(line.companyId),
          [
            for (final c in line.changes)
              '${c.name}: ${c.was ?? ''} -> ${c.now ?? ''}',
          ].join('; '),
        ],
    ],
  );
}

/// One line of the log with everything in it.
class _LineSheet extends StatelessWidget {
  const _LineSheet({required this.line});

  final PlatformLogLine line;

  @override
  Widget build(BuildContext context) {
    final console = context.console;
    final nav = context.consoleNav;
    final company = console.companyName(line.companyId);
    final target = '${line.data['targetId'] ?? ''}';
    final person = line.kind == LogKind.people ? console.people[target] : null;
    void go(VoidCallback open) {
      Navigator.pop(context);
      open();
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              ToyBlock(icon: line.icon, color: line.color, size: 44),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  line.words,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (line.trouble case final trouble?) ConsoleFact('State', trouble),
          ConsoleFact('Who', whoDid(console, line)),
          if (line.actorEmail.isNotEmpty &&
              line.actorEmail != whoDid(console, line))
            ConsoleFact('Email', line.actorEmail),
          if (nameByUid(console, line.actorUid) == null &&
              line.actorUid.isNotEmpty)
            ConsoleFact('Their id', line.actorUid, copyAs: 'Id'),
          if (line.at case final at?)
            ConsoleFact('When', AppDates.dayTime.format(at)),
          if (line.changes.isNotEmpty) ...[
            const Divider(height: 28),
            LogChanges(line.changes),
          ],
          if (company.isNotEmpty || person != null) const Divider(height: 28),
          if (company.isNotEmpty)
            ConsoleRow(
              side: 0,
              leading: LetterBlock(company, size: 40),
              title: company,
              detail: 'Its page',
              onTap: () => go(() => nav.openCompany(line.companyId)),
            ),
          if (person != null)
            ConsoleRow(
              side: 0,
              leading: LetterBlock(person.name, size: 40),
              title: person.name,
              detail: 'Their page',
              onTap: () => go(() => nav.openPerson(target)),
            ),
        ],
      ),
    );
  }
}
