import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../models/product_model.dart';
import '../../providers/product_provider.dart';
import '../../utils/bill_words.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/money_input.dart';
import '../../utils/responsive.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_bar_title_row.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/searchable_picker.dart' show PickerItem;
import '../orders/widgets/order_desk.dart' show OrderFindField;
import '../orders/widgets/order_kit.dart' show OrderPlaceField;
import '../pos/widgets/pos_ui.dart';
import '../pos/widgets/product_panel.dart' show PosKeyCap;
import 'bill_form.dart';
import 'new_bill_page.dart';
import 'new_bill_phone.dart' show BillSaid, billSums, newBillNotices;
import 'widgets/bill_goods.dart';
import 'widgets/bill_leaf.dart';
import 'widgets/bill_more.dart';
import 'widgets/bill_pay.dart';

/// A new bill on a computer: all three questions are in view, and it can be
/// written from the first letter of the name to the end without the mouse.
class NewBillDesk extends StatefulWidget {
  const NewBillDesk({super.key, required this.page});

  final NewBillPageState page;

  @override
  State<NewBillDesk> createState() => _NewBillDeskState();
}

class _NewBillDeskState extends State<NewBillDesk> {
  NewBillPageState get page => widget.page;
  BillForm get form => page.form;

  final _goods = FocusNode(debugLabel: 'goods search');
  bool _more = false;

  @override
  void initState() {
    super.initState();
    // Whoever it is for is known: the next thing is what they take.
    if (form.knowsWho) _toGoods();
  }

  @override
  void dispose() {
    _goods.dispose();
    super.dispose();
  }

