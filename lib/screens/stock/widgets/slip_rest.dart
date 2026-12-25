import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/theme.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/khata_provider.dart';
import '../../../providers/product_provider.dart';
import '../../../services/khata_service.dart';
import '../../../utils/currency.dart';
import '../../../utils/slip_words.dart';
import '../../pos/widgets/pos_ui.dart';
import 'slip_actions.dart';
import 'slip_money_sheet.dart';
import 'slip_tag.dart';

/// What is left when the bill of a slip is made.
class SlipLeft {
  const SlipLeft({
    required this.slipId,
    required this.party,
    this.goods = false,
    this.money = 0,
  });

  final String slipId;
  final KhataParty party;

  /// They did not take everything. The rest is tied up as before.
  final bool goods;

  /// They had given more than the bill came to, and nothing is tied up for it any
  /// more.
  final double money;

  bool get isNothing => !goods && money <= 0;
}

/// Says what is left of a slip after its bill, with a button for each. Neither the
/// goods nor the money go anywhere by themselves.
class SlipRest extends StatefulWidget {
  const SlipRest(this.left, {super.key});

  final SlipLeft left;

  @override
  State<SlipRest> createState() => _SlipRestState();
}

class _SlipRestState extends State<SlipRest> {
  bool _settled = false;

  Future<void> _giveBack() async {
    final left = widget.left;
    final end = await askAboutMoney(
      context,
      party: left.party,
      amount: left.money,
      why: '${left.party.name} gave more than the bill came to.',
      button: 'Done',
    );
    if (end != null && mounted) setState(() => _settled = true);
  }

  @override
  Widget build(BuildContext context) {
    final left = widget.left;
    if (_settled) return const SizedBox.shrink();
    if (left.goods) {
      final slip = slipsOf(
        context,
      ).where((s) => s.id == left.slipId).firstOrNull;
      // Put back since, here or on another phone.
      if (slip == null) return const SizedBox.shrink();
      final mayBack =
          context.read<AuthProvider>().currentUser?.mayUntie(slip) ?? false;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'This stays tied up',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: AppTheme.textSec(context),
            ),
          ),
          SlipTag(
            slip,
            productById: context.read<ProductProvider>().productById,
            symbol: Money.symbolOf(context),
            footer: !mayBack
                ? null
                : Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton(
                      key: const Key('slip-rest-back'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 44),
                      ),
                      onPressed: () => putSlipBack(context, slip),
                      child: const Text('They do not want it: put it back'),
                    ),
                  ),
          ),
        ],
      );
    }
    // Used or given back since.
    final free =
        context.watch<KhataProvider>().khataOf(left.party.id)?.freeKept ?? 0;
    if (left.money <= 0 || free < left.money - .005) {
      return const SizedBox.shrink();
    }
    return PosNotice(
      '${Money.short(Money.symbolOf(context), left.money)} of '
      '${left.party.name} is left over. It stays for their next bill.',
      actionLabel: 'Give it back',
      onAction: _giveBack,
    );
  }
}
