import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../config/motion.dart';
import '../../config/plan_limits.dart';
import '../../config/theme.dart';
import '../../models/company_model.dart';
import '../../models/company_plan_model.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/desk.dart';
import '../../utils/dialogs.dart';
import '../../utils/responsive.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/record_card.dart';
import '../../widgets/shimmer_loading.dart';
import 'console_data.dart';

// What the pages of the platform console are put together from.

// -----------------------------------------------------------------------------
// Words
// -----------------------------------------------------------------------------

/// `1,25,000`.
///
/// Deliberately not [Money.of], which follows the currency one company has
/// chosen: the console speaks for the platform and not for a company.
String consoleNumber(int value) =>
    Money.number(value, symbol: AppTheme.currencySymbol, decimals: 0);

/// A price of the platform, in its own currency for the same reason.
String platformPrice(num value) =>
    Money.withSymbol(AppTheme.currencySymbol, value, decimals: 0);

/// `1 person`, `1,250 people`.
String howMany(int count, String one, String many) =>
    '${consoleNumber(count)} ${count == 1 ? one : many}';

/// `1 company`, `8 companies`.
String companiesInWords(int count) => howMany(count, 'company', 'companies');

/// What a company holds, in one line: `1 person, 0 products, 0 bills, 0 orders`.
///
/// People that could not be counted are not zero people. A confident zero here
/// is what once hid a missing security rule.
String countsInWords(CompanyStats stats) => [
  stats.usersUnknown
      ? 'People not known'
      : howMany(stats.users, 'person', 'people'),
  howMany(stats.products, 'product', 'products'),
  howMany(stats.invoices, 'bill', 'bills'),
  howMany(stats.salesOrders + stats.purchaseOrders, 'order', 'orders'),
].join(', ');

/// `partiallyPaid` is "Partially paid" and `stock_in` "Stock in".
String plainWords(String stored) {
  final words = stored
      .replaceAllMapped(RegExp('([a-z])([A-Z])'), (m) => '${m[1]} ${m[2]}')
      .replaceAll(RegExp(r'[_.\-]+'), ' ')
      .trim()
      .toLowerCase();
  return words.isEmpty ? '' : '${words[0].toUpperCase()}${words.substring(1)}';
}

/// `Active`, `Stopped`, `Deleted`: the words the company itself is shown.
String statusNameOf(CompanyStatus status) =>
    CompanyModel(id: '', status: status).statusLabel;

/// The same for one company, which can also be half gone.
String stateNameOf(CompanyModel company) =>
    company.erasing ? 'Half deleted' : company.statusLabel;

Color statusColorOf(CompanyStatus status) => switch (status) {
  CompanyStatus.active => AppTheme.successColor,
  CompanyStatus.suspended => AppTheme.warningColor,
  CompanyStatus.deleted => AppTheme.dangerColor,
};

/// `₹999 a month, free now`. Null for a plan nobody has given a price.
String? priceInWords(PlanDefinition plan) {
  final price = plan.nominalPrice;
  final now = plan.promotionalPrice;
  if (price == null) return null;
  final month = '${platformPrice(price)} a month';
  return switch (now) {
    null => month,
    0 => '$month, free now',
    _ => '$month, ${platformPrice(now)} now',
  };
}

/// `₹999 a month, free now`, what it is, and its limits. A line each.
String planInWords(PlanDefinition plan) => [
  ?priceInWords(plan),
  if (plan.description.isNotEmpty) plan.description,
  if (plan.limits.isEmpty)
    'No limits'
  else
    'Limits: ${[for (final MapEntry(:key, :value) in plan.limits.entries) '${PlanLimitKeys.labelOf(key)} ${consoleNumber(value)}'].join(', ')}',
].join('\n');

/// Per-company counts, keyed the way [PlanLimitKeys] expects, so plan caps can
/// be measured against the same numbers the console already displays.
Map<String, int> planUsageOf(CompanyStats stats) => {
  PlanLimitKeys.users: stats.users,
  PlanLimitKeys.products: stats.products,
  PlanLimitKeys.invoices: stats.invoices,
  PlanLimitKeys.salesOrders: stats.salesOrders,
  PlanLimitKeys.purchaseOrders: stats.purchaseOrders,
};

/// Whatever is not as it should be with a company, and its plan while the plans count.
/// None is a company that is active.
List<Widget> companyBadges(CompanyModel company) => [
  if (!company.isActive)
    StatusBadge(stateNameOf(company), color: statusColorOf(company.status)),
  if (!PlanCatalog.freeForAll) ...planBadges(company.plan),
];

/// "Plan cancelled". The word alone reads as if the company was.
String planStateOf(CompanyPlan plan) =>
    'Plan ${CompanyPlan.statusLabel(plan.status).toLowerCase()}';

