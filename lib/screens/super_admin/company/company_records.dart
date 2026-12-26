import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../models/company_model.dart';
import '../../../services/super_admin_service.dart';
import '../../../utils/currency.dart';
import '../../../utils/date_formats.dart';
import '../../../utils/desk.dart';
import '../../../utils/parse_helpers.dart';
import '../../../utils/responsive.dart';
import '../../../widgets/admin_search_bar.dart';
import '../../../widgets/app_list_row.dart';
import '../../../widgets/brand/toy_block.dart';
import '../../../widgets/document_sheet.dart';
import '../../../widgets/record_card.dart';
import '../../../widgets/records.dart';
import '../console_parts.dart';
import '../console_widgets.dart';
import 'company_data.dart';

/// Everything a company has saved, kind by kind, to look at. To change
/// something, one works inside.
class CompanyRecords extends StatefulWidget {
  const CompanyRecords({super.key, required this.company, required this.data});

  final CompanyModel company;
  final CompanyData data;

  @override
  State<CompanyRecords> createState() => _CompanyRecordsState();
}

class _CompanyRecordsState extends State<CompanyRecords> {
  String? _open;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.data.counts,
    builder: (context, _) {
      final asked = widget.data.counts;
      final counts = asked.value ?? const <String, int?>{};
      // Null could not be counted, and there may be something.
      final some = [
        for (final c in SuperAdminService.shownCollections)
          if (counts[c.name] != 0) c,
      ];
      return ConsoleListState(
        isLoading: asked.value == null && asked.error == null,
        error: asked.value == null ? asked.error : null,
        onRetry: asked.again,
        isEmpty: some.isEmpty,
        emptyIcon: Icons.inbox_rounded,
        emptyTitle: 'Nothing saved yet',
        emptySubtitle: 'What its people add shows here.',
        child: LayoutBuilder(
          builder: (context, box) {
            final beside = Desk.of(context) && box.maxWidth >= 860;
            final open = _open ?? (beside ? some.firstOrNull?.name : null);
            final list = _kinds(some, counts, open, beside);
            if (!beside) {
              return open == null
                  ? list
                  : _Browser(
                      key: ValueKey(open),
                      companyId: widget.company.id,
                      name: open,
                      count: counts[open],
                      onBack: () => setState(() => _open = null),
                    );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(width: 290, child: list),
                Expanded(
                  child: open == null
                      ? const SizedBox.shrink()
                      : _Browser(
                          key: ValueKey(open),
                          companyId: widget.company.id,
                          name: open,
                          count: counts[open],
                        ),
                ),
              ],
            );
          },
        ),
      );
    },
  );

  Widget _kinds(
    List<CompanyCollection> kinds,
    Map<String, int?> counts,
    String? open,
    bool beside,
  ) => ListView(
    padding: EdgeInsets.fromLTRB(
      Responsive.horizontalPadding(context),
      12,
      beside ? 0 : Responsive.horizontalPadding(context),
      32,
    ),
    children: [
      RowPanel(
        children: [
          for (final kind in kinds)
            AppListRow(
              title: kind.label,
              dense: true,
              highlighted: beside && kind.name == open,
              showChevron: false,
              trailing: Text(
                counts[kind.name] == null
                    ? '?'
                    : consoleNumber(counts[kind.name]!),
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  fontFeatures: AppTheme.tabular,
                  color: AppTheme.textSec(context),
                ),
              ),
              onTap: () => setState(() => _open = kind.name),
            ),
        ],
      ),
    ],
  );
}

/// The newest records of one kind, whatever is in them.
class _Browser extends StatefulWidget {
  const _Browser({
    super.key,
    required this.companyId,
    required this.name,
    required this.count,
    this.onBack,
  });

  final String companyId;
  final String name;

  /// How many there are in all. Null is not known.
  final int? count;
  final VoidCallback? onBack;

  @override
  State<_Browser> createState() => _BrowserState();
}

class _BrowserState extends State<_Browser> {
  static const _atMost = 200;

  late final CompanyCollection? _kind = SuperAdminService.collectionNamed(
    widget.name,
  );
  String _query = '';

