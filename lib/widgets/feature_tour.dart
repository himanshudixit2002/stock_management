import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../config/motion.dart';
import '../utils/desk.dart';
import 'brand/nova_says.dart';
import 'floating_nav_padding.dart';

const String _prefKey = 'feature_tour_completed';

/// What the signed-in user's Home actually shows, so the hints can fit it.
class FeatureTourNavigation {
  const FeatureTourNavigation({
    required this.isWide,
    this.hasQuickActions = true,
    this.hasFeatureShortcuts = true,
  });

  /// True when the shell uses the side rail instead of the bottom bar.
  final bool isWide;

  final bool hasQuickActions;
  final bool hasFeatureShortcuts;
}

/// Two hints from Nova for somebody's first look at Home.
///
/// This was five boxes in the middle of a darkened screen, to be clicked away
/// before anything could be touched. People skip those, and those who read them
/// do no better (Nielsen Norman Group, 70 people, four apps). So the hints wait
/// in the corner, in one sentence each, and the app under them works.
class FeatureTour extends StatefulWidget {
  final VoidCallback onComplete;
  final FeatureTourNavigation navigation;

  const FeatureTour({
    super.key,
    required this.onComplete,
    required this.navigation,
  });

  static Future<bool> isCompleted() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_prefKey) ?? false;
  }

  /// True once the tour is over in this run of the app, so a shell that had
  /// already decided to show it can take it down.
  static final ValueNotifier<bool> finished = ValueNotifier(false);

  static Future<void> markCompleted() async {
    finished.value = true;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefKey, true);
  }

  @override
  State<FeatureTour> createState() => _FeatureTourState();
}

class _FeatureTourState extends State<FeatureTour> {
  int _step = 0;

  /// Recomputed on every build: Home's sections are still arriving when this
  /// first opens. It only speaks of what is there for this user.
  List<String> get _hints => Desk.hasMenu(context)
      ? const [
          'Everything this app does is in the menu on the left. Click a name to '
              'open it.',
          'On the keyboard: N makes something new, and / searches.',
        ]
      : _hintsInHand;

  List<String> get _hintsInHand => [
    if (widget.navigation.hasQuickActions)
      'The blocks on Home are your shortcuts. Tap one to sell or to add stock.',
    if (widget.navigation.hasFeatureShortcuts)
      'Looking for something else? "All features" is at the end of Home.',
    'The search on top finds products, customers and anything the app can do.',
  ];

  Future<void> _finish() async {
    await FeatureTour.markCompleted();
    if (mounted) widget.onComplete();
  }

  void _next() {
    if (_step >= _hints.length - 1) {
      _finish();
    } else {
      setState(() => _step++);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hints = _hints;
    final step = _step.clamp(0, hints.length - 1);
    final last = step == hints.length - 1;
    final wide = widget.navigation.isWide;

    return Align(
      alignment: wide ? Alignment.bottomLeft : Alignment.bottomCenter,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          // The rail of a tablet is part of this page, the menu of a computer is
          // not.
          !wide
              ? 14
              : Desk.hasMenu(context)
              ? 24
              : 104,
          0,
          14,
          wide ? 24 : floatingNavContentInset(context) + 6,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: AnimatedSwitcher(
            duration: reduceMotion(context)
                ? Duration.zero
                : const Duration(milliseconds: 220),
            child: NovaSays(
              key: ValueKey(step),
              text: hints[step],
              onClose: _finish,
              action: TextButton(
                onPressed: _next,
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(64, 40),
                  alignment: Alignment.centerLeft,
                ),
                child: Text(
                  last ? 'Got it' : 'Next',
                  semanticsLabel: last
                      ? 'Got it'
                      : 'Next, hint ${step + 1} of ${hints.length}',
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
