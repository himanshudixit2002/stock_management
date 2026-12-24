import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import 'scene_kit.dart';

/// One small moving picture for each thing a business can do, by
/// [BusinessNeeds] id. `scenes_test.dart` draws every one of them.
final Map<String, SceneBuilder> needScenes = {
  'billing': _billing,
  'counter': _counter,
  'credit': _credit,
  'gst': _gst,
  'quotes': _quotes,
  'orders': _orders,
  'price_lists': _priceLists,
  'recurring': _recurring,
  'till_shifts': _tillShifts,
  'suppliers': _suppliers,
  'barcode': _barcode,
  'expiry': _expiry,
  'variants': _variants,
  'serials': _serials,
  'locations': _locations,
  'wastage': _wastage,
  'counting': _counting,
  'reserve': _reserve,
  'approvals': _approvals,
  'repairs': _repairs,
  'manufacturing': _manufacturing,
  'job_work': _jobWork,
  'profit': _profit,
  'expenses': _expenses,
  'planning': _planning,
  'commission': _commission,
};

// -----------------------------------------------------------------------------
// Selling
// -----------------------------------------------------------------------------

List<Widget> _billing(BuildContext c, Beat b, SceneShop s) {
  final total = s.price(0) * 2 + s.price(1);
  return [
    for (var i = 0; i < 3; i++)
      put(
        14,
        18.0 + i * 40,
        138,
        36,
        MiniCard(
          edge: i < 2 && b.past(0.1 + i * 0.16) ? AppTheme.primary(c) : null,
          child: MiniRow(
            title: s.item(i),
            end: i == 0 && b.past(0.1)
                ? '× 2'
                : i == 1 && b.past(0.26)
                ? '× 1'
                : s.money(s.price(i)),
            endColor: i < 2 && b.past(0.1 + i * 0.16)
                ? AppTheme.primaryText(c)
                : AppTheme.textTer(c),
          ),
        ),
      ),
    put(66, 22, 32, 32, Finger(tapAt(b, 0.04, 0.16))),
    put(66, 62, 32, 32, Finger(tapAt(b, 0.20, 0.32))),
    put(
      170,
      16,
      136,
      126,
      enter(
        b.at(0.36, 0.5),
        MiniPaper(
          children: [
            words(
              c,
              s.name,
              size: 12,
              weight: FontWeight.w800,
              color: MiniPaper.ink,
              align: TextAlign.center,
            ),
            const SizedBox(height: 6),
            MiniPaper.line(
              c,
              '${s.item(0)} × 2',
              s.money(s.price(0) * 2),
              shown: b.at(0.46, 0.54),
            ),
            MiniPaper.line(
              c,
              '${s.item(1)} × 1',
              s.money(s.price(1)),
              shown: b.at(0.52, 0.6),
            ),
            const Spacer(),
            const Divider(height: 8, color: Color(0xFF9AA5B1)),
            MiniPaper.line(
              c,
              'To pay',
              s.money(b.count(0, total, 0.58, 0.72)),
              strong: true,
            ),
          ],
        ),
        from: const Offset(0, 40),
      ),
    ),
    put(
      170,
      150,
      136,
      26,
      pop(
        b.at(0.8, 0.92),
        const MiniTag('Sent on WhatsApp', icon: Icons.check_rounded),
      ),
    ),
    put(14, 144, 138, 32, MiniButton('Make bill', press: tapAt(b, 0.34, 0.42))),
  ];
}