/// Which plan counts, and whether it is paid and on trial.
List<Widget> planBadges(CompanyPlan plan) => [
  StatusBadge(plan.label, color: AppTheme.primaryColor),
  if (plan.status != PlanStatus.active)
    StatusBadge(planStateOf(plan), color: AppTheme.dangerColor),
  if (plan.isOnTrial)
    const StatusBadge('On trial', color: AppTheme.violetColor),
  if (plan.isUndecided)
    const StatusBadge('Trial is over', color: AppTheme.warningColor),
];

/// Why it is not known that nothing is wrong: what is missing can hide a full
/// plan, or somebody who waits. Null when everything is there. What [failed] does
/// not come by itself.
({String words, bool failed})? whyUnsure(ConsoleData data) {
  final admin = data.admin;
  final failed = admin.companies.any((c) => admin.statsFailedFor(c.id))
      ? 'Some companies could not be counted.'
      : data.feedback.error != null
      ? 'The messages of the shops did not load.'
      : data.records.error != null || data.accounts.error != null
      ? 'It is not known who used the app.'
      : null;
  if (failed != null) return (words: failed, failed: true);
  return admin.companies.every((c) => admin.statsFor(c.id) != null) &&
          data.waiting != null &&
          data.people.isKnown
      ? null
      : (words: 'Some of it is still on its way.', failed: false);
}

/// `₹1,234.50`, for what the AI cost.
String rupees(num value) => Money.withSymbol(
  AppTheme.currencySymbol,
  value,
  // Paise matter while it is a handful of rupees.
  decimals: value != 0 && value.abs() < 100 ? 2 : 0,
);

/// `Today`, `Yesterday`, `5 days ago`, `12 Mar 2026`. The sign-in service knows
/// it to within an hour.
String agoInWords(DateTime? at) {
  if (at == null) return 'Never';
  final past = DateTime.now().difference(at);
  if (past.inMinutes < 70) return 'Within the hour';
  final days = -AppDates.daysUntil(at, now: DateTime.now());
  return switch (days) {
    <= 0 => 'Today',
    1 => 'Yesterday',
    < 30 => '$days days ago',
    _ => AppDates.day.format(at),
  };
}

/// When somebody of a company last had the app open, or that it is not known.
String lastUsedInWords(ConsoleData data, CompanyModel company) =>
    switch (data.people.lastUsed(company)) {
      (isKnown: false, at: null) => notKnown,
      (isKnown: _, :final at) => agoInWords(at),
    };

/// For what did not load, or not yet. It is no zero, no "never" and no "nobody".
const String notKnown = 'Not known yet';

/// Reading text beside the main words.
TextStyle consoleQuiet(BuildContext context) =>
    TextStyle(fontSize: 13, height: 1.45, color: AppTheme.textSec(context));

// -----------------------------------------------------------------------------
// Colours of the plans
// -----------------------------------------------------------------------------

// Not the green, orange and red that say how a company is.
const _planHues = [4, 5, 6, 0, 9, 7];

/// The plan at [index] on a bar.
Color planPaint(BuildContext context, int index) =>
    AppTheme.chartRamp(context)[_planHues[index % _planHues.length]];

/// The same on a painted block, which looks alike by day and by night.
Color planBlockPaint(int index) =>
    AppTheme.chartRampLight[_planHues[index % _planHues.length]];

// -----------------------------------------------------------------------------
// Pages and their parts
// -----------------------------------------------------------------------------

/// How wide a page of the console is at most, with the room at its sides.
const double consoleWidth = 1400;

/// A page of the console: its name, its buttons, and what is on it.
class ConsoleFrame extends StatelessWidget {
  const ConsoleFrame({
    super.key,
    required this.title,
    this.subtitle,
    this.actions = const [],
    this.button,
    this.bottom,
    required this.body,
  });

  final String title;

  /// A line under the title: words, or a widget for one that changes.
  final Object? subtitle;
  final List<Widget> actions;

  /// The one next thing to do: round on a phone, in the head on a computer.
  final FloatingActionButton? button;

  /// Tabs.
  final PreferredSizeWidget? bottom;
  final Widget body;

  @override
  Widget build(BuildContext context) => PageScaffold(
    maxWidth: consoleWidth,
    appBar: AppBar(
      backgroundColor: Colors.transparent,
      scrolledUnderElevation: 0,
      title: _FrameTitle(title, subtitle),
      actions: actions,
      bottom: bottom,
    ),
    floatingActionButton: button,
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: consoleWidth),
        child: body,
      ),
    ),
  );
}

/// The name of a page, and close under it what it is about.
class _FrameTitle extends StatelessWidget {
  const _FrameTitle(this.title, this.line);

  final String title;
  final Object? line;

  @override
  Widget build(BuildContext context) {
    final name = Semantics(
      header: true,
      child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
    final line = switch (this.line) {
      final Widget one => one,
      final String words when words.isNotEmpty => Text(words),
      _ => null,
    };
    if (line == null) return name;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 3,
      children: [
        name,
        DefaultTextStyle(
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: AppTheme.fontFamily,
            fontSize: 13,
            height: 1.25,
            letterSpacing: 0,
            fontWeight: FontWeight.w400,
            color: AppTheme.textSec(context),
          ),
          child: line,
        ),
      ],
    );
  }
}

