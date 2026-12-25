import 'package:flutter/foundation.dart';

import '../config/routes.dart';
import 'guide.dart';
import 'guide_parts.dart';
import 'target.dart';

/// Which product it is about, on the pages that ask for it first. On a phone it is
/// chosen from a list, on a computer typed right in the page.
const _whichProduct = [
  GuideStep([
    Way(
      Target.any([
        Target.words('Tap to select a product'),
        Target.words('Tap to choose a product'),
      ]),
      Say('Which product? Tap here.', 'Kaunsa product? Yahan dabaiye.'),
    ),
  ], onDesk: false),
  GuideStep(
    [
      Way(
        Target.key(GuidePart.picker),
        Say('Tap the right one.', 'Jo sahi hai, use dabaiye.'),
      ),
    ],
    onDesk: false,
    asks: true,
  ),
  GuideStep([
    Way(
      Target.key(Key('goods-search')),
      Say(
        'Type its name. Then press Enter.',
        'Naam likhiye. Phir Enter dabaiye.',
      ),
      by: Doing.typing,
      takes: true,
    ),
  ], onPhone: false),
];

/// Where it lies. A shop with one place is not asked.
const _whichPlace = [
  GuideStep(
    [
      Way(
        Target.words('Choose the place'),
        Say('Where is it? Tap here.', 'Kahan rakha hai? Yahan dabaiye.'),
      ),
    ],
    onDesk: false,
    maybe: true,
  ),
  GuideStep(
    [
      Way(
        Target.key(GuidePart.picker),
        Say('Tap the place.', 'Jagah dabaiye.'),
      ),
    ],
    onDesk: false,
    asks: true,
    maybe: true,
  ),
  GuideStep(
    [
      Way(
        Target.key(GuidePart.places),
        Say('Where is it? Tap the place.', 'Kahan rakha hai? Jagah dabaiye.'),
      ),
    ],
    onPhone: false,
    maybe: true,
  ),
];

const _howMany = GuideStep([
  Way(
    Target.key(GuidePart.howMany),
    Say('How many? Type it.', 'Kitne? Likhiye.'),
    by: Doing.typing,
  ),
]);

const _thenTap = Say('Then tap {it}.', 'Phir {it} dabaiye.');

/// The form of a new product.
const _newProduct = [
  GuideStep([
    Way(
      Target.words('Product name'),
      Say('What is it called? Type its name.', 'Naam kya hai? Likhiye.'),
      by: Doing.typing,
    ),
  ]),
  GuideStep([
    Way(
      Target.key(Key('form-price')),
      Say('What do you sell it for?', 'Kitne mein bechte hain?'),
      by: Doing.typing,
    ),
  ]),
  GuideStep([
    Way(
      Target.key(Key('form-count')),
      Say('How many are there now?', 'Abhi kitne hain?'),
      by: Doing.typing,
    ),
  ]),
  GuideStep([Way(Target.key(Key('form-save')), _thenTap)]),
];

/// What they take. A phone has tiles, and a pad for the numbers.
const _billGoodsOnPhone = [
  GuideStep([
    Way(
      Target.key(GuidePart.found),
      Say('Tap the right one.', 'Jo sahi hai, use dabaiye.'),
    ),
    Way(
      Target.key(GuidePart.oftenTaken),
      Say(
        'What do they take? Tap it, or type its name.',
        'Kya le rahe hain? Dabaiye, ya naam likhiye.',
      ),
    ),
    Way(
      Target.key(Key('bill-words')),
      Say(
        'What do they take? Type its name.',
        'Kya le rahe hain? Naam likhiye.',
      ),
      by: Doing.typing,
    ),
  ], onDesk: false),
  GuideStep([
    Way(
      Target.key(GuidePart.padPrice),
      Say('What does one cost? Type it.', 'Ek kitne ka hai? Likhiye.'),
      by: Doing.typing,
      reads: Target.key(GuidePart.price),
    ),
    Way(
      Target.key(GuidePart.pad),
      Say('How many? Type it.', 'Kitne? Likhiye.'),
      by: Doing.typing,
      reads: Target.key(GuidePart.count),
    ),
  ], onDesk: false),
  GuideStep([Way(Target.words('Next'), _thenTap)], onDesk: false),
  GuideStep([
    Way(
      Target.key(Key('bill-next')),
      Say('Is that all? Then tap here.', 'Bas itna hi? To yahan dabaiye.'),
    ),
  ], onDesk: false),
];

