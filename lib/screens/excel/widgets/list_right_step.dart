import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../services/lists/list_reader.dart';
import '../../../services/lists/list_words.dart';
import '../../../services/lists/people_plan.dart';
import '../../../utils/product_look.dart';
import '../../../widgets/brand/toy_block.dart';
import '../bring_list_controller.dart';
import 'list_answers.dart';
import 'list_ask_step.dart';
import 'list_shelf.dart';

/// One real product of the list, as it will be in the shop: is this right?
///
/// This takes the place of "which column is what". Whoever reads "38 rupees, you
/// sell it for" next to their own soap knows at once if it is wrong.
class ListRightStep extends StatelessWidget {
  const ListRightStep({
    super.key,
    required this.controller,
    required this.money,
    required this.seesCosts,
    required this.fixing,
    this.askOwner = 'Ask the owner',
  });

  final BringListController controller;
  final String Function(double) money;
  final bool seesCosts;

  /// Somebody said that something is wrong: the lines say that they can be
  /// tapped.
  final bool fixing;

  /// Whom to turn to for what one may not do: "Ask Ramesh".
  final String askOwner;

  Future<void> _change(BuildContext context, ListField field) async {
    final list = controller.list!;
    // What was typed is put right in the text.
    if (list.typed) return controller.openPaste();
    final person = controller.person;
    final goods = person == null ? controller.example : null;
    final picked = await askColumn(
      context,
      list: list,
      name: person?.name ?? goods!.name,
      row: person == null ? goods!.source : person.rows.first.source,
      field: field,
    );
    if (picked != null) controller.answerColumn(field, picked.column);
  }

  @override
  Widget build(BuildContext context) {
    final list = controller.list!;
    if (list.kind == ListKind.people) {
      return _Person(
        controller: controller,
        money: money,
        fixing: fixing,
        onChange: (field) => _change(context, field),
      );
    }
    final goods = controller.example!;
    final look = ProductLook.named(goods.name, category: goods.category);
    final many = list.goods.length;
    final sender = controller.sender;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BigQuestion(
          'Is this right?',
          note: fixing
              ? 'Tap the line that is wrong.'
              : sender != null
              ? many == 1
                    ? 'From the list of ${sender.name}.'
                    : 'One of the $many in the list of ${sender.name}.'
              : many == 1
              ? 'This is what the list says.'
              : 'One of the $many in your list.',
        ),
        const SizedBox(height: 16),
        Material(
          color: AppTheme.card(context),
          borderRadius: BorderRadius.circular(AppTheme.radiusXL),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Board(
                look: look,
                name: goods.name,
                onBack: controller.exampleCount > 1
                    ? () => controller.showExample(-1)
                    : null,
                onNext: controller.exampleCount > 1
                    ? () => controller.showExample(1)
                    : null,
              ),
              for (final line in _lines(goods, list))
                _Line(
                  line,
                  fixing: fixing,
                  onTap: () => _change(context, line.field),
                ),
              if (_rest(goods) case final rest when rest.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
                  child: Text(
                    rest,
                    style: TextStyle(
                      fontSize: 14.5,
                      height: 1.45,
                      color: AppTheme.textSec(context),
                    ),
                  ),
                ),
            ],
          ),
        ),
        // Told, and not left out without a word.
        if (!seesCosts && list.goods.any((g) => g.cost != null))
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Text(
              'Buying prices are in this list too. They stay out, because your '
              'key does not open them. $askOwner to bring them.',
              style: TextStyle(
                fontSize: 14.5,
                height: 1.45,
                color: AppTheme.textSec(context),
              ),
            ),
          ),
        // The app may have taken it for the wrong one.
        if (controller.mayBringRates && (sender != null || fixing))
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              style: AppTheme.flushText,
              onPressed: controller.askOwnerAgain,
              child: Text(
                sender != null
                    ? 'It is not from ${sender.name}'
                    : 'It is the rate list of a supplier',
              ),
            ),
          ),
        if (list.otherSheets.isNotEmpty) _sheets(context, list),
      ],
    );
  }

  List<_Said> _lines(ListGoods g, ReadList list) {
    final supplier = controller.isFromSupplier;
    String? sum(double? value) => value == null ? null : money(value);
    final count = g.stock ?? g.places.values.fold<double>(0, (a, b) => a + b);
    final said = g.stock != null || g.places.isNotEmpty;
    String n(double v) => v == v.roundToDouble() ? '${v.toInt()}' : '$v';
    return [
      if (!supplier)
        _Said(
          ListField.sell,
          sum(g.sell),
          'you sell it for',
          strange: g.strange[ListField.sell],
          missing: 'Your price is not in it',
        ),
      if (seesCosts && (supplier || list.has(ListField.cost) || g.cost != null))
        _Said(
          ListField.cost,
          sum(g.cost),
          'you pay for it',
          strange: g.strange[ListField.cost],
          missing: 'What you pay is not in it',
        ),
      if (list.hasStock || !supplier && !list.typed)
        _Said(
          ListField.stock,
          said
              ? '${n(count)}${g.unit.isEmpty ? '' : ' ${g.unit}'}'
                    '${g.loose > 0 ? ' ${g.loose}' : ''}'
              : null,
          count == 1 ? 'is in the list' : 'are in the list',
          strange: g.strange[ListField.stock],
          missing: 'How many you have is not in it',
          quiet: !list.hasStock,
        ),
      if (g.mrp != null || g.strange[ListField.mrp] != null)
        _Said(
          ListField.mrp,
          sum(g.mrp),
          'is the MRP on the pack',
          strange: g.strange[ListField.mrp],
        ),
      if (g.gst != null || g.strange[ListField.gst] != null)
        _Said(
          ListField.gst,
          g.gst == null ? null : '${n(g.gst!)}%',
          'is the GST',
          strange: g.strange[ListField.gst],
        ),
    ];
  }

  /// What matters less, in one line.
  String _rest(ListGoods g) => [
    if (g.category.isNotEmpty) g.category,
    if (g.size.isNotEmpty) g.size,
    if (g.company.isNotEmpty) 'made by ${g.company}',
    if (g.place.isNotEmpty) 'in ${g.place}',
    for (final e in g.places.entries.take(3)) '${e.key} ${e.value.toInt()}',
    if (g.supplier.isNotEmpty && seesCosts) 'from ${g.supplier}',
    if (g.hsn.isNotEmpty) 'HSN ${g.hsn}',
    if (g.barcode.isNotEmpty) 'barcode ${g.barcode}',
  ].join(', ');

  Widget _sheets(BuildContext context, ReadList list) => Padding(
    padding: const EdgeInsets.only(top: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          list.sheet.isEmpty
              ? 'There is more in this file:'
              : 'This is the sheet "${list.sheet}". There is more in the file:',
          style: TextStyle(fontSize: 14.5, color: AppTheme.textSec(context)),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final name in list.otherSheets.take(12))
              ActionChip(
                label: Text(name),
                onPressed: () => controller.showSheet(name),
              ),
          ],
        ),
      ],
    ),
  );
}