List<Widget> _counter(BuildContext c, Beat b, SceneShop s) {
  final first = b.past(0.12) ? 1 : 0;
  final second = b.past(0.44) ? 2 : (b.past(0.3) ? 1 : 0);
  final total = s.price(0) * first + s.price(1) * second;
  final paid = b.at(0.74, 0.84);
  Widget tile(int i, int count) => MiniCard(
    edge: count > 0 ? AppTheme.primary(c) : null,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const MiniIcon(Icons.shopping_basket_rounded, size: 22),
            const Spacer(),
            if (count > 0)
              CircleAvatar(
                radius: 9,
                backgroundColor: AppTheme.primaryDark,
                child: words(c, '$count', size: 10.5, color: Colors.white),
              ),
          ],
        ),
        const Spacer(),
        words(c, s.item(i)),
        words(c, s.money(s.price(i)), size: 11, color: AppTheme.textSec(c)),
      ],
    ),
  );
  return [
    put(14, 14, 92, 86, tile(0, first)),
    put(114, 14, 92, 86, tile(1, second)),
    put(214, 14, 92, 86, tile(2, 0)),
    put(44, 40, 32, 32, Finger(tapAt(b, 0.06, 0.18))),
    put(144, 40, 32, 32, Finger(tapAt(b, 0.24, 0.36) + tapAt(b, 0.38, 0.5))),
    put(
      14,
      112,
      292,
      28,
      Row(
        children: [
          words(c, 'To take', size: 12, color: AppTheme.textSec(c)),
          const Spacer(),
          words(c, s.money(total), size: 20, weight: FontWeight.w800),
        ],
      ),
    ),
    put(14, 144, 142, 34, MiniButton('Cash', quiet: true, press: 0)),
    put(164, 144, 142, 34, MiniButton('UPI', press: tapAt(b, 0.6, 0.72))),
    put(
      12,
      104,
      296,
      78,
      pop(
        paid,
        MiniCard(
          color: Color.alphaBlend(
            AppTheme.success(c).withValues(alpha: 0.16),
            AppTheme.surface(c),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.check_circle_rounded,
                size: 26,
                color: AppTheme.success(c),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: words(
                  c,
                  '${s.money(s.price(0) + s.price(1) * 2)} paid',
                  size: 16,
                  weight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  ];
}

List<Widget> _credit(BuildContext c, Beat b, SceneShop s) {
  final owes = b.count(300, 840, 0.05, 0.35);
  final paid = b.at(0.78, 0.92);
  final left = owes * (1 - paid);
  return [
    put(
      14,
      16,
      292,
      78,
      MiniCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MiniRow(
              icon: Icons.person_rounded,
              title: SceneShop.customer,
              end: paid > 0.95 ? 'All paid' : 'owes ${s.money(left)}',
              endColor: paid > 0.95 ? AppTheme.success(c) : AppTheme.warning(c),
            ),
            const Spacer(),
            MiniBar(
              left / 1000,
              color: paid > 0.5 ? AppTheme.success(c) : AppTheme.warning(c),
            ),
            const SizedBox(height: 6),
            words(
              c,
              'Limit ${s.money(1000)}',
              size: 10.5,
              color: AppTheme.textSec(c),
            ),
          ],
        ),
      ),
    ),
    put(
      90,
      104,
      216,
      38,
      enter(
        b.at(0.44, 0.54),
        MiniBubble(
          'Ravi ji, ${s.money(840)} is left to pay',
          mine: true,
          color: Color.alphaBlend(
            AppTheme.success(c).withValues(alpha: 0.18),
            AppTheme.surface(c),
          ),
        ),
      ),
    ),
    put(
      14,
      144,
      180,
      36,
      enter(b.at(0.64, 0.74), const MiniBubble('Sent it now by UPI')),
    ),
  ];
}

List<Widget> _gst(BuildContext c, Beat b, SceneShop s) {
  final tax = b.at(0.2, 0.36);
  return [
    put(
      16,
      16,
      146,
      158,
      MiniPaper(
        children: [
          words(
            c,
            s.name,
            size: 12,
            weight: FontWeight.w800,
            color: MiniPaper.ink,
            align: TextAlign.center,
          ),
          const SizedBox(height: 10),
          MiniPaper.line(c, s.item(0), s.money(100)),
          MiniPaper.line(c, 'GST 18%', '+ ${s.money(18)}', shown: tax),
          const Spacer(),
          const Divider(height: 8, color: Color(0xFF9AA5B1)),
          MiniPaper.line(
            c,
            'To pay',
            s.money(b.count(100, 118, 0.3, 0.44)),
            strong: true,
          ),
        ],
      ),
    ),
    put(
      178,
      34,
      128,
      110,
      enter(
        b.at(0.54, 0.66),
        MiniCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              words(c, 'GST this month', color: AppTheme.textSec(c)),
              const SizedBox(height: 4),
              words(
                c,
                s.money(b.count(0, 4320, 0.6, 0.86)),
                size: 20,
                weight: FontWeight.w800,
              ),
              const Spacer(),
              MiniTag(
                'For your return',
                color: b.past(0.88) ? AppTheme.success(c) : AppTheme.textTer(c),
              ),
            ],
          ),
        ),
        from: const Offset(20, 0),
      ),
    ),
  ];
}

List<Widget> _quotes(BuildContext c, Beat b, SceneShop s) {
  final yes = b.at(0.42, 0.52);
  final turn = b.at(0.62, 0.78);
  final isOrder = turn > 0.5;
  return [
    put(
      82,
      12,
      156,
      128,
      Transform(
        alignment: Alignment.center,
        transform: Matrix4.identity()
          ..setEntry(3, 2, 0.001)
          ..rotateY(math.sin(turn * math.pi) * 1.4),
        child: MiniPaper(
          children: [
            words(
              c,
              isOrder ? 'Order' : 'Price for ${SceneShop.customer}',
              size: 13,
              weight: FontWeight.w800,
              color: MiniPaper.ink,
              align: TextAlign.center,
            ),
            const SizedBox(height: 8),
            MiniPaper.line(
              c,
              '${s.item(0)} × 10',
              s.money(s.price(0) * 10),
              shown: b.at(0.04, 0.14),
            ),
            MiniPaper.line(
              c,
              '${s.item(1)} × 5',
              s.money(s.price(1) * 5),
              shown: b.at(0.12, 0.22),
            ),
            const Spacer(),
            const Divider(height: 8, color: Color(0xFF9AA5B1)),
            MiniPaper.line(
              c,
              'Total',
              s.money(s.price(0) * 10 + s.price(1) * 5),
              strong: true,
              shown: b.at(0.2, 0.3),
            ),
          ],
        ),
      ),
    ),
    put(
      196,
      96,
      110,
      34,
      enter(turn > 0 ? 1 - turn : yes, const MiniBubble('Yes, go ahead')),
    ),
    put(
      70,
      150,
      180,
      28,
      pop(
        b.at(0.82, 0.92),
        const MiniTag('Same prices, now an order', icon: Icons.check_rounded),
      ),
    ),
  ];
}

