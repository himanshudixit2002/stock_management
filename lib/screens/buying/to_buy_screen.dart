import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/purchase_order_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/purchase_order_provider.dart';
import '../../providers/return_provider.dart';
import '../../providers/vendor_provider.dart';
import '../../services/buy_lists.dart';
import '../../utils/app_news.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/desk.dart';
import '../../utils/dialogs.dart';
import '../../utils/give_back.dart';
import '../../utils/give_back_ui.dart';
import '../../utils/goods_count.dart';
import '../../utils/responsive.dart';
import '../../utils/shop_plan.dart';
import '../../utils/supplier_list_ui.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_list_row.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/buying/slip_paper.dart';
import '../../widgets/buying/supplier_slip.dart';
import '../../widgets/desk/record_pane.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/no_products_yet.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/provider_error_banner.dart';
import '../../widgets/record_card.dart';
import '../inventory/widgets/panel_table.dart' show DeskBody;
import 'order_words.dart';
import 'put_on_list.dart';
import 'who_sells_sheet.dart';

/// To buy: one paper slip for each supplier, and what is on the way.
///
/// The slips fill themselves. Sending one opens the chat with that supplier with
/// the whole list in it. It took the place of "Buy again", which did not know who
/// sells what, and of "Purchase orders", where everything had to be typed.
class ToBuyScreen extends StatefulWidget {
  const ToBuyScreen({super.key, this.adding = false});

  /// Asks at once what is needed, for "New" in the menu.
  final bool adding;

  /// One of these opens it.
  static const rights = [
    AppPermissions.viewPurchaseOrders,
    AppPermissions.viewReorderSuggestions,
    AppPermissions.createPurchaseOrders,
  ];

  @override
  State<ToBuyScreen> createState() => _ToBuyScreenState();
}

