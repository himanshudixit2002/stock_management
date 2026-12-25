import 'package:flutter/material.dart';

import '../../config/permissions.dart';
import '../../config/shop_rooms.dart';
import '../../config/theme.dart';
import '../../widgets/brand/shop_house.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/glass_panel.dart';
import 'permission_panels.dart';
import 'rights_draft.dart';

/// The house with the rooms somebody may go into, and what that means in two
/// plain sentences. A tap on a room opens or closes it.
class RoomsView extends StatelessWidget {
  const RoomsView({
    super.key,
    required this.draft,
    required this.used,
    this.name = '',
    this.who = 'They',
    this.canChange = true,
  });

  final RightsDraft draft;

  /// Whether a right is for something this shop uses.
  final bool Function(String right) used;

  /// Whoever stands at the door.
  final String name;

  /// How the sentences begin.
  final String who;
  final bool canChange;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: draft,
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ShopHouse(
          name: name,
          rooms: ShopRooms.of(used),
          lightOf: (room) => ShopRooms.lightOf(room, draft.now, used: used),
          onTap: canChange
              ? (room) => draft.switchRoom(room, used: used)
              : null,
        ),
        if (canChange) ...[
          const SizedBox(height: 8),
          Text(
            'Tap a room to open or close it.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: AppTheme.textSec(context)),
          ),
        ],
        const SizedBox(height: 14),
        CanAndCannot(rights: draft.now, used: used, who: who),
      ],
    ),
  );
}

/// "They can: sell, take money. They cannot: see what you pay and earn."
class CanAndCannot extends StatelessWidget {
  const CanAndCannot({
    super.key,
    required this.rights,
    required this.used,
    this.who = 'They',
  });

  final Map<String, bool> rights;
  final bool Function(String right) used;
  final String who;

  @override
  Widget build(BuildContext context) {
    final said = ShopRooms.sentences(rights, used: used);
    return Semantics(
      container: true,
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          _line(
            context,
            '$who can',
            said.can.isEmpty ? 'do nothing yet' : said.can.join(', '),
            AppTheme.success(context),
          ),
          if (said.cannot.isNotEmpty)
            _line(
              context,
              '$who cannot',
              said.cannot.join(', '),
              AppTheme.danger(context),
            ),
        ],
      ),
    );
  }

  Widget _line(BuildContext context, String who, String what, Color color) =>
      Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '$who: ',
              style: TextStyle(fontWeight: FontWeight.w700, color: color),
            ),
            TextSpan(text: '$what.'),
          ],
        ),
        style: TextStyle(
          fontSize: 15.5,
          height: 1.45,
          color: AppTheme.textPri(context),
        ),
      );
}

/// All switches one by one, folded away: for the shop in which one helper may
/// count but not correct. Only what this shop uses stands here.
class EverySwitch extends StatefulWidget {
  const EverySwitch({
    super.key,
    required this.draft,
    required this.used,
    this.usual,
  });

  final RightsDraft draft;
  final bool Function(String right) used;

  /// What the job says, so that what is different can be marked.
  final Map<String, bool>? usual;

  @override
  State<EverySwitch> createState() => _EverySwitchState();
}

class _EverySwitchState extends State<EverySwitch> {
  bool _open = false;
  late final _parts = permissionParts(widget.draft.saved, used: widget.used);

  void _switch(PermissionDef perm, bool on) =>
      tellAlsoSwitched(context, widget.draft.switchRight(perm.key, on));

  String? _different(PermissionDef perm) {
    final usual = widget.usual;
    if (usual == null) return null;
    final byJob = usual[perm.key] ?? false;
    if (widget.draft.allows(perm.key) == byJob) return null;
    return byJob ? 'Less than their job' : 'More than their job';
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.draft,
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GlassPanel(
          useContentVariant: true,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(AppTheme.radiusLG),
              onTap: () => setState(() => _open = !_open),
              child: Semantics(
                button: true,
                expanded: _open,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Every switch',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'One by one, for a single thing',
                              style: TextStyle(
                                fontSize: 13,
                                color: AppTheme.textSec(context),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        _open
                            ? Icons.keyboard_arrow_up_rounded
                            : Icons.keyboard_arrow_down_rounded,
                        color: AppTheme.iconMute(context),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        if (_open) ...[
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, box) => box.maxWidth >= 640
                ? PermissionPanels(
                    parts: _parts,
                    allows: (perm) => widget.draft.allows(perm.key),
                    special: _different,
                    onChanged: _switch,
                  )
                : _narrow(context),
          ),
        ],
      ],
    ),
  );

  Widget _narrow(BuildContext context) => GlassPanel(
    useContentVariant: true,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(AppTheme.radiusLG),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          children: [
            for (final (group, perms) in _parts)
              ExpansionTile(
                key: PageStorageKey(group.id),
                shape: const Border(),
                leading: ToyBlock(
                  icon: group.icon,
                  color: perms.any((perm) => widget.draft.allows(perm.key))
                      ? LetterBlock.paintOf(group.label)
                      : AppTheme.iconMute(context),
                  size: 36,
                ),
                title: Text(group.label),
                subtitle: Text(
                  partWords(
                    perms.where((p) => widget.draft.allows(p.key)).length,
                    perms.length,
                  ),
                ),
                children: [
                  for (final perm in perms)
                    SwitchListTile(
                      value: widget.draft.allows(perm.key),
                      onChanged: (on) => _switch(perm, on),
                      title: Text(perm.label),
                      subtitle: Text(
                        _different(perm) ?? perm.description,
                        style: _different(perm) == null
                            ? null
                            : TextStyle(
                                fontWeight: FontWeight.w600,
                                color: AppTheme.warning(context),
                              ),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    ),
  );
}
