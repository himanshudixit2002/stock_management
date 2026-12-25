import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/motion.dart';
import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../models/category_model.dart';
import '../../models/product_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/category_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/stock_provider.dart';
import '../../utils/currency.dart';
import '../../utils/old_packs.dart';
import '../../utils/price_change.dart';
import '../../utils/product_hints.dart';
import '../../utils/product_tidy.dart';
import '../../widgets/animations.dart';
import '../../widgets/burst.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/product_visuals.dart';
import '../pos/widgets/pos_ui.dart';
import '../stock/widgets/stock_desk.dart' show DeskPanel;
import 'widgets/old_packs_answer.dart';
import 'widgets/price_sheet.dart';

/// "Fix them one by one": one product, one question, the next product.
///
/// The jobs that make a list useful are small and dull, and nobody does them
/// from a form with fourteen fields. Here each takes one answer, and the ring
/// on top fills with every one.
class ProductTidyScreen extends StatefulWidget {
  const ProductTidyScreen({super.key});

  @override
  State<ProductTidyScreen> createState() => _ProductTidyScreenState();
}

class _ProductTidyScreenState extends State<ProductTidyScreen> {
  /// Passed over this time. They come back on the next visit.
  final Set<String> _skipped = {};
  int _fixed = 0;
  bool _saving = false;
  bool _cheered = false;
  String? _error;

  /// Clicked in the list beside it, on a computer. Else it is the first one.
  String? _wanted;

