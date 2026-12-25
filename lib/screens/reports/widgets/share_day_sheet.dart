import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../config/feature_visibility.dart';
import '../../../config/permissions.dart';
import '../../../config/theme.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/billing_settings_provider.dart';
import '../../../services/excel_service.dart' deferred as excel_service;
import '../../../services/report_files.dart' deferred as report_files;
import '../../../utils/currency.dart';
import '../../../utils/dialogs.dart';
import '../../../utils/report_message.dart';
import '../../../utils/report_range.dart';
import '../../../utils/whatsapp_share.dart';
import '../../pos/widgets/pos_ui.dart';
import '../report_data.dart';
import 'report_kit.dart';

/// Sends the chosen days to a partner, a group or an accountant.
///
/// [range] is for a page that is about one day of its own, such as Home.
Future<void> showShareDay(BuildContext context, {ReportRange? range}) =>
    showPosPanel<void>(
      context,
      maxWidth: 460,
      builder: (_) => _ShareDay(range: range),
    );

class _ShareDay extends StatefulWidget {
  const _ShareDay({this.range});

  final ReportRange? range;

  @override
  State<_ShareDay> createState() => _ShareDayState();
}

class _ShareDayState extends State<_ShareDay> {
  bool _withProfit = false;
  String _making = '';

  @override
  void initState() {
    super.initState();
    // Home does not need them, and the file made from there said "Kept in the
    // end" without the rent.
    loadForReports(context);
  }

  String _shop(BuildContext context) {
    final bills = context
        .read<BillingSettingsProvider>()
        .settings
        .businessName
        .trim();
    return bills.isNotEmpty
        ? bills
        : context.read<AuthProvider>().currentUser?.companyName ?? '';
  }

  Future<void> _file(String kind) async {
    final shop = _shop(context);
    final symbol = Money.symbolOf(context, listen: false);
    final costs = FeatureVisibility.read(context).has(AppPermissions.viewCosts);
    setState(() => _making = kind);
    try {
      final expenses = await expensesReady(context);
      if (!mounted) return;
      final report = readReport(context, range: widget.range);
      await Future.wait([
        report_files.loadLibrary(),
        excel_service.loadLibrary(),
      ]);
      final file = kind == 'pdf'
          ? await report_files.ReportFiles.pdf(
              report,
              shop: shop.isEmpty ? 'My shop' : shop,
              symbol: symbol,
              costs: costs,
              expenses: expenses,
            )
          : report_files.ReportFiles.excel(
              report,
              shop: shop,
              costs: costs,
              expenses: expenses,
            );
      await excel_service.ExcelService().saveAndShare(file);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (!mounted) return;
      setState(() => _making = '');
      showErrorSnackBar(context, 'Could not make the file. Try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final report = watchReports(context, range: widget.range).report;
    final costs = FeatureVisibility.watch(
      context,
    ).has(AppPermissions.viewCosts);
    final message = reportMessage(
      report,
      shop: _shop(context),
      symbol: Money.symbolOf(context),
      received: paymentsByName(report.moneyIn),
      withProfit: _withProfit && costs,
    );
    return PosPanel(
      title: 'Share these numbers',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppTheme.well(context),
              borderRadius: BorderRadius.circular(AppTheme.radiusMD),
            ),
            child: Text(
              message.replaceAll('*', ''),
              key: const Key('share-text'),
              style: TextStyle(
                fontSize: 14,
                height: 1.5,
                color: AppTheme.textPri(context),
              ),
            ),
          ),
          if (costs)
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Show the profit too',
                style: TextStyle(fontSize: 14.5),
              ),
              value: _withProfit,
              onChanged: (v) => setState(() => _withProfit = v),
            ),
          SizedBox(height: costs ? 4 : 12),
          FilledButton.icon(
            key: const Key('share-whatsapp'),
            style: FilledButton.styleFrom(minimumSize: const Size(0, 50)),
            onPressed: report.isEmpty
                ? null
                : () async {
                    final ok = await WhatsAppShare.shareText(
                      phone: '',
                      message: message,
                    );
                    if (!context.mounted) return;
                    if (ok) {
                      Navigator.pop(context);
                    } else {
                      showErrorSnackBar(context, 'Could not open WhatsApp.');
                    }
                  },
            icon: const Icon(Icons.send_rounded, size: 20),
            label: const Text('Send on WhatsApp'),
          ),
          const SizedBox(height: 8),
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: _Quiet(
                  icon: Icons.copy_rounded,
                  label: 'Copy',
                  onTap: () async {
                    await Clipboard.setData(ClipboardData(text: message));
                    if (!context.mounted) return;
                    Navigator.pop(context);
                    showSuccessSnackBar(context, 'Copied');
                  },
                ),
              ),
              Expanded(
                child: _Quiet(
                  icon: Icons.picture_as_pdf_rounded,
                  label: 'PDF',
                  busy: _making == 'pdf',
                  onTap: _making.isEmpty ? () => _file('pdf') : null,
                ),
              ),
              Expanded(
                child: _Quiet(
                  icon: Icons.table_chart_rounded,
                  label: 'Excel',
                  busy: _making == 'excel',
                  onTap: _making.isEmpty ? () => _file('excel') : null,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            costs
                ? 'The PDF and Excel files have every item and the profit.'
                : 'The PDF and Excel files have every item.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12.5, color: AppTheme.textSec(context)),
          ),
        ],
      ),
    );
  }
}

class _Quiet extends StatelessWidget {
  const _Quiet({
    required this.icon,
    required this.label,
    required this.onTap,
    this.busy = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) => OutlinedButton(
    style: OutlinedButton.styleFrom(
      minimumSize: const Size(0, 48),
      padding: const EdgeInsets.symmetric(horizontal: 6),
    ),
    onPressed: onTap,
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: 6,
      children: [
        busy
            ? const SizedBox.square(
                dimension: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Icon(icon, size: 18),
        Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
      ],
    ),
  );
}
