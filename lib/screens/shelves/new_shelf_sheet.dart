import 'package:flutter/material.dart';

import '../../config/theme.dart';
import '../../services/shelves.dart';
import '../../utils/same_name.dart';
import '../../widgets/animations.dart';
import '../../widgets/show_sheet.dart';
import 'shelf_actions.dart';

/// Asks for the name of a new shelf. Gives back a name that may be that of a
/// shelf there is: then that one is meant.
Future<String?> askNewShelf(BuildContext context, Shelves wall) =>
    showSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => NewShelfSheet(wall: wall),
    );

class NewShelfSheet extends StatefulWidget {
  const NewShelfSheet({super.key, required this.wall});

  final Shelves wall;

  @override
  State<NewShelfSheet> createState() => _NewShelfSheetState();
}

class _NewShelfSheetState extends State<NewShelfSheet> {
  final _name = TextEditingController();
  Shelf? _twin;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _make({bool sure = false}) {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    final there = ShelfActions.twinOf(widget.wall, name);
    if (there != null && sameLetters(there.name, name)) {
      Navigator.pop(context, there.name);
    } else if (there != null && !sure) {
      setState(() => _twin = there);
    } else {
      Navigator.pop(context, name);
    }
  }

  @override
  Widget build(BuildContext context) {
    final byKind = widget.wall.kind == ShelfKind.category;
    final ideas = [
      for (final idea in widget.wall.ideas)
        if (idea.shelf == null) idea,
    ];
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SlideUpSheet(
        title: 'A new shelf',
        subtitle: byKind ? 'What stands on it?' : 'Who makes these products?',
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const Key('new-shelf-name'),
                controller: _name,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  hintText: byKind ? 'Biscuits, Soap' : 'Tata, Parle',
                ),
                onChanged: (_) {
                  if (_twin != null) setState(() => _twin = null);
                },
                onSubmitted: (_) => _make(),
              ),
              if (ideas.isNotEmpty && _twin == null) ...[
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final idea in ideas.take(6))
                      ActionChip(
                        label: Text('${idea.name}  ${idea.goods.length}'),
                        onPressed: () => Navigator.pop(context, idea.name),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 18),
              if (_twin case final twin?) ...[
                Text(
                  'You have ${twin.name} already. Is it the same?',
                  style: TextStyle(
                    fontSize: 15.5,
                    height: 1.35,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textPri(context),
                  ),
                ),
                const SizedBox(height: 12),
                ShimmerButton(
                  label: 'Yes, open ${twin.name}',
                  onPressed: () => Navigator.pop(context, twin.name),
                ),
                TextButton(
                  onPressed: () => _make(sure: true),
                  child: Text('No, make "${_name.text.trim()}"'),
                ),
              ] else
                ShimmerButton(label: 'Make it', onPressed: _make),
            ],
          ),
        ),
      ),
    );
  }
}
