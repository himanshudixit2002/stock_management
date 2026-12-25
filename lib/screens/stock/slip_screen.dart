import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../models/name_slip.dart';
import '../../models/user_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/slip_provider.dart';
import '../../providers/stock_provider.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/dialogs.dart';
import '../../utils/parcel_words.dart' show parcelAmount;
import '../../utils/slip_money.dart';
import '../../utils/slip_words.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/khata/khata_data.dart' show KhataRights;
import '../../widgets/not_found_state.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/records.dart' show FigureCell;
import '../orders/widgets/order_kit.dart';
import 'widgets/slip_actions.dart';
import 'widgets/slip_money_sheet.dart';
import 'widgets/slip_print.dart';
import 'widgets/slip_tag.dart';

/// One bundle with its tag: what is in it, what is left to pay, and what one can
/// do with it.
class SlipScreen extends StatelessWidget {
  const SlipScreen({super.key, required this.slipId});

  final String slipId;

  @override
  Widget build(BuildContext context) => PermissionGate(
    permission: AppPermissions.viewStockHolds,
    featureName: 'Kept aside',
    child: Builder(builder: _buildPage),
  );

  Widget _buildPage(BuildContext context) {
    final slip = slipsOf(context).where((s) => s.id == slipId).firstOrNull;
    final user = context.watch<AuthProvider>().currentUser;
    if (slip == null || user == null) {
      return AppScreenScaffold(
        icon: Icons.sell_rounded,
        title: 'Kept aside',
        isLoading: context.watch<StockProvider>().isLoading,
        body: const NotFoundState(
          title: 'Nothing is kept on this slip',
          message: 'It was given out, or put back on the shelf.',
        ),
      );
    }
    return _buildSlip(context, slip, user);
  }