/// A button in the head of a page: with its words on a computer, and only its
/// picture where there is less room.
class ConsoleHeadButton extends StatelessWidget {
  const ConsoleHeadButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.busy = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final picture = busy
        ? const SizedBox.square(
            dimension: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : Icon(icon, size: 20);
    final width = MediaQuery.sizeOf(context).width;
    // Big letters need more of it, and a page has only so much.
    final hasRoom =
        width >= Desk.menuFrom &&
        math.min(width, consoleWidth) >=
            MediaQuery.textScalerOf(context).scale(800);
    return hasRoom
        ? Padding(
            padding: const EdgeInsets.only(left: 6),
            child: OutlinedButton.icon(
              onPressed: busy ? null : onPressed,
              icon: picture,
              label: Text(label),
            ),
          )
        : IconButton(
            tooltip: label,
            onPressed: busy ? null : onPressed,
            icon: picture,
          );
  }
}

/// A page of the console that scrolls. On a wide screen what is on it keeps to
/// the middle, while the wheel still works at the edges.
class ConsolePageList extends StatelessWidget {
  const ConsolePageList({
    super.key,
    required this.children,
    this.maxWidth = consoleWidth,
  });

  final List<Widget> children;
  final double maxWidth;

  /// The room left and right of a page that is at most [maxWidth] wide.
  static double sideOf(BuildContext context, double width, double maxWidth) =>
      math.max(Responsive.horizontalPadding(context), (width - maxWidth) / 2);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final side = sideOf(context, box.maxWidth, maxWidth);
      return ListView(
        // Room for the round button of a phone.
        padding: EdgeInsets.fromLTRB(
          side,
          12,
          side,
          Desk.of(context) ? 32 : 96,
        ),
        children: children,
      );
    },
  );
}

/// Two things side by side where there is room for it, and one below the other
/// where there is not.
class ConsolePair extends StatelessWidget {
  const ConsolePair({super.key, required this.first, required this.second});

  final Widget first;
  final Widget second;

  /// Whether [width] is enough for two.
  static bool fits(BuildContext context, double width) =>
      width >= MediaQuery.textScalerOf(context).scale(720);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => !fits(context, box.maxWidth)
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [first, second],
          )
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 16,
            children: [
              Expanded(child: first),
              Expanded(child: second),
            ],
          ),
  );
}

/// The heading over a part of a console page.
class ConsoleSectionTitle extends StatelessWidget {
  const ConsoleSectionTitle({
    super.key,
    required this.title,
    this.hint,
    this.trailing,
  });

  final String title;

  /// A line under it, for a heading that does not explain itself.
  final String? hint;

  /// A button beside it.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    // A button is taller than the words and brings some of the room along. Two
    // headings side by side still stand on one line.
    padding: trailing == null
        ? const EdgeInsets.only(top: 24, bottom: 10)
        : EdgeInsets.only(top: 9, bottom: hint == null ? 0 : 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _TitleLine(title, trailing),
        if (hint case final hint?)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(hint, style: consoleQuiet(context)),
          ),
      ],
    ),
  );
}

/// A heading with a button at its end, or under it where the two do not fit.
class _TitleLine extends StatelessWidget {
  const _TitleLine(this.title, this.button);

  final String title;
  final Widget? button;

  @override
  Widget build(BuildContext context) {
    final words = Semantics(
      container: true,
      header: true,
      child: Text(title, style: Theme.of(context).textTheme.titleLarge),
    );
    final button = this.button;
    if (button == null) return words;
    return LayoutBuilder(
      builder: (context, box) =>
          box.maxWidth < MediaQuery.textScalerOf(context).scale(290)
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(padding: const EdgeInsets.only(top: 10), child: words),
                button,
              ],
            )
          : Row(
              children: [
                Expanded(child: words),
                button,
              ],
            ),
    );
  }
}

/// A white card: a heading, and close under it what belongs to it.
class ConsoleCard extends StatelessWidget {
  const ConsoleCard({
    super.key,
    required this.child,
    this.title,
    this.trailing,
  });

  final String? title;

  /// A button beside the heading.
  final Widget? trailing;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    // A button is taller than the heading and has room of its own around it.
    final edge = trailing == null ? 16.0 : 6.0;
    return GlassPanel(
      useContentVariant: true,
      padding: EdgeInsets.fromLTRB(16, edge, edge, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title case final title?) ...[
            _TitleLine(title, trailing),
            SizedBox(height: trailing == null ? 12 : 2),
          ],
          Padding(
            padding: EdgeInsets.only(right: 16 - edge),
            child: child,
          ),
        ],
      ),
    );
  }
}

/// A line to know about, with a picture that says how serious it is, and
/// perhaps a button.
class ConsoleNote extends StatelessWidget {
  const ConsoleNote(
    this.words, {
    super.key,
    required this.icon,
    required this.color,
    this.action,
    this.besideFrom = 300,
  });

  final String words;
  final IconData icon;

  /// May be a fixed one: at night it is lifted.
  final Color color;
  final Widget? action;