  Future<void> _save(TidyTask task, ProductModel changed) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final user = context.read<AuthProvider>().currentUser;
    final products = context.read<ProductProvider>();
    final saved = await products.updateProduct(
      changed.copyWith(
        updatedAt: DateTime.now(),
        updatedBy: user?.uid ?? '',
        updatedByName: user?.name ?? '',
      ),
      original: task.product,
    );
    if (!mounted) return;
    if (saved) HapticFeedback.mediumImpact();
    setState(() {
      _saving = false;
      if (saved) {
        _fixed++;
        // Kept at the same wrong price on purpose: do not ask again now.
        _skipped.add(task.key);
      } else {
        _error = products.errorMessage ?? 'Could not save. Try again.';
      }
    });
  }

  void _saveAmount(TidyTask task, double value) => _save(
    task,
    task.kind == TidyKind.noCost
        ? task.product.copyWith(costPrice: value)
        : task.product.copyWith(sellingPrice: value),
  );

  Future<void> _answerOldPacks(TidyTask task, Future<bool> writing) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final products = context.read<ProductProvider>();
    final saved = await writing;
    if (!mounted) return;
    if (saved) HapticFeedback.mediumImpact();
    setState(() {
      _saving = false;
      if (saved) {
        _fixed++;
        _skipped.add(task.key);
      } else {
        _error = products.errorMessage ?? 'Could not save. Try again.';
      }
    });
  }

  void _skip(TidyTask task) {
    HapticFeedback.selectionClick();
    setState(() {
      _error = null;
      _skipped.add(task.key);
    });
  }

  @override
  Widget build(BuildContext context) => PermissionGate(
    permission: AppPermissions.editProducts,
    featureName: 'Fix your list',
    child: Builder(builder: _body),
  );

  Widget _body(BuildContext context) {
    final products = context.watch<ProductProvider>();
    final pricing = context.watch<SettingsProvider>().pricingEnabled;
    final costs = context.watch<AuthProvider>().currentUser?.seesCosts ?? false;
    final tidy = ProductTidy.of(
      products.analyticsProducts,
      pricing: pricing,
      costs: costs,
      categories: context.watch<CategoryProvider>().idsIfLoaded,
      oldPacksGone: OldPacks.gone(
        products.analyticsProducts,
        context.watch<StockProvider>().allTransactions,
      ),
    );
    final left = [
      for (final t in tidy.tasks)
        if (!_skipped.contains(t.key)) t,
    ];
    final task =
        left.where((t) => t.key == _wanted).firstOrNull ?? left.firstOrNull;
    if (task == null && _fixed > 0 && !_cheered) {
      _cheered = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) showBurst(this.context);
      });
    }
    final answer = AnimatedSwitcher(
      duration: reduceMotion(context)
          ? Duration.zero
          : const Duration(milliseconds: 260),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween(
            begin: const Offset(0.12, 0),
            end: Offset.zero,
          ).animate(animation),
          child: child,
        ),
      ),
      child: task == null
          ? _Finished(
              key: const ValueKey('finished'),
              fixed: _fixed,
              leftOver: tidy.tasks.length,
              onAgain: () => setState(() {
                _skipped.clear();
                _fixed = 0;
                _cheered = false;
              }),
            )
          : _question(context, task),
    );
    return PageScaffold(
      maxWidth: FormSides.widest,
      appBar: AppBar(title: const Text('Fix your list')),
      body: FormSides.fitsIn(context)
          ? FormSides(
              main: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: answer,
                  ),
                ),
              ],
              side: [
                DeskPanel(children: [_progress(context, tidy, left.length)]),
                if (left.length > 1) ...[
                  const SizedBox(height: 14),
                  _stillToDo(context, left, task),
                ],
              ],
            )
          : SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
                        child: _progress(context, tidy, left.length),
                      ),
                      Expanded(child: answer),
                    ],
                  ),
                ),
              ),
            ),
    );
  }

  /// What is left, with what each one needs. Whoever knows an answer now can
  /// give that one first.
  Widget _stillToDo(BuildContext context, List<TidyTask> left, TidyTask? task) {
    const most = 9;
    return DeskPanel(
      title: 'Still to do',
      gap: 0,
      children: [
        for (final t in left.take(most))
          Material(
            color: t.key == task?.key
                ? AppTheme.primaryTint(context)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(AppTheme.radiusMD),
            child: InkWell(
              borderRadius: BorderRadius.circular(AppTheme.radiusMD),
              hoverColor: AppTheme.hoverTint(context),
              onTap: _saving
                  ? null
                  : () => setState(() {
                      _wanted = t.key;
                      _error = null;
                    }),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                child: Row(
                  children: [
                    ProductAvatar.of(t.product, size: 32),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 3,
                      child: Text(
                        t.product.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.textPri(context),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 2,
                      child: Text(
                        switch (t.kind) {
                          TidyKind.oldPacksGone => 'New price',
                          TidyKind.noPrice => 'No price',
                          TidyKind.noCost => 'No buying price',
                          TidyKind.belowCost => 'Below cost',
                          TidyKind.aboveMrp => 'Above MRP',
                          TidyKind.noCategory => 'No category',
                        },
                        maxLines: 1,
                        textAlign: TextAlign.end,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: AppTheme.textTer(context),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        if (left.length > most)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
            child: Text(
              'and ${left.length - most} more',
              style: TextStyle(fontSize: 13, color: AppTheme.textTer(context)),
            ),
          ),
      ],
    );
  }

  Widget _progress(BuildContext context, ProductTidy tidy, int left) => Row(
    children: [
      ProgressRing(percent: tidy.percent, size: 56, stroke: 6),
      const SizedBox(width: 14),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Your list is ${tidy.percent}% ready',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppTheme.textPri(context),
              ),
            ),
            Text(
              [
                if (_fixed > 0) '$_fixed fixed',
                left == 0 ? 'nothing left' : '$left to go',
              ].join(' · '),
              style: TextStyle(
                fontSize: 13.5,
                color: AppTheme.textSec(context),
              ),
            ),
          ],
        ),
      ),
    ],
  );

  Widget _question(BuildContext context, TidyTask task) {
    final p = task.product;
    final symbol = Money.symbolOf(context);
    final costs = context.watch<AuthProvider>().currentUser?.seesCosts ?? false;
    final facts = [
      if (costs && task.kind != TidyKind.noCost && p.hasCost)
        'You bought it at ${Money.short(symbol, p.costPrice)}',
      if (task.kind == TidyKind.noCost && p.hasPrice)
        'You sell it at ${Money.short(symbol, p.sellingPrice)}',
      if (p.mrp > 0) 'MRP ${Money.short(symbol, p.mrp)}',
      if (p.quantity > 0) '${p.formatQuantity(p.quantity)} in the shop',
    ];
    final question = switch (task.kind) {
      TidyKind.oldPacksGone =>
        'The old packs should be finished. '
            '${Money.short(symbol, p.nextPrice?.selling ?? 0)} from now?',
      TidyKind.noPrice => 'What do you sell it for?',
      TidyKind.noCost =>
        p.baseUnit == 'pcs'
            ? 'What did you pay for one?'
            : 'What did you pay for one ${p.baseUnit}?',
      TidyKind.belowCost =>
        'You sell this for less than you paid. Right price?',
      TidyKind.aboveMrp => 'This is above the MRP. What is the right price?',
      TidyKind.noCategory => 'What kind of product is it?',
    };
    return SingleChildScrollView(
      key: ValueKey(task.key),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
            decoration: BoxDecoration(
              color: AppTheme.card(context),
              borderRadius: BorderRadius.circular(AppTheme.radiusXL),
              border: Border.all(color: AppTheme.glassBorderCont(context)),
              boxShadow: AppTheme.shadowFor(context, level: 2),
            ),
            child: Column(
              children: [
                ProductAvatar.of(p, size: 72),
                const SizedBox(height: 12),
                Text(
                  p.name,
                  textAlign: TextAlign.center,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: AppTheme.displayFamily,
                    fontSize: 20,
                    height: 1.25,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textPri(context),
                  ),
                ),
                if (facts.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    facts.join(' · '),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.4,
                      color: AppTheme.textTer(context),
                    ),
                  ),
                ],
                const SizedBox(height: 20),
                Semantics(
                  container: true,
                  header: true,
                  child: Text(
                    question,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 16,
                      height: 1.35,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                if (task.kind == TidyKind.noCategory)
                  _categories(context, task)
                else if (task.kind == TidyKind.oldPacksGone)
                  p.nextPrice == null
                      ? const SizedBox.shrink()
                      : OldPacksAnswer(
                          product: p,
                          saving: _saving,
                          onStart: () =>
                              _answerOldPacks(task, startNextPrice(context, p)),
                          onLeft: (left) => _answerOldPacks(
                            task,
                            waitLonger(context, p, left),
                          ),
                        )
                else
                  _PriceAnswer(
                    task: task,
                    saving: _saving,
                    onSave: (value) => _saveAmount(task, value),
                  ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  PosNotice(_error!, tone: PosTone.danger),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          TextButton(
            key: const Key('tidy-skip'),
            style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
            onPressed: _saving ? null : () => _skip(task),
            child: Text(
              task.kind == TidyKind.belowCost
                  ? 'It is right, skip'
                  : 'I don\'t know, skip',
            ),
          ),
        ],
      ),
    );
  }

  Widget _categories(BuildContext context, TidyTask task) {
    final all = context.watch<CategoryProvider>().categories;
    if (all.isEmpty) {
      return const PosNotice(
        'You have no categories yet. Make one in Categories first.',
      );
    }
    final likely = likelyCategories(
      task.product.name,
      context.read<ProductProvider>().analyticsProducts,
      all,
    );
    final ordered = <CategoryModel>[
      ...likely,
      for (final c in all)
        if (!likely.contains(c)) c,
    ];
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      alignment: WrapAlignment.center,
      children: [
        for (final c in ordered)
          PosChoice(
            label: c.name,
            // The best guess stands out. It is still their tap that decides.
            selected: likely.isNotEmpty && c == likely.first,
            icon: likely.isNotEmpty && c == likely.first
                ? Icons.lightbulb_rounded
                : null,
            onTap: () => _save(
              task,
              task.product.copyWith(categoryId: c.id, categoryName: c.name),
            ),
          ),
      ],
    );
  }
}

