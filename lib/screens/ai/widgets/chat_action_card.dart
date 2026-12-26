import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../config/theme.dart';

/// What will happen, in full, and the button that does it.
///
/// One card for every action, whether the app or the assistant's server carries
/// it out: a title, the details that matter, and a confirm button that names
/// the deed rather than saying "OK".
class ChatActionCard extends StatefulWidget {
  const ChatActionCard({
    super.key,
    required this.action,
    required this.onDecision,
    this.onEdit,
    this.enabled = true,
    this.busy = false,
    this.running = false,
    this.decision,
  });

  final Map<String, dynamic> action;
  final ValueChanged<bool> onDecision;
  final VoidCallback? onEdit;

  /// False once a newer card has replaced this one.
  final bool enabled;
  final bool busy;

  /// This card is being carried out right now.
  final bool running;
  final bool? decision;

  /// Whether [action] describes itself well enough for this card.
  static bool fits(Map<String, dynamic>? action) =>
      action != null && action['title'] != null && action['fields'] is List;

  @override
  State<ChatActionCard> createState() => _ChatActionCardState();
}

class _ChatActionCardState extends State<ChatActionCard> {
  static const _collapsed = 5;
  bool _all = false;

  List<Map<String, dynamic>> _rows(String key) => [
    for (final row in (widget.action[key] as List? ?? const []))
      if (row is Map) Map<String, dynamic>.from(row),
  ];

  void _decide(bool confirmed) {
    if (!widget.enabled || widget.busy || widget.decision != null) return;
    HapticFeedback.mediumImpact();
    widget.onDecision(confirmed);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final title = widget.action['title'].toString();
    if (widget.decision != null || !widget.enabled) {
      return _settled(context, title);
    }

    final accent = AppTheme.primary(context);
    final warning = widget.action['warning']?.toString().trim() ?? '';
    final fields = _rows('fields');
    final targets = _rows('targets');
    final shown = _all ? targets : targets.take(_collapsed).toList();
    final hidden = targets.length - shown.length;

    return Semantics(
      container: true,
      label: 'Needs your confirmation: $title',
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(AppTheme.spacingLG),
        decoration: BoxDecoration(
          color: AppTheme.surface(context),
          borderRadius: BorderRadius.circular(AppTheme.radiusMD),
          border: Border.all(color: accent.withValues(alpha: 0.45)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: AppTheme.spacingSM),
            for (final field in fields)
              _Line(
                label: field['label']?.toString() ?? '',
                value: field['value']?.toString() ?? '',
              ),
            if (targets.isNotEmpty) ...[
              const SizedBox(height: AppTheme.spacingXS),
              for (final row in shown)
                _Line(
                  label: row['name']?.toString() ?? '',
                  value: '${row['before']} → ${row['after']}',
                  strongLabel: true,
                ),
              if (hidden > 0)
                TextButton(
                  onPressed: () => setState(() => _all = true),
                  child: Text('Show $hidden more'),
                ),
            ],
            if (warning.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: AppTheme.spacingSM),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      size: 18,
                      color: AppTheme.warning(context),
                    ),
                    const SizedBox(width: AppTheme.spacingSM),
                    Expanded(
                      child: Text(
                        warning,
                        style: text.bodyMedium?.copyWith(
                          color: AppTheme.textPri(context),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: AppTheme.spacingMD),
            Wrap(
              spacing: AppTheme.spacingSM,
              runSpacing: AppTheme.spacingXS,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton(
                  onPressed: widget.busy ? null : () => _decide(true),
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
                  child: widget.running
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(
                          widget.action['confirm_label']?.toString() ??
                              'Confirm',
                        ),
                ),
                TextButton(
                  onPressed: widget.busy ? null : () => _decide(false),
                  style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                  child: const Text('Cancel'),
                ),
                if (widget.onEdit != null)
                  TextButton(
                    onPressed: widget.busy ? null : widget.onEdit,
                    style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                    child: const Text('Edit'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// After the decision the card is one line that still says what it was.
  Widget _settled(BuildContext context, String title) {
    final done = widget.decision ?? false;
    final color = done ? AppTheme.success(context) : AppTheme.textTer(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          done ? Icons.check_circle_rounded : Icons.cancel_outlined,
          size: 18,
          color: color,
        ),
        const SizedBox(width: AppTheme.spacingSM),
        Expanded(
          child: Text(
            switch (widget.decision) {
              true => title,
              false => '$title. Cancelled, nothing changed.',
              null => '$title. No longer active.',
            },
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: done
                  ? AppTheme.textPri(context)
                  : AppTheme.textTer(context),
              fontWeight: done ? FontWeight.w600 : null,
            ),
          ),
        ),
      ],
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({
    required this.label,
    required this.value,
    this.strongLabel = false,
  });

  final String label;
  final String value;
  final bool strongLabel;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: strongLabel ? 3 : 2,
            child: Text(
              label,
              style: text.bodyMedium?.copyWith(
                color: strongLabel
                    ? AppTheme.textPri(context)
                    : AppTheme.textTer(context),
              ),
            ),
          ),
          const SizedBox(width: AppTheme.spacingMD),
          Expanded(
            flex: 3,
            child: Text(
              value,
              style: text.bodyMedium?.copyWith(
                color: AppTheme.textPri(context),
                fontWeight: FontWeight.w600,
                fontFeatures: AppTheme.tabular,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Things to do about an answer, as buttons under it.
class ChatNextSteps extends StatelessWidget {
  const ChatNextSteps({
    super.key,
    required this.steps,
    required this.onSelected,
  });

  /// `{label, icon, prompt | open}`.
  final List<Map<String, dynamic>> steps;
  final ValueChanged<Map<String, dynamic>> onSelected;

  static IconData _icon(String? name) => switch (name) {
    'remind' => Icons.send_rounded,
    'payment' => Icons.payments_outlined,
    'bill' => Icons.receipt_long_outlined,
    'order' => Icons.shopping_cart_outlined,
    'price' => Icons.sell_outlined,
    'damage' => Icons.report_gmailerrorred_rounded,
    _ => Icons.open_in_new_rounded,
  };

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: AppTheme.spacingSM,
      runSpacing: AppTheme.spacingSM,
      children: [
        for (final step in steps)
          OutlinedButton.icon(
            onPressed: () {
              HapticFeedback.selectionClick();
              onSelected(step);
            },
            // Quieter than a card's confirm button: these only start something.
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 44),
              padding: const EdgeInsets.symmetric(horizontal: 14),
            ),
            icon: Icon(_icon(step['icon']?.toString()), size: 18),
            label: Text(step['label']?.toString() ?? ''),
          ),
      ],
    );
  }
}
