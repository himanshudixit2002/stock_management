import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../config/theme.dart';
import '../../../models/product_model.dart';
import '../../../utils/date_formats.dart';
import '../../../utils/desk.dart';
import '../../../utils/product_look.dart';
import '../../../utils/responsive.dart';
import '../../../widgets/animations.dart';
import '../../../widgets/app_screen_scaffold.dart';
import '../../../widgets/bottom_action_bar.dart';
import '../../../widgets/brand/toy_block.dart';
import '../../../widgets/form_sides.dart';
import '../../../widgets/glass_panel.dart';
import '../../../widgets/pack_quantity_field.dart';
import '../../../widgets/product_visuals.dart';
import '../../../widgets/searchable_picker.dart';
import 'order_desk.dart';

export 'order_desk.dart';

// What the pages of orders, returns, quotations, shipments, transfers, stock
// requests and landed costs are put together from. No other page uses it.

/// `PO-NDCRGR`: the number an order is known by, here and on WhatsApp.
String orderNumber(String kind, String id) =>
    '$kind-${(id.length < 6 ? id : id.substring(0, 6)).toUpperCase()}';

/// `1 item`, `3 items`.
String howMany(int count, String one) => '$count $one${count == 1 ? '' : 's'}';

/// `5`, `2.5`: without a `.0` at the end.
String plainNumber(double value) =>
    value == value.roundToDouble() ? '${value.round()}' : '$value';

/// `6 pcs`, or `6` for what has no unit.
String amountOf(int quantity, String unit) =>
    unit.isEmpty ? '$quantity' : '$quantity $unit';

/// `24 Dec`, and its year when that is not this one.
String shortDate(DateTime day) => day.year == DateTime.now().year
    ? AppDates.shortDay.format(day)
    : AppDates.day.format(day);

/// Whether the screen is so narrow, or the letters on it are so large, that two
/// things side by side would both be cut. [under] is the width they need with
/// ordinary letters.
bool orderTight(BuildContext context, {double under = 360}) =>
    MediaQuery.sizeOf(context).width <
    MediaQuery.textScalerOf(context).scale(under);

/// Opens the calendar on [at], or on the nearest day that can still be picked:
/// a day that has passed breaks a calendar that begins today.
Future<DateTime?> pickOrderDay(
  BuildContext context, {
  required DateTime at,
  required DateTime first,
  required DateTime last,
  String? helpText,
}) => showDatePicker(
  context: context,
  initialDate: at.isBefore(first)
      ? first
      : at.isAfter(last)
      ? last
      : at,
  firstDate: first,
  lastDate: last,
  helpText: helpText,
);

/// The filter chips over a list, in one row that can be pushed sideways.
class OrderChips extends StatelessWidget {
  const OrderChips({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.symmetric(
        horizontal: Responsive.horizontalPadding(context),
        vertical: 6,
      ),
      child: Row(spacing: 8, children: children),
    ),
  );
}

/// The page of one record: who and how much, the goods, then the small facts.
///
/// On a phone and in a pane the next step waits under the thumb, however long the
/// list of goods is. On a computer it stands beside them.
class OrderPage extends StatelessWidget {
  const OrderPage({
    super.key,
    required this.icon,
    required this.title,
    this.number = '',
    this.actions,
    required this.head,
    required this.goods,
    this.facts = const [],
    this.next,
    this.more = const [],
  });

  final IconData icon;

  /// What kind of record it is. Who it is with stands in [head].
  final String title;

  /// Small under the title. People quote it on the phone.
  final String number;
  final List<Widget>? actions;
  final Widget head;
  final Widget goods;

  /// Pairs of a name and a value for [OrderFacts].
  final List<(String, String)> facts;

  /// The one marigold button, or two answers side by side.
  final Widget? next;

  /// What else can be opened or done.
  final List<Widget> more;

  @override
  Widget build(BuildContext context) {
    final side = Responsive.horizontalPadding(context);
    final wide = FormSides.fitsIn(context);
    final facts = this.facts.where((f) => f.$2.trim().isNotEmpty).toList();
    final small = [if (facts.isNotEmpty) OrderFacts(facts), ...more];

    return AppScreenScaffold(
      icon: icon,
      title: title,
      subtitle: number.isEmpty ? null : number,
      actions: actions,
      maxWidth: FormSides.widest,
      bottomNavigationBar: wide || next == null
          ? null
          : BottomActionBar(
              maxWidth: Responsive.formMaxWidth(context),
              minimum: EdgeInsets.fromLTRB(side, 8, side, 12),
              child: next!,
            ),
      body: FormSides(
        sideWidth: orderSideWidth(context),
        padding: EdgeInsets.fromLTRB(side, 8, side, 32),
        main: [goods],
        side: [
          _column([head, ?next, ...small]),
        ],
        narrow: [
          _column([head, goods, ...small]),
        ],
      ),
    );
  }