/// What one line of the example says.
class _Said {
  const _Said(
    this.field,
    this.value,
    this.words, {
    this.strange,
    this.missing = '',
    this.quiet = false,
  });

  final ListField field;

  /// Null when the list has nothing.
  final String? value;
  final String words;

  /// What stands there and could not be read.
  final String? strange;
  final String missing;
  final bool quiet;
}

/// The thing on its board, with arrows to the next one.
class _Board extends StatelessWidget {
  const _Board({
    required this.look,
    required this.name,
    this.onBack,
    this.onNext,
  });

  final ProductLook look;
  final String name;
  final VoidCallback? onBack;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: AppTheme.peacock,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 128,
          child: Row(
            children: [
              _arrow(Icons.chevron_left_rounded, 'The one before', onBack),
              Expanded(
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: AnimatedSwitcher(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 220),
                    transitionBuilder: (child, t) => SlideTransition(
                      position:
                          Tween(
                            begin: const Offset(0, -.25),
                            end: Offset.zero,
                          ).animate(
                            CurvedAnimation(parent: t, curve: Curves.easeOut),
                          ),
                      child: FadeTransition(opacity: t, child: child),
                    ),
                    layoutBuilder: (now, before) => Stack(
                      alignment: Alignment.bottomCenter,
                      children: [...before, ?now],
                    ),
                    child: StandingGood(look, key: ValueKey(name), scale: 1.6),
                  ),
                ),
              ),
              _arrow(Icons.chevron_right_rounded, 'Another one', onNext),
            ],
          ),
        ),
        const SizedBox(
          height: 8,
          child: ColoredBox(color: AppTheme.peacockLit),
        ),
        Container(
          color: AppTheme.peacockDeep,
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
          alignment: Alignment.center,
          child: Container(
            constraints: const BoxConstraints(minHeight: 40),
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 7),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              name,
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: AppTheme.display(
                19,
                weight: FontWeight.w700,
                height: 1.2,
                color: AppTheme.toyInk,
              ),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _arrow(IconData icon, String tip, VoidCallback? onTap) => onTap == null
      ? const SizedBox(width: 56)
      : IconButton(
          tooltip: tip,
          iconSize: 34,
          padding: const EdgeInsets.all(11),
          color: AppTheme.cream,
          onPressed: onTap,
          icon: Icon(icon),
        );
}

class _Line extends StatelessWidget {
  const _Line(this.said, {required this.fixing, required this.onTap});

