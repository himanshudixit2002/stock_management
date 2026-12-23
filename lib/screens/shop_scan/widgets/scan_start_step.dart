import 'package:flutter/material.dart';

import '../../../config/shop_scan_words.dart';
import '../../../config/theme.dart';
import '../../../utils/responsive.dart';
import '../../../widgets/animations.dart';
import '../../../widgets/glass_panel.dart';
import 'scan_visuals.dart';

/// Where it begins: a picture of what will happen, and three ways to do it.
class ScanStartStep extends StatelessWidget {
  const ScanStartStep({
    super.key,
    required this.words,
    required this.onLanguage,
    required this.onListen,
    required this.onFilm,
    required this.onPhotos,
    required this.onVideo,
    required this.unfinished,
    required this.onCarryOn,
    required this.onDiscard,
    required this.photosLeft,
    required this.monthlyPhotos,
    required this.canDrop,
    required this.isDropping,
  });

  final ShopScanWords words;
  final ValueChanged<ScanLanguage> onLanguage;
  final VoidCallback onListen;
  final VoidCallback onFilm;
  final VoidCallback onPhotos;
  final VoidCallback onVideo;

  /// Products left from last time.
  final int unfinished;
  final VoidCallback onCarryOn;
  final VoidCallback onDiscard;
  final int? photosLeft;
  final int? monthlyPhotos;

  /// On a computer, where files can be dropped on the page.
  final bool canDrop;
  final bool isDropping;

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final about = Column(
      crossAxisAlignment: wide
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.stretch,
      children: [
        ShelfDemo(height: wide ? 230 : 164),
        const SizedBox(height: AppTheme.spacingXL),
        Text(
          words.headline,
          textAlign: wide ? TextAlign.start : TextAlign.center,
          style: TextStyle(
            fontSize: wide ? 34 : 27,
            height: 1.15,
            fontWeight: FontWeight.w800,
            color: AppTheme.textPri(context),
          ),
        ),
        const SizedBox(height: AppTheme.spacingSM),
        Text(
          words.intro,
          textAlign: wide ? TextAlign.start : TextAlign.center,
          style: TextStyle(
            fontSize: 16.5,
            height: 1.45,
            color: AppTheme.textSec(context),
          ),
        ),
        const SizedBox(height: AppTheme.spacingSM),
        Align(
          alignment: wide ? Alignment.centerLeft : Alignment.center,
          child: TextButton.icon(
            onPressed: onListen,
            icon: const Icon(Icons.volume_up_rounded),
            label: Text(words.listen),
          ),
        ),
      ],
    );
    final choices = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (unfinished > 0) ...[
          _Unfinished(
            words: words,
            count: unfinished,
            onCarryOn: onCarryOn,
            onDiscard: onDiscard,
          ),
          const SizedBox(height: AppTheme.spacingMD),
        ],
        if (canDrop) ...[
          _DropHere(words: words, isOver: isDropping, onTap: onPhotos),
          const SizedBox(height: AppTheme.spacingMD),
        ],
        _FilmButton(words: words, onTap: onFilm, isMain: !canDrop),
        const SizedBox(height: AppTheme.spacingMD),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _Choice(
                  icon: Icons.photo_library_rounded,
                  label: words.photos,
                  colour: AppTheme.violet(context),
                  onTap: onPhotos,
                ),
              ),
              const SizedBox(width: AppTheme.spacingMD),
              Expanded(
                child: _Choice(
                  icon: Icons.video_library_rounded,
                  label: words.video,
                  colour: AppTheme.info(context),
                  onTap: onVideo,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppTheme.spacingLG),
        _Notes(words: words, left: photosLeft, monthly: monthlyPhotos),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LanguagePicker(current: words.language, onChanged: onLanguage),
        const SizedBox(height: AppTheme.spacingLG),
        if (wide)
          Row(
            children: [
              Expanded(flex: 11, child: FadeSlideIn(child: about)),
              const SizedBox(width: 48),
              Expanded(flex: 10, child: FadeSlideIn(index: 2, child: choices)),
            ],
          )
        else ...[
          FadeSlideIn(child: about),
          const SizedBox(height: AppTheme.spacingLG),
          FadeSlideIn(index: 2, child: choices),
        ],
      ],
    );
  }
}

/// Three languages, each written in itself.
class LanguagePicker extends StatelessWidget {
  const LanguagePicker({
    super.key,
    required this.current,
    required this.onChanged,
  });

  final ScanLanguage current;
  final ValueChanged<ScanLanguage> onChanged;

