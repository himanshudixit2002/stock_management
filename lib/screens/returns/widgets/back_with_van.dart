import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/theme.dart';
import '../../../providers/return_provider.dart';
import '../../../utils/give_back.dart';
import '../../../utils/give_back_ui.dart';
import '../../../widgets/brand/toy_block.dart';
import '../../../widgets/glass_panel.dart';

/// "3 things wait to go back with them", where the van of a supplier is met. Once
/// it has left, nobody thinks of the broken soap under the counter.
///
/// Nothing at all when nothing waits.
class BackWithVan extends StatelessWidget {
  const BackWithVan({
    super.key,
    required this.supplierId,
    this.padding = EdgeInsets.zero,
  });

  final String supplierId;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    // Not every page that meets a van has the returns around it.
    final pile = supplierId.isEmpty
        ? null
        : context.watch<ReturnProvider?>()?.pileOf(supplierId);
    if (pile == null || pile.isEmpty) return const SizedBox.shrink();
    final one = pile.length == 1;
    return Padding(
      padding: padding,
      child: GlassCard(
        onTap: () => openPile(context, supplierId),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
          child: Row(
            children: [
              const ToyBlock(
                icon: Icons.assignment_return_rounded,
                color: AppTheme.warningColor,
                size: 34,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  '${pileThings(pile)} ${one ? 'waits' : 'wait'} to go back '
                  'with them',
                  style: TextStyle(
                    fontSize: 14.5,
                    height: 1.3,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textPri(context),
                  ),
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: AppTheme.iconMute(context),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