List<Widget> _orders(BuildContext c, Beat b, SceneShop s) {
  final road = b.at(0.5, 0.86, Curves.easeInOut);
  const stops = [
    (Icons.edit_note_rounded, 'Order taken', 0.06),
    (Icons.inventory_2_rounded, 'Packed', 0.36),
    (Icons.home_rounded, 'Delivered', 0.86),
  ];
  return [
    put(
      14,
      14,
      292,
      44,
      MiniCard(
        child: MiniRow(
          icon: Icons.person_rounded,
          title: '${SceneShop.customer}: ${s.item(0)} × 10',
          end: 'for Friday',
          endColor: AppTheme.textSec(c),
        ),
      ),
    ),
    put(48, 105, 224, 4, MiniBar(b.count(0, 0.5, 0.2, 0.36) + road * 0.5)),
    for (final (i, (icon, label, start)) in stops.indexed) ...[
      put(
        36.0 + i * 112,
        94,
        26,
        26,
        CircleAvatar(
          backgroundColor: b.past(start)
              ? AppTheme.primaryDark
              : AppTheme.dividerStrongC(c),
          child: Icon(icon, size: 15, color: Colors.white),
        ),
      ),
      put(
        4.0 + i * 112,
        126,
        90,
        18,
        words(
          c,
          label,
          align: TextAlign.center,
          color: b.past(start) ? AppTheme.textPri(c) : AppTheme.textTer(c),
        ),
      ),
    ],
    put(
      140 + road * 100,
      66,
      34,
      26,
      Opacity(
        opacity: b.at(0.44, 0.5) * (road >= 1 ? 0 : 1),
        child: Icon(
          Icons.local_shipping_rounded,
          size: 28,
          color: AppTheme.primary(c),
        ),
      ),
    ),
    put(
      60,
      152,
      200,
      28,
      pop(
        b.at(0.88, 0.97),
        const MiniTag('Bill made, stock is right', icon: Icons.check_rounded),
      ),
    ),
  ];
}

List<Widget> _priceLists(BuildContext c, Beat b, SceneShop s) {
  final wholesale = b.past(0.45);
  final price = s.price(0);
  Widget who(String name, String kind, bool on) => MiniCard(
    edge: on ? AppTheme.primary(c) : null,
    child: MiniRow(
      icon: Icons.person_rounded,
      title: name,
      end: kind,
      endColor: AppTheme.textSec(c),
    ),
  );
  return [
    put(14, 18, 150, 38, who('Ravi', 'Walk-in', !wholesale)),
    put(14, 64, 150, 38, who('Metro Store', 'Shop', wholesale)),
    put(72, 67, 32, 32, Finger(tapAt(b, 0.36, 0.5))),
    put(
      180,
      18,
      126,
      118,
      MiniCard(
        child: Column(
          children: [
            const MiniIcon(Icons.shopping_basket_rounded, size: 34),
            const SizedBox(height: 6),
            words(c, s.item(0)),
            const Spacer(),
            words(
              c,
              s.money(price),
              size: wholesale ? 12 : 22,
              weight: FontWeight.w800,
              color: wholesale ? AppTheme.textTer(c) : null,
            ).struck(wholesale),
            if (wholesale)
              pop(
                b.at(0.46, 0.58),
                words(
                  c,
                  s.money(price * 0.9),
                  size: 22,
                  weight: FontWeight.w800,
                  color: AppTheme.success(c),
                ),
              ),
          ],
        ),
      ),
    ),
    put(
      30,
      148,
      260,
      28,
      pop(
        b.at(0.72, 0.84),
        const MiniTag('The right price by itself', icon: Icons.sell_rounded),
      ),
    ),
  ];
}

List<Widget> _recurring(BuildContext c, Beat b, SceneShop s) {
  const months = ['Jan', 'Feb', 'Mar', 'Apr'];
  return [
    put(
      14,
      14,
      292,
      40,
      MiniCard(
        child: MiniRow(
          icon: Icons.person_rounded,
          title: '${SceneShop.customer}: same every month',
          end: s.money(1500),
        ),
      ),
    ),
    for (var i = 0; i < 4; i++) ...[
      put(
        14.0 + i * 74,
        64,
        68,
        22,
        words(
          c,
          '1 ${months[i]}',
          align: TextAlign.center,
          color: b.past(0.12 + i * 0.18)
              ? AppTheme.textPri(c)
              : AppTheme.textTer(c),
        ),
      ),
      put(
        20.0 + i * 74,
        84,
        56,
        62,
        enter(
          b.at(0.12 + i * 0.18, 0.24 + i * 0.18, Curves.easeOutBack),
          MiniPaper(
            children: [
              for (var k = 0; k < 2; k++)
                Container(
                  height: 3,
                  margin: EdgeInsets.only(bottom: 5, right: k * 12.0),
                  color: const Color(0xFFCBD5DC),
                ),
              const Spacer(),
              words(
                c,
                s.money(1500),
                size: 10,
                weight: FontWeight.w800,
                color: MiniPaper.ink,
                align: TextAlign.right,
              ),
            ],
          ),
          from: const Offset(0, -26),
        ),
      ),
    ],
    put(
      50,
      154,
      220,
      26,
      pop(
        b.at(0.86, 0.96),
        const MiniTag('Due today: tap Make', icon: Icons.check_rounded),
      ),
    ),
  ];
}

List<Widget> _tillShifts(BuildContext c, Beat b, SceneShop s) {
  Widget line(String a, String v, double shown, {Color? color}) => Opacity(
    opacity: shown,
    child: Row(
      children: [
        Expanded(child: words(c, a, color: AppTheme.textSec(c))),
        words(c, v, weight: FontWeight.w800, color: color),
      ],
    ),
  );
  return [
    put(
      14,
      16,
      110,
      118,
      MiniCard(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const MiniIcon(Icons.point_of_sale_rounded, size: 42),
            const SizedBox(height: 8),
            words(c, 'Cashier: Asha'),
            words(
              c,
              b.past(0.5) ? 'Going home' : 'Selling',
              size: 11,
              color: AppTheme.textSec(c),
            ),
          ],
        ),
      ),
    ),
    put(
      136,
      16,
      170,
      118,
      MiniCard(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            line('Cash at the start', s.money(2000), b.at(0.04, 0.14)),
            line(
              'Cash sales',
              s.money(b.count(0, 6400, 0.16, 0.46)),
              b.at(0.14, 0.22),
            ),
            Divider(height: 1, color: AppTheme.dividerC(c)),
            line('Should be there', s.money(8400), b.at(0.5, 0.58)),
            line('She counted', s.money(8350), b.at(0.62, 0.7)),
          ],
        ),
      ),
    ),
    put(
      60,
      146,
      200,
      28,
      pop(
        b.at(0.8, 0.9),
        MiniTag(
          '${s.money(50)} is missing',
          color: AppTheme.warning(c),
          icon: Icons.info_rounded,
        ),
      ),
    ),
  ];
}

