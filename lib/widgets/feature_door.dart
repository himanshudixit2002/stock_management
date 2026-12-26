import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config/feature_map.dart';
import '../config/feature_visibility.dart';
import '../models/company_plan_model.dart';
import '../providers/platform_news_provider.dart';
import '../providers/settings_provider.dart';
import '../screens/closed/closed_screen.dart' show ReachSupport;
import 'permission_gate.dart';

/// Stands in front of a page and shows it only while its feature is not switched off
/// in super admin.
///
/// The menus hide such a feature. This is for whoever gets to the page all the same: by
/// a button on another page, an old address, or a word to Nova.
class FeatureDoor extends StatefulWidget {
  const FeatureDoor({super.key, required this.featureId, required this.child});

  /// [page] behind a door, when its address belongs to a feature.
  static Widget before(RouteSettings settings, Widget page) {
    if (goesOn(settings.name, settings.arguments)) return page;
    return switch (FeatureMap.ofRoute(settings.name)) {
      final id? => FeatureDoor(featureId: id, child: page),
      null => page,
    };
  }

  final String featureId;
  final Widget child;

  @override
  State<FeatureDoor> createState() => _FeatureDoorState();
}

class _FeatureDoorState extends State<FeatureDoor> {
  /// It was open when somebody came in. They stay in, also when it is switched off in
  /// the meantime: what they have typed would be gone.
  bool _inside = false;

  @override
  Widget build(BuildContext context) {
    final news = context.watch<PlatformNewsProvider?>();
    final (plan, known) = context
        .select<SettingsProvider?, (CompanyPlan?, bool)>(
          (s) => (s?.plan, s?.isInitialized ?? true),
        );
    final id = widget.featureId;
    if (_inside ||
        plan == null ||
        FeatureMap.isInPlan(id, plan) ||
        somethingIsStuck(context, id)) {
      // Not before everybody has answered. Until then all looks open.
      _inside = _inside || (known && (news?.isKnown ?? true));
      return widget.child;
    }
    final name = FeatureMap.getById(id)?.label ?? 'This page';
    final off = FeatureMap.isSwitchedOff(id, plan);
    return ClosedRoom(
      name: name,
      title: off ? 'Switched off for now' : 'Not in your plan',
      text: off
          ? 'You cannot use this at the moment. What you saved is safe.'
          : 'The plan of this shop does not have this. What you saved is safe.',
      below: ReachSupport(about: name),
    );
  }
}
