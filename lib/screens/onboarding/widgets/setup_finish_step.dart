import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../services/workspace_setup_applier.dart';
import '../../../widgets/app_list_row.dart';
import '../../../widgets/glass_panel.dart';
import '../../ai/widgets/nova_orb.dart';

/// How far one [SetupStep] has got.
enum SetupStepState { waiting, running, done, failed }

/// Shows the setup being carried out, one real step at a time.
class SetupBuildingStep extends StatelessWidget {
  const SetupBuildingStep({
    super.key,
    required this.steps,
    required this.onRetry,
    required this.onContinue,
  });

  final Map<SetupStep, SetupStepState> steps;
  final VoidCallback onRetry;
  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) {
    final failed = steps.values.contains(SetupStepState.failed);
    final running = steps.values.contains(SetupStepState.running);
    final stuck = failed && !running;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: NovaOrb(
            size: 72,
            mood: stuck ? NovaMood.idle : NovaMood.thinking,
          ),
        ),
        const SizedBox(height: AppTheme.spacingLG),
        Text(
          stuck ? 'Almost there' : 'Setting up your app',
          textAlign: TextAlign.center,
          style: Theme.of(
            context,
          ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: AppTheme.spacingLG),
        GlassPanel(
          useContentVariant: true,
          padding: const EdgeInsets.all(AppTheme.spacingLG),
          child: Column(
            children: [
              for (final MapEntry(key: step, value: state) in steps.entries)
                _StepLine(label: step.label, state: state),
            ],
          ),
        ),
        if (stuck) ...[
          const SizedBox(height: AppTheme.spacingLG),
          Text(
            'Some of it did not save. Check your internet and try again. '
            'Nothing will be added twice.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppTheme.textSec(context), height: 1.4),
          ),
          const SizedBox(height: AppTheme.spacingLG),
          ElevatedButton(onPressed: onRetry, child: const Text('Try again')),
          TextButton(
            onPressed: onContinue,
            child: const Text('Continue without it'),
          ),
        ],
      ],
    );
  }
}

class _StepLine extends StatelessWidget {
  const _StepLine({required this.label, required this.state});

  final String label;
  final SetupStepState state;

  @override
  Widget build(BuildContext context) {
    final waiting = state == SetupStepState.waiting;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          SizedBox(
            width: 22,
            height: 22,
            child: switch (state) {
              SetupStepState.running => const Padding(
                padding: EdgeInsets.all(2),
                child: CircularProgressIndicator(strokeWidth: 2.4),
              ),
              SetupStepState.done => Icon(
                Icons.check_circle_rounded,
                size: 22,
                color: AppTheme.success(context),
              ),
              SetupStepState.failed => Icon(
                Icons.error_outline_rounded,
                size: 22,
                color: AppTheme.danger(context),
              ),
              SetupStepState.waiting => Icon(
                Icons.radio_button_unchecked_rounded,
                size: 22,
                color: AppTheme.iconMute(context),
              ),
            },
          ),
          const SizedBox(width: AppTheme.spacingMD),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 15,
                color: waiting
                    ? AppTheme.textTer(context)
                    : AppTheme.textPri(context),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The end of setup, and the one thing worth doing next: getting products in.
class SetupDoneStep extends StatelessWidget {
  const SetupDoneStep({
    super.key,
    required this.businessName,
    required this.isExisting,
    required this.productCount,
    required this.onFilmShop,
    required this.onScanBill,
    required this.onImport,
    required this.onScanBarcode,
    required this.onType,
  });

  final String businessName;
  final bool isExisting;

  /// Products already in the workspace.
  final int productCount;

  /// Null hides the row when the owner has switched this off.
  final VoidCallback? onFilmShop;

  /// Null hides the row for someone whose plan or role has no assistant.
  final VoidCallback? onScanBill;
  final VoidCallback onImport;
  final VoidCallback? onScanBarcode;
  final VoidCallback onType;

  @override
  Widget build(BuildContext context) {
    final name = businessName.trim().isEmpty ? 'Your app' : businessName.trim();
    // A new shop that named two products still has the rest to bring in.
    final adding = productCount == 0 || !isExisting;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Center(child: NovaOrb(size: 72)),
        const SizedBox(height: AppTheme.spacingLG),
        Text(
          isExisting ? 'Done. Your app is simpler now' : '$name is ready',
          textAlign: TextAlign.center,
          style: Theme.of(
            context,
          ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: AppTheme.spacingSM),
        Text(
          adding
              ? 'Last thing: add ${productCount == 0 ? 'your' : 'the rest of your'} '
                    'products. Pick whichever is easiest.'
              : 'Home now shows only what you use. Everything else is under '
                    '"All features".',
          textAlign: TextAlign.center,
          style: TextStyle(color: AppTheme.textSec(context), height: 1.4),
        ),
        if (adding) ...[
          const SizedBox(height: AppTheme.spacingLG),
          if (onFilmShop case final filmShop?)
            AppListRow(
              icon: Icons.videocam_rounded,
              title: 'Film your shop',
              subtitle: 'Fastest. Show your shelves, say the prices',
              highlighted: true,
              onTap: filmShop,
            ),
          if (onScanBill case final scanBill?)
            AppListRow(
              icon: Icons.document_scanner_rounded,
              title: 'Photo of a supplier bill',
              subtitle: 'I read the bill and add everything on it',
              onTap: scanBill,
            ),
          AppListRow(
            icon: Icons.upload_file_rounded,
            title: 'Excel file',
            subtitle: 'Bring a list from Tally, Vyapar or Excel',
            onTap: onImport,
          ),
          if (onScanBarcode case final scanBarcode?)
            AppListRow(
              icon: Icons.qr_code_scanner_rounded,
              title: 'Scan a barcode',
              subtitle: 'Add products one by one with the camera',
              onTap: scanBarcode,
            ),
          AppListRow(
            icon: Icons.edit_rounded,
            title: 'Type it in',
            subtitle: 'Name, price and stock',
            onTap: onType,
          ),
        ],
      ],
    );
  }
}