class _ToBuyScreenState extends State<ToBuyScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<ProductProvider>().loadAnalytics();
      if (widget.adding) addSomething(context);
    });
  }

  @override
  Widget build(BuildContext context) => AnyPermissionGate(
    permissions: ToBuyScreen.rights,
    featureName: 'To buy',
    child: Builder(builder: _page),
  );

  Widget _page(BuildContext context) {
    final rights = BuyRights.of(context);
    final orders = context.watch<PurchaseOrderProvider>();
    final lists = shopBuyLists(context);
    // Before the suppliers are here everything would belong to nobody.
    final loading =
        lists.toBuy.isEmpty &&
            context.watch<ProductProvider>().isLoadingAnalytics ||
        context.watch<VendorProvider>().isLoading ||
        orders.orders.isEmpty && orders.isLoading;
    final slips = [
      // Until somebody says that it really went out.
      for (final asked in orders.askedNow.values) (asked.list, asked),
      for (final list in lists.toBuy)
        if (!orders.askedNow.containsKey(list.supplierId)) (list, null),
    ];
    final nothing = slips.isEmpty && lists.onTheWay.isEmpty;

    return AppScreenScaffold(
      icon: Icons.shopping_cart_rounded,
      title: 'To buy',
      actions: [
        if (rights.write && !loading)
          Desk.of(context)
              ? OutlinedButton.icon(
                  onPressed: () => addSomething(context),
                  icon: const Icon(Icons.add_rounded, size: 20),
                  label: const Text('Add something'),
                )
              : IconButton(
                  tooltip: 'Add something',
                  onPressed: () => addSomething(context),
                  icon: const Icon(Icons.add_rounded),
                ),
      ],
      isLoading: loading,
      body: DeskBody(
        child: LayoutBuilder(
          builder: (context, box) {
            final side = Responsive.horizontalPadding(context);
            final wide = box.maxWidth >= 1000;
            final around = [
              if (lists.onTheWay.isNotEmpty) ...[
                _Heading('On the way', first: wide),
                for (final order in lists.onTheWay)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: OnTheWayCard(order: order, rights: rights),
                  ),
              ],
              if (lists.earlier.isNotEmpty) ...[
                _Heading(
                  'Lists before',
                  first: wide && lists.onTheWay.isEmpty,
                  action: 'All',
                  onAction: () =>
                      Navigator.pushNamed(context, AppRoutes.sentLists),
                ),
                RowPanel(
                  children: [
                    for (final order in lists.earlier.take(4))
                      AppListRow(
                        leading: LetterBlock(nameOf(order), size: 40),
                        title: nameOf(order),
                        subtitle: sentenceOf(whenOf(order)),
                        onTap: () => _open(context, order),
                      ),
                  ],
                ),
              ],
            ];
            final board = [
              for (final (i, slip) in slips.indexed)
                _Slip(
                  key: ValueKey('slip ${slip.$1.supplierId}'),
                  list: slip.$1,
                  asked: slip.$2,
                  rights: rights,
                  // One marigold button: the next slip to send, or the question
                  // about the one that was.
                  next:
                      orders.askedNow.isEmpty &&
                      i ==
                          slips.indexWhere(
                            (s) =>
                                s.$1.lines.isNotEmpty &&
                                s.$1.supplierId.isNotEmpty,
                          ),
                ),
            ];
            final empty = nothing && NoProductsYet.isSo(context)
                ? const NoProductsYet(
                    then: 'What runs low will stand here, with who sells it.',
                  )
                : nothing
                ? EmptyStateWidget(
                    icon: Icons.shopping_basket_rounded,
                    title: 'Nothing to buy now',
                    subtitle:
                        'What you have will last until the supplier can come.',
                    buttonText: rights.write ? 'Add something' : null,
                    onButtonPressed: rights.write
                        ? () => addSomething(context)
                        : null,
                  )
                : slips.isEmpty
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 20),
                    child: Text(
                      'Nothing more to ask for now.',
                      textAlign: TextAlign.center,
                    ),
                  )
                : null;
            return ListView(
              padding: EdgeInsets.fromLTRB(side, 10, side, 32),
              children: [
                if (orders.errorMessage case final problem?)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: ProviderErrorBanner(
                      message: problem,
                      onDismiss: orders.clearError,
                      onRetry: () => orders.initialize(
                        companyId: context
                            .read<AuthProvider>()
                            .currentUser!
                            .companyId,
                      ),
                    ),
                  ),
                if (wide && around.isNotEmpty)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: empty ?? _Board(children: board)),
                      const SizedBox(width: 28),
                      SizedBox(
                        width: 340,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: around,
                        ),
                      ),
                    ],
                  )
                else ...[
                  empty ?? _Board(children: board),
                  ...around,
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

void _open(BuildContext context, PurchaseOrderModel order) => openRecord(
  context,
  AppRoutes.purchaseOrderDetail,
  arguments: order.id,
  id: order.id,
);

class _Heading extends StatelessWidget {
  const _Heading(this.words, {this.first = false, this.action, this.onAction});

  final String words;
  final bool first;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(top: first ? 0 : 22, bottom: 10),
    child: Row(
      children: [
        Expanded(
          child: Text(words, style: Theme.of(context).textTheme.titleLarge),
        ),
        if (action case final action?)
          TextButton(onPressed: onAction, child: Text(action)),
      ],
    ),
  );
}

/// The slips side by side, as many as there is room for, and each row of them begins
/// on one line. On a phone they hang under each other.
class _Board extends StatelessWidget {
  const _Board({required this.children});

  final List<_Slip> children;

  static const double _gap = 20;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final across = math.min(
        children.length,
        math.max(1, (box.maxWidth + _gap) ~/ (300 + _gap)),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: _gap - 6,
        children: [
          if (across <= 1)
            ...children
          else
            for (var at = 0; at < children.length; at += across)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: _gap,
                children: [
                  for (var i = at; i < at + across; i++)
                    Expanded(
                      child: i < children.length
                          ? children[i]
                          : const SizedBox.shrink(),
                    ),
                ],
              ),
        ],
      );
    },
  );
}

/// One slip on the page, with what can be done with it.
class _Slip extends StatelessWidget {
  const _Slip({
    super.key,
    required this.list,
    required this.asked,
    required this.rights,
    required this.next,
  });

  final BuyList list;
  final AskedNow? asked;
  final BuyRights rights;
  final bool next;

  @override
  Widget build(BuildContext context) {
    final id = 'slip ${list.supplierId}';
    return SupplierSlip(
      list: list,
      symbol: Money.symbolOf(context),
      seesCosts: rights.seesCosts,
      chosen: isOpenBeside(context, id),
      onOpen: asked == null && list.supplierId.isNotEmpty
          ? () => openRecord(
              context,
              AppRoutes.buySlip,
              arguments: list.supplierId,
              id: id,
            )
          : null,
      foot: _foot(context),
    );
  }

  static String _ask(BuildContext context) =>
      context.watch<AuthProvider>().askOwner;