  Widget _buildSlip(BuildContext context, NameSlip slip, UserModel user) {
    final byId = context.read<ProductProvider>().productById;
    final symbol = Money.symbolOf(context);
    final money = SlipMoney.of(context);
    final given = money.givenFor(slip);
    final busy = context.watch<SlipProvider>().isBusy;
    final bills = mayBillSlips(context);
    final lets = user.hasPermission(AppPermissions.releaseStock);
    final mine = user.mayUntie(slip);
    final total = money.totalOf(slip);
    final left = money.leftOf(slip);
    String amount(String id, int many) =>
        parcelAmount(many, byId(id)?.baseUnit ?? '', byId(id));

    return OrderPage(
      icon: Icons.sell_rounded,
      title: 'Kept aside',
      number: slip.code,
      actions: [
        IconButton(
          key: const Key('slip-print'),
          onPressed: () => printSlipTag(context, slip),
          icon: const Icon(Icons.print_rounded),
          tooltip: 'Print the tag',
        ),
        if (slip.phone.isNotEmpty || slip.hasName)
          IconButton(
            key: const Key('slip-tell'),
            onPressed: () => remindOfSlip(context, slip),
            icon: const Icon(Icons.chat_rounded),
            tooltip: 'Tell them on WhatsApp',
          ),
      ],
      head: SlipTag(slip, productById: byId, symbol: symbol, big: true),
      goods: OrderGoods(
        lines: [
          for (final line in slip.lines)
            OrderLine(
              name: line.productName,
              words: [
                amount(line.productId, line.remainingQuantity),
                if (line.price case final price?)
                  'at ${Money.short(symbol, price)}',
                if (line.hasLocation) 'in ${line.location}',
              ].join(' '),
              note: byId(line.productId) == null
                  ? 'Not in your products now'
                  : null,
              noteColor: AppTheme.warning(context),
              amount: line.price == null
                  ? null
                  : Money.short(symbol, line.price! * line.remainingQuantity),
            ),
        ],
        columns: const [
          OrderColumn.name(),
          OrderColumn('How many', width: 104),
          OrderColumn('Price', width: 88),
          OrderColumn('Together', width: 104),
        ],
        rows: [
          for (final line in slip.lines)
            [
              OrderName(
                line.productName,
                line: line.hasLocation ? 'in ${line.location}' : null,
              ),
              FigureCell(amount(line.productId, line.remainingQuantity)),
              FigureCell(
                line.price == null ? null : Money.short(symbol, line.price!),
                strong: false,
              ),
              FigureCell(
                line.price == null
                    ? null
                    : Money.short(symbol, line.price! * line.remainingQuantity),
              ),
            ],
        ],
        sums: [
          if (total != null) ...[
            // The prices above are without the tax then.
            if (total - slip.worth! >= .01)
              OrderSum(
                context.read<BillingSettingsProvider>().settings.taxLabel,
                Money.short(symbol, total - slip.worth!),
              ),
            OrderSum('Together', Money.short(symbol, total)),
            if (given > 0)
              OrderSum('Given already', Money.short(symbol, given)),
            if (left != null)
              OrderSum('Left to pay', Money.short(symbol, left), strong: true),
          ],
        ],
      ),
      facts: [
        ('Phone', slip.phone),
        ('Kept since', AppDates.day.format(slip.since)),
        ('Tied by', slip.byName),
        if (slip.remindedAt case final at?)
          (
            'Told on WhatsApp',
            [
              AppDates.shortDay.format(at),
              if (slip.remindedBy.isNotEmpty) slip.remindedBy,
            ].join(', '),
          ),
        for (final line in slip.soldAway)
          (
            'Sold to somebody else',
            [
              '${amount(line.productId, line.soldQuantity)} ${line.productName}',
              if (line.soldByName.isNotEmpty) line.soldByName,
              if (line.soldAt case final at?) AppDates.shortDay.format(at),
            ].join(', '),
          ),
        ('Note', slip.note),
      ],
      next: bills
          ? ShimmerButton(
              icon: Icons.receipt_long_rounded,
              label: 'Make the bill',
              onPressed: busy ? null : () => _bill(context, slip),
            )
          : lets
          ? ShimmerButton(
              icon: Icons.shopping_bag_rounded,
              label: 'They took it',
              onPressed: busy ? null : () => _give(context, slip),
            )
          : null,
      more: [
        if (!mine)
          OrderSmallPrint(
            '${context.read<AuthProvider>().askOwner} to put it back.',
          ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (bills &&
                slip.isSlip &&
                slip.customerId.isNotEmpty &&
                (left == null || left > 0) &&
                KhataRights.of(context).take)
              OutlinedButton(
                onPressed: () => _takeMoney(context, slip, left),
                child: const Text('They give money'),
              ),
            if (mine)
              OutlinedButton(
                onPressed: busy ? null : () => _back(context, slip),
                child: const Text('Put back'),
              ),
            if (mine && slip.pieces > 1)
              OutlinedButton(
                onPressed: busy ? null : () => _someBack(context, slip),
                child: const Text('Put some back'),
              ),
            if (mine)
              OutlinedButton(
                onPressed: busy ? null : () => askOtherDay(context, slip),
                child: Text(slip.until == null ? 'Set a day' : 'Another day'),
              ),
            // Money that lies here needs a bill to go on.
            if (bills && lets && given <= 0)
              TextButton(
                onPressed: busy ? null : () => _give(context, slip),
                child: const Text('Taken without a bill'),
              ),
          ],
        ),
      ],
    );
  }

  static Future<void> _takeMoney(
    BuildContext context,
    NameSlip slip,
    double? left,
  ) async {
    final given = await askMoneyForSlip(context, slip, left: left);
    if (given == null || !context.mounted) return;
    final symbol = Money.symbolOf(context, listen: false);
    showSuccessSnackBar(
      context,
      '${Money.short(symbol, given)} is written down for ${slip.name}.',
    );
  }

  static Future<void> _bill(BuildContext context, NameSlip slip) async {
    final page = Navigator.of(context);
    if (await billSlip(context, slip)) _leave(page);
  }

  static Future<void> _back(BuildContext context, NameSlip slip) async {
    final page = Navigator.of(context);
    if (await putSlipBack(context, slip)) _leave(page);
  }

  static Future<void> _someBack(BuildContext context, NameSlip slip) async {
    final page = Navigator.of(context);
    if (await putSomeBack(context, slip)) _leave(page);
  }

  static Future<void> _give(BuildContext context, NameSlip slip) async {
    final page = Navigator.of(context);
    if (await handSlipOver(context, slip)) _leave(page);
  }

  /// There is nothing left to look at.
  static void _leave(NavigatorState page) {
    if (page.mounted) page.maybePop();
  }
}