// -----------------------------------------------------------------------------
// Stock
// -----------------------------------------------------------------------------

List<Widget> _suppliers(BuildContext c, Beat b, SceneShop s) {
  final out = b.at(0.18, 0.4, Curves.easeInOut);
  final back = b.at(0.5, 0.74, Curves.easeInOut);
  final arrived = back >= 1;
  return [
    put(
      14,
      20,
      96,
      96,
      MiniCard(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const MiniIcon(Icons.storefront_rounded, size: 34),
            const SizedBox(height: 6),
            words(c, 'You', align: TextAlign.center),
          ],
        ),
      ),
    ),
    put(
      210,
      20,
      96,
      96,
      MiniCard(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            MiniIcon(
              Icons.warehouse_rounded,
              size: 34,
              color: AppTheme.indigo(c),
            ),
            const SizedBox(height: 6),
            words(c, 'Metro', align: TextAlign.center),
          ],
        ),
      ),
    ),
    put(
      106 + out * 76,
      38,
      34,
      34,
      Opacity(
        opacity: b.at(0.1, 0.18) * (out >= 1 ? 0 : 1),
        child: Icon(
          Icons.description_rounded,
          size: 30,
          color: AppTheme.primary(c),
        ),
      ),
    ),
    put(
      180 - back * 76,
      70,
      34,
      34,
      Opacity(
        opacity: b.at(0.44, 0.5) * (arrived ? 0 : 1),
        child: Icon(
          Icons.inventory_2_rounded,
          size: 30,
          color: AppTheme.warning(c),
        ),
      ),
    ),
    put(
      14,
      130,
      292,
      44,
      MiniCard(
        edge: b.past(0.74) ? AppTheme.success(c) : null,
        child: MiniRow(
          title: s.item(0),
          end: '${b.count(4, 24, 0.74, 0.9).round()} in stock',
          endColor: b.past(0.8) ? AppTheme.success(c) : AppTheme.warning(c),
        ),
      ),
    ),
  ];
}

List<Widget> _barcode(BuildContext c, Beat b, SceneShop s) {
  final sweep = b.t < 0.5 ? math.sin(b.t * 2 * math.pi * 2).abs() : 0.5;
  final found = b.at(0.5, 0.62);
  const bars = [3, 1, 2, 1, 3, 2, 1, 1, 3, 1, 2, 3, 1, 2, 1, 3, 1, 2];
  return [
    put(
      14,
      16,
      140,
      158,
      DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xFF16313A),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Center(
              child: SizedBox(
                height: 62,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final w in bars)
                      Container(
                        width: w.toDouble() * 1.4,
                        margin: const EdgeInsets.only(right: 2.2),
                        color: const Color(0xFF16313A),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
    put(
      22,
      50 + sweep * 86,
      124,
      3,
      ColoredBox(
        color: b.past(0.5) ? AppTheme.successColor : const Color(0xFFE5484D),
      ),
    ),
    put(
      168,
      42,
      138,
      74,
      enter(
        found,
        MiniCard(
          edge: AppTheme.success(c),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MiniRow(title: s.item(0)),
              const Spacer(),
              Row(
                children: [
                  words(
                    c,
                    s.money(s.price(0)),
                    size: 17,
                    weight: FontWeight.w800,
                  ),
                  const Spacer(),
                  words(c, '24 left', size: 11, color: AppTheme.textSec(c)),
                ],
              ),
            ],
          ),
        ),
        from: const Offset(-16, 0),
      ),
    ),
    put(
      168,
      130,
      138,
      32,
      pop(b.at(0.72, 0.82), const MiniButton('Add to bill')),
    ),
  ];
}

List<Widget> _expiry(BuildContext c, Beat b, SceneShop s) {
  final days = b.count(60, 12, 0.08, 0.55).round();
  final soon = days <= 30;
  return [
    put(
      14,
      16,
      292,
      64,
      MiniCard(
        edge: soon ? AppTheme.warning(c) : null,
        child: Column(
          children: [
            MiniRow(
              title: s.item(0),
              end: '$days days left',
              endColor: soon ? AppTheme.warning(c) : AppTheme.success(c),
            ),
            const Spacer(),
            MiniBar(
              days / 60,
              color: soon ? AppTheme.warning(c) : AppTheme.success(c),
            ),
          ],
        ),
      ),
    ),
    put(
      14,
      88,
      292,
      36,
      MiniCard(
        child: MiniRow(
          title: s.item(1),
          end: '8 months left',
          endColor: AppTheme.success(c),
        ),
      ),
    ),
    put(
      40,
      136,
      240,
      40,
      enter(
        b.at(0.6, 0.72, Curves.easeOutBack),
        MiniCard(
          child: MiniRow(
            icon: Icons.notifications_active_rounded,
            color: AppTheme.warning(c),
            title: 'Sell ${s.item(0)} first',
          ),
        ),
        from: const Offset(0, 24),
      ),
    ),
  ];
}

