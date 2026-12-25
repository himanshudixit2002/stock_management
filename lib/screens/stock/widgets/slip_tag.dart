import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../models/name_slip.dart';
import '../../../models/product_model.dart';
import '../../../utils/product_look.dart';
import '../../../utils/slip_money.dart';
import '../../../utils/slip_words.dart';
import '../../../widgets/product_visuals.dart';

/// A paper tag on a string, as one ties it to a bundle: the name in big letters,
/// what is in it, till when, and the money.
class PaperTag extends StatelessWidget {
  const PaperTag({
    super.key,
    required this.name,
    this.until = '',
    this.untilColor,
    this.goods = const [],
    this.words = '',
    this.money = '',
    this.code = '',
    this.footer,
    this.onTap,
    this.big = false,
  });

  final String name;

  /// Beside the name, like a stamp: "Till Sunday".
  final String until;
  final Color? untilColor;

  /// The pictures of what is in the bundle, 30 wide each.
  final List<Widget> goods;
  final String words;
  final String money;

  /// The digits on the paper.
  final String code;
  final Widget? footer;
  final VoidCallback? onTap;

  /// On a page of its own.
  final bool big;

  @override
  Widget build(BuildContext context) {
    final body = Padding(
      padding: EdgeInsets.fromLTRB(46, big ? 18 : 13, 16, big ? 18 : 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 6,
            children: [
              Text(
                name,
                maxLines: big ? 4 : 2,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.display(
                  big ? 26 : 19,
                  height: 1.15,
                  color: AppTheme.textPri(context),
                ),
              ),
              if (until.isNotEmpty)
                _Stamp(until, color: untilColor ?? AppTheme.textSec(context)),
            ],
          ),
          if (goods.isNotEmpty) ...[
            const SizedBox(height: 9),
            Wrap(spacing: 6, runSpacing: 6, children: goods),
          ],
          if (words.isNotEmpty) ...[
            const SizedBox(height: 7),
            Text(
              words,
              maxLines: big ? null : 2,
              overflow: big ? null : TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14,
                height: 1.35,
                fontWeight: FontWeight.w600,
                color: AppTheme.textPri(context),
              ),
            ),
          ],
          if (money.isNotEmpty || code.isNotEmpty) ...[
            const SizedBox(height: 3),
            Row(
              children: [
                Expanded(
                  child: Text(
                    money,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.4,
                      color: AppTheme.textSec(context),
                    ),
                  ),
                ),
                if (code.isNotEmpty)
                  Semantics(
                    label: 'Number $code',
                    excludeSemantics: true,
                    child: Text(
                      code,
                      style: AppTheme.display(
                        13,
                        weight: FontWeight.w700,
                        color: AppTheme.textTer(context),
                      ).copyWith(letterSpacing: 1.5),
                    ),
                  ),
              ],
            ),
          ],
          if (footer case final footer?) ...[
            const SizedBox(height: 10),
            footer,
          ],
        ],
      ),
    );
    return Padding(
      // The string goes up behind what is above it.
      padding: const EdgeInsets.only(top: 12),
      child: Semantics(
        button: onTap != null,
        child: CustomPaint(
          painter: _TagPainter(
            paper: paperOf(context),
            edge: AppTheme.isDark(context)
                ? AppTheme.dividerStrongC(context)
                : AppTheme.creamShade,
            behind: AppTheme.bg(context),
          ),
          child: Material(
            type: MaterialType.transparency,
            shape: const _TagShape(),
            clipBehavior: Clip.antiAlias,
            child: onTap == null ? body : InkWell(onTap: onTap, child: body),
          ),
        ),
      ),
    );
  }

  /// Cream by day. At night a white sheet would shine, so it is as dark as the
  /// other cards.
  static Color paperOf(BuildContext context) =>
      AppTheme.isDark(context) ? AppTheme.card(context) : AppTheme.cream;
}

/// The tag of a slip that is tied up.
class SlipTag extends StatelessWidget {
  const SlipTag(
    this.slip, {
    super.key,
    required this.productById,
    required this.symbol,
    this.footer,
    this.onTap,
    this.big = false,
  });

  final NameSlip slip;
  final ProductModel? Function(String id) productById;
  final String symbol;
  final Widget? footer;
  final VoidCallback? onTap;
  final bool big;

