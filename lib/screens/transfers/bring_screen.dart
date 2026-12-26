import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/transfer_order_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/bring_list.dart';
import '../../services/bring_list_pdf.dart';
import '../../services/stock_plan.dart';
import '../../utils/bring_words.dart';
import '../../utils/dialogs.dart';
import '../../utils/invoice_print_format.dart';
import '../../utils/parcel_way.dart';
import '../../utils/parcel_words.dart';
import '../../utils/place_names.dart';
import '../../utils/racks.dart';
import '../../utils/responsive.dart';
import '../../utils/shop_bring.dart';
import '../../utils/shop_clock.dart';
import '../../utils/supplier_list_ui.dart' show LanguageChoice, openChatWith;
import '../../utils/supplier_message.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/bottom_action_bar.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/no_products_yet.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/show_sheet.dart';
import '../orders/widgets/order_kit.dart';
import '../pos/widgets/pos_ui.dart' show PosChoice;
import 'widgets/parcel_goods.dart';
import 'widgets/parcel_road.dart';

/// What is nearly finished in one place while another one has it, with how many of
/// each to bring. It goes to a helper on WhatsApp, on paper, or into a parcel.
class BringScreen extends StatefulWidget {
  const BringScreen({super.key, this.start});

  /// Without one it is for the place this phone stands in.
  final BringStart? start;

  @override
  State<BringScreen> createState() => _BringScreenState();
}

class _BringScreenState extends State<BringScreen> {
  static const _languageKey = 'bring_list_language';

  late final String? _to = widget.start?.to;
  late String _from = widget.start?.from ?? '';

  /// Numbers that somebody changed, by product. 0 for what stays there.
  final _many = <String, int>{};
  ListLanguage? _language;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((prefs) {
      final last = ListLanguage.of(
        prefs.getString(_languageKey) ??
            // Chosen once for messages to customers.
            prefs.getString('whatsapp_share_language') ??
            '',
      );
      if (mounted) setState(() => _language = last);
    });
  }

  int _of(BringLine line) => _many[line.product.id] ?? line.quantity;

  List<ToFetch> _goods(BringList list) => [
    for (final line in list.lines)
      if (_of(line) case final many when many > 0)
        (product: line.product, quantity: many),
  ];

  void _set(BringLine line, int many) =>
      setState(() => _many[line.product.id] = many.clamp(0, line.there));

  // --- Out with it ------------------------------------------------------------

  Future<void> _chooseLanguage(BringList list, {bool thenSend = false}) async {
    final chosen = await showSheet<ListLanguage>(
      context: context,
      isScrollControlled: true,
      builder: (_) =>
          LanguageChoice(textIn: (language) => _textOf(list, language)),
    );
    if (chosen == null || !mounted) return;
    setState(() => _language = chosen);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_languageKey, chosen.name);
    if (thenSend && mounted) await _send(list);
  }

  String _textOf(BringList list, ListLanguage language) => bringText(
    from: list.from,
    to: list.to,
    goods: _goods(list),
    language: language,
    day: ShopClock.now(),
  );

  /// To whoever fetches them: WhatsApp asks to whom.
  Future<void> _send(BringList list) async {
    final language = _language;
    if (language == null) return _chooseLanguage(list, thenSend: true);
    final opened = await openChatWith(
      context,
      phone: '',
      text: _textOf(list, language),
    );
    if (opened || !mounted) return;
    showErrorSnackBar(context, 'Could not open WhatsApp.');
  }

  Future<void> _print(BringList list) async {
    final format = await InvoicePrintPrefs.loadFastPosFormat();
    try {
      await BringListPdf.print(
        from: list.from,
        to: list.to,
        goods: _goods(list),
        day: ShopClock.now(),
        widthMm: format.widthMm ?? 80,
      );
    } catch (_) {
      if (!mounted) return;
      showErrorSnackBar(
        context,
        'The list did not print. Look at the printer, or send it.',
      );
    }
  }

  void _pack(BringList list) {
    HapticFeedback.selectionClick();
    Navigator.pushNamed(
      context,
      AppRoutes.createTransferOrder,
      arguments: ParcelStart(
        from: list.from,
        to: list.to,
        lines: asPacked(_goods(list), list.from),
      ),
    );
  }

  // --- The page ---------------------------------------------------------------

  static const _icon = Icons.shopping_basket_rounded;
  static const _title = 'Bring goods';

  @override
  Widget build(BuildContext context) {
    // A place can get another name while the page is open.
    final to = _to == null ? null : PlaceNames.now.of(_to);
    final from = PlaceNames.now.of(_from);
    final lists = shopBringLists(context, place: to);
    final list =
        lists.where((l) => l.from == from).firstOrNull ?? lists.firstOrNull;
    final loading =
        !context.watch<ProductProvider>().isAnalyticsLoaded && lists.isEmpty;
    if (list == null) return _nothing(context, loading);

    final mayPack =
        context.watch<AuthProvider>().currentUser?.mayPackParcels ?? false;
    final side = Responsive.horizontalPadding(context);
    final wide = FormSides.fitsIn(context);
    final goods = _goods(list);
    final road = ClipRRect(
      borderRadius: BorderRadius.circular(AppTheme.radiusLG),
      child: ParcelRoad(
        from: list.from,
        to: list.to,
        at: 0,
        height: wide ? 118 : 112,
        goods: toysIn([
          for (final (:product, :quantity) in goods)
            (quantity, product.name, product),
        ]),
      ),
    );
    final words = Text(
      '${list.said}. ${list.lines.length == 1 ? 'The number is' : 'The numbers are'} '
      'for about ${BringList.days} days.',
      style: TextStyle(
        fontSize: 15,
        height: 1.4,
        color: AppTheme.textSec(context),
      ),
    );
    final others = lists.length < 2
        ? null
        : Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final one in lists)
                PosChoice(
                  key: Key('bring-from-${one.from}'),
                  label: 'From ${one.from}, ${one.lines.length}',
                  selected: one.from == list.from,
                  onTap: () => setState(() => _from = one.from),
                ),
            ],
          );
    final lines = OrderPanel(
      children: [
        for (final line in list.lines)
          _Line(
            key: ValueKey(line.product.id),
            line: line,
            from: list.from,
            many: _of(line),
            onChanged: (many) => _set(line, many),
          ),
      ],
    );
    final more = Wrap(
      alignment: WrapAlignment.center,
      spacing: 4,
      children: [
        if (mayPack)
          TextButton.icon(
            key: const Key('bring-send'),
            onPressed: goods.isEmpty ? null : () => _send(list),
            icon: const Icon(Icons.chat_rounded, size: 20),
            label: const Text('Send the list'),
          ),
        if (_language case final language?)
          TextButton.icon(
            key: const Key('bring-language'),
            onPressed: () => _chooseLanguage(list),
            icon: const Icon(Icons.translate_rounded, size: 20),
            label: Text(language.label),
          ),
        TextButton.icon(
          key: const Key('bring-print'),
          onPressed: goods.isEmpty ? null : () => _print(list),
          icon: const Icon(Icons.print_rounded, size: 20),
          label: const Text('Print'),
        ),
      ],
    );
    final buttons = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ShimmerButton(
          key: const Key('bring-pack'),
          icon: mayPack ? Icons.inventory_2_rounded : Icons.chat_rounded,
          label: goods.isEmpty
              ? 'Tick something first'
              : mayPack
              ? goods.length == 1
                    ? 'Pack it'
                    : 'Pack these ${goods.length}'
              : 'Send the list',
          onPressed: goods.isEmpty
              ? null
              : () => mayPack ? _pack(list) : _send(list),
        ),
        const SizedBox(height: 2),
        more,
      ],
    );
    return AppScreenScaffold(
      icon: _icon,
      title: _title,
      maxWidth: FormSides.widest,
      bottomNavigationBar: wide ? null : BottomActionBar(child: buttons),
      body: FormSides(
        sideWidth: orderSideWidth(context),
        padding: EdgeInsets.fromLTRB(side, 8, side, 28),
        main: orderApart([?others, lines]),
        side: orderApart([road, words, buttons]),
        narrow: orderApart([road, words, ?others, lines]),
      ),
    );
  }

  Widget _nothing(BuildContext context, bool loading) {
    final settings = context.watch<SettingsProvider>();
    final to = _to ?? settings.startPlace;
    return AppScreenScaffold(
      icon: _icon,
      title: _title,
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : settings.locations.length < 2
          ? const EmptyStateWidget(
              icon: Icons.storefront_rounded,
              title: 'Your shop has one place',
              subtitle:
                  'With a godown or a second shop you see here what to bring '
                  'from there.',
            )
          : NoProductsYet.isSo(context)
          ? const NoProductsYet(
              then: 'What to bring from another place will stand here.',
            )
          : EmptyStateWidget(
              icon: Icons.check_circle_outline_rounded,
              title: 'Nothing to bring now',
              subtitle:
                  'What $to sells is there for some days, or no other place has '
                  'it.',
            ),
    );
  }
}

