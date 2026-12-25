import 'feature_map.dart';
import 'permissions.dart';
import 'report_groups.dart';

/// What a [BusinessNeed] is, told to somebody who has never seen it: one line
/// on what it does, how it is used, and which screen to open first.
///
/// A new owner does not know what the app has. The setup talk, the page with
/// everything the app can do, and Nova all explain a need from here, so they
/// never say three different things about it.
class NeedGuide {
  const NeedGuide({
    required this.what,
    required this.steps,
    required this.opens,
    this.words = const [],
  });

  /// One or two short sentences: what it does for the shop.
  final String what;

  /// How it is used, in order. Two or three, a few words each.
  final List<String> steps;

  /// The [FeatureMap] feature to open first.
  final String opens;

  /// What people call it, beyond its title: "udhaar", "khata". Lower case.
  final List<String> words;

  static const Map<String, NeedGuide> all = {
    // ---------------------------------------------------------------- selling
    'billing': NeedGuide(
      what:
          'Make a bill in a few taps. Print it, or send it on WhatsApp. Your '
          'stock goes down by itself.',
      steps: ['Pick the items', 'Take the money', 'Print or send the bill'],
      opens: 'invoices',
      words: [
        'bill', 'bills', 'billing', 'invoice', 'invoices', 'bil', //
        'day book', 'daily cash',
      ],
    ),
    'counter': NeedGuide(
      what:
          'One fast screen for people standing in front of you. Tap the items, '
          'take cash or UPI, done.',
      steps: ['Tap or scan the items', 'Take cash or UPI', 'Next customer'],
      opens: 'fastPos',
      words: [
        'counter', 'pos', 'fast pos', 'point of sale', 'checkout', //
        'walk in', 'dukaan', 'galla',
      ],
    ),
    'credit': NeedGuide(
      what:
          'The app remembers who has to pay you and how much. Set a limit for '
          'each customer, and send a reminder on WhatsApp.',
      steps: [
        'Sell now, pay later',
        'See who owes what',
        'Send a reminder on WhatsApp',
      ],
      opens: 'aging',
      words: [
        'credit', 'udhaar', 'udhar', 'khata', 'pay later', 'baaki', //
        'credit control', 'उधार', 'खाता',
      ],
    ),
    'gst': NeedGuide(
      what:
          'GST is worked out on every bill. At the end of the month you get '
          'the totals for your return.',
      steps: [
        'Set the GST rate once',
        'It is added on every bill',
        'See the month\'s GST in one page',
      ],
      opens: 'taxSummary',
      words: ['gst', 'tax', 'जीएसटी'],
    ),
    'quotes': NeedGuide(
      what:
          'Write down a price for a customer first. When they say yes, it '
          'becomes an order with one tap.',
      steps: [
        'Write the prices',
        'Tell the customer',
        'They agree: make it an order',
      ],
      opens: 'quotations',
      words: [
        'quotation', 'quotations', 'quote', 'quotes', 'estimate', //
        'estimates',
      ],
    ),
    'orders': NeedGuide(
      what:
          'Write down an order today and send the goods later. You always see '
          'what still has to go out.',
      steps: [
        'Take the order',
        'Pack the goods',
        'Send them and make the bill',
      ],
      opens: 'salesOrders',
      words: [
        'order', 'orders', 'sales order', 'sales orders', 'delivery', //
        'deliveries', 'deliver', 'home delivery', 'डिलीवरी',
      ],
    ),
    'price_lists': NeedGuide(
      what:
          'Give some customers their own prices. The right price comes on the '
          'bill by itself.',
      steps: [
        'Make a list, like Wholesale',
        'Put customers on it',
        'Their price comes by itself',
      ],
      opens: 'priceLists',
      words: [
        'price list', 'price lists', 'special price', 'special prices', //
        'customer prices', 'wholesale price', 'wholesale prices',
        'different prices',
      ],
    ),
    'recurring': NeedGuide(
      what:
          'For customers who pay the same every month. Write the bill once. '
          'When it is due again, one tap makes it.',
      steps: ['Write the bill once', 'Choose the day', 'On that day, tap Make'],
      opens: 'recurringInvoices',
      words: [
        'recurring', 'repeat bill', 'repeat bills', 'monthly bill', //
        'monthly bills', 'subscription', 'every month',
      ],
    ),
    'till_shifts': NeedGuide(
      what:
          'Count the cash drawer when a cashier starts and when they stop. The '
          'app says if money is missing.',
      steps: [
        'Count the cash at the start',
        'Sell all day',
        'Count again and compare',
      ],
      opens: 'registerSessions',
      words: [
        'shift', 'shifts', 'cashier', 'cashiers', 'cash drawer', //
        'register', 'till',
      ],
    ),
    // ------------------------------------------------------------------ stock
    'suppliers': NeedGuide(
      what:
          'Keep your suppliers and their phone numbers. Send an order, and tick '
          'what arrived.',
      steps: [
        'Choose what to buy',
        'Send the order',
        'Tick what arrived: stock goes up',
      ],
      opens: 'purchaseOrders',
      words: [
        'supplier', 'suppliers', 'vendor', 'vendors', 'purchase order', //
        'purchase orders', 'distributor', 'party',
      ],
    ),
    'barcode': NeedGuide(
      what:
          'Point your phone at a barcode to find a product or put it on a '
          'bill. No barcode on it? Print one.',
      steps: [
        'Point the phone at it',
        'The product opens',
        'Print labels for loose items',
      ],
      opens: 'barcodeScanner',
      words: [
        'barcode', 'barcodes', 'scan', 'scanner', 'scanning', 'label', //
        'labels', 'qr',
      ],
    ),
    'expiry': NeedGuide(
      what:
          'The app tells you before something goes out of date, so you can sell '
          'it first.',
      steps: [
        'Write the date when stock comes',
        'Get a warning in time',
        'Sell the old stock first',
      ],
      // Where the dates are written. What is about to expire is one tap on.
      opens: 'batchTracking',
      words: [
        'expiry', 'expire', 'expires', 'expiry date', 'expiry dates', //
        'batch', 'batches', 'date nikal',
      ],
    ),
    'variants': NeedGuide(
      what:
          'One shirt in five sizes and three colours is fifteen products. Make '
          'all of them in one go.',
      steps: [
        'Write the name once',
        'Write the sizes and colours',
        'All of them are added',
      ],
      opens: 'variantGenerator',
      words: [
        'size', 'sizes', 'colour', 'colours', 'color', 'colors', //
        'variant', 'variants',
      ],
    ),
    'serials': NeedGuide(
      what:
          'Keep the number of each piece, like the IMEI of a phone. When one '
          'comes back, look it up: when it was sold, and if it is still in '
          'warranty.',
      steps: [
        'Write the numbers when stock comes',
        'Mark a piece when you sell it',
        'Look up the warranty any time',
      ],
      opens: 'serials',
      words: [
        'serial', 'serials', 'serial number', 'serial numbers', 'imei', //
        'warranty', 'guarantee',
      ],
    ),
    'locations': NeedGuide(
      what:
          'See how much is in the shop and how much is in the godown. The app '
          'says what is nearly finished in one and lies in the other.',
      steps: [
        'Name your places',
        'See each morning what to bring',
        'Send the list, or pack a parcel',
      ],
      opens: 'transfer',
      words: [
        'godown', 'godowns', 'branch', 'branches', 'more than one place', //
        'warehouse', 'warehouses', 'transfer', 'transfers', 'गोदाम',
      ],
    ),
    'wastage': NeedGuide(
      what:
          'Write down what broke or went bad. Your stock stays right, and you '
          'see what it cost you.',
      steps: [
        'Pick the item',
        'Say how many and why',
        'See the loss each month',
      ],
      opens: 'damage',
      words: [
        'damage', 'damaged', 'waste', 'wastage', 'wasted', 'spoiled', //
        'broken', 'breakage', 'kharab',
      ],
    ),
    'counting': NeedGuide(
      what:
          'Count what is on the shelf and the app shows where the number is '
          'wrong. One tap puts it right.',
      steps: [
        'Count a shelf',
        'See what does not match',
        'Fix all of it at once',
      ],
      opens: 'stockTake',
      words: [
        'stock count', 'stock take', 'stock taking', 'counting', //
        'count stock', 'physical count', 'ginti',
      ],
    ),
    'reserve': NeedGuide(
      what:
          'Somebody wants it, but takes it later. Tie it up with their name on '
          'it, and nobody else is sold it by mistake.',
      steps: [
        'Write whose it is, and till when',
        'Write down money they give now',
        'They come: one tap makes the bill',
      ],
      opens: 'hold',
      words: [
        'hold', 'holds', 'hold stock', 'keep aside', 'reserve', //
        'reserved', 'booking', 'advance booking', 'layaway', 'name slip',
        'keep for someone', 'alag rakhna',
      ],
    ),
    'approvals': NeedGuide(
      what:
          'Your staff ask for stock in the app. You say yes or no, and it is '
          'written down.',
      steps: ['Staff ask', 'You say yes or no', 'After a yes, order it'],
      opens: 'requisitions',
      words: [
        'approval', 'approvals', 'approve', 'stock request', //
        'stock requests', 'requisition', 'requisitions', 'indent',
      ],
    ),
    // ------------------------------------------------------------------- work
    'repairs': NeedGuide(
      what:
          'Book in a phone or a machine, write what is wrong, and add the parts '
          'and the work. You see what to charge.',
      steps: [
        'Take the item in',
        'Add parts and work done',
        'Give it back and charge for it',
      ],
      opens: 'serviceJobs',
      words: [
        'repair', 'repairs', 'repairing', 'service job', 'service jobs', //
        'servicing', 'मरम्मत',
      ],
    ),
    'manufacturing': NeedGuide(
      what:
          'Say what goes into a product. When you make ten, the raw material '
          'goes down and the finished goods go up.',
      steps: [
        'Write the recipe once',
        'Say how many you made',
        'Both stocks are right',
      ],
      opens: 'boms',
      words: [
        'manufacture', 'manufacturing', 'production', 'recipe', 'recipes', //
        'raw material', 'raw materials', 'bill of materials', 'bom',
      ],
    ),
    'job_work': NeedGuide(
      what:
          'Send cloth to the tailor and get shirts back. You know what is with '
          'whom, and what came back.',
      steps: [
        'Send the material out',
        'See who has what',
        'Take the finished goods in',
      ],
      opens: 'jobWork',
      words: [
        'job work',
        'jobwork',
        'outside work',
        'outside workers',
        'karigar',
      ],
    ),
    // ------------------------------------------------------------------ money
    'profit': NeedGuide(
      what:
          'See what you really kept after the cost of the goods. And see what '
          'has been lying on the shelf for months.',
      steps: [
        'Sell as you always do',
        'Open Profit and loss',
        'See what does not sell',
      ],
      opens: 'profitLoss',
      words: [
        'profit', 'loss', 'margin', 'munafa', 'slow stock', 'dead stock', //
        'मुनाफा',
      ],
    ),
    'expenses': NeedGuide(
      what:
          'Write down rent, light bill and salaries. The day book shows all '
          'money that came in and went out.',
      steps: [
        'Add rent or salary',
        'See the day\'s cash',
        'Profit counts it too',
      ],
      opens: 'expenses',
      words: [
        'expense', 'expenses', 'rent', 'salary', 'salaries', 'kharcha', //
        'खर्चा',
      ],
    ),
    'planning': NeedGuide(
      what:
          'See what you will need next month, your best sellers, and if you '
          'are inside your budget.',
      steps: [
        'See what will run out',
        'See your best sellers',
        'Set a budget for the month',
      ],
      opens: 'stockForecast',
      words: [
        'forecast', 'forecasts', 'future sales', 'budget', 'budgets', //
        'planning', 'best sellers', 'analysis',
      ],
    ),
    'commission': NeedGuide(
      what:
          'Each salesperson\'s share is worked out from their bills. No more '
          'counting at the end of the month.',
      steps: [
        'Set the share, like 2%',
        'They make bills',
        'See what each one earned',
      ],
      opens: 'commissions',
      words: ['commission', 'commissions', 'incentive', 'salesman', 'salesmen'],
    ),
  };

