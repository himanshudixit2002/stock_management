import 'package:flutter/material.dart';

import '../../../config/shop_scan_words.dart';
import '../../../config/theme.dart';
import '../../../models/shop_scan_item.dart';
import '../../../services/shop_scan/shop_scan_controller.dart';
import '../../../widgets/animations.dart';
import '../../../widgets/glass_panel.dart';
import '../../../widgets/success_check_animation.dart';
import '../../ai/widgets/nova_orb.dart';
import 'scan_visuals.dart';

/// What is about to be saved, and the few things that apply to all of it.
class ScanFinishStep extends StatelessWidget {
  const ScanFinishStep({
    super.key,
    required this.controller,
    required this.words,
    required this.locations,
    required this.location,
    required this.onLocation,
    required this.offersGst,
    required this.useGst,
    required this.onGst,
    required this.error,
    required this.onSave,
    required this.onAddMore,
    required this.onLookAgain,
  });

  final ShopScanController controller;
  final ShopScanWords words;
  final List<String> locations;
  final String location;
  final ValueChanged<String> onLocation;

  /// The shop charges GST, so rates are worth offering.
  final bool offersGst;
  final bool useGst;
  final ValueChanged<bool> onGst;

  /// Why the last save stopped, or empty.
  final String error;
  final VoidCallback onSave;
  final VoidCallback onAddMore;
  final VoidCallback onLookAgain;

  @override
  Widget build(BuildContext context) {
    final ready = controller.confirmed;
    final skipped = controller.skipped.length;
    final worth = ready
        .where((i) => !i.isExisting)
        .fold(
          0.0,
          (sum, i) => sum + (i.price?.value ?? 0) * (i.stock?.value ?? 0),
        );
    final withGst = ready.where((i) => !i.isExisting && i.gst != null).length;
    final w = words;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: NovaOrb(
            size: 76,
            mood: ready.isEmpty ? NovaMood.idle : NovaMood.happy,
          ),
        ),
        const SizedBox(height: AppTheme.spacingLG),
        Text(
          ready.isEmpty ? w.nothingToSave : w.readyToSave(ready.length),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: AppTheme.displayFamily,
            fontSize: 25,
            fontWeight: FontWeight.w800,
            color: AppTheme.textPri(context),
          ),
        ),
        const SizedBox(height: AppTheme.spacingLG),
        if (ready.isNotEmpty)
          GlassPanel(
            useContentVariant: true,
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (worth > 0)
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          w.worth,
                          style: TextStyle(
                            fontSize: 15,
                            color: AppTheme.textSec(context),
                          ),
                        ),
                      ),
                      CountUpText(
                        worth,
                        formatter: (v) => w.money(v.roundToDouble()),
                        style: TextStyle(
                          fontFamily: AppTheme.displayFamily,
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          fontFeatures: AppTheme.tabular,
                          color: AppTheme.success(context),
                        ),
                      ),
                    ],
                  ),
                if (worth > 0) const Divider(height: 24),
                for (final item in ready.take(5)) _line(context, item),
                if (ready.length > 5)
                  Text(
                    '+ ${ready.length - 5}',
                    style: TextStyle(color: AppTheme.textTer(context)),
                  ),
              ],
            ),
          ),
        if (locations.length > 1) ...[
          const SizedBox(height: AppTheme.spacingLG),
          Text(
            w.keptWhere,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: AppTheme.textPri(context),
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            children: [
              for (final place in locations)
                ChoiceChip(
                  label: Text(place),
                  selected: place == location,
                  onSelected: (_) => onLocation(place),
                ),
            ],
          ),
        ],
        if (offersGst && withGst > 0) ...[
          const SizedBox(height: AppTheme.spacingMD),
          GlassPanel(
            child: SwitchListTile(
              value: useGst,
              onChanged: onGst,
              title: Text(w.gstFor(withGst)),
              subtitle: Text(w.gstNote),
            ),
          ),
        ],
        if (skipped > 0)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '${w.skippedCount}: $skipped',
                  style: TextStyle(color: AppTheme.textTer(context)),
                ),
                TextButton(onPressed: onLookAgain, child: Text(w.lookAgain)),
              ],
            ),
          ),
        if (error.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(top: AppTheme.spacingMD),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppTheme.tint(context, AppTheme.danger(context)),
              borderRadius: BorderRadius.circular(AppTheme.radiusMD),
            ),
            child: Semantics(
              liveRegion: true,
              child: Text(error, textAlign: TextAlign.center),
            ),
          ),
        const SizedBox(height: AppTheme.spacingXL),
        if (ready.isNotEmpty)
          SizedBox(
            height: 60,
            child: FilledButton.icon(
              onPressed: onSave,
              icon: const Icon(Icons.check_circle_rounded),
              label: Text(
                w.saveAll(ready.length),
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        const SizedBox(height: 6),
        TextButton.icon(
          onPressed: onAddMore,
          icon: const Icon(Icons.add_a_photo_rounded),
          label: Text(w.addMore),
        ),
      ],
    );
  }

  Widget _line(BuildContext context, ShopScanItem item) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Expanded(
          child: Text(
            item.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: AppTheme.textPri(context)),
          ),
        ),
        const SizedBox(width: 12),
        Text(
          [
            if (!item.isExisting) words.money(item.price?.value ?? 0),
            '× ${ShopScanWords.count(item.stock?.value ?? 0, item.unit)}',
          ].join('  '),
          style: TextStyle(
            fontWeight: FontWeight.w600,
            fontFeatures: AppTheme.tabular,
            color: AppTheme.textSec(context),
          ),
        ),
      ],
    ),
  );
}

