import '../config/routes.dart';
import '../models/delivery.dart';
import '../models/goods_draft.dart';
import '../models/goods_in.dart';

/// Something about goods that is waiting for this person, in words, with where to
/// go for it.
class GoodsToDo {
  const GoodsToDo({
    required this.name,
    required this.words,
    required this.button,
    required this.route,
    this.arguments,
    this.urgent = false,
  });

  /// Who brought them, for the letter in front.
  final String name;

  /// "Sharma, 23 things. Not in stock yet."
  final String words;

  /// "Go on"
  final String button;
  final String route;
  final Object? arguments;

  /// Goods that could not go in: the stock is wrong until somebody looks.
  final bool urgent;
}

/// All of it, what matters most first: goods that could not go in, a list that was
/// left in the middle, and prices that a helper left open.
List<GoodsToDo> goodsToDo({
  List<({GoodsIn goods, String error})> waiting = const [],
  List<GoodsDraft> drafts = const [],
  List<Delivery> toFinish = const [],
}) {
  String who(String name) => name.isEmpty ? 'A delivery' : name;
  String things(int n) => n == 1 ? '1 thing' : '$n things';
  return [
    for (final one in waiting)
      if (one.error.isNotEmpty)
        GoodsToDo(
          name: one.goods.vendorName,
          words:
              '${who(one.goods.vendorName)}, ${things(one.goods.things)}. They '
              'could not go in.',
          button: 'Look',
          route: AppRoutes.goodsCame,
          urgent: true,
        ),
    for (final draft in drafts)
      if (draft.things > 0)
        GoodsToDo(
          name: draft.vendorName,
          words:
              '${who(draft.vendorName)}, ${things(draft.things)}. Not in stock '
              'yet.',
          button: 'Go on',
          route: AppRoutes.goodsIn,
          arguments: GoodsInStart(draftId: draft.id),
        ),
    for (final delivery in toFinish)
      if (delivery.isOpen)
        GoodsToDo(
          name: delivery.vendorName,
          words: delivery.pricesLeft
              ? '${delivery.byName.isEmpty ? 'Somebody' : delivery.byName} put '
                    'in goods'
                    '${delivery.vendorName.isEmpty ? '' : ' from ${delivery.vendorName}'}.'
              : '${who(delivery.vendorName)}, ${things(delivery.things)}. '
                    'Something is left to do.',
          button: delivery.pricesLeft ? 'Write the prices' : 'Finish it',
          route: AppRoutes.goodsIn,
          arguments: GoodsInStart(deliveryId: delivery.id),
        ),
  ];
}