List<Widget> _variants(BuildContext c, Beat b, SceneShop s) {
  const sizes = ['S', 'M', 'L', 'XL'];
  final colours = [
    (const Color(0xFF2F6F9F), 'Blue'),
    (const Color(0xFFB3243B), 'Red'),
    (const Color(0xFF3C7A4B), 'Green'),
  ];
  return [
    put(
      14,
      14,
      292,
      34,
      MiniCard(
        child: MiniRow(
          icon: Icons.checkroom_rounded,
          title: 'Cotton shirt',
          end: '${b.count(0, 12, 0.2, 0.86).round()} made',
          endColor: AppTheme.primaryText(c),
        ),
      ),
    ),
    for (var i = 0; i < 4; i++)
      put(
        76.0 + i * 58,
        54,
        52,
        18,
        words(c, sizes[i], align: TextAlign.center, color: AppTheme.textSec(c)),
      ),
    for (final (r, (colour, name)) in colours.indexed) ...[
      put(
        14,
        82.0 + r * 34,
        58,
        20,
        words(c, name, color: AppTheme.textSec(c)),
      ),
      for (var i = 0; i < 4; i++)
        put(
          76.0 + i * 58,
          76.0 + r * 34,
          52,
          29,
          pop(
            b.at(0.2 + (r * 4 + i) * 0.052, 0.3 + (r * 4 + i) * 0.052),
            DecoratedBox(
              decoration: BoxDecoration(
                color: colour,
                borderRadius: BorderRadius.circular(7),
              ),
              child: const Icon(
                Icons.checkroom_rounded,
                size: 17,
                color: Colors.white,
              ),
            ),
          ),
        ),
    ],
  ];
}