/// Saving, one product after another.
class ScanSavingStep extends StatelessWidget {
  const ScanSavingStep({
    super.key,
    required this.words,
    required this.done,
    required this.total,
  });

  final ShopScanWords words;
  final int done;
  final int total;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 72),
    child: Column(
      children: [
        SizedBox.square(
          dimension: 156,
          child: Stack(
            alignment: Alignment.center,
            children: [
              SizedBox.expand(
                child: TweenAnimationBuilder<double>(
                  tween: Tween(end: total == 0 ? 0 : done / total),
                  duration: const Duration(milliseconds: 260),
                  builder: (_, value, _) => CircularProgressIndicator(
                    value: value,
                    strokeWidth: 10,
                    strokeCap: StrokeCap.round,
                    backgroundColor: AppTheme.well(context),
                  ),
                ),
              ),
              Text(
                '$done',
                style: TextStyle(
                  fontFamily: AppTheme.displayFamily,
                  fontSize: 46,
                  fontWeight: FontWeight.w800,
                  fontFeatures: AppTheme.tabular,
                  color: AppTheme.textPri(context),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 28),
        Semantics(
          liveRegion: true,
          child: Text(
            words.saving(done, total),
            style: TextStyle(fontSize: 17, color: AppTheme.textSec(context)),
          ),
        ),
      ],
    ),
  );
}

/// The shop is in the app.
class ScanDoneStep extends StatelessWidget {
  const ScanDoneStep({
    super.key,
    required this.words,
    required this.count,
    required this.onAnother,
    required this.onSeeProducts,
  });

  final ShopScanWords words;
  final int count;
  final VoidCallback onAnother;
  final VoidCallback onSeeProducts;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 56),
          const Center(child: SuccessCheckAnimation(size: 108)),
          const SizedBox(height: 28),
          Text(
            words.saved(count),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: AppTheme.displayFamily,
              fontSize: 27,
              height: 1.2,
              fontWeight: FontWeight.w800,
              color: AppTheme.textPri(context),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            words.wellDone,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 16.5, color: AppTheme.textSec(context)),
          ),
          const SizedBox(height: 36),
          SizedBox(
            height: 58,
            child: FilledButton.icon(
              onPressed: onAnother,
              icon: const Icon(Icons.videocam_rounded),
              label: Text(
                words.anotherShelf,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 54,
            child: OutlinedButton(
              onPressed: onSeeProducts,
              child: Text(words.seeProducts),
            ),
          ),
        ],
      ),
      const Positioned.fill(child: Celebration()),
    ],
  );
}