  /// From this width the button stands beside the words, and else under them.
  final double besideFrom;

  @override
  Widget build(BuildContext context) {
    final said = Row(
      children: [
        Icon(icon, size: 24, color: AppTheme.adaptiveAccent(context, color)),
        const SizedBox(width: 12),
        Expanded(child: Text(words, style: consoleQuiet(context))),
      ],
    );
    final action = this.action;
    if (action == null) {
      return GlassPanel(
        useContentVariant: true,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: said,
      );
    }
    return GlassPanel(
      useContentVariant: true,
      padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
      child: LayoutBuilder(
        // Beside a button there would be two words to a line.
        builder: (context, box) =>
            box.maxWidth < MediaQuery.textScalerOf(context).scale(besideFrom)
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(0, 6, 12, 0),
                    child: said,
                  ),
                  action,
                ],
              )
            : Row(
                children: [
                  Expanded(child: said),
                  const SizedBox(width: 4),
                  action,
                ],
              ),
      ),
    );
  }
}

/// A row on a panel. Unlike `AppListRow` it never cuts its words short: in the
/// console they say what is wrong with somebody's business.
class ConsoleRow extends StatefulWidget {
  const ConsoleRow({
    super.key,
    required this.title,
    this.leading,
    this.detail,
    this.trailing,
    this.onTap,
    this.more,
    this.side = AppTheme.spacingLG,
  }) : assert(onTap == null || more == null, 'A tap does one thing.');

  final Widget? leading;
  final String title;
  final String? detail;
  final Widget? trailing;
  final VoidCallback? onTap;

  /// What a tap opens under the row.
  final Widget? more;

  /// The room left and right of the words.
  final double side;

  @override
  State<ConsoleRow> createState() => _ConsoleRowState();
}

class _ConsoleRowState extends State<ConsoleRow> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final more = widget.more;
    final opens = more != null;
    final tap = opens ? () => setState(() => _open = !_open) : widget.onTap;
    // On a small phone with big letters the words would stand letter under
    // letter beside it.
    final under =
        MediaQuery.sizeOf(context).width <
        MediaQuery.textScalerOf(context).scale(230);
    return Material(
      type: MaterialType.transparency,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            container: true,
            button: tap != null,
            expanded: opens ? _open : null,
            child: InkWell(
              onTap: tap,
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: widget.side,
                  vertical: 11,
                ),
                child: Row(
                  children: [
                    if (widget.leading case final leading?) ...[
                      leading,
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            widget.title,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          if (widget.detail case final detail?
                              when detail.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(detail, style: consoleQuiet(context)),
                            ),
                          if (widget.trailing case final trailing? when under)
                            Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: trailing,
                            ),
                        ],
                      ),
                    ),
                    if (widget.trailing case final trailing? when !under) ...[
                      const SizedBox(width: 10),
                      trailing,
                    ],
                    if (tap != null) ...[
                      const SizedBox(width: 4),
                      Icon(
                        !opens
                            ? Icons.chevron_right_rounded
                            : _open
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        size: 24,
                        color: AppTheme.iconMute(context),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          if (_open && opens)
            Padding(
              padding: EdgeInsets.fromLTRB(widget.side, 0, widget.side, 14),
              child: more,
            ),
        ],
      ),
    );
  }
}

/// A handful of names. One of them may have a comma of its own.
class ConsoleNames extends StatelessWidget {
  const ConsoleNames(this.names, {super.key});

  final List<String> names;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 6,
    runSpacing: 6,
    children: [
      for (final name in names)
        DecoratedBox(
          decoration: BoxDecoration(
            color: AppTheme.well(context),
            borderRadius: BorderRadius.circular(AppTheme.radiusSM),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            child: Text(
              name,
              style: TextStyle(
                fontSize: 13,
                height: 1.3,
                color: AppTheme.textPri(context),
              ),
            ),
          ),
        ),
    ],
  );
}

/// One fact about a record: its name, what it is, and a button for the ones
/// people take with them.
class ConsoleFact extends StatelessWidget {
  const ConsoleFact(
    this.label,
    this.value, {
    super.key,
    this.copyAs,
    this.stacked = false,
  });

  final String label;
  final String value;

  /// The name always stands over the value. For names of any length.
  final bool stacked;

  /// What is copied, for the message after it: "Company id". Without one there
  /// is no button.
  final String? copyAs;