  @override
  Widget build(BuildContext context) => LiveBuilder<List<Map<String, dynamic>>>(
    open: (admin) => admin.service.watchCompanyCollection(
      widget.companyId,
      widget.name,
      limit: _atMost,
    ),
    fallback: 'Could not read these records.',
    builder: (context, live) {
      final rows = live.value ?? const <Map<String, dynamic>>[];
      final q = _query.toLowerCase();
      final shown = q.isEmpty
          ? rows
          : [
              for (final row in rows)
                // There is no list of fields for forty kinds of records.
                if (row.values.any((v) => '$v'.toLowerCase().contains(q))) row,
            ];
      final all = widget.count;
      return Column(
        children: [
          Row(
            children: [
              if (widget.onBack case final onBack?)
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: IconButton(
                    tooltip: 'All kinds of records',
                    onPressed: onBack,
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                ),
              Expanded(
                child: ListTools(
                  search: AdminSearchBar<void, void>(
                    hintText: 'Search ${_kind?.label.toLowerCase() ?? ''}',
                    onChanged: (words) => setState(() => _query = words),
                  ),
                  end: Text(
                    all != null && all > rows.length && rows.isNotEmpty
                        ? 'The newest ${consoleNumber(rows.length)} of '
                              '${consoleNumber(all)}'
                        : howMany(shown.length, 'record', 'records'),
                    style: consoleQuiet(context),
                  ),
                ),
              ),
            ],
          ),
          Expanded(
            child: ConsoleListState(
              isLoading: live.loading,
              error: live.value == null ? live.error : null,
              onRetry: live.again,
              isEmpty: shown.isEmpty,
              emptyIcon: Icons.inbox_rounded,
              emptyTitle: rows.isEmpty ? 'Nothing here' : 'Nothing found',
              emptySubtitle: rows.isEmpty
                  ? null
                  : all != null && all > rows.length
                  ? 'Only the newest ${consoleNumber(rows.length)} are looked '
                        'through here. For an older one, look inside.'
                  : 'Try other words.',
              child: Records<Map<String, dynamic>>(
                records: shown,
                idOf: (row) => '${row['id']}',
                onOpen: _show,
                card: (context, row) => RecordCard(
                  leading: LetterBlock(_titleOf(row)),
                  title: _titleOf(row),
                  subtitle: _dayOf(row),
                  badges: [
                    if (_stateOf(row) case final state when state.isNotEmpty)
                      StatusBadge(state, color: AppTheme.infoColor),
                  ],
                  amount: _amountOf(row),
                  onTap: () => _show(row),
                ),
                columns: [
                  RecordColumn(
                    'What',
                    flex: 3,
                    by: (row) => _titleOf(row).toLowerCase(),
                    cell: (_, row) => NameCell(
                      _titleOf(row),
                      line: _titleOf(row) == '${row['id']}'
                          ? null
                          : '${row['id']}',
                    ),
                  ),
                  RecordColumn(
                    'State',
                    width: 110,
                    from: 620,
                    by: _stateOf,
                    cell: (_, row) => TextCell(_stateOf(row)),
                  ),
                  RecordColumn(
                    'Amount',
                    width: 100,
                    end: true,
                    from: 560,
                    by: _sumOf,
                    cell: (_, row) => FigureCell(_amountOf(row)),
                  ),
                  RecordColumn(
                    'When',
                    width: 168,
                    from: 700,
                    by: (row) => _stampOf(row)?.toDate(),
                    cell: (_, row) => TextCell(_dayOf(row)),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    },
  );

  void _show(Map<String, dynamic> row) => showDocumentSheet(
    context,
    title: _titleOf(row),
    subtitle: '${_kind?.label ?? widget.name}, ${row['id']}',
    data: row,
  );

  /// The field that says most what it is. Else its id.
  static String _titleOf(Map<String, dynamic> row) {
    for (final key in const [
      'name',
      'title',
      'invoiceNumber',
      'orderNumber',
      'poNumber',
      'soNumber',
      'quoteNumber',
      'shipmentNumber',
      'jobNumber',
      'referenceNumber',
      'registerName',
      'serialNumber',
      'productName',
      'outputProductName',
      'customerName',
      'vendorName',
      'entityName',
      'message',
      'reference',
      'email',
    ]) {
      final said = safeString(row[key]).trim();
      if (said.isNotEmpty) return said;
    }
    return '${row['id']}';
  }

  static String _stateOf(Map<String, dynamic> row) =>
      plainWords(safeString(row['status'], safeString(row['type'])));

  static num? _sumOf(Map<String, dynamic> row) {
    for (final key in const ['grandTotal', 'totalAmount', 'total', 'amount']) {
      if (row[key] case final num sum) return sum;
    }
    return null;
  }

  static String? _amountOf(Map<String, dynamic> row) => switch (_sumOf(row)) {
    null => null,
    // In the money of the shop, which a record does not name.
    final sum => Money.number(sum, symbol: AppTheme.currencySymbol),
  };

  Timestamp? _stampOf(Map<String, dynamic> row) {
    for (final key in [_kind?.orderBy ?? '', 'createdAt', 'updatedAt']) {
      if (row[key] case final Timestamp at) return at;
    }
    return null;
  }

  String _dayOf(Map<String, dynamic> row) => switch (_stampOf(row)) {
    null => '',
    final at => AppDates.dayTime.format(at.toDate()),
  };
}

/// What was done in a company: by its own people, and by super admins.
class CompanyLog extends StatefulWidget {
  const CompanyLog({super.key, required this.company});

  final CompanyModel company;

  @override
  State<CompanyLog> createState() => _CompanyLogState();
}

class _CompanyLogState extends State<CompanyLog> {
  bool _here = false;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      ListTools(
        chips: [
          for (final (label, here) in const [
            ('By its people', false),
            ('By super admins', true),
          ])
            ChoiceChip(
              label: Text(label),
              selected: here == _here,
              onSelected: (_) => setState(() => _here = here),
            ),
        ],
      ),
      Expanded(
        child: _here
            ? ConsolePageList(
                children: [
                  DoneHere(
                    companyId: widget.company.id,
                    limit: 100,
                    title: 'Done here by super admins',
                  ),
                ],
              )
            : _ShopLog(companyId: widget.company.id),
      ),
    ],
  );
}

/// The company's own log, as it writes it.
class _ShopLog extends StatelessWidget {
  const _ShopLog({required this.companyId});

  final String companyId;

  static const _atMost = 200;

  static String _whenOf(Map<String, dynamic> row) => switch (row['timestamp']) {
    final Timestamp at => AppDates.dayTime.format(at.toDate()),
    _ => '',
  };

  static String _whoOf(Map<String, dynamic> row) =>
      safeString(row['userName'], 'Somebody');

  static String _aboutOf(Map<String, dynamic> row) =>
      safeString(row['entityName'], plainWords(safeString(row['entityType'])));

  @override
  Widget build(BuildContext context) => LiveBuilder<List<Map<String, dynamic>>>(
    open: (admin) => admin.service.watchCompanyCollection(
      companyId,
      'auditLogs',
      limit: _atMost,
    ),
    fallback: 'Could not load its log.',
    builder: (context, live) {
      final rows = live.value ?? const <Map<String, dynamic>>[];
      void show(Map<String, dynamic> row) => showDocumentSheet(
        context,
        title: plainWords(safeString(row['action'])),
        subtitle: _whenOf(row),
        data: row,
      );
      return ConsoleListState(
        isLoading: live.loading,
        error: live.value == null ? live.error : null,
        onRetry: live.again,
        isEmpty: rows.isEmpty,
        emptyIcon: Icons.history_rounded,
        emptyTitle: 'Nothing yet',
        emptySubtitle: 'What its people do in the app shows here.',
        child: Records<Map<String, dynamic>>(
          records: rows,
          idOf: (row) => '${row['id']}',
          onOpen: show,
          head: rows.length < _atMost
              ? null
              : Text(
                  'The newest ${consoleNumber(_atMost)}',
                  style: consoleQuiet(context),
                ),
          card: (context, row) => RecordCard(
            leading: const ToyBlock(
              icon: Icons.history_rounded,
              color: AppTheme.accentColor,
              size: 44,
            ),
            title: [
              plainWords(safeString(row['action'])),
              if (_aboutOf(row).isNotEmpty) _aboutOf(row),
            ].join(': '),
            subtitle: '${_whoOf(row)}, ${_whenOf(row)}',
            onTap: () => show(row),
          ),
          columns: [
            RecordColumn(
              'What',
              flex: 2,
              cell: (_, row) => TextCell(
                plainWords(safeString(row['action'])),
                strong: true,
                color: AppTheme.textPri(context),
              ),
            ),
            RecordColumn(
              'About',
              flex: 3,
              cell: (_, row) => TextCell(_aboutOf(row)),
            ),
            RecordColumn(
              'Who',
              from: 640,
              cell: (_, row) => TextCell(_whoOf(row)),
            ),
            RecordColumn(
              'When',
              width: 168,
              cell: (_, row) => TextCell(_whenOf(row)),
            ),
          ],
        ),
      );
    },
  );
}
