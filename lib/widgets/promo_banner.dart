import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config/motion.dart';
import '../config/theme.dart';
import '../models/promo_config_model.dart';
import '../providers/promo_provider.dart';
import 'animations.dart';

/// The founding-member offer, shown above the signed-out forms.
///
/// Renders nothing at all when there is no offer, it is switched off, or the
/// read failed — a promotion is decoration and must never sit between someone
/// and a signup.
///
/// The copy is intentionally careful: nothing here promises the offer *ends* at
/// the cap, because the cap is not enforced. Past it the message changes; what
/// a new workspace is granted does not. See [PromoConfig].
class PromoBanner extends StatefulWidget {
  const PromoBanner({super.key, this.compact = false});

  /// A one-line variant for screens where the offer is context, not the point.
  final bool compact;

  @override
  State<PromoBanner> createState() => _PromoBannerState();
}

class _PromoBannerState extends State<PromoBanner> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<PromoProvider>().load();
    });
  }

  @override
  Widget build(BuildContext context) {
    final promo = context.watch<PromoProvider>().visibleConfig;
    final reduced = reduceMotion(context);

    return AnimatedSize(
      duration: reduced ? Duration.zero : const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: promo == null
          ? const SizedBox.shrink()
          : FadeSlideIn(
              child: widget.compact
                  ? _CompactBanner(promo: promo)
                  : _FullBanner(promo: promo),
            ),
    );
  }
}

class _FullBanner extends StatelessWidget {
  const _FullBanner({required this.promo});

  final PromoConfig promo;

  @override
  Widget build(BuildContext context) {
    final progress = promo.progress;

    return Container(
      margin: const EdgeInsets.only(bottom: 20),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: AppTheme.primaryGrad(context),
        borderRadius: BorderRadius.circular(AppTheme.radiusLG),
        boxShadow: AppTheme.isDark(context)
            ? const []
            : AppTheme.coloredShadow(AppTheme.primary(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // A filled chip rather than a bare glyph: it anchors the headline
              // and survives the gradient behind it at small sizes.
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: AppTheme.onGradient.withValues(alpha: 0.20),
                  borderRadius: BorderRadius.circular(AppTheme.radiusSM),
                ),
                alignment: Alignment.center,
                child: Icon(
                  promo.isFull ? Icons.verified_rounded : Icons.sell_rounded,
                  color: AppTheme.onGradient,
                  size: 18,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  promo.activeHeadline,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: AppTheme.onGradient,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            promo.activeSubtext,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: AppTheme.onGradientMuted,
              height: 1.4,
            ),
          ),
          if (progress != null && !promo.isFull) ...[
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: progress),
                duration: reduceMotion(context)
                    ? Duration.zero
                    : kCountUpDuration,
                curve: Curves.easeOutQuart,
                builder: (_, value, _) => LinearProgressIndicator(
                  value: value,
                  minHeight: 7,
                  backgroundColor: AppTheme.onGradient.withValues(alpha: 0.25),
                  valueColor: const AlwaysStoppedAnimation(AppTheme.onGradient),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '${promo.claimedCount} of ${promo.capCount} claimed'
              '  ·  ${promo.remaining} left',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: AppTheme.onGradientMuted,
                fontWeight: FontWeight.w600,
                fontSize: 12,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _CompactBanner extends StatelessWidget {
  const _CompactBanner({required this.promo});

  final PromoConfig promo;

  /// A price tag: small, flat, and in the colour of the button below it.
  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.fromLTRB(10, 6, 13, 6),
      decoration: BoxDecoration(
        color: AppTheme.marigold.withValues(alpha: 0.24),
        borderRadius: BorderRadius.circular(AppTheme.radiusSM),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.sell_rounded,
            size: 18,
            color: AppTheme.isDark(context)
                ? AppTheme.marigold
                : AppTheme.warning(context),
          ),
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              promo.activeHeadline,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 13,
                color: AppTheme.textPri(context),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
