import '../config/feature_visibility.dart';
import 'guide.dart';
import 'guide_book.dart';

/// Something that happens in a shop, to be tapped instead of said.
class Choice {
  const Choice(this.say, this.topicId);

  final Say say;
  final String topicId;

  Topic get topic => GuideBook.byId(topicId)!;
}

/// What Chiku offers under "What happened?".
abstract final class Choices {
  static const _everyDay = [
    Choice(Say('New goods came', 'Naya maal aaya'), 'stockIn'),
    Choice(Say('I want to make a bill', 'Bill banana hai'), 'createInvoice'),
    Choice(Say('Customer gives it back', 'Grahak ne wapas kiya'), 'returns'),
    Choice(Say('Take now, pay later', 'Udhaar dena hai'), 'sellOnCredit'),
    Choice(Say('The number is wrong', 'Ginti galat hai'), 'adjust'),
    Choice(Say('Something broke', 'Kuch toot gaya'), 'damage'),
    Choice(Say('Somebody pays me', 'Udhaar wapas aaya'), 'takeMoney'),
    Choice(Say('I need to buy goods', 'Maal mangwana hai'), 'purchaseOrders'),
    Choice(Say('Add a helper', 'Naya helper jodna'), 'userManagement'),
    Choice(Say('Send to my godown', 'Godown bhejna hai'), 'transfer'),
    Choice(Say('Change prices', 'Daam badalne hain'), 'changePrices'),
    Choice(Say('Close the day', 'Din band karna hai'), 'closeDay'),
    Choice(Say('Where is it kept?', 'Kahan rakha hai?'), 'whereIsIt'),
    Choice(Say('What runs low?', 'Kya khatam ho raha hai?'), 'lowStock'),
  ];

  /// What a shop with nothing in it needs first.
  static const _firstDay = [
    Choice(Say('Add my products', 'Mera saamaan jodna'), 'firstProducts'),
    Choice(
      Say('Fit the app to my shop', 'App meri dukaan jaisa banana hai'),
      'features.setup',
    ),
    Choice(Say('Make my first bill', 'Pehla bill banana hai'), 'createInvoice'),
    Choice(
      Say('My shop name on bills', 'Bill par dukaan ka naam'),
      'billing.businessProfile',
    ),
    Choice(Say('New goods came', 'Naya maal aaya'), 'stockIn'),
    Choice(Say('Add a helper', 'Naya helper jodna'), 'userManagement'),
  ];

  static const _oldNames = Choice(
    Say('Where is "Stock In" now?', '"Stock In" kahan gaya?'),
    'answer.names',
  );

  /// Up to six, for this person and this shop. [page] is the topic of the page that
  /// is open; the shop is [empty] while it has only a few products. What is done, a
  /// first bill or the name on it, is not offered as new again. Somebody who
  /// [knewOldNames] may look for a page that is called something else by now.
  static List<Choice> now(
    FeatureVisibility vis, {
    required bool empty,
    bool namedOnBills = true,
    bool hasBills = true,
    bool knewOldNames = false,
    Topic? page,
  }) {
    bool may(Choice choice) => GuideBook.whyNot(choice.topic, vis) == null;
    bool isNews(Choice choice) => switch (choice.topicId) {
      'billing.businessProfile' => !namedOnBills,
      'createInvoice' => empty && !hasBills,
      _ => empty,
    };
    final offered = [..._firstDay.where(isNews), ..._everyDay];
    final seen = <String>{};
    final open = [
      for (final choice in offered)
        if (may(choice) && seen.add(choice.topicId)) choice,
    ];
    final ofPage = [
      if (page != null && page.isPage)
        Choice(
          Say('What is "${page.name}"?', '"${page.name}" kya hai?'),
          page.id,
        ),
      ...open.where((c) => c.topicId != page?.id),
    ];
    return [...ofPage.take(knewOldNames ? 5 : 6), if (knewOldNames) _oldNames];
  }
}
