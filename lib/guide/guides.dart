import 'package:flutter/foundation.dart';

import 'guide.dart';
import 'guide_parts.dart';
import 'target.dart';

/// The jobs he leads through on the real page, step by step, by topic.
///
/// The words are those on the buttons. A test does every job on the real page, on
/// a phone and on a computer: when a button gets another name, it turns red.
const Map<String, Guide> guides = {
  'stockIn': Guide(
    steps: [
      GuideStep([
        Way(
          Target.key(GuidePart.whoCame),
          Say('Who brought it? Tap the name.', 'Kaun laaya? Naam dabaiye.'),
        ),
      ]),
      // Nobody is known yet, or it was somebody else.
      GuideStep([
        Way(
          Target.words('Type their name'),
          Say('Type the name.', 'Naam likhiye.'),
          by: Doing.typing,
        ),
      ]),
      GuideStep([
        Way(Target.start('Add "'), Say('Now tap {it}.', 'Ab {it} dabaiye.')),
      ]),
      GuideStep([
        Way(
          Target.key(GuidePart.found),
          Say('Tap the right one.', 'Jo sahi hai, use dabaiye.'),
        ),
        Way(
          Target.key(GuidePart.usuallyBrings),
          Say('What came? Tap it.', 'Kya aaya? Us par dabaiye.'),
        ),
        Way(
          Target.key(Key('goods-in-words')),
          Say('Type the name of what came.', 'Jo aaya, uska naam likhiye.'),
          by: Doing.typing,
        ),
      ], onDesk: false),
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
          Target.key(Key('what-came')),
          Say(
            'What came? Type its name. Then press Enter.',
            'Kya aaya? Naam likhiye. Phir Enter dabaiye.',
          ),
          by: Doing.typing,
        ),
      ], onPhone: false),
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
    done: Target.like(r'^\d+ things? (is|are) (in|on this)'),
  ),
  'firstProducts': Guide(
    steps: [
      GuideStep([
        Way(
          Target.words('Add products'),
          Say(
            'Tap here. Then choose what is easiest.',
            'Yahan dabaiye. Phir jo aasaan lage, chuniye.',
          ),
        ),
      ]),
    ],
    done: Target.words('How do you want to add products?'),
    said: Say('Now choose one.', 'Ab ek chuniye.'),
  ),
};
