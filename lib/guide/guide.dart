import 'target.dart';

/// The two languages Chiku speaks. The app itself is in easy English, so the
/// words on a button stay English in both.
enum GuideTongue { english, hindi }

/// One sentence of his, in both.
class Say {
  const Say(this.en, this.hi);

  final String en;

  /// Hinglish, as people write it on WhatsApp.
  final String hi;

  /// [put] fills in what stands in braces: "Then tap {it}."
  String of(GuideTongue tongue, {Map<String, String> put = const {}}) {
    var said = tongue == GuideTongue.hindi ? hi : en;
    for (final MapEntry(:key, :value) in put.entries) {
      said = said.replaceAll('{$key}', value);
    }
    return said;
  }
}

/// How a step is done.
enum Doing {
  tap,
  typing,

  /// It may be right as it is. "Okay" in his bubble goes on.
  look,
}

/// One way to do a step: what to look for, and what he says about it. `{it}` in
/// it is what stands on the thing.
class Way {
  const Way(
    this.target,
    this.say, {
    this.by = Doing.tap,
    this.takes = false,
    this.reads,
  });

  final Target target;
  final Say say;
  final Doing by;

  /// What is typed is only looked for. Enter takes it, and until then nothing has
  /// happened, however long it stands there.
  final bool takes;

  /// Where that appears which is typed, when it is not the thing itself.
  final Target? reads;
}

/// One thing to do. It can look different from shop to shop: then it has several
/// [ways], and the first one that is on the screen is taken.
class GuideStep {
  const GuideStep(
    this.ways, {
    this.onDesk = true,
    this.onPhone = true,
    this.asks = false,
    this.maybe = false,
  });

  final List<Way> ways;
  final bool onDesk;
  final bool onPhone;

  /// Only in a question or a list that lies over the page. The page itself may have
  /// a button with the same words.
  final bool asks;

  /// Only in some shops, or only sometimes: the price of something new. It is not
  /// counted, so that a job does not look longer than it is.
  final bool maybe;
}

/// What a job does to the number of a product.
enum Changes { up, down, both }

/// A job, from its page to its end, step by step.
class Guide {
  const Guide({
    required this.steps,
    this.done,
    this.told,
    this.said,
    this.changes,
    this.alsoOn = const {},
  }) : assert(
         done != null || told != null,
         'he would never know that it is done',
       );

  final List<GuideStep> steps;

  /// What is on the screen only when it was really done.
  final Target? done;

  /// How the app itself says that it was done, as a pattern: "Counted 12 pcs". For
  /// a page that is gone at once.
  final String? told;

  /// What he says then, when "Done!" is not enough.
  final Say? said;

  /// Then he also says "28 is now 48". Null: the job is about something else, and a
  /// number that changes meanwhile was changed by somebody else.
  final Changes? changes;

  /// Other pages that belong to the job, by their routes.
  final Set<String> alsoOn;

  List<GuideStep> stepsFor({required bool desk}) => [
    for (final step in steps)
      if (desk ? step.onDesk : step.onPhone) step,
  ];
}
