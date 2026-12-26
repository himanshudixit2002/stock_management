import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../guide/guide_parts.dart';
import '../../models/billing_settings_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/product_provider.dart';
import '../../utils/currency.dart';
import '../../utils/desk.dart';
import '../../utils/dialogs.dart';
import '../../utils/gst_helpers.dart';
import '../../utils/responsive.dart';
import '../../utils/upi_payment_helper.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/shimmer_loading.dart';
import '../pos/widgets/pos_ui.dart';
import '../settings/settings_focus.dart';
import '../settings/widgets/setting_rows.dart';
import 'widgets/bill_preview.dart';

/// What prints on a bill, how tax is counted, and how the shop gets paid.
///
/// Every line shows what it is set to now and changes one thing. It used to be
/// a form of thirty boxes with one Save at the bottom, which wrote all thirty
/// back, among them the next bill number as it was when the page was opened.
class BillingSettingsScreen extends StatefulWidget {
  const BillingSettingsScreen({super.key, this.focusId});

  /// Section to scroll to and flash, when arrived at from settings search.
  final String? focusId;

  @override
  State<BillingSettingsScreen> createState() => _BillingSettingsScreenState();
}

class _BillingSettingsScreenState extends State<BillingSettingsScreen>
    with SettingsFocusMixin {
  bool _focused = false;

  BillingSettingsProvider get _billing =>
      context.read<BillingSettingsProvider>();

  Future<bool> _change(
    BillingSettings Function(BillingSettings now) edit,
  ) async {
    final ok = await _billing.change(edit);
    if (!ok && mounted) {
      showErrorSnackBar(
        context,
        _billing.errorMessage ?? 'Could not save. Try again.',
      );
    }
    return ok;
  }

  Future<void> _text({
    required String title,
    required String value,
    required BillingSettings Function(BillingSettings now, String text) save,
    String? help,
    String? hint,
    String? Function(String text)? check,
    TextInputType? keyboard,
    TextCapitalization capitals = TextCapitalization.none,
    int lines = 1,
    int? max,
  }) => showTextSetting(
    context,
    title: title,
    value: value,
    help: help,
    hint: hint,
    check: check,
    keyboard: keyboard,
    capitals: capitals,
    lines: lines,
    max: max,
    onSave: (text) => _change((now) => save(now, text)),
  );

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<BillingSettingsProvider>();
    final bs = provider.settings;
    final side = Responsive.horizontalPadding(context);
    final width = MediaQuery.sizeOf(context).width;
    final desk = Desk.of(context);
    // The bill stays in view while the settings scroll past it.
    final wide = width >= (desk ? 800 : 940);
    // On a big screen the groups stand in two columns: each is a short panel
    // that is read by itself.
    final two = desk && width >= 1200;
    final most = two
        ? 1500.0
        : wide
        ? 1120.0
        : 640 + 2 * side;
    if (provider.isInitialized && !_focused) {
      _focused = true;
      focusAfterLayout(widget.focusId ?? settingsAnchorOf(context));
    }
    final auth = context.watch<AuthProvider>();
    final canEdit =
        !auth.isOnlyLooking &&
        (auth.currentUser?.hasPermission(
              AppPermissions.manageCompanySettings,
            ) ??
            false);
    return PageScaffold(
      maxWidth: most,
      appBar: AppBar(
        title: Text('Bills and ${bs.taxLabel.isEmpty ? 'tax' : bs.taxLabel}'),
      ),
      body: DecoratedBox(
        decoration: BoxDecoration(gradient: AppTheme.scaffoldGrad(context)),
        child: !provider.isInitialized
            ? Padding(
                padding: EdgeInsets.all(side),
                child: const ShimmerLoading(layout: ShimmerLayout.detail),
              )
            : _buildPage(
                context,
                bs,
                canEdit: canEdit,
                side: side,
                most: most,
                wide: wide,
                two: two,
              ),
      ),
    );
  }

  Widget _buildPage(
    BuildContext context,
    BillingSettings bs, {
    required bool canEdit,
    required double side,
    required double most,
    required bool wide,
    required bool two,
  }) {
    final preview = BillPreview(
      settings: bs,
      products: context.watch<ProductProvider>().analyticsProducts,
    );
    final sections = _sections(context, bs, canEdit);
    Widget column(List<Widget> children) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: children,
    );
    final rows = column([
      if (!canEdit)
        const PosNotice(
          'Only the owner, or someone allowed to change the '
          'shop\'s settings, can change these.',
        ),
      if (!wide) preview,
      if (!two)
        ...sections
      else
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 20,
          children: [
            // The shop, its tax and the counter: what is set on the first day.
            // Then money, words, numbers and orders. Both are about as long.
            for (final part in const [
              [0, 1, 4],
              [2, 3, 5, 6],
            ])
              Expanded(child: column([for (final i in part) sections[i]])),
          ],
        ),
    ]);
    Widget page(Widget child, double left, double right) =>
        SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(left, 12, right, 40),
          child: child,
        );
    if (!wide) {
      return page(
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: rows,
          ),
        ),
        side,
        side,
      );
    }
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: most),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: page(rows, side, 20)),
            SizedBox(width: 380, child: page(preview, 0, side)),
          ],
        ),
      ),
    );
  }

  Widget _section(
    String title,
    List<Widget> rows, {
    String? anchor,
    String? hint,
  }) {
    final card = SettingCard(
      title: title,
      hint: hint,
      flashing: anchor != null && isFlashing(anchor),
      children: rows,
    );
    return anchor == null
        ? card
        : KeyedSubtree(key: keyFor(anchor), child: card);
  }

  List<Widget> _sections(BuildContext context, BillingSettings bs, bool can) {
    final tax = bs.taxLabel.isEmpty ? 'tax' : bs.taxLabel;
    VoidCallback? tap(VoidCallback run) => can ? run : null;
    final gstin = GstHelpers.gstinProblem(bs.taxId);
    final state = GstHelpers.stateCodeOf(bs.taxId).isNotEmpty
        ? GstHelpers.stateCodeOf(bs.taxId)
        : GstHelpers.stateCodeOf(bs.businessState);
    return [
      _section('Your shop, on every bill', [
        SettingRow(
          icon: Icons.storefront_rounded,
          title: 'Shop name',
          value: bs.businessName,
          onTap: tap(
            () => _text(
              title: 'Shop name',
              value: bs.businessName,
              hint: 'Verma Kirana Store',
              help: 'It is on top of every bill.',
              capitals: TextCapitalization.words,
              max: 80,
              save: (now, t) => now.copyWith(businessName: t),
            ),
          ),
        ),
        SettingRow(
          icon: Icons.place_rounded,
          title: 'Address',
          value: bs.businessAddress,
          onTap: tap(
            () => _text(
              title: 'Address',
              value: bs.businessAddress,
              hint: 'Shop 4, Market Road, Pune 411001',
              capitals: TextCapitalization.words,
              lines: 3,
              max: 240,
              save: (now, t) => now.copyWith(businessAddress: t),
            ),
          ),
        ),
        SettingRow(
          icon: Icons.call_rounded,
          title: 'Phone',
          value: bs.businessPhone,
          onTap: tap(
            () => _text(
              title: 'Phone',
              value: bs.businessPhone,
              hint: '98200 12345',
              keyboard: TextInputType.phone,
              max: 40,
              check: (t) {
                final digits = t.replaceAll(RegExp(r'\D'), '');
                return t.isEmpty || digits.length >= 6
                    ? null
                    : 'This number is too short.';
              },
              save: (now, t) => now.copyWith(businessPhone: t),
            ),
          ),
        ),
        SettingRow(
          icon: Icons.mail_rounded,
          title: 'Email',
          value: bs.businessEmail,
          empty: 'Not added. You do not need one',
          calm: true,
          onTap: tap(
            () => _text(
              title: 'Email',
              value: bs.businessEmail,
              keyboard: TextInputType.emailAddress,
              max: 120,
              check: (t) =>
                  t.isEmpty || RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(t)
                  ? null
                  : 'This does not look like an email.',
              save: (now, t) => now.copyWith(businessEmail: t),
            ),
          ),
        ),
      ], anchor: 'billing.business'),
      _section(tax, [
        GuideMark(
          part: GuidePart.chargesTax,
          when: !bs.enableTax,
          child: SettingSwitch(
            icon: Icons.percent_rounded,
            title: 'I charge $tax',
            subtitle: 'Turn this off if your bills have no $tax',
            value: bs.enableTax,
            onChanged: can
                ? (v) => _change((now) => now.copyWith(enableTax: v))
                : null,
          ),
        ),
        if (bs.enableTax) ...[
          SettingRow(
            icon: Icons.badge_rounded,
            title: '$tax number',
            value: bs.taxId,
            warning: gstin,
            onTap: tap(
              () => _text(
                title: '$tax number',
                value: bs.taxId,
                hint: '27ABCDE1234F1Z5',
                help:
                    'It has 15 letters and numbers. It is printed on the '
                    'bill.',
                capitals: TextCapitalization.characters,
                max: 24,
                // Another country's tax number has another shape.
                check:
                    bs.taxLabel.toUpperCase() == 'GST' &&
                        bs.baseCurrencyCode == 'INR'
                    ? GstHelpers.gstinProblem
                    : null,
                save: (now, t) =>
                    now.copyWith(taxId: t.toUpperCase().replaceAll(' ', '')),
              ),
            ),
          ),
          SettingRow(
            icon: Icons.sell_rounded,
            title: 'Usual $tax',
            value: bs.defaultTaxRate <= 0
                ? 'None'
                : '${plainNumber(bs.defaultTaxRate)}%',
            subtitle: 'For items that do not have their own',
            onTap: tap(() => _rate(context, bs, tax)),
          ),
          SettingSwitch(
            icon: Icons.shopping_bag_rounded,
            title: 'My selling prices have $tax inside',
            subtitle: bs.taxInclusive
                ? 'A 100 rupee item is billed at 100'
                : bs.defaultTaxRate > 0
                ? 'A 100 rupee item is billed at '
                      '${plainNumber(100 + bs.defaultTaxRate)}'
                : '$tax is added on top',
            value: bs.taxInclusive,
            onChanged: can
                ? (v) => _change((now) => now.copyWith(taxInclusive: v))
                : null,
          ),
          SettingRow(
            icon: Icons.local_shipping_rounded,
            title: 'My buying prices',
            value: switch (bs.costIncludesTax) {
              true => '$tax inside',
              false => 'Without $tax',
              null => '',
            },
            empty: 'Tell me, so your profit is right',
            onTap: tap(
              () => showChoiceSetting<bool>(
                context,
                title: 'The buying prices you write down',
                help:
                    'If you write the full amount you pay the supplier, '
                    '$tax is inside.',
                selected: bs.costIncludesTax,
                choices: {true: '$tax is inside', false: '$tax is added later'},
                onSave: (v) =>
                    _change((now) => now.copyWith(costIncludesTax: v)),
              ),
            ),
          ),
          SettingRow(
            icon: Icons.map_rounded,
            title: 'State',
            value: state.isEmpty ? '' : GstHelpers.stateCodes[state] ?? '',
            subtitle: GstHelpers.stateCodeOf(bs.taxId).isNotEmpty
                ? 'From your $tax number'
                : 'So a sale to another state is taxed right',
            onTap: GstHelpers.stateCodeOf(bs.taxId).isNotEmpty
                ? null
                : tap(
                    () => showChoiceSetting<String>(
                      context,
                      title: 'State',
                      selected: state,
                      choices: GstHelpers.stateCodes,
                      onSave: (v) =>
                          _change((now) => now.copyWith(businessState: v)),
                    ),
                  ),
          ),
        ],
      ], anchor: 'billing.tax'),
      _section('Getting paid', [
        SettingRow(
          icon: Icons.qr_code_2_rounded,
          title: 'UPI ID',
          value: bs.upiId,
          subtitle: 'Prints a QR on the bill to pay you',
          onTap: tap(
            () => _text(
              title: 'UPI ID',
              value: bs.upiId,
              hint: 'shop@okaxis',
              help:
                  'Customers scan the QR on the bill and the money comes to '
                  'this UPI ID.',
              keyboard: TextInputType.emailAddress,
              max: 80,
              check: (t) => UpiPaymentHelper.isBlankOrValidVpa(t)
                  ? null
                  : 'A UPI ID looks like shop@okaxis.',
              save: (now, t) => now.copyWith(upiId: t),
            ),
          ),
        ),
        SettingRow(
          icon: Icons.account_balance_rounded,
          title: 'Bank account',
          value: bs.bankAccountNumber.isEmpty
              ? ''
              : [
                  if (bs.bankName.isNotEmpty) bs.bankName,
                  'ending ${_tail(bs.bankAccountNumber)}',
                ].join(', '),
          empty: 'Not added. For big bills only',
          calm: true,
          onTap: tap(
            () => showFieldsSetting(
              context,
              title: 'Bank account',
              help:
                  'Printed on the bill, for customers who send money to the '
                  'bank.',
              fields: [
                FieldSpec('Bank', bs.bankName, hint: 'State Bank of India'),
                FieldSpec('Name on the account', bs.bankAccountHolder),
                FieldSpec(
                  'Account number',
                  bs.bankAccountNumber,
                  keyboard: TextInputType.number,
                ),
                FieldSpec(
                  'IFSC',
                  bs.bankIfsc,
                  hint: 'SBIN0001234',
                  capitals: TextCapitalization.characters,
                ),
              ],
              check: (v) =>
                  v[3].isEmpty ||
                      RegExp(
                        r'^[A-Z]{4}0[A-Z0-9]{6}$',
                      ).hasMatch(v[3].toUpperCase())
                  ? null
                  : 'An IFSC has 11 letters and numbers, like SBIN0001234.',
              onSave: (v) => _change(
                (now) => now.copyWith(
                  bankName: v[0],
                  bankAccountHolder: v[1],
                  bankAccountNumber: v[2],
                  bankIfsc: v[3].toUpperCase(),
                ),
              ),
            ),
          ),
        ),
      ], anchor: 'billing.bank'),
      _section('Credit and words on the bill', [
        SettingRow(
          icon: Icons.schedule_rounded,
          title: 'Time to pay on credit',
          value: bs.defaultPaymentTermDays <= 0
              ? 'Same day'
              : '${bs.defaultPaymentTermDays} days',
          subtitle: 'After that a bill counts as late',
          onTap: tap(
            () => showChoiceSetting<int>(
              context,
              title: 'Time to pay on credit',
              selected: bs.defaultPaymentTermDays,
              choices: {
                0: 'Same day',
                for (final d in {
                  7,
                  15,
                  30,
                  45,
                  60,
                  90,
                  bs.defaultPaymentTermDays,
                })
                  if (d > 0) d: '$d days',
              },
              onSave: (v) =>
                  _change((now) => now.copyWith(defaultPaymentTermDays: v)),
            ),
          ),
        ),
        SettingRow(
          icon: Icons.format_quote_rounded,
          title: 'Last line of the bill',
          value: bs.invoiceFooter,
          empty: 'Thank you!',
          calm: true,
          onTap: tap(
            () => _text(
              title: 'Last line of the bill',
              value: bs.invoiceFooter,
              hint: 'Thank you, visit again',
              capitals: TextCapitalization.sentences,
              lines: 2,
              max: 200,
              save: (now, t) => now.copyWith(invoiceFooter: t),
            ),
          ),
        ),
        SettingRow(
          icon: Icons.notes_rounded,
          title: 'Note on every big bill',
          value: bs.defaultNotes,
          empty: 'None',
          calm: true,
          subtitle: 'Such as "Goods once sold are not taken back"',
          onTap: tap(
            () => _text(
              title: 'Note on every big bill',
              value: bs.defaultNotes,
              capitals: TextCapitalization.sentences,
              lines: 3,
              max: 400,
              save: (now, t) => now.copyWith(defaultNotes: t),
            ),
          ),
        ),
        SettingRow(
          icon: Icons.draw_rounded,
          title: 'Words above the signature',
          value: bs.signatoryLabel,
          onTap: tap(
            () => _text(
              title: 'Words above the signature',
              value: bs.signatoryLabel,
              hint: 'Authorized Signatory',
              capitals: TextCapitalization.words,
              max: 60,
              save: (now, t) => now.copyWith(
                signatoryLabel: t.isEmpty ? 'Authorized Signatory' : t,
              ),
            ),
          ),
        ),
      ], anchor: 'billing.terms'),
      _section('At the counter', [
        SettingSwitch(
          icon: Icons.discount_rounded,
          title: 'Give discounts',
          subtitle: 'On an item or on the whole bill',
          value: bs.enableDiscounts,
          onChanged: can
              ? (v) => _change((now) => now.copyWith(enableDiscounts: v))
              : null,
        ),
        if (bs.enableDiscounts)
          SettingRow(
            icon: Icons.shield_rounded,
            title: 'Most a helper can take off',
            value: bs.posMaxDiscountPercent <= 0
                ? 'No limit'
                : bs.helpersMayNotDiscount
                ? 'None'
                : '${plainNumber(bs.posMaxDiscountPercent)}%',
            onTap: tap(
              () => showChoiceSetting<double>(
                context,
                title: 'Most a helper can take off',
                help: 'You can always give more yourself.',
                selected: bs.posMaxDiscountPercent,
                choices: {
                  0: 'No limit',
                  BillingSettings.noHelperDiscount: 'None',
                  for (final d in {
                    2.0,
                    5.0,
                    10.0,
                    15.0,
                    20.0,
                    bs.posMaxDiscountPercent,
                  })
                    if (d >= 0.1) d: '${plainNumber(d)}%',
                },
                onSave: (v) =>
                    _change((now) => now.copyWith(posMaxDiscountPercent: v)),
              ),
            ),
          ),
        SettingSwitch(
          icon: Icons.payments_rounded,
          title: 'Round the bill to a full rupee',
          subtitle: bs.enableRoundOff
              ? '99.60 becomes 100'
              : '99.60 stays 99.60',
          value: bs.enableRoundOff,
          onChanged: can
              ? (v) => _change((now) => now.copyWith(enableRoundOff: v))
              : null,
        ),
        SettingSwitch(
          icon: Icons.menu_book_rounded,
          title: 'What they owe, on every bill',
          subtitle: bs.showDuesOnBill
              ? 'Under the total: from before, and in all'
              : 'A bill shows only itself',
          value: bs.showDuesOnBill,
          onChanged: can
              ? (v) => _change((now) => now.copyWith(showDuesOnBill: v))
              : null,
        ),
        SettingSwitch(
          icon: Icons.inventory_2_rounded,
          title: 'Sell even when the app shows none left',
          subtitle: 'For when the shelf has it but the count is old',
          value: bs.allowSaleBeyondStock,
          onChanged: can
              ? (v) => _change((now) => now.copyWith(allowSaleBeyondStock: v))
              : null,
        ),
      ]),
      _section('Bill numbers and money sign', [
        _number(
          context,
          can,
          title: 'Bills',
          prefix: bs.invoicePrefix,
          next: bs.nextInvoiceNumber,
          fallback: 'INV',
          icon: Icons.tag_rounded,
          save: (now, p, n) =>
              now.copyWith(invoicePrefix: p, nextInvoiceNumber: n),
        ),
        _number(
          context,
          can,
          title: 'Supplier bills',
          prefix: bs.purchasePrefix,
          next: bs.nextPurchaseNumber,
          fallback: 'BILL',
          icon: Icons.tag_rounded,
          save: (now, p, n) =>
              now.copyWith(purchasePrefix: p, nextPurchaseNumber: n),
        ),
        _number(
          context,
          can,
          title: 'Delivery slips',
          prefix: bs.challanPrefix,
          next: bs.nextChallanNumber,
          fallback: 'DC',
          icon: Icons.tag_rounded,
          save: (now, p, n) =>
              now.copyWith(challanPrefix: p, nextChallanNumber: n),
        ),
        _number(
          context,
          can,
          title: 'Bills before the sale (proforma)',
          prefix: bs.proformaPrefix,
          next: bs.nextProformaNumber,
          fallback: 'PI',
          icon: Icons.tag_rounded,
          save: (now, p, n) =>
              now.copyWith(proformaPrefix: p, nextProformaNumber: n),
        ),
        _number(
          context,
          can,
          title: 'Goods sent back to a supplier',
          prefix: bs.debitNotePrefix,
          next: bs.nextDebitNoteNumber,
          fallback: 'DN',
          icon: Icons.tag_rounded,
          save: (now, p, n) =>
              now.copyWith(debitNotePrefix: p, nextDebitNoteNumber: n),
        ),
        SettingRow(
          icon: Icons.currency_rupee_rounded,
          title: 'Money sign',
          value: Money.symbolOrFallback(bs.currencySymbol),
          onTap: tap(
            () => _text(
              title: 'Money sign',
              value: bs.currencySymbol,
              hint: Money.fallbackSymbol,
              help: 'Shown before every amount in the app.',
              max: 6,
              save: (now, t) =>
                  now.copyWith(currencySymbol: Money.symbolOrFallback(t)),
            ),
          ),
        ),
      ], anchor: 'billing.numbering'),
      _section('Orders made by themselves', [
        SettingSwitch(
          icon: Icons.outbox_rounded,
          title: 'A customer order for every bill',
          subtitle: 'For shops that check goods going out against orders',
          value: bs.autoCreateSalesOrderForStandaloneSales,
          onChanged: can
              ? (v) => _change(
                  (now) =>
                      now.copyWith(autoCreateSalesOrderForStandaloneSales: v),
                )
              : null,
        ),
        SettingSwitch(
          icon: Icons.move_to_inbox_rounded,
          title: 'Also write a list for every supplier bill',
          subtitle: 'Only if you compare each bill with a list',
          value: bs.autoCreatePurchaseOrderForStandaloneBills,
          onChanged: can
              ? (v) => _change(
                  (now) => now.copyWith(
                    autoCreatePurchaseOrderForStandaloneBills: v,
                  ),
                )
              : null,
        ),
      ]),
    ];
  }

  static String _tail(String account) {
    final digits = account.replaceAll(RegExp(r'\s'), '');
    return digits.length <= 4 ? digits : digits.substring(digits.length - 4);
  }

  Future<void> _rate(BuildContext context, BillingSettings bs, String tax) =>
      showChoiceSetting<double>(
        context,
        title: 'Usual $tax',
        help: 'An item with its own rate keeps it.',
        selected: bs.defaultTaxRate,
        choices: {
          0: 'None',
          for (final r in ({
            5.0,
            12.0,
            18.0,
            28.0,
            40.0,
            bs.defaultTaxRate,
          }.toList()..sort()))
            if (r > 0) r: '${plainNumber(r)}%',
        },
        other: 'Another rate',
        parseOther: (t) {
          final v = double.tryParse(t.replaceAll('%', '').trim());
          return v == null || v < 0 || v > 100 ? null : v;
        },
        onSave: (v) => _change((now) => now.copyWith(defaultTaxRate: v)),
      );

  Widget _number(
    BuildContext context,
    bool can, {
    required String title,
    required String prefix,
    required int next,
    required String fallback,
    required IconData icon,
    required BillingSettings Function(BillingSettings now, String p, int n)
    save,
  }) => SettingRow(
    icon: icon,
    title: title,
    value: '${BillingSettings.documentNumber(prefix, next)} is next',
    onTap: !can
        ? null
        : () => showFieldsSetting(
            context,
            title: 'Numbers of: ${title.toLowerCase()}',
            help:
                'The next one will be '
                '${BillingSettings.documentNumber(prefix, next)}. Do not go '
                'back to a number that was used: no two bills may have the '
                'same one.',
            fields: [
              FieldSpec(
                'Letters in front',
                prefix,
                hint: fallback,
                capitals: TextCapitalization.characters,
              ),
              FieldSpec(
                'Next number',
                '$next',
                keyboard: TextInputType.number,
                formatters: [FilteringTextInputFormatter.digitsOnly],
              ),
            ],
            check: (v) {
              final n = int.tryParse(v[1]);
              if (n == null || n < 1) return 'Write the next number.';
              // Read again: a helper may have made a bill since this opened.
              final used = _numberNow(title);
              final sameLetters = v[0].trim() == prefix;
              // What GST allows in the number of a bill. Letters that are in
              // use already are left alone.
              if (!sameLetters &&
                  RegExp(r'[^A-Za-z0-9/-]').hasMatch(v[0].trim())) {
                return 'Use only letters, numbers, - and /. No spaces.';
              }
              return sameLetters && used != null && n < used
                  ? 'Numbers up to ${used - 1} are used already.'
                  : null;
            },
            onSave: (v) => _change((now) {
              final typed = int.parse(v[1]);
              // Left as it was, it stays wherever the counter is by now.
              final n = typed == next ? (_numberNow(title) ?? typed) : typed;
              return save(now, v[0].trim().isEmpty ? fallback : v[0].trim(), n);
            }),
          ),
  );

  int? _numberNow(String title) {
    final bs = _billing.settings;
    return switch (title) {
      'Bills' => bs.nextInvoiceNumber,
      'Supplier bills' => bs.nextPurchaseNumber,
      'Delivery slips' => bs.nextChallanNumber,
      'Bills before the sale (proforma)' => bs.nextProformaNumber,
      'Goods sent back to a supplier' => bs.nextDebitNoteNumber,
      _ => null,
    };
  }
}