  /// The field that was just left asks for the cursor once more.
  void _toGoods() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) _goods.requestFocus();
  });

  static const _new = '+new';
  static const _walkIn = '+walk-in';

  Future<void> _picked(String id) async {
    if (id == _new) {
      await page.chooseCustomer();
    } else if (id == _walkIn) {
      form.setCustomer(null);
    } else {
      form.setCustomer(
        page.buyersNow.where((customer) => customer.id == id).firstOrNull,
      );
    }
    _toGoods();
  }

  Future<void> _writeOther([String name = '']) async {
    final other = await showPosPanel<(String, double)>(
      context,
      maxWidth: 420,
      builder: (_) => _OtherSheet(symbol: page.symbol, name: name),
    );
    if (other == null) return;
    form.addOther(name: other.$1, price: other.$2);
    _toGoods();
  }

  @override
  Widget build(BuildContext context) => PageScaffold(
    maxWidth: FormSides.widest,
    backgroundColor: AppTheme.bg(context),
    appBar: AppBar(
      backgroundColor: Colors.transparent,
      scrolledUnderElevation: 0,
      title: AppBarTitleRow(
        icon: Icons.receipt_long_rounded,
        color: AppTheme.primary(context),
        title: form.draft != null
            ? 'Finish the bill'
            : form.isSale
            ? 'New bill'
            : paperNameOf(form.kind),
      ),
      actions: [
        if (form.draft == null && !page.widget.start.hasPurpose)
          TextButton(
            onPressed: page.chooseKind,
            child: const Text('Another kind of paper'),
          ),
      ],
    ),
    // As wide as its head and no wider.
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: FormSides.widest),
        child: LayoutBuilder(builder: _sides),
      ),
    ),
  );

  Widget _sides(BuildContext context, BoxConstraints box) {
    final room = Responsive.horizontalPadding(context);
    // In a small window the goods need the room more.
    final beside = (box.maxWidth * .32).clamp(320.0, 400.0);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView(
            padding: EdgeInsets.fromLTRB(room, 4, 10, 32),
            children: _main(context),
          ),
        ),
        SizedBox(
          width: beside + room + 10,
          child: Padding(
            padding: EdgeInsets.fromLTRB(10, 4, room, 16),
            child: _side(context),
          ),
        ),
      ],
    );
  }

  List<Widget> _main(BuildContext context) => [
    ...newBillNotices(context, page),
    _panel([_who(context)]),
    const SizedBox(height: 14),
    _panel([
      BillGoodsTable(
        form: form,
        settings: page.settings,
        products: context.watch<ProductProvider>().analyticsProducts,
        search: _goods,
        onScan: page.scan,
        // While some products are still on their way, a name may be one of them.
        onNew: context.watch<ProductProvider>().someAreMissing
            ? null
            : _writeOther,
        places: page.places,
      ),
      ..._offers(context),
    ]),
  ];

  /// What it comes to and whether it is paid. The button stands under it, and
  /// stays in view when there is more to say than fits.
  Widget _side(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Flexible(
        child: ListView(
          primary: false,
          shrinkWrap: true,
          children: [
            _sum(context),
            const SizedBox(height: 4),
            BillMoreRow(
              words: billMoreWords(form, page.symbol),
              isOpen: _more,
              onTap: () => setState(() => _more = !_more),
            ),
            if (_more) ...[
              const SizedBox(height: 8),
              BillMore(form: form, settings: page.settings),
            ],
            const SizedBox(height: 10),
            if (form.isSale && form.lines.isNotEmpty) ...[
              Text(
                'Is it paid?',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 10),
              BillPay(
                form: form,
                settings: page.settings,
                sentBefore: page.sentBefore,
                onChooseCustomer: page.chooseCustomer,
                onChangeLimit: page.changeLimit,
              ),
              const SizedBox(height: 8),
            ],
            const SizedBox(height: 8),
          ],
        ),
      ),
      if (page.said != null) ...[
        BillSaid(page: page),
        const SizedBox(height: 10),
      ],
      _button(),
      if (form.isBegun && page.mayMoveGoods)
        TextButton(
          key: const Key('bill-later'),
          onPressed: page.saving ? null : page.finishLater,
          child: const Text('Finish it later'),
        ),
    ],
  );

  Widget _panel(List<Widget> children) => GlassPanel(
    useContentVariant: true,
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );

  Widget _who(BuildContext context) {
    final customer = form.customer;
    final people = page.buyers(context, all: true);
    final field = OrderFindField(
      label: 'Who buys?',
      icon: Icons.person_rounded,
      hint: 'A name or a phone number. Empty: somebody who came in',
      autofocus: !form.knowsWho,
      selected: customer?.id,
      name: form.partyName,
      detail: customer == null ? form.buyerPhone : page.lineOf(customer),
      onClear: customer == null ? null : () => form.setCustomer(null),
      items: [
        if (form.isSale)
          const PickerItem(
            value: _walkIn,
            label: 'Just came in',
            subtitle: 'No name on the bill',
            icon: Icons.directions_walk_rounded,
          ),
        for (final one in people)
          PickerItem(
            value: one.id,
            label: one.name,
            subtitle: page.lineOf(one),
          ),
        if (page.user.hasPermission(AppPermissions.addCustomers))
          const PickerItem(
            value: _new,
            label: 'Somebody new',
            icon: Icons.person_add_alt_1_rounded,
            isAction: true,
          ),
      ],
      onPicked: _picked,
    );
    if (page.places.isEmpty || !form.movesGoods) return field;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        field,
        const SizedBox(height: 12),
        OrderPlaceField(
          label: 'Goods leave from',
          places: page.places,
          place: form.place,
          onPicked: (place) => form.place = place,
        ),
      ],
    );
  }

  /// What they mostly take, one click each, and all of the last time in one.
  List<Widget> _offers(BuildContext context) {
    final here = {for (final line in form.lines) line.productId};
    final goods = [
      for (final product in page.offers(most: 14))
        if (!here.contains(product.id)) product,
    ].take(8).toList();
    final last = form.habits.last;
    final same = last != null && last.items.length > 1 && !form.hasAllOf(last);
    return [
      const SizedBox(height: 14),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (goods.isNotEmpty || same)
            Text(
              form.customer == null || last == null
                  ? 'Sold most here'
                  : '${form.customer!.name} often takes',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: AppTheme.textSec(context),
              ),
            ),
          if (same)
            ActionChip(
              key: const Key('bill-same-again'),
              avatar: Icon(
                Icons.replay_rounded,
                size: 18,
                color: AppTheme.primaryText(context),
              ),
              label: Text(
                'All ${last.items.length} as on '
                '${AppDates.shortDay.format(last.invoiceDate)}',
              ),
              onPressed: page.sameAgain,
            ),
          for (final product in goods) _offer(product),
          TextButton(
            key: const Key('bill-other'),
            onPressed: _writeOther,
            child: const Text('Something that is not in your list'),
          ),
        ],
      ),
    ];
  }

  Widget _offer(ProductModel product) {
    final before = form.habits.pieces[product.id] ?? 0;
    return ActionChip(
      key: Key('bill-offer-${product.id}'),
      avatar: ProductAvatar.of(product, size: 22),
      label: Text(
        before > 0
            ? '${product.name}, ${product.formatQuantity(before)}'
            : product.name,
        overflow: TextOverflow.ellipsis,
      ),
      onPressed: () {
        final (line, _) = form.add(product, pieces: before > 0 ? before : null);
        before > 0
            ? _toGoods()
            : WidgetsBinding.instance.addPostFrameCallback(
                (_) => line.manyFocus.requestFocus(),
              );
      },
    );
  }

  /// The foot of the paper, with the stamp it is going to have.
  Widget _sum(BuildContext context) {
    final bill = form.written();
    final paid = form.paid;
    final many = form.lines.length;
    final said = form.isSale && many > 0 && form.total > 0 && paid != null;
    final done = said && form.due <= 0;
    return BillLeaf(
      title: paperNameOf(form.kind),
      end: AppDates.shortDay.format(form.date),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
          child: Text(
            many == 0
                ? 'Nothing on it yet.'
                : '${many == 1 ? '1 thing' : '$many things'} for '
                      '${form.partyName.isEmpty ? 'somebody who came in' : form.partyName}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 14, color: Color(0xFF52606D)),
          ),
        ),
        const LeafRule(strong: true),
        ...billSums(bill, page.settings, page.symbol),
        if (said)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
            child: Align(
              alignment: Alignment.centerLeft,
              child: PaidStamp(
                key: ValueKey('$paid $done'),
                pressed: form.saidPaid,
                isPaid: done,
                words: done
                    ? 'PAID'
                    : form.taken > 0
                    ? '${Money.short(page.symbol, form.due)} LEFT'
                    : 'NOT PAID',
                line: done
                    ? form.taken > 0
                          ? form.way.words
                          : 'with their money'
                    : form.hasDueDay
                    ? 'by ${AppDates.shortDay.format(form.dueDay)}'
                    : '',
              ),
            ),
          ),
      ],
    );
  }

  Widget _button() {
    final leaves = !page.mayMoveGoods;
    return ShimmerButton.child(
      key: const Key('bill-save'),
      onPressed: page.saving
          ? null
          : leaves
          ? page.finishLater
          : form.mustPayNow
          ? null
          : page.save,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                page.saving
                    ? 'One moment'
                    : leaves
                    ? 'Leave it for the owner'
                    : form.lines.isEmpty
                    ? 'Save the bill'
                    : form.saveWords(page.money),
              ),
            ),
          ),
          const SizedBox(width: 10),
          const ExcludeSemantics(
            child: PosKeyCap('Ctrl Enter', color: AppTheme.toyInk),
          ),
        ],
      ),
    );
  }
}