  static Widget _column(List<Widget> parts) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 12,
    children: parts,
  );
}

/// Who it is with, how much it is, and where it stands.
class OrderHead extends StatelessWidget {
  const OrderHead({
    super.key,
    required this.picture,
    required this.title,
    required this.line,
    this.amount,
    this.badges = const [],
    this.footer,
  });

  /// A `LetterBlock` for a person or a firm, a toy for anything else; 52 wide.
  final Widget picture;
  final String title;

  /// What and when, in one line of plain words.
  final String line;

  /// Money or a count, already written out.
  final String? amount;
  final List<Widget> badges;
  final Widget? footer;

  @override
  Widget build(BuildContext context) => ScaleFadeIn(
    child: GlassPanel(
      useContentVariant: true,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              picture,
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Whole, however long: nowhere else is all of it.
                    Text(
                      title,
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    if (line.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        line,
                        style: TextStyle(
                          fontSize: 13.5,
                          height: 1.35,
                          color: AppTheme.textSec(context),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          // A long amount and two badges do not fit side by side on a phone.
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              if (amount case final amount?)
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    amount,
                    style: AppTheme.display(
                      28,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                ),
              Wrap(spacing: 6, runSpacing: 6, children: badges),
            ],
          ),
          if (footer case final footer?) ...[
            const SizedBox(height: 14),
            footer,
          ],
        ],
      ),
    ),
  );
}

/// How far it is, as a bar, and in words where they are given.
class OrderProgress extends StatelessWidget {
  const OrderProgress({
    super.key,
    required this.done,
    required this.of,
    this.words,
  });

  final int done;
  final int of;
  final String? words;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: LinearProgressIndicator(
          value: of <= 0 ? 0 : (done / of).clamp(0.0, 1.0),
          minHeight: 7,
          color: AppTheme.primary(context),
          backgroundColor: AppTheme.well(context),
        ),
      ),
      if (words case final words?) ...[
        const SizedBox(height: 6),
        Text(
          words,
          style: TextStyle(fontSize: 12.5, color: AppTheme.textSec(context)),
        ),
      ],
    ],
  );
}

/// The goods on it, with a thin line between them, and what they come to.
///
/// On a computer it is a table, so that figures stand under figures: [columns]
/// are its headings and [rows] what each of the goods says under them.
class OrderGoods extends StatelessWidget {
  const OrderGoods({
    super.key,
    required this.lines,
    this.columns = const [],
    this.rows = const [],
    this.sums = const [],
    this.note,
  });

  final List<Widget> lines;
  final List<OrderColumn> columns;

  /// Mostly an [OrderName], then one cell for each of the other [columns].
  final List<List<Widget>> rows;
  final List<Widget> sums;

  /// Something to know about all of them, in small words at the end.
  final String? note;

  @override
  Widget build(BuildContext context) => GlassSectionCard(
    title: 'Items',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (rows.isNotEmpty && FormSides.fitsIn(context)) ...[
          OrderTable(
            columns: columns,
            count: rows.length,
            cells: (_, i) => rows[i],
          ),
          if (sums.isNotEmpty)
            // Under the amounts, and not with the words at the other end.
            Align(
              alignment: Alignment.centerRight,
              child: Container(
                constraints: const BoxConstraints(maxWidth: 380),
                padding: const EdgeInsets.only(top: 12),
                child: Column(children: sums),
              ),
            ),
        ] else ...[
          for (final (i, line) in lines.indexed) ...[
            // From where the words begin, past the toy.
            if (i > 0) const Divider(height: 21, indent: 56),
            line,
          ],
          if (sums.isNotEmpty) ...[const Divider(height: 25), ...sums],
        ],
        if (note case final note?) ...[
          const SizedBox(height: 12),
          Text(
            note,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.4,
              color: AppTheme.textSec(context),
            ),
          ),
        ],
      ],
    ),
  );
}

