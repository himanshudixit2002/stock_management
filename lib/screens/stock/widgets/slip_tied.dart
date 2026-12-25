import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/motion.dart';
import '../../../config/theme.dart';
import '../../../models/name_slip.dart';
import '../../../providers/product_provider.dart';
import '../../../utils/currency.dart';
import '../../../utils/responsive.dart';
import '../../../widgets/animations.dart';
import '../../orders/widgets/order_kit.dart';
import 'slip_actions.dart';
import 'slip_print.dart';
import 'slip_tag.dart';

/// The bundle is tied: its tag swings on the string, and what one does next
/// stands below.
class SlipTied extends StatelessWidget {
  const SlipTied({super.key, required this.slipId, required this.onAnother});

  final String slipId;
  final VoidCallback onAnother;

  @override
  Widget build(BuildContext context) {
    // It may take a moment until the list has heard of it.
    final slip = slipsOf(context).where((s) => s.id == slipId).firstOrNull;
    final side = Responsive.horizontalPadding(context);
    final code = NameSlip.codeOf(slipId);
    return ListView(
      padding: EdgeInsets.fromLTRB(side, 4, side, 32),
      children: [
        if (slip == null)
          SwingingTag(
            child: PaperTag(name: 'Kept aside', code: code, big: true),
          )
        else
          SwingingTag(
            child: SlipTag(
              slip,
              productById: context.read<ProductProvider>().productById,
              symbol: Money.symbolOf(context),
            ),
          ),
        const SizedBox(height: 18),
        Semantics(
          liveRegion: true,
          container: true,
          header: true,
          child: Text(
            slip == null ? 'It is kept' : 'Kept for ${slip.name}',
            style: Theme.of(context).textTheme.headlineMedium,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Write the name and $code on a paper, and tie it to the goods. '
          'Nobody else is sold them now.',
          style: TextStyle(
            fontSize: 14.5,
            height: 1.4,
            color: AppTheme.textSec(context),
          ),
        ),
        const SizedBox(height: 18),
        if (slip != null) ...[
          ShimmerButton(
            icon: Icons.chat_rounded,
            label: 'Tell them on WhatsApp',
            onPressed: () => remindOfSlip(context, slip),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            key: const Key('slip-print'),
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 50)),
            onPressed: () => printSlipTag(context, slip),
            icon: const Icon(Icons.print_rounded, size: 20),
            label: const Text('Print the tag'),
          ),
          const SizedBox(height: 10),
        ],
        OrderFieldRow(
          children: [
            OutlinedButton(
              onPressed: onAnother,
              child: const Text('Keep more'),
            ),
            OutlinedButton(
              onPressed: () => Navigator.of(context).maybePop(),
              child: const Text('Done'),
            ),
          ],
        ),
        if (slip != null) ...[
          const SizedBox(height: 12),
          Center(
            child: TextButton(
              onPressed: () async {
                final back = await putSlipBack(context, slip);
                if (back && context.mounted) onAnother();
              },
              child: const Text('Untie it'),
            ),
          ),
        ],
      ],
    );
  }
}

/// Swings a little when it comes, as a tag does when one lets go of it.
class SwingingTag extends StatelessWidget {
  const SwingingTag({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => reduceMotion(context)
      ? child
      : TweenAnimationBuilder<double>(
          tween: Tween(begin: -.07, end: 0),
          duration: const Duration(milliseconds: 900),
          curve: Curves.elasticOut,
          builder: (_, turn, child) => Transform.rotate(
            angle: turn,
            // On its string.
            alignment: Alignment.topLeft,
            child: child,
          ),
          child: child,
        );
}