/// The name and the price of something that is in no list.
class _OtherSheet extends StatefulWidget {
  const _OtherSheet({required this.symbol, required this.name});

  final String symbol;

  /// As it was typed already.
  final String name;

  @override
  State<_OtherSheet> createState() => _OtherSheetState();
}

class _OtherSheetState extends State<_OtherSheet> {
  late final _name = TextEditingController(text: widget.name);
  final _price = TextEditingController();
  String? _problem;

  @override
  void dispose() {
    _name.dispose();
    _price.dispose();
    super.dispose();
  }

  void _done() {
    final name = _name.text.trim();
    final price = readAmount(_price.text) ?? 0;
    if (name.isEmpty || price <= 0) {
      setState(
        () => _problem = name.isEmpty
            ? 'What is it? Write its name.'
            : 'What does one cost? Write a price.',
      );
      return;
    }
    Navigator.pop(context, (name, price));
  }

  @override
  Widget build(BuildContext context) => PosPanel(
    title: 'Something that is not in your list',
    footer: FilledButton(
      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
      onPressed: _done,
      child: const Text('Write it on the bill'),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        if (_problem case final problem?)
          PosNotice(problem, tone: PosTone.warning),
        TextField(
          key: const Key('bill-other-name'),
          controller: _name,
          autofocus: widget.name.isEmpty,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.next,
          decoration: const InputDecoration(labelText: 'What is it?'),
        ),
        TextField(
          key: const Key('bill-other-price'),
          controller: _price,
          autofocus: widget.name.isNotEmpty,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: const [AmountInput()],
          onSubmitted: (_) => _done(),
          decoration: InputDecoration(
            labelText: 'What does one cost?',
            prefixText: '${widget.symbol} ',
          ),
        ),
      ],
    ),
  );
}
