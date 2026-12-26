import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/app_navigation.dart';
import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/serial_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/serial_provider.dart';
import '../../providers/service_job_provider.dart';
import '../../utils/date_formats.dart';
import '../../utils/dialogs.dart';
import '../../utils/product_look.dart';
import '../../widgets/animations.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/record_card.dart';

/// The colour that goes with where a unit is now.
Color serialStatusColor(SerialStatus status) => switch (status) {
  SerialStatus.inStock => AppTheme.successColor,
  SerialStatus.allocated => AppTheme.infoColor,
  SerialStatus.sold => AppTheme.indigoColor,
  SerialStatus.returned => AppTheme.warningColor,
  SerialStatus.scrapped => AppTheme.dangerColor,
};

/// One unit: where it is, what has happened to it, and what to do next.
class SerialDetailSheet extends StatefulWidget {
  const SerialDetailSheet({
    super.key,
    required this.serial,
    required this.userId,
    required this.userName,
  });

  final SerialModel serial;
  final String userId;
  final String userName;

  @override
  State<SerialDetailSheet> createState() => _SerialDetailSheetState();
}

class _SerialDetailSheetState extends State<SerialDetailSheet> {
  late SerialModel _serial = widget.serial;

  /// Why the last change was not saved. Told in the sheet: a message at the
  /// bottom of the page stands behind it, where nobody sees it.
  String? _problem;

  Future<void> _move(SerialStatus status) async {
    final note = await showDialog<String>(
      context: context,
      builder: (_) => _NoteDialog(status),
    );
    if (note == null || !mounted) return;

    final provider = context.read<SerialProvider>();
    final ok = await provider.changeStatus(
      serial: _serial,
      status: status,
      userId: widget.userId,
      userName: widget.userName,
      note: note,
    );
    if (!mounted) return;
    if (!ok) {
      setState(
        () => _problem = provider.errorMessage ?? 'Could not save. Try again.',
      );
      return;
    }
    setState(() {
      _problem = null;
      _serial = _serial.withEvent(
        SerialEvent(
          action: SerialModel.statusLabelOf(status),
          note: note,
          userId: widget.userId,
          userName: widget.userName,
          at: DateTime.now(),
        ),
        status: status,
      );
    });
    showSuccessSnackBar(
      context,
      '${_serial.serialNumber} is now ${_serial.statusLabel.toLowerCase()}.',
    );
  }