List<Widget> _serials(BuildContext c, Beat b, SceneShop s) {
  const number = '3567 8210 4491 027';
  final typed = (number.length * b.at(0.06, 0.36, Curves.linear)).round();
  return [
    put(
      14,
      16,
      292,
      42,
      MiniCard(
        edge: AppTheme.primary(c),
        child: Row(
          children: [
            const MiniIcon(Icons.pin_rounded),
            const SizedBox(width: 8),
            Expanded(
              child: words(
                c,
                number.substring(0, typed),
                size: 14,
                weight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    ),
    put(
      14,
      68,
      292,
      106,
      enter(
        b.at(0.42, 0.54),
        MiniCard(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              MiniRow(
                icon: Icons.smartphone_rounded,
                title: s.item(0),
                end: 'this piece',
              ),
              Opacity(
                opacity: b.at(0.56, 0.66),
                child: MiniRow(
                  icon: Icons.receipt_long_rounded,
                  color: AppTheme.info(c),
                  title: 'Sold',
                  end: '12 March',
                ),
              ),
              Opacity(
                opacity: b.at(0.68, 0.78),
                child: MiniRow(
                  icon: Icons.verified_rounded,
                  color: AppTheme.success(c),
                  title: 'Warranty',
                  end: '7 months left',
                  endColor: AppTheme.success(c),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  ];
}

List<Widget> _locations(BuildContext c, Beat b, SceneShop s) {
  final way = b.at(0.28, 0.62, Curves.easeInOut);
  final there = b.past(0.62);
  Widget place(IconData icon, String name, int count, bool lit) => MiniCard(
    edge: lit ? AppTheme.success(c) : null,
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        MiniIcon(icon, size: 34),
        const SizedBox(height: 6),
        words(c, name),
        words(c, '$count', size: 22, weight: FontWeight.w800),
      ],
    ),
  );
  return [
    put(
      14,
      16,
      100,
      118,
      place(Icons.warehouse_rounded, 'Godown', b.past(0.3) ? 30 : 40, false),
    ),
    put(
      206,
      16,
      100,
      118,
      place(Icons.storefront_rounded, 'Shop', there ? 22 : 12, there),
    ),
    put(
      110 + way * 66,
      54,
      34,
      34,
      Opacity(
        opacity: b.at(0.2, 0.28) * (way >= 1 ? 0 : 1),
        child: Icon(
          Icons.inventory_2_rounded,
          size: 30,
          color: AppTheme.warning(c),
        ),
      ),
    ),
    put(
      40,
      148,
      240,
      28,
      pop(
        b.at(0.74, 0.86),
        MiniTag('10 ${s.item(0)} moved', icon: Icons.check_rounded),
      ),
    ),
  ];
}

List<Widget> _wastage(BuildContext c, Beat b, SceneShop s) {
  final gone = b.past(0.46);
  return [
    put(
      14,
      16,
      292,
      44,
      MiniCard(
        child: MiniRow(
          title: s.item(0),
          end: '${gone ? 22 : 24} in stock',
          endColor: gone ? AppTheme.textPri(c) : AppTheme.textSec(c),
        ),
      ),
    ),
    for (final (i, reason) in ['Broken', 'Out of date', 'Lost'].indexed)
      put(
        14.0 + i * 98,
        70,
        94,
        32,
        MiniButton(
          reason,
          quiet: !(i == 0 && b.past(0.2)),
          color: AppTheme.dangerColor,
        ),
      ),
    put(45, 70, 32, 32, Finger(tapAt(b, 0.12, 0.26))),
    put(
      14,
      112,
      292,
      62,
      enter(
        b.at(0.5, 0.62),
        MiniCard(
          child: Row(
            children: [
              MiniIcon(
                Icons.broken_image_rounded,
                color: AppTheme.danger(c),
                size: 30,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: words(
                  c,
                  '2 broken this week',
                  color: AppTheme.textSec(c),
                ),
              ),
              words(
                c,
                '- ${s.money(b.count(0, s.price(0) * 2, 0.6, 0.8))}',
                size: 17,
                weight: FontWeight.w800,
                color: AppTheme.danger(c),
              ),
            ],
          ),
        ),
      ),
    ),
  ];
}

List<Widget> _counting(BuildContext c, Beat b, SceneShop s) {
  final counted = b.count(0, 22, 0.08, 0.46).round();
  final fixed = b.past(0.78);
  Widget side(String title, String number, Color? color) => MiniCard(
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        words(c, title, color: AppTheme.textSec(c)),
        words(c, number, size: 26, weight: FontWeight.w800, color: color),
      ],
    ),
  );
  return [
    put(
      14,
      14,
      292,
      32,
      words(
        c,
        s.item(0),
        size: 14,
        weight: FontWeight.w800,
        align: TextAlign.center,
      ),
    ),
    put(14, 40, 142, 74, side('The app says', fixed ? '22' : '24', null)),
    put(
      164,
      40,
      142,
      74,
      side(
        'You counted',
        '$counted',
        counted == 22 && !fixed ? AppTheme.warning(c) : null,
      ),
    ),
    put(
      60,
      130,
      200,
      36,
      fixed
          ? pop(
              b.at(0.78, 0.9),
              const MiniTag('Now it matches', icon: Icons.check_rounded),
            )
          : Opacity(
              opacity: b.at(0.5, 0.6),
              child: MiniButton('Put it right', press: tapAt(b, 0.64, 0.78)),
            ),
    ),
  ];
}

List<Widget> _reserve(BuildContext c, Beat b, SceneShop s) {
  final kept = b.at(0.24, 0.38, Curves.easeOutBack);
  return [
    put(
      40,
      16,
      132,
      112,
      MiniCard(
        edge: b.past(0.3) ? AppTheme.violet(c) : null,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const MiniIcon(Icons.inventory_2_rounded, size: 42),
            const SizedBox(height: 8),
            words(c, s.item(0)),
            words(c, s.money(s.price(0)), size: 11, color: AppTheme.textSec(c)),
          ],
        ),
      ),
    ),
    put(
      184,
      34,
      112,
      28,
      pop(
        kept,
        MiniTag(
          'For ${SceneShop.customer}',
          color: AppTheme.violet(c),
          icon: Icons.lock_rounded,
        ),
      ),
    ),
    put(
      184,
      74,
      112,
      34,
      Opacity(
        opacity: b.past(0.5) ? 0.45 : 1,
        child: MiniButton('Sell', press: tapAt(b, 0.5, 0.64)),
      ),
    ),
    put(224, 74, 32, 34, Finger(tapAt(b, 0.5, 0.64))),
    put(
      30,
      142,
      260,
      30,
      pop(
        b.at(0.66, 0.78),
        const MiniTag('Nobody else can sell it', icon: Icons.check_rounded),
      ),
    ),
  ];
}

List<Widget> _approvals(BuildContext c, Beat b, SceneShop s) {
  final yes = b.past(0.62);
  return [
    put(
      14,
      16,
      220,
      40,
      enter(
        b.at(0.06, 0.18),
        MiniBubble('Asha: I need 10 ${s.item(0)}'),
        from: const Offset(-16, 0),
      ),
    ),
    put(
      70,
      68,
      236,
      76,
      enter(
        b.at(0.26, 0.38),
        MiniCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              words(c, 'Shall we get it?', align: TextAlign.center),
              const SizedBox(height: 6),
              Expanded(
                child: Row(
                  children: [
                    const Expanded(child: MiniButton('No', quiet: true)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: MiniButton('Yes', press: tapAt(b, 0.5, 0.62)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
    put(
      40,
      152,
      240,
      26,
      pop(
        yes ? b.at(0.66, 0.78) : 0,
        const MiniTag('You said yes, 10:42', icon: Icons.check_rounded),
      ),
    ),
  ];
}

// -----------------------------------------------------------------------------
// Work
// -----------------------------------------------------------------------------

List<Widget> _repairs(BuildContext c, Beat b, SceneShop s) {
  final ready = b.past(0.72);
  final turning = b.t > 0.28 && !ready ? math.sin(b.t * 40) * 0.3 : 0.0;
  return [
    put(
      14,
      16,
      104,
      158,
      MiniCard(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              ready ? Icons.smartphone_rounded : Icons.broken_image_rounded,
              size: 56,
              color: ready ? AppTheme.success(c) : AppTheme.danger(c),
            ),
            const SizedBox(height: 8),
            Transform.rotate(
              angle: turning,
              child: Icon(
                ready ? Icons.check_circle_rounded : Icons.build_rounded,
                size: 24,
                color: ready ? AppTheme.success(c) : AppTheme.textSec(c),
              ),
            ),
          ],
        ),
      ),
    ),
    put(
      130,
      16,
      176,
      112,
      MiniCard(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            const MiniRow(
              icon: Icons.person_rounded,
              title: '${SceneShop.customer}\'s phone',
            ),
            Opacity(
              opacity: b.at(0.32, 0.42),
              child: MiniRow(title: 'New screen', end: s.money(1800)),
            ),
            Opacity(
              opacity: b.at(0.48, 0.58),
              child: MiniRow(
                icon: Icons.build_rounded,
                title: 'Work',
                end: s.money(300),
              ),
            ),
          ],
        ),
      ),
    ),
    put(
      130,
      138,
      176,
      36,
      ready
          ? pop(
              b.at(0.72, 0.84),
              MiniTag('Ready, ${s.money(2100)}', icon: Icons.check_rounded),
            )
          : Center(
              child: words(c, 'Being repaired', color: AppTheme.textSec(c)),
            ),
    ),
  ];
}

List<Widget> _manufacturing(BuildContext c, Beat b, SceneShop s) {
  final mix = b.at(0.2, 0.5, Curves.easeInOut);
  final done = b.at(0.56, 0.7, Curves.easeOutBack);
  const parts = [
    (Icons.grain_rounded, 'Flour', 20, 15),
    (Icons.water_drop_rounded, 'Oil', 8, 6),
    (Icons.egg_rounded, 'Eggs', 60, 40),
  ];
  return [
    for (final (i, (icon, name, from, to)) in parts.indexed) ...[
      put(
        14,
        16.0 + i * 54,
        108,
        46,
        MiniCard(
          child: MiniRow(
            icon: icon,
            title: name,
            end: '${b.count(from, to, 0.3, 0.55).round()}',
          ),
        ),
      ),
      put(
        118 + mix * 34,
        28 + i * 54 + (78 - (28 + i * 54)) * mix,
        20,
        20,
        Opacity(
          opacity: mix > 0 && mix < 1 ? 1 : 0,
          child: MiniIcon(icon, size: 20),
        ),
      ),
    ],
    put(
      152,
      70,
      34,
      34,
      Transform.rotate(
        angle: b.at(0.3, 0.6, Curves.linear) * math.pi * 2,
        child: Icon(
          Icons.settings_rounded,
          size: 34,
          color: AppTheme.textTer(c),
        ),
      ),
    ),
    put(
      200,
      36,
      106,
      102,
      pop(
        done,
        MiniCard(
          edge: AppTheme.success(c),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              MiniIcon(Icons.cake_rounded, size: 38, color: AppTheme.pinkColor),
              const SizedBox(height: 6),
              words(c, 'Cake'),
              words(
                c,
                '+ ${b.count(0, 10, 0.64, 0.84).round()}',
                size: 20,
                weight: FontWeight.w800,
                color: AppTheme.success(c),
              ),
            ],
          ),
        ),
      ),
    ),
  ];
}

List<Widget> _jobWork(BuildContext c, Beat b, SceneShop s) {
  final out = b.at(0.1, 0.36, Curves.easeInOut);
  final back = b.at(0.56, 0.82, Curves.easeInOut);
  return [
    put(
      14,
      18,
      92,
      92,
      const MiniCard(
        child: Center(child: MiniIcon(Icons.storefront_rounded, size: 44)),
      ),
    ),
    put(
      214,
      18,
      92,
      92,
      MiniCard(
        child: Center(
          child: MiniIcon(
            Icons.content_cut_rounded,
            size: 44,
            color: AppTheme.violet(c),
          ),
        ),
      ),
    ),
    put(
      102 + out * 84,
      32,
      32,
      32,
      Opacity(
        opacity: out > 0 && out < 1 ? 1 : 0,
        child: Icon(Icons.layers_rounded, size: 28, color: AppTheme.info(c)),
      ),
    ),
    put(
      186 - back * 84,
      66,
      32,
      32,
      Opacity(
        opacity: back > 0 && back < 1 ? 1 : 0,
        child: Icon(
          Icons.checkroom_rounded,
          size: 30,
          color: AppTheme.success(c),
        ),
      ),
    ),
    put(
      14,
      124,
      292,
      50,
      MiniCard(
        edge: b.past(0.82) ? AppTheme.success(c) : null,
        child: MiniRow(
          icon: b.past(0.82) ? Icons.checkroom_rounded : Icons.layers_rounded,
          title: b.past(0.82)
              ? '10 shirts came back'
              : b.past(0.36)
              ? 'With Raju tailor'
              : 'Cloth in the shop',
          end: b.past(0.82) ? 'Done' : '20 metres',
          endColor: b.past(0.82) ? AppTheme.success(c) : AppTheme.textSec(c),
        ),
      ),
    ),
  ];
}

// -----------------------------------------------------------------------------
// Money
// -----------------------------------------------------------------------------

List<Widget> _profit(BuildContext c, Beat b, SceneShop s) {
  final rows = [
    ('Sold', 8000, AppTheme.primary(c), 0.04),
    ('Cost of the goods', 6100, AppTheme.textTer(c), 0.24),
    ('Rent and others', 600, AppTheme.textTer(c), 0.42),
  ];
  return [
    for (final (i, (label, value, color, start)) in rows.indexed)
      put(
        14,
        14.0 + i * 37,
        292,
        34,
        Opacity(
          opacity: b.at(start, start + 0.08),
          child: Column(
            children: [
              Row(
                children: [
                  words(c, label, color: AppTheme.textSec(c)),
                  const Spacer(),
                  words(
                    c,
                    '${i == 0 ? '' : '- '}${s.money(value)}',
                    weight: FontWeight.w800,
                  ),
                ],
              ),
              const SizedBox(height: 4),
              MiniBar(
                value / 8000 * b.at(start, start + 0.18),
                color: color,
                height: 9,
              ),
            ],
          ),
        ),
      ),
    put(
      14,
      128,
      292,
      48,
      enter(
        b.at(0.62, 0.74),
        MiniCard(
          color: Color.alphaBlend(
            AppTheme.success(c).withValues(alpha: 0.16),
            AppTheme.surface(c),
          ),
          edge: AppTheme.success(c),
          child: Row(
            children: [
              words(c, 'You kept', size: 13),
              const Spacer(),
              words(
                c,
                s.money(b.count(0, 1300, 0.68, 0.9)),
                size: 21,
                weight: FontWeight.w800,
                color: AppTheme.success(c),
              ),
            ],
          ),
        ),
      ),
    ),
  ];
}

List<Widget> _expenses(BuildContext c, Beat b, SceneShop s) {
  const rows = [
    (Icons.home_work_rounded, 'Shop rent', 12000, 0.06),
    (Icons.lightbulb_rounded, 'Light bill', 2300, 0.24),
    (Icons.badge_rounded, 'Asha\'s salary', 9000, 0.42),
  ];
  var total = 0.0;
  for (final (_, _, value, start) in rows) {
    total += value * b.at(start + 0.04, start + 0.16);
  }
  return [
    for (final (i, (icon, label, value, start)) in rows.indexed)
      put(
        14,
        12.0 + i * 40,
        292,
        36,
        enter(
          b.at(start, start + 0.12),
          MiniCard(
            child: MiniRow(
              icon: icon,
              color: AppTheme.violet(c),
              title: label,
              end: s.money(value),
            ),
          ),
          from: const Offset(0, -16),
        ),
      ),
    put(
      14,
      138,
      292,
      36,
      Row(
        children: [
          words(c, 'Spent this month', size: 13, color: AppTheme.textSec(c)),
          const Spacer(),
          words(c, s.money(total), size: 21, weight: FontWeight.w800),
        ],
      ),
    ),
  ];
}

List<Widget> _planning(BuildContext c, Beat b, SceneShop s) => [
  put(
    14,
    14,
    292,
    112,
    MiniCard(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
      child: CustomPaint(
        painter: _LinePainter(
          past: b.at(0.04, 0.42, Curves.easeInOut),
          future: b.at(0.44, 0.7, Curves.easeInOut),
          ink: AppTheme.primary(c),
          soon: AppTheme.warning(c),
          quiet: AppTheme.dividerC(c),
        ),
        child: Align(
          alignment: Alignment.bottomRight,
          child: Opacity(
            opacity: b.at(0.5, 0.6),
            child: words(
              c,
              'Next month',
              size: 10.5,
              color: AppTheme.textSec(c),
            ),
          ),
        ),
      ),
    ),
  ),
  put(
    14,
    136,
    292,
    40,
    enter(
      b.at(0.74, 0.86),
      MiniCard(
        child: MiniRow(
          icon: Icons.shopping_cart_rounded,
          color: AppTheme.warning(c),
          title: 'Buy 40 ${s.item(0)}',
          end: 'by Friday',
          endColor: AppTheme.warning(c),
        ),
      ),
    ),
  ),
];

List<Widget> _commission(BuildContext c, Beat b, SceneShop s) {
  const people = [
    ('Asha', 48000, 0.08),
    ('Imran', 36000, 0.24),
    ('Lata', 21000, 0.4),
  ];
  return [
    for (final (i, (name, sold, start)) in people.indexed)
      put(
        14,
        12.0 + i * 46,
        292,
        42,
        MiniCard(
          child: Row(
            children: [
              CircleAvatar(
                radius: 12,
                backgroundColor: [
                  AppTheme.primaryDark,
                  AppTheme.violetColor,
                  AppTheme.indigoColor,
                ][i],
                child: words(c, name[0], color: Colors.white),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    words(c, name),
                    const SizedBox(height: 3),
                    MiniBar(sold / 48000 * b.at(start, start + 0.3), height: 5),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              SizedBox(
                width: 64,
                child: words(
                  c,
                  s.money(b.count(0, sold * 0.02, start, start + 0.3)),
                  size: 14,
                  weight: FontWeight.w800,
                  align: TextAlign.right,
                  color: AppTheme.success(c),
                ),
              ),
            ],
          ),
        ),
      ),
    put(
      40,
      152,
      240,
      28,
      pop(b.at(0.78, 0.9), const MiniTag('2% of what each one sold')),
    ),
  ];
}

/// A line of sales so far, and dots for what is likely to come.
class _LinePainter extends CustomPainter {
  const _LinePainter({
    required this.past,
    required this.future,
    required this.ink,
    required this.soon,
    required this.quiet,
  });

  final double past;
  final double future;
  final Color ink;
  final Color soon;
  final Color quiet;

  static const _points = [0.7, 0.55, 0.62, 0.42, 0.5, 0.32];
  static const _next = [0.32, 0.22, 0.26, 0.1];

  @override
  void paint(Canvas canvas, Size size) {
    final h = size.height - 14;
    for (var i = 0; i < 3; i++) {
      final y = h * (i + 1) / 3;
      canvas.drawLine(
        Offset(0, y),
        Offset(size.width, y),
        Paint()..color = quiet,
      );
    }
    final half = size.width * 0.62;
    Path line(List<double> ys, double x0, double x1) {
      final path = Path()..moveTo(x0, ys.first * h);
      for (var i = 1; i < ys.length; i++) {
        path.lineTo(x0 + (x1 - x0) * i / (ys.length - 1), ys[i] * h);
      }
      return path;
    }

    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (final m in line(_points, 0, half).computeMetrics()) {
      canvas.drawPath(m.extractPath(0, m.length * past), pen..color = ink);
    }
    for (final m in line(_next, half, size.width).computeMetrics()) {
      for (var d = 0.0; d < m.length * future; d += 9) {
        canvas.drawPath(
          m.extractPath(d, math.min(d + 3, m.length * future)),
          pen..color = soon,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_LinePainter old) =>
      old.past != past || old.future != future || old.ink != ink;
}

extension on Text {
  /// With a line through it, for an old price.
  Text struck(bool on) => on
      ? Text(
          data!,
          maxLines: maxLines,
          overflow: overflow,
          textAlign: textAlign,
          style: style!.copyWith(decoration: TextDecoration.lineThrough),
        )
      : this;
}