/// One of the goods: its toy, its name, how many, and what it comes to.
class OrderLine extends StatelessWidget {
  const OrderLine({
    super.key,
    required this.name,
    this.words = '',
    this.wordsColor,
    this.note,
    this.noteColor,
    this.amount,
    this.trailing,
  });

  final String name;
  final String words;
  final Color? wordsColor;

  /// What still has to happen, or went wrong: "12 left to send".
  final String? note;
  final Color? noteColor;
  final String? amount;

  /// A small button or a field at the very end.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final figure = amount == null
        ? null
        : FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              amount!,
              style: AppTheme.display(
                15,
                weight: FontWeight.w700,
                color: AppTheme.textPri(context),
              ),
            ),
          );
    // Beside it, only two short words of the name would be left.
    final under = orderTight(context, under: trailing == null ? 360 : 400);
    return Row(
      children: [
        ProductAvatar(look: ProductLook.named(name), size: 44),
        const SizedBox(width: 12),
        Expanded(child: _words(context, under ? figure : null)),
        if (figure != null && !under) ...[
          const SizedBox(width: 10),
          ConstrainedBox(
            // The name is what people look for, so it keeps the most room.
            constraints: const BoxConstraints(maxWidth: 120),
            child: figure,
          ),
        ],
        ?trailing,
      ],
    );
  }

  Widget _words(BuildContext context, Widget? figure) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      // Whole, however long: "250g" and "500g" stand at the end of it.
      Text(
        name.isEmpty ? 'Product without a name' : name,
        style: TextStyle(
          fontSize: 14.5,
          height: 1.25,
          fontWeight: FontWeight.w600,
          color: AppTheme.textPri(context),
        ),
      ),
      if (words.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text(
            words,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.35,
              color: wordsColor ?? AppTheme.textSec(context),
            ),
          ),
        ),
      if (note case final note?)
        Text(
          note,
          style: TextStyle(
            fontSize: 12.5,
            height: 1.4,
            fontWeight: FontWeight.w600,
            color: noteColor ?? AppTheme.textSec(context),
          ),
        ),
      if (figure != null)
        Padding(padding: const EdgeInsets.only(top: 4), child: figure),
    ],
  );
}

/// A figure under the goods. The one that counts is [strong].
class OrderSum extends StatelessWidget {
  const OrderSum(
    this.label,
    this.value, {
    super.key,
    this.strong = false,
    this.color,
  });

  final String label;
  final String value;
  final bool strong;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final name = Text(
      label,
      style: strong
          ? Theme.of(context).textTheme.titleLarge
          : TextStyle(fontSize: 14, color: AppTheme.textSec(context)),
    );
    final figure = FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        value,
        style: AppTheme.display(
          strong ? 22 : 15,
          weight: strong ? FontWeight.w800 : FontWeight.w700,
          color: color ?? AppTheme.textPri(context),
        ),
      ),
    );
    // A long amount gets smaller, not cut.
    Widget beside(double width) => Row(
      children: [
        Expanded(child: name),
        const SizedBox(width: 12),
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: width),
          child: figure,
        ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: orderTight(context, under: 300)
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                name,
                Align(alignment: Alignment.centerRight, child: figure),
              ],
            )
          // On a computer its panel is only a part of the page.
          : Desk.of(context)
          ? LayoutBuilder(builder: (_, box) => beside(box.maxWidth * .66))
          : beside(MediaQuery.sizeOf(context).width * .55),
    );
  }
}

/// The small facts on one panel, a line for each. A long one gets the whole
/// width, under its name.
class OrderFacts extends StatelessWidget {
  const OrderFacts(this.facts, {super.key});

  final List<(String, String)> facts;

  @override
  Widget build(BuildContext context) => GlassPanel(
    useContentVariant: true,
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, (name, value)) in facts.indexed) ...[
          if (i > 0) const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: _fact(context, name, value),
          ),
        ],
      ],
    ),
  );

  Widget _fact(BuildContext context, String name, String value) {
    final label = Text(
      name,
      style: TextStyle(
        fontSize: 13.5,
        height: 1.4,
        color: AppTheme.textSec(context),
      ),
    );
    final style = TextStyle(
      fontSize: 14,
      height: 1.4,
      fontWeight: FontWeight.w600,
      color: AppTheme.textPri(context),
    );
    if (value.length > 28 || value.contains('\n')) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 2,
        children: [
          label,
          Text(value, style: style),
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        label,
        const SizedBox(width: 16),
        Expanded(
          child: Text(value, textAlign: TextAlign.end, style: style),
        ),
      ],
    );
  }
}

