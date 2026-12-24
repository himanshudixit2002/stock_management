import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../config/theme.dart';
import '../providers/connectivity_provider.dart';
import 'animations.dart';
import 'brand/toy_block.dart';
import 'brand/toy_elephant.dart';

class EmptyStateWidget extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final String? buttonText;
  final VoidCallback? onButtonPressed;

  const EmptyStateWidget({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.buttonText,
    this.onButtonPressed,
  });

  /// A plus promises something new, so "Check now" and "Try again" get their own.
  IconData? get _buttonIcon {
    final said = buttonText!.toLowerCase();
    if (RegExp(r'^(?:add|new|create|make|invite|start)\b').hasMatch(said)) {
      return Icons.add_rounded;
    }
    return RegExp(r'^(?:try|retry|check|refresh|reload)\b').hasMatch(said)
        ? Icons.refresh_rounded
        : null;
  }

  @override
  Widget build(BuildContext context) {
    final content = Padding(
      padding: const EdgeInsets.all(AppTheme.spacingXXL),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ScaleFadeIn(child: _buildVisual(context)),
          const SizedBox(height: 16),
          FadeSlideIn(
            delay: const Duration(milliseconds: 120),
            child: Text(
              title,
              style: Theme.of(context).textTheme.headlineMedium,
              textAlign: TextAlign.center,
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Text(
                subtitle!,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: AppTheme.textSec(context),
                ),
                textAlign: TextAlign.center,
              ),
            ),
          ],
          // Without internet an empty list may only mean it was never loaded
          // on this device. Nobody should think their shop is gone.
          if (Provider.of<ConnectivityProvider?>(context)?.isOffline ??
              false) ...[
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Text(
                'There is no internet, so this may not be everything.',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: AppTheme.textPri(context),
                  fontWeight: FontWeight.w600,
                ),
                textAlign: TextAlign.center,
              ),
            ),
          ],
          if (buttonText != null && onButtonPressed != null) ...[
            const SizedBox(height: 20),
            FadeSlideIn(
              delay: const Duration(milliseconds: 240),
              child: ShimmerButton(
                label: buttonText!,
                onPressed: onButtonPressed,
                icon: _buttonIcon,
                fullWidth: false,
              ),
            ),
          ],
        ],
      ),
    );

    // Centred when there is room, scrollable when there is not. A fixed
    // column of about 300 px overflowed short boxes: landscape phones, the
    // lower half of split screens, and larger text sizes.
    return LayoutBuilder(
      builder: (context, constraints) {
        if (!constraints.hasBoundedHeight) return Center(child: content);
        return SingleChildScrollView(
          primary: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Center(child: content),
          ),
        );
      },
    );
  }

  Widget _buildVisual(BuildContext context) {
    // The elephant, back with an empty crate. What is missing rides on it.
    const width = 168.0;
    final height = ToyElephant.heightFor(width);
    return SizedBox(
      width: width,
      height: height,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          const ToyElephant(width: width, load: ElephantLoad.crate),
          Positioned(
            left: width * .17,
            bottom: height * .735,
            child: ToyBlock(icon: icon, color: AppTheme.primaryColor, size: 42),
          ),
        ],
      ),
    );
  }
}