/// On a computer everything is typed.
const _billGoodsOnDesk = [
  GuideStep([
    Way(
      Target.key(Key('goods-search')),
      Say(
        'What do they take? Type its name. Press Enter.',
        'Kya le rahe hain? Naam likhiye. Enter dabaiye.',
      ),
      by: Doing.typing,
      takes: true,
    ),
  ], onPhone: false),
  // It is in no list: then the bill wants to know its price.
  GuideStep(
    [
      Way(
        Target.key(Key('bill-other-price')),
        Say('What does one cost? Type it.', 'Ek kitne ka hai? Likhiye.'),
        by: Doing.typing,
      ),
    ],
    onPhone: false,
    maybe: true,
  ),
  GuideStep(
    [Way(Target.words('Write it on the bill'), _thenTap)],
    onPhone: false,
    maybe: true,
  ),
  GuideStep([
    Way(
      Target.cursor(butNot: Key('goods-search')),
      Say(
        'How many? Type it. Then press Enter.',
        'Kitne? Likhiye. Phir Enter dabaiye.',
      ),
      by: Doing.typing,
    ),
  ], onPhone: false),
];

const _saveBill = GuideStep([
  Way(
    Target.key(Key('bill-save')),
    Say('All right? Then tap here.', 'Sab sahi hai? To yahan dabaiye.'),
  ),
]);

/// Without internet it is kept on the device, and an estimate has a name of its own.
const _billIsMade = Target.like(r'^.+ is made$|^kept on this device$');

/// On "Who owes" the other side is open: whom the shop has to pay.
const _theirSide = GuideStep([
  Way(
    Target.key(GuidePart.theirSide),
    Say(
      'Who owes you is on this side. Tap it.',
      'Aapka paisa is taraf hai. Dabaiye.',
    ),
  ),
], maybe: true);

const _howMuchMoney = [
  GuideStep([
    Way(
      Target.key(Key('take-amount')),
      Say('How much? Type it.', 'Kitna? Likhiye.'),
      by: Doing.typing,
    ),
  ]),
  GuideStep([
    Way(
      Target.key(Key('take-money')),
      Say(
        'It pays the oldest bills first. Tap {it}.',
        'Pehle sabse purane bill kat-te hain. {it} dabaiye.',
      ),
    ),
  ]),
];

/// The box of a setting, and its button.
const _writeAndSave = [
  GuideStep([
    Way(
      Target.key(Key('setting-field-0')),
      Say('Type it here.', 'Yahan likhiye.'),
      by: Doing.typing,
    ),
  ], asks: true),
  GuideStep([Way(Target.key(Key('setting-save')), _thenTap)], asks: true),
];