/// Something to pick from a list, mostly who it is with: drawn like the fields
/// people type in.
class OrderPickField extends StatelessWidget {
  const OrderPickField({
    super.key,
    required this.label,
    required this.icon,
    required this.name,
    required this.hint,
    required this.onTap,
    this.detail = '',
    this.picture,
    this.onClear,
  });

  final String label;

  /// Shown while nothing is picked.
  final IconData icon;
  final String name;
  final String hint;

  /// Null when it cannot be changed any more.
  final VoidCallback? onTap;

  /// A phone number, or how much is left to send.
  final String detail;

  /// For what is not a person or a firm; 30 wide.
  final Widget? picture;

  /// For one that may stay empty.
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final picked = name.isNotEmpty;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTheme.radiusMD),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          enabled: onTap != null,
          prefixIcon: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 10, 0),
            // The room for the icon is at least 48 high, and would pull the
            // block to that height.
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: picked
                  ? picture ?? LetterBlock(name, size: 30)
                  : Icon(icon),
            ),
          ),
          suffixIcon: picked && onClear != null
              ? IconButton(
                  onPressed: onClear,
                  icon: const Icon(Icons.close_rounded, size: 18),
                  tooltip: 'Clear selection',
                )
              : const Icon(Icons.expand_more_rounded),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              picked ? name : hint,
              style: TextStyle(
                fontSize: 15,
                height: 1.3,
                fontWeight: picked ? FontWeight.w600 : FontWeight.w400,
                color: picked
                    ? AppTheme.textPri(context)
                    : AppTheme.textSec(context),
              ),
            ),
            if (picked && detail.isNotEmpty)
              Text(
                detail,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.35,
                  color: AppTheme.textSec(context),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A day: a field that opens the calendar.
class OrderDateField extends StatelessWidget {
  const OrderDateField({
    super.key,
    required this.label,
    required this.date,
    required this.onTap,
    this.onClear,
  });

  final String label;
  final DateTime? date;
  final VoidCallback? onTap;

  /// Null for a day that is always needed.
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(AppTheme.radiusMD),
    child: InputDecorator(
      isEmpty: date == null,
      decoration: InputDecoration(
        labelText: label,
        suffixIcon: date != null && onClear != null
            ? IconButton(
                onPressed: onClear,
                icon: const Icon(Icons.close_rounded, size: 18),
                tooltip: 'Clear the day',
              )
            : const Icon(Icons.calendar_today_rounded, size: 18),
      ),
      child: Text(
        date == null ? '' : AppDates.day.format(date!),
        style: TextStyle(fontSize: 16, color: AppTheme.textPri(context)),
      ),
    ),
  );
}

/// The product of a line: a field that opens the list of products.
class OrderProductField extends StatelessWidget {
  const OrderProductField({
    super.key,
    required this.name,
    required this.onTap,
    this.words,
    this.wordsColor,
    this.onRemove,
  });

  /// Empty while none is chosen.
  final String name;
  final VoidCallback onTap;
  final String? words;
  final Color? wordsColor;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Material(
          color: AppTheme.inputFill(context),
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusMD),
            side: BorderSide(color: AppTheme.dividerC(context)),
          ),
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 12, 8),
              child: Row(
                children: [
                  if (name.isEmpty)
                    const ToyBlock(
                      icon: Icons.inventory_2_rounded,
                      color: AppTheme.primaryColor,
                      size: 38,
                    )
                  else
                    ProductAvatar(look: ProductLook.named(name), size: 38),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name.isEmpty ? 'Choose a product' : name,
                          style: TextStyle(
                            fontSize: 14.5,
                            height: 1.25,
                            fontWeight: FontWeight.w600,
                            color: name.isEmpty
                                ? AppTheme.textSec(context)
                                : AppTheme.textPri(context),
                          ),
                        ),
                        if (words case final words?)
                          Text(
                            words,
                            style: TextStyle(
                              fontSize: 12.5,
                              height: 1.4,
                              fontWeight: FontWeight.w600,
                              color: wordsColor ?? AppTheme.textSec(context),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    Icons.expand_more_rounded,
                    size: 20,
                    color: AppTheme.iconMute(context),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      if (onRemove != null)
        IconButton(
          onPressed: onRemove,
          icon: const Icon(Icons.close_rounded, size: 18),
          tooltip: 'Remove',
        ),
    ],
  );
}

