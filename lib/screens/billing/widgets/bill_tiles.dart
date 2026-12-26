import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../widgets/brand/toy_block.dart';
import '../../../widgets/glass_panel.dart';

/// One thing that can be done with a paper.
class BillTile {
  const BillTile({
    required this.id,
    required this.icon,
    required this.color,
    required this.words,
    required this.onTap,
  });

  final String id;
  final IconData icon;
  final Color color;
  final String words;
  final VoidCallback? onTap;
}

/// The few things most papers need, as blocks one can hit without reading.
class BillTiles extends StatelessWidget {
  const BillTiles(this.tiles, {super.key});

  final List<BillTile> tiles;

  @override
  Widget build(BuildContext context) => GlassPanel(
    useContentVariant: true,
    padding: const EdgeInsets.fromLTRB(6, 10, 6, 8),
    child: LayoutBuilder(
      builder: (context, box) {
        // "WhatsApp" in one piece, also in large letters.
        final needs = MediaQuery.textScalerOf(context).scale(66);
        final beside = box.maxWidth / tiles.length >= needs ? tiles.length : 2;
        return Wrap(
          children: [
            for (final tile in tiles)
              SizedBox(
                width: box.maxWidth / beside,
                child: _block(context, tile),
              ),
          ],
        );
      },
    ),
  );

  Widget _block(BuildContext context, BillTile tile) => Semantics(
    button: true,
    child: InkWell(
      key: Key('bill-do-${tile.id}'),
      borderRadius: BorderRadius.circular(AppTheme.radiusMD),
      onTap: tile.onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 6),
        child: Column(
          children: [
            ToyBlock(icon: tile.icon, color: tile.color, size: 40),
            const SizedBox(height: 7),
            Text(
              tile.words,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                height: 1.2,
                fontWeight: FontWeight.w600,
                color: AppTheme.textPri(context),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
