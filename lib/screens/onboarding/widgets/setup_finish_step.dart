import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../services/workspace_setup_applier.dart';
import '../../../widgets/brand/nova_says.dart';
import '../../../widgets/glass_panel.dart';
import '../../products/widgets/add_products_ways.dart';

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
        Text(
          stuck ? 'Almost there' : 'Setting up your app',
          style: AppTheme.display(28, color: AppTheme.textPri(context)),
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
    this.questionsLeft = 0,
    this.onGoOn,
  });

  /// What the setup talk still has to ask, and the way into it.
  final int questionsLeft;
  final VoidCallback? onGoOn;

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
    final name = businessName.trim().isEmpty
        ? 'Your shop'
        : businessName.trim();
    // A new shop that named two products still has the rest to bring in.
    final adding = productCount == 0 || !isExisting;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          isExisting ? 'Done. Your app is simpler now' : '$name is open!',
          style: AppTheme.display(28, color: AppTheme.textPri(context)),
        ),
        const SizedBox(height: AppTheme.spacingSM),
        Text(
          adding
              ? 'Your Home has what you need now, and nothing more.'
              : 'Home now shows only what you use. The rest is in "All features".',
          style: TextStyle(
            fontSize: 15.5,
            color: AppTheme.textSec(context),
            height: 1.4,
          ),
        ),
        if (questionsLeft > 0 && onGoOn != null) ...[
          const SizedBox(height: AppTheme.spacingXL),
          NovaSays(
            title: 'Shall we do the rest together?',
            text:
                '$questionsLeft short questions about your bills and stock, '
                'with pictures. Stop any time and go on later.',
            action: ElevatedButton(
              key: const Key('setup-go-on'),
              onPressed: onGoOn,
              style: ElevatedButton.styleFrom(
                minimumSize: const Size(0, 46),
                padding: const EdgeInsets.symmetric(horizontal: 22),
              ),
              child: const Text('Yes, go on'),
            ),
          ),
        ],
        if (adding) ...[
          const SizedBox(height: 28),
          Text(
            productCount == 0
                ? 'Or fill the shelves first'
                : 'Or add the rest of your products',
            style: AppTheme.display(
              18,
              weight: FontWeight.w700,
              color: AppTheme.textPri(context),
            ),
          ),
          const SizedBox(height: AppTheme.spacingSM),
          AddProductsWays(
            onVideo: onFilmShop,
            onBill: onScanBill,
            onExcel: onImport,
            onScanBarcode: onScanBarcode,
            onType: onType,
          ),
        ],
      ],
    );
  }
}
