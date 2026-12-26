import 'package:flutter/material.dart';

import '../../../config/motion.dart';
import '../../../config/shop_scan_words.dart';
import '../../../config/theme.dart';
import '../../../models/shop_scan_item.dart';
import '../../../services/shop_scan/shop_scan_controller.dart';
import '../../../widgets/glass_panel.dart';
import '../../ai/widgets/nova_orb.dart';
import 'scan_visuals.dart';

/// The photos being read, with the products appearing on them.
///
/// The owner does not have to wait here: the button to start checking is live
/// from the first product.
class ScanReadingStep extends StatefulWidget {
  const ScanReadingStep({
    super.key,
    required this.controller,
    required this.words,
    required this.onCheck,
    required this.onAddMore,
  });

  final ShopScanController controller;
  final ShopScanWords words;
  final VoidCallback onCheck;
  final VoidCallback onAddMore;

  @override
  State<ScanReadingStep> createState() => _ScanReadingStepState();
}

class _ScanReadingStepState extends State<ScanReadingStep> {
  /// A photo tapped by the owner. Otherwise the newest one with news.
  String? _chosen;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.controller,
    builder: (context, _) => _body(context),
  );

  (ScanPhoto, ScanPiece)? _shown(List<(ScanPhoto, ScanPiece)> all) {
    if (all.isEmpty) return null;
    return all.where((p) => p.$1.id == _chosen).firstOrNull ??
        all.where((p) => p.$2.state == PieceState.reading).firstOrNull ??
        all.last;
  }

  Widget _body(BuildContext context) {
    final scan = widget.controller;
    final w = widget.words;
    final photos = [
      for (final piece in scan.pieces)
        for (final photo in piece.photos) (photo, piece),
    ];
    final shown = _shown(photos);
    final found = scan.items.length;
    final reading = scan.isReading;
    final wide = MediaQuery.sizeOf(context).width >= 900;

    final picture = shown == null
        ? Padding(
            padding: const EdgeInsets.symmetric(vertical: 48),
            child: Center(
              child: NovaOrb(
                size: 104,
                mood: reading ? NovaMood.thinking : NovaMood.oops,
              ),
            ),
          )
        : Column(
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height * 0.46,
                ),
                child: ShelfPicture(
                  key: ValueKey(shown.$1.id),
                  photo: shown.$1,
                  sightings: shown.$2.sightings,
                  isReading:
                      shown.$2.state == PieceState.reading ||
                      shown.$2.state == PieceState.waiting,
                ),
              ),
              if (photos.length > 1) ...[
                const SizedBox(height: 10),
                _strip(context, photos, shown.$1.id),
              ],
            ],
          );

    final news = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          liveRegion: true,
          child: Column(
            children: [
              // A nought here looked like an answer before there was one.
              if (found > 0 || !reading)
                TweenAnimationBuilder<double>(
                  tween: Tween(end: found.toDouble()),
                  duration: reduceMotion(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 500),
                  builder: (_, value, _) => Text(
                    '${value.round()}',
                    style: TextStyle(
                      fontSize: 44,
                      height: 1.05,
                      fontWeight: FontWeight.w600,
                      fontFeatures: AppTheme.tabular,
                      color: AppTheme.primaryText(context),
                    ),
                  ),
                ),
              if (found > 0 || !reading)
                Text(
                  w.foundSoFar(found),
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textSec(context),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (reading) ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(AppTheme.radiusXS),
            child: LinearProgressIndicator(
              value: scan.progress == 0 ? null : scan.progress,
              minHeight: 7,
              backgroundColor: AppTheme.well(context),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            scan.isPreparing && photos.isEmpty ? w.lookingAtVideo : w.reading,
            textAlign: TextAlign.center,
            style: TextStyle(color: AppTheme.textSec(context)),
          ),
        ],
        if (scan.hasFailures)
          _Problem(
            text: w.failure(scan.failure, scan.failureMessage),
            action: scan.failure == 'monthly_limit' ? null : w.tryAgain,
            onAction: scan.retryFailed,
          )
        else if (!reading && found == 0)
          _Problem(
            text: w.problem(
              scan.pieces
                      .map((p) => p.problem)
                      .where((p) => p.isNotEmpty)
                      .firstOrNull ??
                  '',
            ),
          )
        else if (!reading &&
            scan.videoMoments > 0 &&
            scan.blurredMoments * 2 > scan.videoMoments)
          _Problem(text: w.walkSlower),
        if (scan.items.isNotEmpty) ...[
          const SizedBox(height: 14),
          _names(context, scan.items),
        ],
        const SizedBox(height: 18),
        if (found > 0 || !reading)
          SizedBox(
            height: 58,
            child: FilledButton(
              onPressed: scan.waiting.isEmpty ? null : widget.onCheck,
              child: Text(
                w.check(scan.waiting.length),
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        const SizedBox(height: 6),
        TextButton.icon(
          onPressed: scan.isPreparing ? null : widget.onAddMore,
          icon: const Icon(Icons.add_a_photo_rounded),
          label: Text(w.addMore),
        ),
      ],
    );

    return wide
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 6, child: picture),
              const SizedBox(width: 32),
              Expanded(
                flex: 4,
                child: GlassPanel(
                  useContentVariant: true,
                  borderRadius: AppTheme.radiusLG,
                  padding: const EdgeInsets.all(24),
                  child: news,
                ),
              ),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [picture, const SizedBox(height: 16), news],
          );
  }

  Widget _strip(
    BuildContext context,
    List<(ScanPhoto, ScanPiece)> photos,
    String shown,
  ) => SizedBox(
    height: 62,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      itemCount: photos.length,
      separatorBuilder: (_, _) => const SizedBox(width: 8),
      itemBuilder: (context, n) {
        final (photo, piece) = photos[n];
        return Semantics(
          button: true,
          label: '${n + 1}',
          child: GestureDetector(
            onTap: () => setState(() => _chosen = photo.id),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              width: 62,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(AppTheme.radiusMD),
                border: Border.all(
                  color: photo.id == shown
                      ? AppTheme.primary(context)
                      : Colors.transparent,
                  width: 3,
                ),
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  PackPicture(photo: photo, box: null, radius: 9),
                  Align(
                    alignment: Alignment.bottomRight,
                    child: Padding(
                      padding: const EdgeInsets.all(3),
                      child: switch (piece.state) {
                        PieceState.done => const Icon(
                          Icons.check_circle_rounded,
                          size: 18,
                          color: Color(0xFF34D399),
                        ),
                        PieceState.failed => const Icon(
                          Icons.error_rounded,
                          size: 18,
                          color: Color(0xFFF87171),
                        ),
                        _ => const SizedBox.square(
                          dimension: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: Colors.white,
                          ),
                        ),
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );

  /// The latest few, each dropping in as it is found.
  Widget _names(BuildContext context, List<ShopScanItem> items) => Wrap(
    alignment: WrapAlignment.center,
    spacing: 6,
    runSpacing: 6,
    children: [
      for (final item in items.reversed.take(8))
        TweenAnimationBuilder<double>(
          key: ValueKey(item.id),
          tween: Tween(begin: reduceMotion(context) ? 1 : 0, end: 1),
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutBack,
          builder: (_, t, child) => Opacity(
            opacity: t.clamp(0, 1),
            child: Transform.scale(scale: 0.7 + 0.3 * t, child: child),
          ),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 220),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: AppTheme.primaryTint(context),
              borderRadius: BorderRadius.circular(AppTheme.radiusPill),
            ),
            child: Text(
              item.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppTheme.primaryText(context),
              ),
            ),
          ),
        ),
    ],
  );
}

class _Problem extends StatelessWidget {
  const _Problem({required this.text, this.action, this.onAction});

  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: AppTheme.tint(context, AppTheme.warning(context)),
        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 15,
              height: 1.4,
              color: AppTheme.textPri(context),
            ),
          ),
          if (action != null) ...[
            const SizedBox(height: 8),
            FilledButton.tonal(onPressed: onAction, child: Text(action!)),
          ],
        ],
      ),
    ),
  );
}