/// The box for a price. Each question has its own, because the old one is still
/// sliding away while the next comes in.
class _PriceAnswer extends StatefulWidget {
  const _PriceAnswer({
    required this.task,
    required this.saving,
    required this.onSave,
  });

  final TidyTask task;
  final bool saving;
  final ValueChanged<double> onSave;

  @override
  State<_PriceAnswer> createState() => _PriceAnswerState();
}

class _PriceAnswerState extends State<_PriceAnswer> {
  // The old price is there when it is wrong: a slip is then one edit away.
  late final _amount = TextEditingController(
    text: widget.task.kind.isMistake
        ? plainNumber(widget.task.product.sellingPrice)
        : '',
  );
  bool _empty = false;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  void _save() {
    final value = double.tryParse(_amount.text) ?? 0;
    if (value <= 0) {
      setState(() => _empty = true);
      return;
    }
    widget.onSave(value);
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.task.product;
    final symbol = Money.symbolOf(context);
    final asksCost = widget.task.kind == TidyKind.noCost;
    final cost = context.watch<AuthProvider>().currentUser?.seesCosts ?? false
        ? p.costPrice
        : 0.0;
    final ideas = asksCost ? <double>[] : priceIdeas(cost, mrp: p.mrp);
    final typed = double.tryParse(_amount.text) ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MoneyField(
          fieldKey: const Key('tidy-amount'),
          controller: _amount,
          autofocus: true,
          label: asksCost ? 'You buy at' : 'You sell at',
          symbol: symbol,
          large: true,
          textInputAction: TextInputAction.next,
          onChanged: () => setState(() => _empty = false),
          onSubmitted: _save,
        ),
        if (ideas.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              for (final idea in ideas)
                PosChoice(
                  label: idea == p.mrp
                      ? 'MRP ${Money.short(symbol, idea)}'
                      : Money.short(symbol, idea),
                  selected: typed == idea,
                  onTap: () => setState(() {
                    _amount.text = plainNumber(idea);
                    _empty = false;
                  }),
                ),
            ],
          ),
        ],
        const SizedBox(height: 12),
        if (_empty)
          const PosNotice(
            'Write a price first, or skip this one.',
            tone: PosTone.warning,
          )
        else
          EarningsLine(
            price: asksCost ? p.sellingPrice : typed,
            cost: asksCost ? typed : cost,
            mrp: p.mrp,
            unit: p.baseUnit,
          ),
        const SizedBox(height: 14),
        ShimmerButton(
          key: const Key('tidy-save'),
          label: widget.saving ? 'Saving…' : 'Save, next one',
          onPressed: widget.saving ? null : _save,
        ),
      ],
    );
  }
}