/// The jobs he leads through on the real page, step by step, by topic.
///
/// The words are those on the buttons. A test does every job on the real page, on
/// a phone and on a computer: when a button gets another name, it turns red.
const Map<String, Guide> guides = {
  'addProduct': Guide(steps: _newProduct, told: r'added|product'),
  'createInvoice': Guide(
    steps: [
      GuideStep([
        Way(
          Target.key(GuidePart.whoBuys),
          Say(
            'Who buys? Tap the name, or "Just came in".',
            'Kaun khareed raha hai? Naam ya "Just came in" dabaiye.',
          ),
        ),
      ], onDesk: false),
      ..._billGoodsOnPhone,
      GuideStep([
        Way(
          Target.words('Who buys?'),
          Say(
            'Who buys? Type a name. Nobody you know? Press Enter.',
            'Kaun khareed raha hai? Naam likhiye, ya sirf Enter dabaiye.',
          ),
          by: Doing.typing,
          takes: true,
        ),
      ], onPhone: false),
      ..._billGoodsOnDesk,
      GuideStep([
        Way(
          Target.key(GuidePart.isItPaid),
          Say('Is it paid? Tap one.', 'Paisa mila? Ek dabaiye.'),
        ),
      ], maybe: true),
      _saveBill,
    ],
    done: _billIsMade,
  ),
  'sellOnCredit': Guide(
    steps: [
      GuideStep([
        Way(
          Target.key(GuidePart.whoBuys),
          Say(
            'Who takes it? Tap the name, so that it is kept.',
            'Kaun le raha hai? Naam dabaiye, taaki yaad rahe.',
          ),
        ),
      ], onDesk: false),
      ..._billGoodsOnPhone,
      GuideStep([
        Way(
          Target.words('Who buys?'),
          Say(
            'Who takes it? Type the name. Press Enter.',
            'Kaun le raha hai? Naam likhiye. Enter dabaiye.',
          ),
          by: Doing.typing,
          takes: true,
        ),
      ], onPhone: false),
      ..._billGoodsOnDesk,
      GuideStep([
        Way(
          Target.key(Key('bill-paid-later')),
          Say(
            'The money comes later? Tap {it}.',
            'Paisa baad mein? {it} dabaiye.',
          ),
        ),
      ]),
      _saveBill,
    ],
    done: _billIsMade,
    said: Say(
      'Done! "Who owes" remembers it for you.',
      'Ho gaya! "Who owes" mein likha hai.',
    ),
  ),
  'adjust': Guide(
    steps: [
      ..._whichProduct,
      ..._whichPlace,
      GuideStep([
        Way(
          Target.words('You counted'),
          Say('Type how many you counted.', 'Aapne kitne gine, likhiye.'),
          by: Doing.typing,
        ),
      ]),
      GuideStep([Way(Target.words('Save correction'), _thenTap)]),
    ],
    told: r'^Counted ',
    changes: Changes.both,
  ),
  'damage': Guide(
    steps: [
      ..._whichProduct,
      ..._whichPlace,
      _howMany,
      GuideStep([
        Way(
          Target.key(GuidePart.reasons),
          Say('What happened? Tap one.', 'Kya hua? Ek dabaiye.'),
        ),
      ]),
      GuideStep([
        Way(
          Target.any([
            Target.words('Report Damage'),
            Target.words('Keep it for their van'),
          ]),
          _thenTap,
        ),
      ]),
      GuideStep([
        Way(
          Target.words('Report Damage'),
          Say(
            'Look once more. All right? Tap {it}.',
            'Ek baar dekhiye. Sahi hai? {it} dabaiye.',
          ),
        ),
      ], asks: true),
    ],
    told: r'^Damage reported|^Damaged: | waits for ',
    changes: Changes.down,
  ),
  'stockOut': Guide(
    steps: [
      ..._whichProduct,
      ..._whichPlace,
      _howMany,
      GuideStep([
        Way(
          Target.key(GuidePart.reasons),
          Say('Why do they go? Tap one.', 'Kyun ja raha hai? Ek dabaiye.'),
        ),
      ]),
      GuideStep([Way(Target.start('Take '), _thenTap)]),
    ],
    told: r' went out$| waits for ',
    changes: Changes.down,
  ),
  'stockIn': Guide(
    steps: [
      GuideStep([
        // Nobody is known yet.
        Way(
          Target.words('Write their name'),
          Say('Who brought it? Tap here.', 'Kaun laaya? Yahan dabaiye.'),
        ),
        Way(
          Target.key(GuidePart.whoCame),
          Say('Who brought it? Tap the name.', 'Kaun laaya? Naam dabaiye.'),
        ),
      ]),
      GuideStep([
        Way(
          Target.words('Type their name'),
          Say('Type the name.', 'Naam likhiye.'),
          by: Doing.typing,
        ),
      ], maybe: true),
      GuideStep(
        [Way(Target.start('Add "'), Say('Now tap {it}.', 'Ab {it} dabaiye.'))],
        asks: true,
        maybe: true,
      ),
      GuideStep([
        Way(
          Target.key(GuidePart.found),
          Say('Tap the right one.', 'Jo sahi hai, use dabaiye.'),
        ),
        Way(
          Target.key(GuidePart.usuallyBrings),
          Say(
            'What came? Tap it, or type its name.',
            'Kya aaya? Dabaiye, ya naam likhiye.',
          ),
        ),
        Way(
          Target.key(Key('goods-in-words')),
          Say('Type the name of what came.', 'Jo aaya, uska naam likhiye.'),
          by: Doing.typing,
        ),
      ], onDesk: false),
      GuideStep([
        Way(
          Target.key(Key('what-came')),
          Say(
            'What came? Type its name. Then press Enter.',
            'Kya aaya? Naam likhiye. Phir Enter dabaiye.',
          ),
          by: Doing.typing,
          takes: true,
        ),
      ], onPhone: false),
      // The shop never had it: a small sheet asks for its price first.
      GuideStep([
        Way(
          Target.key(Key('new-thing-sells')),
          Say(
            'It is new. What do you sell it for?',
            'Yeh naya hai. Kitne mein bechenge?',
          ),
          by: Doing.typing,
        ),
      ], maybe: true),
      GuideStep([Way(Target.key(Key('new-thing-go')), _thenTap)], maybe: true),
      GuideStep([
        Way(
          Target.key(GuidePart.pad),
          Say('Type how many came.', 'Kitne aaye, likhiye.'),
          by: Doing.typing,
          reads: Target.key(GuidePart.count),
        ),
      ], onDesk: false),
      GuideStep([
        Way(Target.start('Next'), Say('Then tap {it}.', 'Phir {it} dabaiye.')),
      ], onDesk: false),
      GuideStep([
        Way(
          Target.cursor(butNot: Key('what-came')),
          Say('Type how many came.', 'Kitne aaye, likhiye.'),
          by: Doing.typing,
        ),
      ], onPhone: false),
      GuideStep([
        Way(
          Target.start('Put '),
          Say('Is that all? Then tap {it}.', 'Bas itna hi? To {it} dabaiye.'),
        ),
      ]),
    ],
    // Or only names that are in no list yet.
    done: Target.like(
      r'^\d+ things? (is|are) (in|on this)|^it is written down\.?$',
    ),
    changes: Changes.up,
  ),
  'returns': Guide(
    steps: [
      GuideStep([
        Way(
          Target.any([
            Target.words('New return'),
            Target.words('Create return'),
          ]),
          Say('Tap {it}.', '{it} dabaiye.'),
        ),
      ]),
      GuideStep([
        Way(
          Target.words('Choose a customer'),
          Say(
            'Who brought it back? Tap here.',
            'Kaun wapas laya? Yahan dabaiye.',
          ),
        ),
      ], onDesk: false),
      GuideStep(
        [
          Way(
            Target.key(GuidePart.picker),
            Say('Tap the name.', 'Naam dabaiye.'),
          ),
        ],
        onDesk: false,
        asks: true,
      ),
      GuideStep([
        Way(
          Target.words('Choose a product'),
          Say('What came back? Tap here.', 'Kya wapas aaya? Yahan dabaiye.'),
        ),
      ], onDesk: false),
      GuideStep(
        [
          Way(
            Target.key(GuidePart.picker),
            Say('Tap the right one.', 'Jo sahi hai, use dabaiye.'),
          ),
        ],
        onDesk: false,
        asks: true,
      ),
      GuideStep([
        Way(
          Target.words('How many'),
          Say('How many? Type it.', 'Kitne? Likhiye.'),
          by: Doing.typing,
        ),
      ], onDesk: false),
      GuideStep([
        Way(
          Target.words('Customer'),
          Say(
            'Who brought it back? Type the name. Press Enter.',
            'Kaun wapas laya? Naam likhiye. Enter dabaiye.',
          ),
          by: Doing.typing,
          takes: true,
        ),
      ], onPhone: false),
      GuideStep([
        Way(
          Target.key(Key('goods-search')),
          Say(
            'What came back? Type its name. Press Enter.',
            'Kya wapas aaya? Naam likhiye. Enter dabaiye.',
          ),
          by: Doing.typing,
          takes: true,
        ),
      ], onPhone: false),
      GuideStep([
        Way(
          Target.cursor(butNot: Key('goods-search')),
          Say('How many? Type it.', 'Kitne? Likhiye.'),
          by: Doing.typing,
        ),
      ], onPhone: false),
      GuideStep([
        Way(
          Target.key(GuidePart.condition),
          Say(
            'Is it good or broken? Say it here.',
            'Sahi hai ya toota? Yahan bataiye.',
          ),
          by: Doing.look,
        ),
      ]),
      GuideStep([Way(Target.words('Save return'), _thenTap)]),
    ],
    told: r'^Return created',
    alsoOn: {AppRoutes.createReturn},
    changes: Changes.up,
  ),
  'giveBack': Guide(
    steps: [
      GuideStep([
        Way(
          Target.words('To suppliers'),
          Say(
            'What goes back is here. Tap {it}.',
            'Jo wapas jaata hai, yahan hai. {it} dabaiye.',
          ),
        ),
      ]),
      GuideStep([
        Way(
          Target.words('Give something back'),
          Say('Now tap {it}.', 'Ab {it} dabaiye.'),
        ),
      ]),
      GuideStep([
        Way(
          Target.key(GuidePart.picker),
          Say(
            'Who takes it back? Tap the name.',
            'Kaun wapas lega? Naam dabaiye.',
          ),
        ),
      ], asks: true),
      GuideStep([
        Way(
          Target.words('Put something here'),
          Say(
            'What waits for their van is here. Tap {it}.',
            'Unki gaadi ke liye yahan rakhiye. {it} dabaiye.',
          ),
        ),
      ]),
      GuideStep([
        Way(
          Target.key(GuidePart.picker),
          Say('What goes back? Tap it.', 'Kya wapas jaayega? Us par dabaiye.'),
        ),
      ], asks: true),
      GuideStep([
        Way(
          Target.key(GuidePart.howMany),
          Say(
            'How many? Type it, or tap plus.',
            'Kitne? Likhiye, ya plus dabaiye.',
          ),
          by: Doing.look,
        ),
      ], asks: true),
      GuideStep([
        Way(
          Target.key(GuidePart.reasons),
          Say(
            'What is wrong with it? Tap one.',
            'Kya kharabi hai? Ek dabaiye.',
          ),
        ),
      ], asks: true),
      GuideStep([Way(Target.key(Key('lay-aside')), _thenTap)], asks: true),
    ],
    told: r' waits for ',
    said: Say(
      'Done! It waits here for their van.',
      'Ho gaya! Yeh unki gaadi ka intezaar karega.',
    ),
    changes: Changes.down,
    alsoOn: {AppRoutes.giveBack},
  ),
  'takeMoney': Guide(
    steps: [
      _theirSide,
      GuideStep([
        Way(
          Target.key(GuidePart.whoOwes),
          Say(
            'Who gave money? Tap the name.',
            'Kisne paisa diya? Naam dabaiye.',
          ),
        ),
      ], onDesk: false),
      GuideStep([
        Way(
          Target.words('Take money'),
          Say('They gave money? Tap {it}.', 'Paisa diya? {it} dabaiye.'),
        ),
      ], onDesk: false),
      GuideStep([
        Way(
          Target.words('Take money'),
          Say(
            'Who gave money? Tap this in their line.',
            'Kisne paisa diya? Unki line mein yeh dabaiye.',
          ),
        ),
      ], onPhone: false),
      ..._howMuchMoney,
    ],
    done: Target.key(ValueKey('done')),
    said: Say(
      'Done! You can send them the slip now.',
      'Ho gaya! Ab unhe parchi bhej sakte hain.',
    ),
    alsoOn: {AppRoutes.customerDetail},
  ),
  'paySupplier': Guide(
    steps: [
      GuideStep([
        Way(
          Target.key(GuidePart.yourSide),
          Say(
            'Whom you have to pay is on this side. Tap it.',
            'Aapko kise dena hai, is taraf hai. Dabaiye.',
          ),
        ),
      ]),
      GuideStep([
        Way(
          Target.key(GuidePart.whomYouOwe),
          Say(
            'Whom did you pay? Tap the name.',
            'Kise paisa diya? Naam dabaiye.',
          ),
        ),
      ], onDesk: false),
      GuideStep([
        Way(
          Target.key(Key('khata-take')),
          Say('Now tap {it}.', 'Ab {it} dabaiye.'),
        ),
      ], onDesk: false),
      GuideStep([
        Way(
          Target.start('Pay '),
          Say(
            'Whom did you pay? Tap this in their line.',
            'Kise paisa diya? Unki line mein yeh dabaiye.',
          ),
        ),
      ], onPhone: false),
      ..._howMuchMoney,
    ],
    done: Target.key(ValueKey('done')),
    said: Say(
      'Done! Now you owe them less.',
      'Ho gaya! Ab unka baaki kam hai.',
    ),
    alsoOn: {AppRoutes.vendorKhata},
  ),
  'askMoney': Guide(
    steps: [
      _theirSide,
      GuideStep([
        Way(
          Target.key(Key('round')),
          Say(
            'All of them, one after the other. Tap {it}.',
            'Sab, ek ke baad ek. {it} dabaiye.',
          ),
        ),
      ]),
      GuideStep(
        [
          Way(
            Target.words('Start now'),
            Say(
              'It is late. They may sleep. Tap what you want.',
              'Raat ho gayi hai. Jo chahiye, dabaiye.',
            ),
          ),
        ],
        asks: true,
        maybe: true,
      ),
      GuideStep([
        Way(
          Target.key(Key('round-ask')),
          Say(
            'WhatsApp opens, the words are ready. Tap {it}.',
            'WhatsApp khulega, message taiyaar. {it} dabaiye.',
          ),
        ),
      ], asks: true),
    ],
    done: Target.words('That was everybody'),
    said: Say('That was everybody. Well done!', 'Sab ho gaye. Shabaash!'),
  ),
  'purchaseOrders': Guide(
    steps: [
      GuideStep([
        Way(
          Target.words('Send on WhatsApp'),
          Say(
            'This runs low. Tap {it} to ask for it.',
            'Yeh khatam ho raha hai. Mangane ko {it} dabaiye.',
          ),
        ),
        Way(
          Target.words('Who sells these?'),
          Say(
            'First say who sells these. Tap here.',
            'Pehle bataiye yeh kaun bechta hai. Yahan dabaiye.',
          ),
        ),
      ]),
      GuideStep([
        Way(
          Target.words('Yes, sent'),
          Say('Did you send it? Tap {it}.', 'Bhej diya? {it} dabaiye.'),
        ),
      ]),
    ],
    told: r'^The list is sent',
    said: Say(
      'Done! When it comes, tap "It came".',
      'Ho gaya! Maal aaye to "It came" dabaiye.',
    ),
  ),
  'transfer': Guide(
    steps: [
      GuideStep([
        Way(
          Target.words('Add a place'),
          Say(
            'Your shop has one place. Add the other one here.',
            'Dukaan ki ek hi jagah hai. Doosri yahan jodiye.',
          ),
        ),
      ], maybe: true),
      GuideStep([
        Way(
          Target.key(Key('goods-search')),
          Say(
            'What goes? Type its name. Then tap it.',
            'Kya bhejna hai? Naam likhiye. Phir us par dabaiye.',
          ),
          by: Doing.typing,
          takes: true,
        ),
      ], onDesk: false),
      GuideStep([
        Way(
          Target.key(GuidePart.packed),
          Say('How many? Change it here.', 'Kitne? Yahan badliye.'),
          by: Doing.typing,
        ),
      ], onDesk: false),
      GuideStep([
        Way(
          Target.key(Key('goods-search')),
          Say(
            'What goes? Type its name. Press Enter.',
            'Kya bhejna hai? Naam likhiye. Enter dabaiye.',
          ),
          by: Doing.typing,
          takes: true,
        ),
      ], onPhone: false),
      GuideStep([
        Way(
          Target.cursor(butNot: Key('goods-search')),
          Say('How many? Type it.', 'Kitne? Likhiye.'),
          by: Doing.typing,
        ),
      ], onPhone: false),
      GuideStep([
        Way(
          Target.key(Key('send-parcel')),
          Say('Is that all? Then tap {it}.', 'Bas itna hi? To {it} dabaiye.'),
        ),
      ]),
    ],
    done: Target.like(r'^(it is in .+ now|on the way to )'),
  ),
  'userManagement': Guide(
    steps: [
      GuideStep([
        Way(
          Target.words('Give a key'),
          Say(
            'Your helper comes in with a key. Tap {it}.',
            'Helper chaabi se andar aata hai. {it} dabaiye.',
          ),
        ),
      ]),
      GuideStep([
        Way(
          Target.words('Name'),
          Say('Who is it? Type the name.', 'Kaun hai? Naam likhiye.'),
          by: Doing.typing,
        ),
      ]),
      GuideStep([
        Way(
          Target.key(GuidePart.jobs),
          Say(
            'What will they do? Tap a picture.',
            'Kya kaam karenge? Tasveer dabaiye.',
          ),
        ),
      ]),
    ],
    done: Target.words('Give another key'),
    said: Say(
      'Done! Send the link. Tell them the six digits yourself.',
      'Ho gaya! Link bhejiye. Chhe number khud bataiye.',
    ),
    alsoOn: {AppRoutes.giveKey},
  ),
  'takeKeyBack': Guide(
    steps: [
      GuideStep([
        Way(
          Target.key(GuidePart.people),
          Say('Who left? Tap the name.', 'Kaun chala gaya? Naam dabaiye.'),
        ),
      ]),
      GuideStep([
        Way(
          Target.any([
            Target.words('Take the key back'),
            Target.words('Remove from the shop'),
          ]),
          Say('Tap {it}.', '{it} dabaiye.'),
        ),
      ]),
      GuideStep([
        Way(
          Target.any([Target.words('Take it back'), Target.words('Remove')]),
          Say(
            'What they sold stays in your books. Tap {it}.',
            'Unki bikri aapke hisaab mein rahegi. {it} dabaiye.',
          ),
        ),
      ], asks: true),
    ],
    told: r' is out( of the shop)?$',
    said: Say(
      'Done! Your shop is closed for them now.',
      'Ho gaya! Ab dukaan unke liye band hai.',
    ),
    alsoOn: {AppRoutes.staffPermissions},
  ),
  'billing.businessProfile': Guide(
    steps: [
      GuideStep([
        Way(
          Target.words('Shop name'),
          Say(
            'It stands on every bill. Tap here.',
            'Yeh har bill par chhapta hai. Yahan dabaiye.',
          ),
        ),
      ]),
      ..._writeAndSave,
    ],
    told: r'^Saved: Shop name',
  ),
  'billAddress': Guide(
    steps: [
      GuideStep([
        Way(
          Target.words('Address'),
          Say(
            'It stands under your shop name. Tap here.',
            'Yeh dukaan ke naam ke neeche aata hai. Yahan dabaiye.',
          ),
        ),
      ]),
      ..._writeAndSave,
    ],
    told: r'^Saved: Address',
  ),
  'billPhone': Guide(
    steps: [
      GuideStep([
        Way(
          Target.words('Phone'),
          Say(
            'So that people can call you. Tap here.',
            'Taaki log aapko phone karein. Yahan dabaiye.',
          ),
        ),
      ]),
      ..._writeAndSave,
    ],
    told: r'^Saved: Phone',
  ),
  'billing.taxId': Guide(
    steps: [
      GuideStep([
        Way(
          Target.key(GuidePart.chargesTax),
          Say('First turn this on.', 'Pehle yeh chalu kijiye.'),
        ),
      ], maybe: true),
      GuideStep([
        Way(
          Target.like(r'^(gst|vat|tax) number$'),
          Say('Now tap here.', 'Ab yahan dabaiye.'),
        ),
      ]),
      ..._writeAndSave,
    ],
    told: r'^Saved: \S+ number',
  ),
  'billing.upi': Guide(
    steps: [
      GuideStep([
        Way(
          Target.words('UPI ID'),
          Say(
            'It makes a QR on every bill. Tap here.',
            'Isse har bill par QR chhapta hai. Yahan dabaiye.',
          ),
        ),
      ]),
      ..._writeAndSave,
    ],
    told: r'^Saved: UPI ID',
  ),
  'firstProducts': Guide(
    steps: [
      GuideStep([
        // On the page of an empty shop, and on the sheet behind the plus.
        Way(
          Target.key(GuidePart.waysToAdd),
          Say('How? Tap what is easiest.', 'Kaise? Jo aasaan lage, dabaiye.'),
        ),
        Way(
          Target.words('Add products'),
          Say('First tap here.', 'Pehle yahan dabaiye.'),
        ),
      ]),
      // For who types it in. With a video or a list he is not needed.
      ..._newProduct,
    ],
    told: r'added|product',
    alsoOn: {AppRoutes.addProduct},
  ),
};
