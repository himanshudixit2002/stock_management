import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../services/bring_list.dart';
import '../../../widgets/brand/toys.dart';

/// "9 products are nearly finished in Main Store, and Godown has them", with one
/// button.
class BringCard extends StatelessWidget {
  const BringCard({
    super.key,
    required this.list,
    required this.button,
    required this.onTap,
  });

  final BringList list;
  final String button;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: AppTheme.card(context),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppTheme.radiusMD),
      side: BorderSide(color: AppTheme.glassBorderCont(context)),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
        child: Row(
          children: [
            const ToyView('cartons', height: 38),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                list.said,
                style: TextStyle(
                  fontSize: 14.5,
                  height: 1.35,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textPri(context),
                ),
              ),
            ),
            TextButton(onPressed: onTap, child: Text(button)),
          ],
        ),
      ),
    ),
  );
}