/// For number fields that stand side by side. A label inside an empty one would
/// be cut there, so it always stands above.
InputDecoration slimField(String label, {String? before, String? after}) =>
    InputDecoration(
      labelText: label,
      hintText: '0',
      prefixText: before,
      suffixText: after,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      floatingLabelBehavior: FloatingLabelBehavior.always,
    );

/// Fields side by side, or one under the other where each would be too narrow
/// for what stands in it. [flex] is how the room is shared.
class OrderFieldRow extends StatelessWidget {
  const OrderFieldRow({
    super.key,
    required this.children,
    this.flex = const [],
    this.under = 300,
  });

  final List<Widget> children;
  final List<int> flex;

  /// The width of a screen that is too narrow, with ordinary letters.
  final double under;

  @override
  Widget build(BuildContext context) => orderTight(context, under: under)
      ? Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: children,
        )
      : Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 10,
          children: [
            for (final (i, child) in children.indexed)
              Expanded(flex: i < flex.length ? flex[i] : 1, child: child),
          ],
        );
}

/// How many, in packs and loose pieces for what comes in packs.
class OrderQuantityFields extends StatelessWidget {
  const OrderQuantityFields({
    super.key,
    required this.packs,
    required this.pieces,
    required this.packUnit,
    required this.baseUnit,
    required this.inPacks,
    required this.validator,
    this.onChanged,
  });

  final TextEditingController packs;
  final TextEditingController pieces;
  final String packUnit;
  final String baseUnit;
  final bool inPacks;
  final FormFieldValidator<String> validator;
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 10,
    children: [
      Expanded(child: _field('How many', packs, packUnit, validator)),
      // Loose pieces typed for another product still count, so they stay in
      // sight.
      if (inPacks || (int.tryParse(pieces.text) ?? 0) > 0)
        Expanded(child: _field('Loose', pieces, baseUnit, null)),
    ],
  );

  Widget _field(
    String label,
    TextEditingController controller,
    String unit,
    FormFieldValidator<String>? validator,
  ) => TextFormField(
    controller: controller,
    keyboardType: TextInputType.number,
    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
    decoration: slimField(label, after: unit),
    validator: validator,
    onChanged: (_) => onChanged?.call(),
  );
}

/// The place goods leave from or go to: a field that opens the list of places.
/// On a computer a few of them stand there to be clicked.
class OrderPlaceField extends StatelessWidget {
  const OrderPlaceField({
    super.key,
    required this.places,
    required this.place,
    required this.onPicked,
    this.label = 'Place',
  });

  final String label;
  final List<String> places;
  final String? place;
  final ValueChanged<String> onPicked;

  @override
  Widget build(BuildContext context) => Desk.of(context) && places.length <= 6
      ? _chips(context)
      : _field(context);

  Widget _chips(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 8,
    children: [
      Text(
        label,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: AppTheme.textSec(context),
        ),
      ),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final name in places)
            ChoiceChip(
              label: Text(name),
              selected: name == place,
              onSelected: (_) => onPicked(name),
            ),
        ],
      ),
    ],
  );

  Widget _field(BuildContext context) => OrderPickField(
    label: label,
    icon: Icons.location_on_rounded,
    picture: const Icon(Icons.location_on_rounded),
    name: place ?? '',
    hint: 'Tap to select',
    onTap: () async {
      final picked = await showSearchablePicker(
        context: context,
        title: label,
        selectedValue: place,
        items: [
          for (final name in places)
            PickerItem(
              value: name,
              label: name,
              icon: Icons.location_on_rounded,
              iconColor: AppTheme.primary(context),
            ),
        ],
      );
      if (picked != null && context.mounted) onPicked(picked);
    },
  );
}

/// One of the goods in an [OrderMoveDialog]: its place on the order, how many of
/// it are open, and the product, which knows how many go in a box.
typedef OrderMoveLine = ({
  int index,
  String name,
  int open,
  ProductModel? product,
});

/// Asks for a place, and how many of each to send or take in now. All that is
/// open is filled in, so a whole delivery is one tap.
///
/// Closes with the place, and how many by the index of the line.
class OrderMoveDialog extends StatefulWidget {
  const OrderMoveDialog({
    super.key,
    required this.title,
    required this.message,
    required this.openWords,
    required this.fieldLabel,
    required this.confirmLabel,
    required this.places,
    required this.lines,
  });

  final String title;
  final String message;

  /// After the number that is open: "left to send".
  final String openWords;

