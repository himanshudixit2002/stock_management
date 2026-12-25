import 'guide.dart';
import 'target.dart';

/// The jobs he leads through on the real page, step by step, by topic.
///
/// The words are those on the buttons. A test does every job on the real page, on
/// a phone and on a computer: when a button gets another name, it turns red.
const Map<String, Guide> guides = {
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