  @override
  Widget build(BuildContext context) => Center(
    child: Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppTheme.well(context),
        borderRadius: BorderRadius.circular(AppTheme.radiusPill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final language in ScanLanguage.values)
            Flexible(
              child: Semantics(
                button: true,
                selected: language == current,
                child: InkWell(
                  borderRadius: BorderRadius.circular(AppTheme.radiusPill),
                  onTap: () => onChanged(language),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    constraints: const BoxConstraints(minHeight: 44),
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    decoration: BoxDecoration(
                      color: language == current
                          ? AppTheme.card(context)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(AppTheme.radiusPill),
                      boxShadow: language == current
                          ? AppTheme.shadowFor(context)
                          : null,
                    ),
                    child: Text(
                      language.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: language == current
                            ? AppTheme.primaryText(context)
                            : AppTheme.textSec(context),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class _FilmButton extends StatelessWidget {
  const _FilmButton({
    required this.words,
    required this.onTap,
    required this.isMain,
  });

  final ShopScanWords words;
  final VoidCallback onTap;
  final bool isMain;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: DecoratedBox(
      decoration: BoxDecoration(
        gradient: AppTheme.primaryGrad(context),
        borderRadius: BorderRadius.circular(AppTheme.radiusXL),
        boxShadow: AppTheme.coloredShadow(AppTheme.primaryColor),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(AppTheme.radiusXL),
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.all(isMain ? 20 : 16),
            child: Row(
              children: [
                Container(
                  width: isMain ? 64 : 52,
                  height: isMain ? 64 : 52,
                  decoration: const BoxDecoration(
                    color: Color(0x33FFFFFF),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.videocam_rounded,
                    color: Colors.white,
                    size: isMain ? 34 : 28,
                  ),
                ),
                const SizedBox(width: AppTheme.spacingLG),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        words.film,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        words.filmHint,
                        style: const TextStyle(
                          color: AppTheme.onGradientMuted,
                          fontSize: 14,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _Choice extends StatelessWidget {
  const _Choice({
    required this.icon,
    required this.label,
    required this.colour,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color colour;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: GlassPanel(
      useContentVariant: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(AppTheme.radiusLG),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: AppTheme.tint(context, colour),
                  borderRadius: BorderRadius.circular(AppTheme.radiusMD),
                ),
                child: Icon(icon, color: colour, size: 26),
              ),
              const SizedBox(height: 10),
              Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.textPri(context),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _DropHere extends StatelessWidget {
  const _DropHere({
    required this.words,
    required this.isOver,
    required this.onTap,
  });

  final ShopScanWords words;
  final bool isOver;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colour = AppTheme.primary(context);
    return Semantics(
      button: true,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        decoration: BoxDecoration(
          color: isOver
              ? AppTheme.primaryTint(context)
              : AppTheme.card(context),
          borderRadius: BorderRadius.circular(AppTheme.radiusXL),
          border: Border.all(
            color: isOver ? colour : AppTheme.dividerStrongC(context),
            width: 2,
          ),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(AppTheme.radiusXL),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 30, horizontal: 20),
              child: Column(
                children: [
                  AnimatedScale(
                    scale: isOver ? 1.18 : 1,
                    duration: const Duration(milliseconds: 180),
                    child: Icon(
                      Icons.add_photo_alternate_rounded,
                      size: 44,
                      color: colour,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    words.dropHere,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    words.choosePhotos,
                    style: TextStyle(color: AppTheme.primaryText(context)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Unfinished extends StatelessWidget {
  const _Unfinished({
    required this.words,
    required this.count,
    required this.onCarryOn,
    required this.onDiscard,
  });

  final ShopScanWords words;
  final int count;
  final VoidCallback onCarryOn;
  final VoidCallback onDiscard;

  @override
  Widget build(BuildContext context) => GlassPanel(
    useContentVariant: true,
    border: Border.all(color: AppTheme.warning(context), width: 1.5),
    padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.history_rounded, color: AppTheme.warning(context)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                words.unfinished(count),
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.textPri(context),
                ),
              ),
            ),
          ],
        ),
        OverflowBar(
          alignment: MainAxisAlignment.end,
          children: [
            TextButton(onPressed: onDiscard, child: Text(words.startOver)),
            FilledButton(onPressed: onCarryOn, child: Text(words.carryOn)),
          ],
        ),
      ],
    ),
  );
}

class _Notes extends StatelessWidget {
  const _Notes({
    required this.words,
    required this.left,
    required this.monthly,
  });

  final ShopScanWords words;
  final int? left;
  final int? monthly;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontSize: Responsive.isMobile(context) ? 13 : 13.5,
      height: 1.4,
      color: AppTheme.textTer(context),
    );
    return Column(
      children: [
        if (left != null && monthly != null)
          Text(
            words.photosLeft(left!, monthly!),
            textAlign: TextAlign.center,
            style: style.copyWith(
              fontWeight: FontWeight.w600,
              color: left! < 20 ? AppTheme.warning(context) : null,
            ),
          ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.lock_outline_rounded,
              size: 15,
              color: AppTheme.textTer(context),
            ),
            const SizedBox(width: 6),
            Flexible(child: Text(words.privacy, style: style)),
          ],
        ),
      ],
    );
  }
}