  /// Over the number that moves now: "Send now".
  final String fieldLabel;
  final String confirmLabel;
  final List<String> places;
  final List<OrderMoveLine> lines;

  @override
  State<OrderMoveDialog> createState() => _OrderMoveDialogState();
}

class _OrderMoveDialogState extends State<OrderMoveDialog> {
  // The dialog owns its fields. It is still drawn while it closes, and whoever
  // opened it would throw them away before that is over.
  late final List<TextEditingController> _fields = [
    for (final line in widget.lines)
      TextEditingController(text: '${line.open}'),
  ];
  late String? _place = widget.places.length == 1 ? widget.places.first : null;
  bool _nothing = false;

  @override
  void dispose() {
    for (final field in _fields) {
      field.dispose();
    }
    super.dispose();
  }

  void _confirm() {
    final many = <int, int>{};
    for (final (i, line) in widget.lines.indexed) {
      final typed = int.tryParse(_fields[i].text.trim()) ?? 0;
      if (typed > 0) many[line.index] = typed > line.open ? line.open : typed;
    }
    if (many.isEmpty) {
      setState(() => _nothing = true);
      return;
    }
    Navigator.pop(context, (_place!, many));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    // On a small phone the names need the room.
    insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
    constraints: const BoxConstraints(maxWidth: 460),
    scrollable: true,
    title: Text(widget.title),
    content: SizedBox(
      width: double.maxFinite,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.message),
          const SizedBox(height: 16),
          OrderPlaceField(
            places: widget.places,
            place: _place,
            onPicked: (place) => setState(() => _place = place),
          ),
          const SizedBox(height: 18),
          for (final (i, line) in widget.lines.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: _line(context, line, _fields[i]),
            ),
          // Here, because a message on the page would lie behind the dialog.
          if (_nothing)
            Text(
              'Enter a quantity for at least one item.',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: AppTheme.danger(context),
              ),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      ElevatedButton(
        style: ElevatedButton.styleFrom(minimumSize: const Size(88, 44)),
        onPressed: _place == null ? null : _confirm,
        child: Text(widget.confirmLabel),
      ),
    ],
  );

  Widget _line(
    BuildContext context,
    OrderMoveLine line,
    TextEditingController field,
  ) {
    final product = line.product;
    final packed = product != null && product.hasPackUnit;
    final open =
        '${packed ? product.formatQuantity(line.open) : line.open} '
        '${widget.openWords}';
    // On a small phone a field beside the name would leave only the first letters
    // of it.
    if (packed || orderTight(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          OrderLine(name: line.name, words: open),
          PackQuantityField(
            controller: field,
            unitsPerPack: product?.unitsPerPack ?? 1,
            packUnit: product?.packUnit ?? '',
            baseUnit: product?.baseUnit ?? '',
            label: widget.fieldLabel,
            dense: true,
          ),
        ],
      );
    }
    return OrderLine(
      name: line.name,
      words: open,
      trailing: Padding(
        padding: const EdgeInsets.only(left: 12),
        child: SizedBox(
          width: 100,
          child: TextField(
            controller: field,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            textAlign: TextAlign.center,
            decoration: slimField(widget.fieldLabel),
          ),
        ),
      ),
    );
  }
}

/// Asks for a few words about an answer. Closes with them, or with null when
/// they changed their mind.
class OrderNoteDialog extends StatefulWidget {
  const OrderNoteDialog({
    super.key,
    required this.title,
    required this.hint,
    required this.confirmLabel,
    this.label,
    this.needed = false,
  });

  final String title;
  final String hint;
  final String confirmLabel;
  final String? label;

  /// Without words it cannot go on.
  final bool needed;

  @override
  State<OrderNoteDialog> createState() => _OrderNoteDialogState();
}

class _OrderNoteDialogState extends State<OrderNoteDialog> {
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    constraints: const BoxConstraints(maxWidth: 440),
    title: Text(widget.title),
    content: TextField(
      controller: _note,
      autofocus: true,
      maxLines: 3,
      scrollPadding: const EdgeInsets.only(bottom: 100),
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(
        labelText: widget.label,
        hintText: widget.hint,
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      ElevatedButton(
        style: ElevatedButton.styleFrom(minimumSize: const Size(88, 44)),
        onPressed: widget.needed && _note.text.trim().isEmpty
            ? null
            : () => Navigator.pop(context, _note.text.trim()),
        child: Text(widget.confirmLabel),
      ),
    ],
  );
}