  @override
  Widget build(BuildContext context) {
    final letters = MediaQuery.textScalerOf(context);
    final name = Text(
      label,
      style: TextStyle(
        fontSize: 14,
        height: 1.4,
        color: AppTheme.textTer(context),
      ),
    );
    final said = SelectableText(
      value,
      style: TextStyle(
        fontSize: 14,
        height: 1.4,
        fontWeight: FontWeight.w600,
        color: AppTheme.textPri(context),
      ),
    );
    final copy = copyAs == null
        ? null
        : IconButton(
            tooltip: 'Copy ${copyAs!.toLowerCase()}',
            icon: const Icon(Icons.copy_rounded, size: 18),
            style: IconButton.styleFrom(
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: value));
              if (context.mounted) {
                showSuccessSnackBar(context, '$copyAs copied');
              }
            },
          );
    return Padding(
      // The button is taller than the words and brings room of its own.
      padding: EdgeInsets.symmetric(
        vertical: copy != null
            ? 0
            : stacked
            ? 9
            : 5,
      ),
      child: LayoutBuilder(
        builder: (context, box) => stacked || box.maxWidth < letters.scale(272)
            ? Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [name, said],
                    ),
                  ),
                  ?copy,
                ],
              )
            : Row(
                crossAxisAlignment: copy == null
                    ? CrossAxisAlignment.start
                    : CrossAxisAlignment.center,
                children: [
                  SizedBox(width: letters.scale(106), child: name),
                  const SizedBox(width: 8),
                  // Beside what it copies, and not at the other end of a wide
                  // card.
                  Flexible(child: said),
                  ?copy,
                ],
              ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Numbers
// -----------------------------------------------------------------------------

/// Things of one width, in as many columns as there is room for.
class _Columns extends StatelessWidget {
  const _Columns({required this.least, required this.children, this.gap = 12});

  /// No column is narrower than this, with ordinary letters.
  final double least;
  final double gap;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final least = MediaQuery.textScalerOf(context).scale(this.least);
    return LayoutBuilder(
      builder: (context, box) {
        var columns = ((box.maxWidth + gap) / (least + gap)).floor();
        columns = columns.clamp(1, math.max(1, children.length));
        // Four in rows of three leave one alone. Two and two look meant.
        if (columns > 2 && children.length == columns + 1) columns--;
        final width = (box.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: 14,
          children: [
            for (final child in children)
              SizedBox(
                // Two numbers at the two ends of a wide page belong to nothing.
                width: math.min(width, least * 1.7),
                child: child,
              ),
          ],
        );
      },
    );
  }
}

/// A number with its name below.
class _Figure extends StatelessWidget {
  const _Figure({
    required this.name,
    required this.count,
    required this.size,
    this.ink,
    this.nameInk,
    this.paint,
  });

  final String name;

  /// A count, or an amount already written out. Null could not be read. That is
  /// not a zero.
  final Object? count;
  final double size;
  final Color? ink;
  final Color? nameInk;

  /// Its colour on the bar above, as a little square before the name.
  final Color? paint;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            _written(count),
            semanticsLabel: count == null ? 'not known' : null,
            style: AppTheme.display(
              size,
              height: 1.2,
              color: count == 0
                  ? nameInk ?? AppTheme.textTer(context)
                  : ink ?? AppTheme.textPri(context),
            ),
          ),
        ),
        const SizedBox(height: 2),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (paint case final paint?)
              Padding(
                padding: const EdgeInsets.only(top: 3, right: 6),
                child: Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: paint,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
            Expanded(
              child: Text(
                name,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.25,
                  fontWeight: FontWeight.w600,
                  color: nameInk ?? AppTheme.textSec(context),
                ),
              ),
            ),
          ],
        ),
      ],
    ),
  );
}

String _written(Object? count) => switch (count) {
  null => '?',
  final int n => consoleNumber(n),
  _ => '$count',
};

/// Numbers with their names below them, the ones of each column under each
/// other.
class ConsoleFigures extends StatelessWidget {
  const ConsoleFigures(
    this.figures, {
    super.key,
    this.size = 18,
    this.least = 84,
    this.onScene = false,
  });

  /// A count, or an amount already written out. Null could not be read, and says
  /// so.
  final List<(String name, Object? count)> figures;
  final double size;
  final double least;

  /// They stand on teal, and are light by day too.
  final bool onScene;

  @override
  Widget build(BuildContext context) => _Columns(
    // Wide enough for the longest of them. In a narrower column that one would
    // be drawn smaller than the ones beside it.
    least: [
      least,
      for (final (_, count) in figures) _written(count).length * size * .6,
    ].reduce(math.max),
    children: [
      for (final (name, count) in figures)
        _Figure(
          name: name,
          count: count,
          size: size,
          ink: onScene ? AppTheme.onGradient : null,
          nameInk: onScene ? AppTheme.sceneQuiet : null,
        ),
    ],
  );
}

/// One part of a [ConsoleShares] bar.
class ConsoleShare {
  const ConsoleShare(this.name, this.count, {required this.paint, this.ink});

  final String name;
  final int count;
  final Color paint;

  /// Of the number, when its colour means something.
  final Color? ink;
}

/// What a number is made of: a bar, and below it every part with its name.
///
/// Three numbers do not say whether three is a lot. The bar over them does.
class ConsoleShares extends StatelessWidget {
  const ConsoleShares(this.shares, {super.key});

  final List<ConsoleShare> shares;