class _Finished extends StatelessWidget {
  const _Finished({
    super.key,
    required this.fixed,
    required this.leftOver,
    required this.onAgain,
  });

  final int fixed;
  final int leftOver;
  final VoidCallback onAgain;

  @override
  Widget build(BuildContext context) {
    final done = leftOver == 0;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              done ? Icons.emoji_events_rounded : Icons.thumb_up_alt_rounded,
              size: 72,
              color: done
                  ? AppTheme.warning(context)
                  : AppTheme.primary(context),
            ),
            const SizedBox(height: 16),
            Text(
              done ? 'Your list is perfect' : 'That is all for now',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: AppTheme.displayFamily,
                fontSize: 22,
                fontWeight: FontWeight.w700,
                color: AppTheme.textPri(context),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              [
                if (fixed > 0) 'You fixed $fixed today.',
                if (!done) 'You skipped $leftOver. You can do them any time.',
              ].join(' '),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                height: 1.4,
                color: AppTheme.textSec(context),
              ),
            ),
            const SizedBox(height: 24),
            ShimmerButton(
              label: 'Back to products',
              fullWidth: false,
              onPressed: () => Navigator.maybePop(context),
            ),
            if (!done)
              TextButton(
                onPressed: onAgain,
                child: const Text('Go through the skipped ones'),
              ),
          ],
        ),
      ),
    );
  }
}
