import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/theme.dart';
import '../../../providers/super_admin_provider.dart';
import '../../../utils/date_formats.dart';
import '../../../widgets/animated_list_item.dart';
import '../../../widgets/brand/toy_block.dart';
import '../console_widgets.dart';

/// What platform admins did, across every company.
///
/// The per-company `auditLogs` records what a tenant did to its own data;
/// nothing recorded what someone with cross-tenant powers did to a tenant.
/// This is that record, and the rules make it append-only so it cannot be
/// tidied away by the person it describes.
class PlatformAuditSection extends StatefulWidget {
  const PlatformAuditSection({super.key});

  @override
  State<PlatformAuditSection> createState() => _PlatformAuditSectionState();
}

class _PlatformAuditSectionState extends State<PlatformAuditSection> {
  static const double _width = 760;

  String _query = '';
  String? _actionFilter;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        context.read<SuperAdminProvider>().startWatchingPlatformAudit();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<SuperAdminProvider>();
    final all = provider.platformAuditLogs;

    final actions =
        all
            .map((l) => l['action'] as String? ?? '')
            .where((a) => a.isNotEmpty)
            .toSet()
            .toList()
          ..sort();

    final q = _query.toLowerCase();
    final visible = all.where((l) {
      if (_actionFilter != null && l['action'] != _actionFilter) return false;
      if (q.isEmpty) return true;
      return [
        l['actorEmail'],
        l['actorUid'],
        l['targetName'],
        l['targetId'],
        l['action'],
        // As it is written on the card, too.
        _doneInWords(l['action'] as String? ?? ''),
      ].any((v) => (v as String? ?? '').toLowerCase().contains(q));
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ConsoleSearch<void>(
          hint: 'Search the log',
          wideHint: 'Search by admin, company or what was done',
          maxWidth: _width,
          onChanged: (v) => setState(() => _query = v),
          chips: [
            [
              ChoiceChip(
                label: Text('All (${all.length})'),
                selected: _actionFilter == null,
                onSelected: (_) => setState(() => _actionFilter = null),
              ),
              for (final action in actions)
                ChoiceChip(
                  label: Text(
                    '${_doneInWords(action)} '
                    '(${all.where((l) => l['action'] == action).length})',
                  ),
                  selected: _actionFilter == action,
                  onSelected: (_) => setState(
                    () =>
                        _actionFilter = _actionFilter == action ? null : action,
                  ),
                ),
            ],
          ],
        ),
        Expanded(
          child: ConsoleListState(
            // An explicit flag: "no rows" is a legitimate state for this log,
            // and inferring loading from an empty list meant a platform with
            // nothing recorded yet spun forever.
            isLoading: provider.platformAuditLoading,
            error: provider.platformAuditError,
            isEmpty: visible.isEmpty,
            emptyIcon: Icons.history_rounded,
            emptyTitle: all.isEmpty ? 'Nothing yet' : 'Nothing found',
            emptySubtitle: all.isEmpty
                ? 'It is written down here when a platform admin changes a '
                      'plan, stops, deletes or looks inside a company.'
                : 'You can search by admin, company or what was done.',
            onRetry: provider.retryPlatformAudit,
            child: LayoutBuilder(
              builder: (context, box) {
                final side = ConsolePageList.sideOf(
                  context,
                  box.maxWidth,
                  _width,
                );
                return ListView.builder(
                  padding: EdgeInsets.fromLTRB(side, 0, side, 32),
                  itemCount: visible.length,
                  itemBuilder: (context, i) {
                    final day = _dayOf(visible[i]);
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (i == 0 || day != _dayOf(visible[i - 1]))
                          ConsoleSectionTitle(title: day),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: AnimatedListItem(
                            index: i,
                            child: _LogCard(visible[i]),
                          ),
                        ),
                      ],
                    );
                  },
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  /// The heading over the entries of a day.
  static String _dayOf(Map<String, dynamic> log) {
    final at = _timeOf(log);
    if (at == null) return 'Day not known';
    final today = DateUtils.dateOnly(DateTime.now());
    final day = DateUtils.dateOnly(at);
    if (day == today) return 'Today';
    if (day == DateUtils.addDaysToDate(today, -1)) return 'Yesterday';
    return AppDates.day.format(day);
  }
}

DateTime? _timeOf(Map<String, dynamic> log) {
  final at = log['timestamp'];
  return at is Timestamp ? at.toDate() : null;
}

/// What the stored name of an action means.
String _doneInWords(String action) => switch (action) {
  'plan.set' => 'Plan changed',
  'status.active' => 'Made active',
  'status.suspended' => 'Stopped',
  'status.deleted' => 'Deleted',
  'company.purge' => 'Deleted forever',
  'inspect.enter' => 'Looked inside',
  'inspect.exit' => 'Finished looking',
  _ => plainWords(action),
};

class _LogCard extends StatelessWidget {
  const _LogCard(this.log);

  final Map<String, dynamic> log;

  @override
  Widget build(BuildContext context) {
    final action = log['action'] as String? ?? '';
    final done = action.isEmpty ? 'Not known' : _doneInWords(action);
    final target =
        log['targetName'] as String? ?? log['targetId'] as String? ?? '';
    final actor =
        log['actorEmail'] as String? ??
        log['actorUid'] as String? ??
        'an admin who is not known';
    final at = _timeOf(log);

    return ConsoleDocTile(
      data: log,
      leading: ToyBlock(
        icon: _iconFor(action),
        color: _colorFor(action),
        size: 44,
      ),
      title: target.isEmpty ? done : target,
      subtitle: target.isEmpty ? null : done,
      note: at == null ? null : AppDates.time.format(at),
      below: 'By $actor',
      sheetTitle: done,
    );
  }

  static IconData _iconFor(String action) {
    if (action.startsWith('plan')) return Icons.sell_rounded;
    if (action.startsWith('inspect')) return Icons.visibility_rounded;
    if (action.contains('purge')) return Icons.delete_forever_rounded;
    if (action.contains('suspended')) return Icons.pause_rounded;
    if (action.contains('deleted')) return Icons.delete_rounded;
    if (action.contains('active')) return Icons.play_arrow_rounded;
    return Icons.history_rounded;
  }

  static Color _colorFor(String action) {
    if (action.contains('purge') || action.contains('deleted')) {
      return AppTheme.dangerColor;
    }
    if (action.contains('suspended')) return AppTheme.warningColor;
    if (action.contains('active')) return AppTheme.successColor;
    if (action.startsWith('inspect')) return AppTheme.indigoColor;
    if (action.startsWith('plan')) return AppTheme.violetColor;
    return AppTheme.infoColor;
  }
}