  @override
  Widget build(BuildContext context) {
    final total = shares.fold<int>(0, (sum, share) => sum + share.count);
    final radius = BorderRadius.circular(AppTheme.radiusXS);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExcludeSemantics(
          child: SizedBox(
            height: 16,
            child: total == 0
                ? DecoratedBox(
                    decoration: BoxDecoration(
                      color: AppTheme.well(context),
                      borderRadius: radius,
                    ),
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 3,
                    children: [
                      for (final share in shares)
                        if (share.count > 0)
                          Expanded(
                            // One among a thousand still shows.
                            flex: math.max(share.count, (total * .03).ceil()),
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: share.paint,
                                borderRadius: radius,
                              ),
                            ),
                          ),
                    ],
                  ),
          ),
        ),
        const SizedBox(height: 14),
        _Columns(
          least: 72,
          gap: 8,
          children: [
            for (final share in shares)
              _Figure(
                name: share.name,
                count: share.count,
                size: 24,
                ink: share.ink,
                paint: share.paint,
              ),
          ],
        ),
      ],
    );
  }
}

/// How much of something is used: its name, the words for it, and a bar.
class ConsoleMeter extends StatelessWidget {
  const ConsoleMeter({
    super.key,
    required this.label,
    required this.words,
    required this.fraction,
    required this.color,
    this.wordsColor,
  });

  final String label;
  final String words;
  final double fraction;
  final Color color;

  /// When the words are a warning.
  final Color? wordsColor;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // The words go below the name when the two do not fit on a line.
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 12,
          children: [
            Text(label, style: consoleQuiet(context)),
            Text(
              words,
              style: consoleQuiet(context).copyWith(
                fontWeight: FontWeight.w600,
                fontFeatures: AppTheme.tabular,
                color: wordsColor ?? AppTheme.textPri(context),
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: TweenAnimationBuilder<double>(
            // Animated so a limit moving after a plan change reads as a change
            // rather than a redraw.
            tween: Tween(begin: 0, end: fraction),
            duration: reduceMotion(context)
                ? Duration.zero
                : const Duration(milliseconds: 500),
            curve: Curves.easeOutCubic,
            builder: (_, value, _) => LinearProgressIndicator(
              value: value,
              minHeight: 6,
              color: color,
              backgroundColor: AppTheme.well(context),
            ),
          ),
        ),
      ],
    ),
  );
}

/// How far a company is into the limits of its plan, one bar for each.
class ConsoleLimits extends StatelessWidget {
  const ConsoleLimits({
    super.key,
    required this.plan,
    required this.stats,
    required this.failed,
  });

  final CompanyPlan plan;

  /// Null while they are being counted, or when that [failed].
  final CompanyStats? stats;
  final bool failed;

  @override
  Widget build(BuildContext context) {
    final stats = this.stats;
    if (stats == null) {
      return Text(
        failed
            ? 'Could not count what is there.'
            : 'Still counting what is there.',
        style: consoleQuiet(context),
      );
    }
    final capped = PlanLimits.checkAll(
      plan,
      planUsageOf(stats),
    ).where((result) => result.isCapped).toList();
    if (capped.isEmpty) {
      return Text(countsInWords(stats), style: consoleQuiet(context));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final result in capped)
          if (result.key == PlanLimitKeys.users && stats.usersUnknown)
            ConsoleMeter(
              label: result.label,
              words: 'Not known, limit ${consoleNumber(result.limit!)}',
              fraction: 0,
              color: AppTheme.success(context),
            )
          else
            _meter(context, result),
      ],
    );
  }

  Widget _meter(BuildContext context, PlanLimitResult result) {
    final used =
        '${consoleNumber(result.current)} of ${consoleNumber(result.limit!)}';
    final (words, color, wordsColor) = switch (result.state) {
      PlanLimitState.blocked => (
        '$used, full',
        AppTheme.danger(context),
        AppTheme.danger(context),
      ),
      PlanLimitState.warning => (
        '$used, almost full',
        AppTheme.warning(context),
        AppTheme.warning(context),
      ),
      PlanLimitState.ok => (used, AppTheme.success(context), null),
    };
    return ConsoleMeter(
      label: result.label,
      words: words,
      fraction: result.fraction ?? 0,
      color: color,
      wordsColor: wordsColor,
    );
  }
}

// -----------------------------------------------------------------------------
// Lists
// -----------------------------------------------------------------------------

/// Renders the loading / error / empty / content states of a console list.
///
/// Every list in the console needs all four, and the one that skipped them —
/// the original global users tab, which showed a spinner whenever the list was
/// empty — is the reason a permission error looked like a hang for weeks.
/// Keeping the triad in one widget means a new list cannot forget it.
class ConsoleListState extends StatelessWidget {
  const ConsoleListState({
    super.key,
    required this.isLoading,
    required this.error,
    required this.isEmpty,
    required this.emptyIcon,
    required this.emptyTitle,
    this.emptySubtitle,
    this.emptyButton,
    required this.child,
    this.onRetry,
  });

  final bool isLoading;
  final String? error;
  final bool isEmpty;
  final IconData emptyIcon;
  final String emptyTitle;
  final String? emptySubtitle;