  Future<void> _delete() async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Delete ${_serial.serialNumber}?',
      message:
          'This item and its history are deleted forever. Mark it as scrap '
          'to keep the record.',
    );
    if (!confirmed || !mounted) return;
    final provider = context.read<SerialProvider>();
    final ok = await provider.deleteSerial(_serial.id);
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
      showSuccessSnackBar(context, 'Deleted ${_serial.serialNumber}.');
    } else {
      setState(
        () => _problem = provider.errorMessage ?? 'Could not delete it.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final canManage = context.select<AuthProvider, bool>(
      (a) =>
          a.currentUser?.hasPermission(AppPermissions.manageSerials) ?? false,
    );
    final busy = context.watch<SerialProvider>().isBusy;
    final history = _serial.history.reversed.toList();

    return SlideUpSheet(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ProductAvatar(
                  look: ProductLook.named(_serial.productName),
                  size: 56,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _serial.serialNumber,
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _serial.productName,
                        style: TextStyle(
                          fontSize: 14,
                          color: AppTheme.textSec(context),
                        ),
                      ),
                      const SizedBox(height: 8),
                      StatusBadge(
                        _serial.statusLabel,
                        color: serialStatusColor(_serial.status),
                      ),
                    ],
                  ),
                ),
                if (canManage)
                  IconButton(
                    onPressed: busy ? null : _delete,
                    icon: const Icon(Icons.delete_outline_rounded),
                    tooltip: 'Delete',
                  ),
              ],
            ),
            _Facts([
              if (_serial.location.isNotEmpty) ('Place', _serial.location),
              if (_serial.batchNumber.isNotEmpty)
                ('Batch', _serial.batchNumber),
              if (_serial.warrantyUntil case final until?)
                (
                  'Warranty',
                  _serial.isUnderWarranty
                      ? 'Until ${AppDates.day.format(until)}'
                      : 'Ended on ${AppDates.day.format(until)}',
                ),
              if (_serial.referenceLabel.isNotEmpty)
                ('Last document', _serial.referenceLabel),
            ]),
            if (_problem case final problem?)
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    problem,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.danger(context),
                    ),
                  ),
                ),
              ),
            if (canManage) ...[
              const _Heading('Mark it as'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final status in SerialStatus.values)
                    if (status != _serial.status)
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 44),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 10,
                          ),
                        ),
                        onPressed: busy ? null : () => _move(status),
                        child: Text(SerialModel.statusLabelOf(status)),
                      ),
                ],
              ),
            ],
            _serviceSection(context),
            const _Heading('What happened to it'),
            if (history.isEmpty)
              Text(
                'Nothing written down yet.',
                style: TextStyle(
                  fontSize: 14,
                  color: AppTheme.textSec(context),
                ),
              )
            else
              for (final event in history)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 5),
                        child: Icon(
                          Icons.circle,
                          size: 9,
                          color: AppTheme.primary(context),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              event.action,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.textPri(context),
                              ),
                            ),
                            Text(
                              [
                                AppDates.dayTime.format(event.at),
                                if (event.userName.isNotEmpty)
                                  'by ${event.userName}',
                                if (event.note.isNotEmpty) event.note,
                              ].join(', '),
                              style: TextStyle(
                                fontSize: 13,
                                height: 1.4,
                                color: AppTheme.textSec(context),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

/// Repairs raised against this unit, and the button that raises another.
///
/// Serial tracking exists so a unit can be identified after it is sold; this is
/// the sheet where somebody standing at a counter with the unit in their hand
/// actually needs that, so the service history lives here rather than only on
/// the service list.
extension _SerialServiceSection on _SerialDetailSheetState {
  Widget _serviceSection(BuildContext context) {
    final user = context.watch<AuthProvider>().currentUser;
    if (user == null ||
        !user.hasPermission(AppPermissions.viewServiceJobs) ||
        !pageIsOpen(context, AppRoutes.serviceJobs)) {
      return const SizedBox.shrink();
    }
    final jobs = context.watch<ServiceJobProvider>().forSerial(_serial.id);
    final canRaise = user.hasPermission(AppPermissions.manageServiceJobs);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Heading(
          'Repairs',
          trailing: canRaise
              ? TextButton(
                  onPressed: () {
                    Navigator.of(context).pop();
                    context.pushAppRoute(
                      AppRoutes.createServiceJob,
                      extra: _serial,
                    );
                  },
                  child: const Text('New repair'),
                )
              : null,
        ),
        if (jobs.isEmpty)
          Text(
            'This unit has never been back.',
            style: TextStyle(fontSize: 14, color: AppTheme.textSec(context)),
          )
        else
          for (final job in jobs)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: RecordCard(
                title: job.faultDescription.isNotEmpty
                    ? job.faultDescription
                    : job.jobNumber.isNotEmpty
                    ? job.jobNumber
                    : 'Repair',
                subtitle:
                    job.faultDescription.isNotEmpty && job.jobNumber.isNotEmpty
                    ? '${job.jobNumber}, came in ${AppDates.day.format(job.receivedAt)}'
                    : 'Came in ${AppDates.day.format(job.receivedAt)}',
                badges: [
                  StatusBadge(
                    job.statusLabel,
                    color: job.isOpen
                        ? AppTheme.warning(context)
                        : AppTheme.success(context),
                  ),
                ],
                onTap: () {
                  Navigator.of(context).pop();
                  context.pushAppRoute(
                    AppRoutes.serviceJobDetail,
                    extra: job.id,
                  );
                },
              ),
            ),
      ],
    );
  }
}

/// Asks for a note, which may stay empty. Gives nothing back when it is closed,
/// so an empty text means "no note" and not "do not do it".
class _NoteDialog extends StatefulWidget {
  const _NoteDialog(this.status);

  final SerialStatus status;

  @override
  State<_NoteDialog> createState() => _NoteDialogState();
}

class _NoteDialogState extends State<_NoteDialog> {
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _save() => Navigator.pop(context, _note.text.trim());

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    constraints: const BoxConstraints(maxWidth: 440),
    title: Text(
      'Mark as ${SerialModel.statusLabelOf(widget.status).toLowerCase()}',
    ),
    content: TextField(
      controller: _note,
      autofocus: true,
      textInputAction: TextInputAction.done,
      scrollPadding: const EdgeInsets.only(bottom: 100),
      onSubmitted: (_) => _save(),
      decoration: const InputDecoration(
        labelText: 'Note (optional)',
        hintText: 'Why, or a bill number (optional)',
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      ShimmerButton.inDialog(label: 'Save', onPressed: _save),
    ],
  );
}

class _Heading extends StatelessWidget {
  const _Heading(this.text, {this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 14),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Row(
        children: [
          Expanded(
            child: Text(text, style: Theme.of(context).textTheme.titleLarge),
          ),
          ?trailing,
        ],
      ),
    ),
  );
}

/// What is known about the unit: names on the left, answers on the right.
class _Facts extends StatelessWidget {
  const _Facts(this.facts);

  final List<(String, String)> facts;

  @override
  Widget build(BuildContext context) {
    if (facts.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: GlassPanel(
        useContentVariant: true,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
        child: Column(
          children: [
            for (final (i, (label, value)) in facts.indexed) ...[
              if (i > 0) Divider(height: 1, color: AppTheme.dividerC(context)),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 11),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 2,
                      child: Text(
                        label,
                        style: TextStyle(
                          fontSize: 14,
                          color: AppTheme.textSec(context),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 3,
                      child: Text(
                        value,
                        textAlign: TextAlign.end,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.textPri(context),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