/// One thing to bring: a tick, what is left here and what lies there, and how
/// many.
class _Line extends StatelessWidget {
  const _Line({
    super.key,
    required this.line,
    required this.from,
    required this.many,
    required this.onChanged,
  });

  final BringLine line;
  final String from;
  final int many;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = line.product;
    final rack = p.rackAt(from);
    final sells = ProductPlan.speedOf(line.perDay).toLowerCase();
    final there =
        '${p.formatQuantity(line.there)} in $from'
        '${rack.isEmpty ? '' : ', ${rackIn(rack)}'}';
    final ticked = many > 0;
    final stepper = PackedStepper(
      line: TransferOrderLine(
        productId: p.id,
        productName: p.name,
        unit: p.baseUnit,
        quantity: many,
      ),
      product: p,
      free: line.there,
      words: there,
      onChanged: onChanged,
    );
    final under = orderTight(context, under: 560);
    // Read out one by one, not all of them in one breath.
    return Semantics(
      container: true,
      child: Row(
        crossAxisAlignment: under
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Opacity(
              opacity: ticked ? 1 : .55,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ProductAvatar.of(p, size: 40),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          p.name,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            height: 1.25,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.textPri(context),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${line.isFinished ? 'Finished' : '${p.formatQuantity(line.left)} left'}, '
                          'sells $sells\n$there',
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.35,
                            color: AppTheme.textSec(context),
                          ),
                        ),
                        if (ticked && under)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: stepper,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (ticked && !under)
            Padding(padding: const EdgeInsets.only(left: 12), child: stepper),
          const SizedBox(width: 4),
          Checkbox(
            key: Key('bring-tick-${p.id}'),
            semanticLabel: 'Bring ${p.name}',
            value: ticked,
            onChanged: (tick) => onChanged(tick ?? false ? line.quantity : 0),
          ),
        ],
      ),
    );
  }
}