  /// Somewhere else to look.
  final (String label, VoidCallback onPressed)? emptyButton;
  final Widget child;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    if (error case final error?) {
      return EmptyStateWidget(
        icon: Icons.cloud_off_rounded,
        title: 'This did not load',
        subtitle: error,
        buttonText: 'Try again',
        onButtonPressed: onRetry,
      );
    }
    if (isLoading) return const ShimmerLoading(layout: ShimmerLayout.listTile);
    if (isEmpty) {
      return EmptyStateWidget(
        icon: emptyIcon,
        title: emptyTitle,
        subtitle: emptySubtitle,
        buttonText: emptyButton?.$1,
        onButtonPressed: emptyButton?.$2,
      );
    }
    return child;
  }
}

/// Copies [rows] to the clipboard as tab-separated values.
///
/// Deliberately not a file download: the app has no cross-platform save path
/// that works on web and mobile alike, and pasting into a spreadsheet covers
/// what someone actually wants from an export here.
Future<void> copyRowsAsTsv(
  BuildContext context, {
  required List<String> headers,
  required List<List<String>> rows,
}) async {
  final buffer = StringBuffer()..writeln(headers.join('\t'));
  for (final row in rows) {
    buffer.writeln(row.map((c) => c.replaceAll('\t', ' ')).join('\t'));
  }
  await Clipboard.setData(ClipboardData(text: buffer.toString()));
  if (context.mounted) {
    showSuccessSnackBar(
      context,
      'Copied ${howMany(rows.length, 'row', 'rows')}. '
      'Paste them into a spreadsheet.',
    );
  }
}

// -----------------------------------------------------------------------------
// Editors
// -----------------------------------------------------------------------------

/// The frame of a form: what is being changed, its short parts, and under them,
/// always in sight, what went wrong and the two buttons.
///
/// Going back never throws away what somebody wrote without a question, and
/// while it is being saved it waits: the work would go on, and nobody would hear
/// how it went.
class ConsoleEditor extends StatefulWidget {
  const ConsoleEditor({
    super.key,
    required this.title,
    required this.children,
    required this.saveLabel,
    required this.onSave,
    this.saving = false,
    this.error,
    this.takesAway = false,
    this.changed = false,
  });

  final String title;
  final List<Widget> children;

  /// Null for somebody who may only look: then there is only a way out.
  final String? saveLabel;

  /// Null while something is missing that has to be there.
  final VoidCallback? onSave;

  /// What it does cannot be undone, or somebody loses something: the button is
  /// red.
  final bool takesAway;
  final bool saving;

  /// Said inside the dialog. A message at the bottom of the page would be
  /// behind it, so the one that is needed is the one nobody can read.
  final String? error;

  /// Something was chosen here that is not saved yet. What is typed it sees by
  /// itself.
  final bool changed;

  @override
  State<ConsoleEditor> createState() => _ConsoleEditorState();
}

/// Somebody typed in a [ConsoleField].
class _Typed extends Notification {
  const _Typed();
}

class _ConsoleEditorState extends State<ConsoleEditor> {
  bool _typed = false;