  static NeedGuide of(String needId) => all[needId]!;
}

/// How to get to a screen by hand: the tab to tap, and what to look for there.
class WhereItIs {
  const WhereItIs(this.tab, this.path);

  final AppTab tab;

  /// The names on the way, the screen itself last: `['Home', 'Fast POS']`.
  final List<String> path;

  /// Where [featureId] is: on Home when it is one of the shortcuts [onHome], in
  /// the tab that lists it, or in All features.
  static WhereItIs of(String featureId, {Set<String> onHome = const {}}) {
    final entry = FeatureMap.getById(featureId)!;
    if (onHome.contains(featureId)) {
      return WhereItIs(AppTab.home, ['Home', entry.label]);
    }
    if (entry.partOf case final page?) {
      final there = of(page, onHome: onHome);
      return WhereItIs(there.tab, [...there.path, entry.label]);
    }
    if (kReportGroups.any((group) => group.$2.contains(featureId))) {
      return WhereItIs(AppTab.reports, ['Reports', entry.label]);
    }
    return switch (entry.placement) {
      // In the menu at the top of that page, on every size of screen.
      FeaturePlacement.tabShortcut => WhereItIs(AppTab.products, [
        'Products',
        'the three dots',
        entry.label,
      ]),
      FeaturePlacement.settingsOnly => WhereItIs(AppTab.settings, [
        'Settings',
        entry.label,
      ]),
      FeaturePlacement.homePrimary ||
      FeaturePlacement.homeSecondary ||
      FeaturePlacement.searchOnly => WhereItIs(AppTab.home, [
        'Home',
        'All features',
        entry.label,
      ]),
    };
  }

  /// "Home, then All features, then Expenses".
  String get said => path.join(', then ');
}

/// The places on the bar at the bottom of the app.
enum AppTab { home, products, reports, settings }

/// Who may use the setup talk: it saves the shop's settings.
const String kSetupPermission = AppPermissions.manageCompanySettings;
