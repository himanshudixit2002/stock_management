import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../config/theme.dart';
import '../../../providers/settings_provider.dart';
import '../../../services/asked_for.dart';
import '../../../widgets/glass_panel.dart';

/// Under a search that found nothing: one tap writes down that a customer wanted
/// it.
class AskedForButton extends StatefulWidget {
  const AskedForButton(this.words, {super.key});

  final String words;

  @override
  State<AskedForButton> createState() => _AskedForButtonState();
}

class _AskedForButtonState extends State<AskedForButton> {
  bool _written = false;

  @override
  void initState() {
    super.initState();
    unawaited(
      AskedFor.instance.load(context.read<SettingsProvider>().companyId),
    );
  }

  @override
  void didUpdateWidget(AskedForButton old) {
    super.didUpdateWidget(old);
    if (old.words != widget.words) _written = false;
  }

  @override
  Widget build(BuildContext context) => TextButton.icon(
    key: const Key('asked-for'),
    onPressed: _written
        ? null
        : () {
            HapticFeedback.lightImpact();
            unawaited(AskedFor.instance.add(widget.words));
            setState(() => _written = true);
          },
    icon: Icon(
      _written ? Icons.check_rounded : Icons.edit_note_rounded,
      size: 20,
    ),
    label: Text(_written ? 'Written down' : 'A customer asked for this'),
  );
}

/// What customers asked for and the shop did not have. Nothing when there is
/// nothing.
class AskedForCard extends StatelessWidget {
  const AskedForCard({super.key, this.topGap = 0});

  /// Space above it, only when it shows.
  final double topGap;

  static const int _most = 6;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: AskedFor.instance,
    builder: (context, _) {
      final items = AskedFor.instance.items.take(_most);
      if (items.isEmpty) return const SizedBox.shrink();
      return Padding(
        padding: EdgeInsets.only(top: topGap),
        child: GlassPanel(
          useContentVariant: true,
          padding: const EdgeInsets.fromLTRB(16, 14, 4, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Asked for, and not here',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              for (final item in items)
                Row(
                  children: [
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          text: item.words,
                          children: [
                            TextSpan(
                              text: '  ${item.timesInWords}',
                              style: TextStyle(
                                fontSize: 13,
                                color: AppTheme.textSec(context),
                              ),
                            ),
                          ],
                        ),
                        style: TextStyle(
                          fontSize: 14.5,
                          color: AppTheme.textPri(context),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Forget it',
                      onPressed: () =>
                          unawaited(AskedFor.instance.forget(item.words)),
                      icon: Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: AppTheme.iconMute(context),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      );
    },
  );
}