  bool get _hasWork => _typed || widget.changed;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  /// Escape goes back, wherever in the form somebody is. Not under a list or a
  /// question that is open over it: there it closes that.
  bool _onKey(KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.escape ||
        !mounted ||
        ModalRoute.of(context)?.isCurrent != true) {
      return false;
    }
    unawaited(Navigator.maybePop(context));
    return true;
  }

  bool _onTyped(_Typed _) {
    if (!_typed) setState(() => _typed = true);
    return true;
  }

  Future<void> _back() async {
    if (widget.saving) return;
    final leave = await confirmDiscardChanges(context, hasChanges: true);
    if (leave && mounted && !widget.saving) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final narrow = Responsive.isMobile(context);
    final side = narrow ? 18.0 : 24.0;
    final saving = widget.saving;
    return PopScope(
      canPop: !saving && !_hasWork,
      onPopInvokedWithResult: (gone, _) {
        if (!gone) unawaited(_back());
      },
      child: Dialog(
        insetPadding: EdgeInsets.symmetric(
          horizontal: narrow ? 12 : 40,
          vertical: 24,
        ),
        clipBehavior: Clip.antiAlias,
        child: Semantics(
          scopesRoute: true,
          namesRoute: true,
          explicitChildNodes: true,
          label: widget.title,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: Responsive.dialogMaxWidth(context),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Flexible(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(side, 22, side, 12),
                    child: NotificationListener<_Typed>(
                      onNotification: _onTyped,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            widget.title,
                            style: Theme.of(context).textTheme.headlineSmall,
                          ),
                          const SizedBox(height: 14),
                          ...widget.children,
                        ],
                      ),
                    ),
                  ),
                ),
                const Divider(),
                if (widget.error case final error?)
                  Padding(
                    padding: EdgeInsets.fromLTRB(side, 12, side, 0),
                    child: Semantics(
                      liveRegion: true,
                      child: Row(
                        children: [
                          Icon(
                            Icons.error_outline_rounded,
                            size: 20,
                            color: AppTheme.danger(context),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              error,
                              style: consoleQuiet(context).copyWith(
                                fontWeight: FontWeight.w600,
                                color: AppTheme.danger(context),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                Padding(
                  padding: EdgeInsets.fromLTRB(side, 12, side, 14),
                  child: OverflowBar(
                    alignment: MainAxisAlignment.end,
                    overflowAlignment: OverflowBarAlignment.end,
                    spacing: 8,
                    overflowSpacing: 4,
                    children: [
                      TextButton(
                        onPressed: saving ? null : () => Navigator.pop(context),
                        child: Text(
                          widget.saveLabel == null ? 'Close' : 'Cancel',
                        ),
                      ),
                      if (widget.saveLabel case final label?)
                        FilledButton(
                          style: widget.takesAway
                              ? FilledButton.styleFrom(
                                  backgroundColor: AppTheme.dangerColor,
                                  foregroundColor: Colors.white,
                                )
                              : null,
                          onPressed: saving ? null : widget.onSave,
                          child: saving
                              ? const SizedBox.square(
                                  dimension: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : Text(label),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One thing to type in a [ConsoleEditor].
class ConsoleField extends StatelessWidget {
  const ConsoleField(
    this.controller, {
    super.key,
    required this.label,
    this.hint,
    this.helper,
    this.enabled = true,
    this.lines = 1,
    this.keyboard,
    this.only,
    this.most,
    this.upTo,
    this.autofocus = false,
    this.onChanged,
    this.onDone,
  });

  final TextEditingController controller;
  final String label;

  /// An example, or what holds while it is empty.
  final String? hint;
  final String? helper;
  final bool enabled;
  final int lines;
  final TextInputType? keyboard;

  /// The only signs that can be typed.
  final RegExp? only;

  /// How many signs are taken. See `PlatformLengths`.
  final int? most;

  /// The highest number that is taken.
  final int? upTo;
  final bool autofocus;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onDone;

  static final digits = RegExp(r'\d');

  /// A whole number, with a minus for "no limit".
  static final wholeNumber = RegExp(r'^-?\d*');

  /// Counted as the server counts. Flutter takes a letter of Hindi and what
  /// hangs on it for one sign, the server for two or three.
  static TextInputFormatter _atMost(int most) =>
      TextInputFormatter.withFunction((was, now) {
        final signs = now.text.runes;
        if (signs.length <= most) return now;
        if (was.text.runes.length == most) return was;
        final cut = String.fromCharCodes(signs.take(most));
        return TextEditingValue(
          text: cut,
          selection: TextSelection.collapsed(offset: cut.length),
        );
      });

  /// Said when there is not much room left.
  String? get _room {
    final most = this.most, used = controller.text.runes.length;
    return most == null || used < most * .9 ? null : '$used of $most';
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: ListenableBuilder(
      listenable: controller,
      builder: (context, _) => TextField(
        controller: controller,
        enabled: enabled,
        autofocus: autofocus,
        minLines: lines,
        maxLines: lines == 1 ? 1 : lines + 4,
        keyboardType: keyboard,
        inputFormatters: [
          if (only case final only?) FilteringTextInputFormatter.allow(only),
          if (most case final most?) _atMost(most),
          if (upTo case final upTo?)
            TextInputFormatter.withFunction(
              (was, now) => (int.tryParse(now.text) ?? 0) > upTo ? was : now,
            ),
        ],
        onChanged: (words) {
          const _Typed().dispatch(context);
          onChanged?.call(words);
        },
        onSubmitted: onDone == null || lines > 1 ? null : (_) => onDone!(),
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          helperText: helper,
          helperMaxLines: 4,
          counterText: _room,
          // What holds while it is empty is there to see without a tap.
          floatingLabelBehavior: hint == null
              ? null
              : FloatingLabelBehavior.always,
        ),
      ),
    ),
  );
}

/// The heading over a part of a [ConsoleEditor].
class ConsoleEditorPart extends StatelessWidget {
  const ConsoleEditorPart(this.title, {super.key, this.hint});

  final String title;
  final String? hint;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 24, bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          container: true,
          header: true,
          child: Text(title, style: Theme.of(context).textTheme.titleLarge),
        ),
        if (hint case final hint?)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(hint, style: consoleQuiet(context)),
          ),
      ],
    ),
  );
}

/// One field for each limit a plan can have, two beside each other where there
/// is room.
class ConsoleLimitFields extends StatelessWidget {
  const ConsoleLimitFields({super.key, required this.field});

  /// Draws the field of one of [PlanLimitKeys.all].
  final Widget Function(String key) field;

  @override
  Widget build(BuildContext context) {
    const gap = 12.0;
    return LayoutBuilder(
      builder: (context, box) {
        final two = box.maxWidth >= MediaQuery.textScalerOf(context).scale(400);
        final width = two ? (box.maxWidth - gap) / 2 : box.maxWidth;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final key in PlanLimitKeys.all)
              SizedBox(width: width, child: field(key)),
          ],
        );
      },
    );
  }
}