  Widget? _foot(BuildContext context) {
    final next = _next(context);
    final back = context.watch<ReturnProvider>().pileOf(list.supplierId);
    if (back.isEmpty) return next;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              minimumSize: const Size(0, 44),
              foregroundColor: SlipPaint.pen,
            ),
            onPressed: () => openPile(context, list.supplierId),
            icon: const Icon(Icons.assignment_return_rounded, size: 18),
            label: Text('${pileThings(back)} to give back'),
          ),
        ),
        if (next != null) ...[const SizedBox(height: 4), next],
      ],
    );
  }

  Widget? _next(BuildContext context) {
    if (asked case final asked?) return DidYouSendIt(asked);
    if (list.supplierId.isEmpty) {
      return rights.chooseSupplier
          ? OutlinedButton(
              onPressed: () => showWhoSells(context),
              child: const Text('Who sells these?'),
            )
          : _Quiet('${_ask(context)} who sells these.');
    }
    if (list.lines.isEmpty) return null;
    if (!rights.send) return _Quiet('${_ask(context)} to send this list.');
    Future<void> send() async {
      final language = await languageFor(
        shopBuyLists(context, listen: false),
        list.supplierId,
      );
      if (context.mounted) {
        await askSupplier(context, list, language: language);
      }
    }

    const label = 'Send on WhatsApp';
    return next
        ? ShimmerButton(label: label, onPressed: send)
        : OutlinedButton(onPressed: send, child: const Text(label));
  }
}

class _Quiet extends StatelessWidget {
  const _Quiet(this.words);

  final String words;

  @override
  Widget build(BuildContext context) =>
      Text(words, style: const TextStyle(fontSize: 13, color: SlipPaint.quiet));
}

/// The stamp on a slip that was just sent, and the one question: the app cannot
/// see whether they pressed send in the chat.
class DidYouSendIt extends StatelessWidget {
  const DidYouSendIt(this.asked, {super.key, this.onYes});

  final AskedNow asked;
  final VoidCallback? onYes;

  @override
  Widget build(BuildContext context) {
    final orders = context.read<PurchaseOrderProvider>();
    final supplier = asked.list.supplierId;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            SlipStamp(
              word: 'Asked',
              day: AppDates.of('d MMM').format(asked.at),
              press: true,
            ),
            const SizedBox(width: 16),
            const Expanded(
              child: Text(
                'Did you send it?',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: SlipPaint.ink,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () async {
                  if (await orders.notSent(supplier) || !context.mounted) {
                    return;
                  }
                  showErrorSnackBar(
                    context,
                    orders.errorMessage ?? 'Could not take this back.',
                  );
                },
                child: const Text('Not yet'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: ShimmerButton(
                label: 'Yes, sent',
                onPressed: () {
                  orders.reallySent(supplier);
                  AppNews.done('The list is sent');
                  onYes?.call();
                },
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// A list that was sent and has not come, or not all of it.
class OnTheWayCard extends StatelessWidget {
  const OnTheWayCard({super.key, required this.order, required this.rights});

  final PurchaseOrderModel order;
  final BuyRights rights;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final late = AppDates.isOver(order.expectedDate);
      final came = rights.takeIn && pageIsOpen(context, AppRoutes.goodsIn)
          ? OutlinedButton(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 44),
                padding: const EdgeInsets.symmetric(horizontal: 14),
              ),
              onPressed: () => openGoodsOf(context, order),
              child: const Text('It came'),
            )
          : null;
      final beside =
          box.maxWidth / MediaQuery.textScalerOf(context).scale(1) >= 300;
      return RecordCard(
        leading: LetterBlock(nameOf(order), size: 40),
        title: nameOf(order),
        subtitle: '${thingsOf(leftToCome(order))}, ${whenOf(order)}',
        badges: [
          StatusBadge(
            dueWords(order),
            color: late ? AppTheme.danger(context) : AppTheme.info(context),
          ),
          if (context.watch<ReturnProvider>().pileOf(order.vendorId)
              case final back when back.isNotEmpty)
            StatusBadge(
              '${back.length} to give back',
              color: AppTheme.warning(context),
            ),
        ],
        onTap: () => _open(context, order),
        trailing: came != null && beside
            ? Padding(padding: const EdgeInsets.only(right: 10), child: came)
            : null,
        footer: came != null && !beside
            ? Align(alignment: Alignment.centerRight, child: came)
            : null,
      );
    },
  );
}
