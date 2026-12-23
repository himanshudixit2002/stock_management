import 'package:flutter/material.dart';

/// The app's brand mark.
///
/// Always render the logo through this widget. The image is a complete rounded
/// tile, so it needs no frame or backdrop around it. At 384px it covers the
/// largest on-screen size (120dp) at 3x with no upscaling, and it is rendered
/// from `brand/logo.svg` by `npm run brand:icons`.
///
/// Rename the file whenever the logo changes: Hosting serves assets as
/// immutable for a year, so a new image under an old name never reaches
/// returning web visitors.
///
/// [cacheWidth]/[cacheHeight] are set from the display size so the decoded
/// bitmap stays proportional to what is actually painted.
class BrandLogo extends StatelessWidget {
  final double size;
  final BoxFit fit;

  const BrandLogo({super.key, required this.size, this.fit = BoxFit.contain});

  static const String assetPath = 'assets/images/brand_logo.png';

  @override
  Widget build(BuildContext context) {
    final ratio = MediaQuery.devicePixelRatioOf(context);
    final cache = (size * ratio).round();
    return Image.asset(
      assetPath,
      width: size,
      height: size,
      fit: fit,
      cacheWidth: cache,
      cacheHeight: cache,
      filterQuality: FilterQuality.medium,
    );
  }
}

/// Static brand mark shown on the startup splash.
class BrandedSplashLogo extends StatelessWidget {
  final double size;
  const BrandedSplashLogo({super.key, this.size = 120});

  @override
  Widget build(BuildContext context) => BrandLogo(size: size);
}