  final _Said said;
  final bool fixing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final value = said.value;
    final strange = said.strange;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 58),
          padding: const EdgeInsets.fromLTRB(20, 8, 14, 8),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(color: AppTheme.dividerC(context)),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: value != null
                    ? Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 10,
                        children: [
                          Text(
                            value,
                            style: AppTheme.display(
                              25,
                              color: AppTheme.textPri(context),
                            ),
                          ),
                          Text(
                            said.words,
                            style: TextStyle(
                              fontSize: 16,
                              color: AppTheme.textSec(context),
                            ),
                          ),
                        ],
                      )
                    : Text(
                        strange != null
                            ? '“$strange” is not a number I can use'
                            : said.missing,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: said.quiet
                              ? FontWeight.w400
                              : FontWeight.w600,
                          color: said.quiet
                              ? AppTheme.textSec(context)
                              : AppTheme.warning(context),
                        ),
                      ),
              ),
              const SizedBox(width: 8),
              Icon(
                Icons.edit_rounded,
                size: fixing ? 24 : 19,
                semanticLabel: 'Change',
                color: fixing
                    ? AppTheme.primary(context)
                    : AppTheme.iconMute(context),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Ramesh owes you ₹450", in plain words, whichever way it goes.
String owesWords(PersonLine line, String Function(double) money) =>
    switch (line.theyOwe) {
      true => 'owes you ${money(line.old.abs())}',
      false => 'you owe ${money(line.old.abs())}',
      null => 'nothing open',
    };

/// One person of a list, with what is open between them and the shop.
class _Person extends StatelessWidget {
  const _Person({
    required this.controller,
    required this.money,
    required this.fixing,
    required this.onChange,
  });

  final BringListController controller;
  final String Function(double) money;
  final bool fixing;
  final ValueChanged<ListField> onChange;

  @override
  Widget build(BuildContext context) {
    final line = controller.person!;
    final plan = controller.people!;
    final many = plan.lines.length;
    final list = controller.list!;
    final quiet = TextStyle(
      fontSize: 16,
      height: 1.4,
      color: AppTheme.textSec(context),
    );
    Widget arrow(IconData icon, String tip, int by) => many < 2
        ? const SizedBox(width: 12)
        : IconButton(
            tooltip: tip,
            iconSize: 32,
            onPressed: () => controller.showPerson(by),
            color: AppTheme.cream,
            icon: Icon(icon),
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BigQuestion(
          'Is this right?',
          note: fixing
              ? 'Tap the line that is wrong.'
              : many == 1
              ? 'This is what the list says.'
              : 'One of the $many people in your list.',
        ),
        const SizedBox(height: 16),
        Material(
          color: AppTheme.card(context),
          borderRadius: BorderRadius.circular(AppTheme.radiusXL),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ColoredBox(
                color: AppTheme.peacock,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  child: Row(
                    children: [
                      arrow(Icons.chevron_left_rounded, 'The one before', -1),
                      Expanded(
                        child: Column(
                          children: [
                            LetterBlock(line.name, size: 64),
                            const SizedBox(height: 12),
                            Text(
                              line.name,
                              textAlign: TextAlign.center,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: AppTheme.display(
                                21,
                                weight: FontWeight.w700,
                                height: 1.2,
                                color: AppTheme.cream,
                              ),
                            ),
                            Text(
                              line.isSupplier ? 'Supplier' : 'Customer',
                              style: const TextStyle(
                                fontSize: 15,
                                height: 1.5,
                                color: AppTheme.cream,
                              ),
                            ),
                          ],
                        ),
                      ),
                      arrow(Icons.chevron_right_rounded, 'Another one', 1),
                    ],
                  ),
                ),
              ),
              _Line(
                _Said(
                  ListField.balance,
                  line.old == 0 ? null : money(line.old.abs()),
                  line.theyOwe ?? true
                      ? 'they have to pay you'
                      : 'you have to pay them',
                  missing: 'Nothing is open',
                  quiet: true,
                ),
                fixing: fixing,
                onTap: () => onChange(ListField.balance),
              ),
              _Line(
                _Said(
                  ListField.phone,
                  line.phone.isEmpty ? null : line.phone,
                  '',
                  missing: 'Without a phone number',
                  quiet: true,
                ),
                fixing: fixing,
                onTap: () => onChange(ListField.phone),
              ),
              if ([
                    line.address,
                    line.email,
                    line.gstin,
                  ].where((s) => s.isNotEmpty).join(', ')
                  case final rest when rest.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
                  child: Text(rest, style: quiet.copyWith(fontSize: 14.5)),
                ),
            ],
          ),
        ),
        if (fixing && plan.isUnsigned && !list.isStillOpen)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              style: AppTheme.flushText,
              onPressed: controller.askSideAgain,
              child: const Text('They owe it the other way round'),
            ),
          ),
      ],
    );
  }
}
