import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../config/shop_scan_words.dart';
import '../../../config/theme.dart';
import '../../../models/shop_scan_item.dart';
import '../../../services/shop_scan/shop_scan_controller.dart';
import '../../../widgets/bottom_action_bar.dart';
import 'scan_visuals.dart';

/// Products with nothing left to ask, looked over together.
///
/// Each is still shown with its picture, price and count. One yes covers what
/// is on this page and ticked, and nothing else.
class ScanReadyPage extends StatefulWidget {
  const ScanReadyPage({
    super.key,
    required this.controller,
    required this.words,
  });

  final ShopScanController controller;
  final ShopScanWords words;

  @override
  State<ScanReadyPage> createState() => _ScanReadyPageState();
}

class _ScanReadyPageState extends State<ScanReadyPage> {
  /// Fixed when the page opens: a product still being read must not slip in
  /// under a yes that was meant for the others.
  late final List<ShopScanItem> _shown = widget.controller.ready;
  late final Set<String> _ticked = {for (final i in _shown) i.id};

  void _toggle(String id) {
    HapticFeedback.selectionClick();
    setState(() => _ticked.remove(id) || _ticked.add(id));
  }

  void _confirm() {
    HapticFeedback.mediumImpact();
    widget.controller.confirmAll(_ticked);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.words;
    return Scaffold(
      backgroundColor: AppTheme.bg(context),
      appBar: AppBar(title: Text(w.isThisRight)),
      bottomNavigationBar: ColoredBox(
        color: AppTheme.surface(context),
        child: BottomActionBar(
          maxWidth: 560,
          minimum: const EdgeInsets.fromLTRB(20, 12, 20, 12),
          child: SizedBox(
            width: double.infinity,
            height: 56,
            child: FilledButton.icon(
              onPressed: _ticked.isEmpty ? null : _confirm,
              icon: const Icon(Icons.done_all_rounded),
              label: Text(
                w.allCorrect(_ticked.length),
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ),
      ),
      body: GridView.builder(
        padding: const EdgeInsets.all(16),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 460,
          mainAxisExtent: 104,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
        ),
        itemCount: _shown.length,
        itemBuilder: (context, n) => _row(context, _shown[n]),
      ),
    );
  }

  Widget _row(BuildContext context, ShopScanItem item) {
    final on = _ticked.contains(item.id);
    final w = widget.words;
    return Semantics(
      checked: on,
      child: Material(
        color: AppTheme.card(context),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusLG),
          side: BorderSide(
            color: on ? AppTheme.success(context) : AppTheme.dividerC(context),
            width: on ? 2 : 1,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppTheme.radiusLG),
          onTap: () => _toggle(item.id),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Opacity(
              opacity: on ? 1 : 0.5,
              child: Row(
                children: [
                  SizedBox.square(
                    dimension: 80,
                    child: PackPicture(
                      photo: widget.controller.photo(item.photoId),
                      box: item.box,
                      outline: false,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15.5,
                            height: 1.2,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.textPri(context),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${w.money(item.price?.value ?? 0)}   × '
                          '${ShopScanWords.count(item.stock?.value ?? 0, item.unit)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            fontFeatures: AppTheme.tabular,
                            color: AppTheme.primaryText(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    on
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded,
                    size: 30,
                    color: on
                        ? AppTheme.success(context)
                        : AppTheme.iconMute(context),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