  @override
  Widget build(BuildContext context) => _tag(context, SlipMoney.of(context));

  Widget _tag(BuildContext context, SlipMoney money) => PaperTag(
    name: slip.name,
    until: slip.until == null ? '' : slip.untilWords(),
    untilColor: untilColorOf(context, slip),
    goods: big
        ? const []
        : [
            for (final id in slip.productIds.take(5))
              ProductAvatar(look: _lookOf(id), size: 30),
          ],
    words: big ? '' : '${slip.goods}: ${sizeOf(slip, productById)}',
    money: slip.moneyWords(
      symbol,
      total: money.totalToPay(slip),
      given: money.givenFor(slip),
    ),
    code: slip.code,
    footer: footer,
    onTap: onTap,
    big: big,
  );

  ProductLook _lookOf(String id) => switch (productById(id)) {
    null => ProductLook.named(
      slip.lines.firstWhere((l) => l.productId == id).productName,
    ),
    final product => ProductLook.of(product),
  };

  static String sizeOf(
    NameSlip slip,
    ProductModel? Function(String id) productById,
  ) {
    if (slip.productIds case [final id]) {
      final product = productById(id);
      if (product != null) return product.formatQuantity(slip.pieces);
    }
    return slip.sizeBy((id) => productById(id)?.baseUnit ?? '');
  }

  /// Red once it is over, warm on the last day.
  static Color untilColorOf(BuildContext context, NameSlip slip) =>
      switch (slip.daysLeft()) {
        null => AppTheme.textTer(context),
        < 0 => AppTheme.danger(context),
        0 => AppTheme.warning(context),
        _ => AppTheme.info(context),
      };
}

class _Stamp extends StatelessWidget {
  const _Stamp(this.words, {required this.color});

  final String words;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(AppTheme.radiusXS),
      border: Border.all(color: color, width: 1.5),
    ),
    child: Text(
      words,
      style: TextStyle(
        fontSize: 12.5,
        height: 1.25,
        fontWeight: FontWeight.w700,
        color: color,
      ),
    ),
  );
}

/// A sheet with its two left corners cut off, as tags are.
class _TagShape extends ShapeBorder {
  const _TagShape();

  static const double _cut = 20;
  static const double _round = 14;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) => Path()
    ..moveTo(rect.left + _cut, rect.top)
    ..lineTo(rect.right - _round, rect.top)
    ..arcToPoint(
      Offset(rect.right, rect.top + _round),
      radius: const Radius.circular(_round),
    )
    ..lineTo(rect.right, rect.bottom - _round)
    ..arcToPoint(
      Offset(rect.right - _round, rect.bottom),
      radius: const Radius.circular(_round),
    )
    ..lineTo(rect.left + _cut, rect.bottom)
    ..lineTo(rect.left, rect.bottom - _cut)
    ..lineTo(rect.left, rect.top + _cut)
    ..close();

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      getOuterPath(rect, textDirection: textDirection);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {}

  @override
  ShapeBorder scale(double t) => this;
}

class _TagPainter extends CustomPainter {
  const _TagPainter({
    required this.paper,
    required this.edge,
    required this.behind,
  });

  final Color paper;
  final Color edge;

  /// What one sees through the hole.
  final Color behind;

  @override
  void paint(Canvas canvas, Size size) {
    final path = const _TagShape().getOuterPath(Offset.zero & size);
    canvas
      ..drawPath(path, Paint()..color = paper)
      ..drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..color = edge,
      );
    const hole = Offset(23, 32);
    canvas
      ..drawCircle(hole, 9, Paint()..color = AppTheme.marigoldDeep)
      ..drawCircle(hole, 4.5, Paint()..color = behind);
    // Up through the hole and away behind the bundle, both ends of it.
    final string = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..color = AppTheme.rani;
    canvas
      ..drawPath(
        Path()
          ..moveTo(hole.dx, hole.dy)
          ..cubicTo(12, 14, 26, 4, 15, -11),
        string,
      )
      ..drawPath(
        Path()
          ..moveTo(hole.dx, hole.dy)
          ..cubicTo(34, 16, 22, 4, 31, -11),
        string,
      );
  }

  @override
  bool shouldRepaint(_TagPainter old) =>
      old.paper != paper || old.edge != edge || old.behind != behind;
}
