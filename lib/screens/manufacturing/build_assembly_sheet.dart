import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/theme.dart';
import '../../models/bom_model.dart';
import '../../providers/bom_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../utils/default_location.dart';
import '../../utils/dialogs.dart';
import '../../utils/product_look.dart';
import '../../widgets/animations.dart';
import '../../widgets/product_visuals.dart';

/// How many times [stock] is enough for [bom].
///
/// [BomModel.maxRunsFrom] looks at the lines one by one. An old recipe may name
/// one product on two of them, and then the stock has to be enough for both.
int runsFrom(BomModel bom, Map<String, int> stock) {
  bool enoughFor(int runs) => bom
      .consumptionFor(runs)
      .entries
      .every((part) => part.value <= (stock[part.key] ?? 0));
  var (most, least) = (bom.maxRunsFrom(stock), 0);
  if (enoughFor(most)) return most;
  while (least < most) {
    final middle = (least + most + 1) ~/ 2;
    if (enoughFor(middle)) {
      least = middle;
    } else {
      most = middle - 1;
    }
  }
  return least;
}

/// Runs a BOM: pick how many runs and where, see exactly what it will consume.
class BuildAssemblySheet extends StatefulWidget {
  const BuildAssemblySheet({
    super.key,
    required this.bom,
    required this.userId,
    required this.userName,
    this.reverse = false,
  });

  final BomModel bom;
  final String userId;
  final String userName;

  /// True for an unbuild: the finished goods are consumed and the components
  /// come back.
  final bool reverse;

  @override
  State<BuildAssemblySheet> createState() => _BuildAssemblySheetState();
}

class _BuildAssemblySheetState extends State<BuildAssemblySheet> {
  final TextEditingController _runs = TextEditingController(text: '1');
  String _location = '';

  @override
  void initState() {
    super.initState();
    _location = defaultStockLocation(context.read<SettingsProvider>());
    _runs.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _runs.dispose();
    super.dispose();
  }

  int get _runCount => int.tryParse(_runs.text.trim()) ?? 0;

  /// On-hand quantity per product at the selected location.
  Map<String, int> _availableAt(BuildContext context) {
    final products = context.watch<ProductProvider>().analyticsProducts;
    return {
      for (final product in products)
        product.id: product.availableAtLocation(_location),
    };
  }

  Future<void> _submit() async {
    final runs = _runCount;
    if (runs <= 0) {
      showErrorSnackBar(context, 'Write how many to make.');
      return;
    }
    final provider = context.read<BomProvider>();
    final units = await provider.runAssembly(
      bom: widget.bom,
      runs: runs,
      location: _location,
      userId: widget.userId,
      userName: widget.userName,
      reverse: widget.reverse,
    );
    if (!mounted) return;
    if (units == null) {
      showErrorSnackBar(
        context,
        provider.errorMessage ?? 'That did not go through.',
      );
      return;
    }
    Navigator.of(context).pop();
    showSuccessSnackBar(
      context,
      widget.reverse
          ? 'Took apart $units ${widget.bom.outputProductName}.'
          : 'Made $units ${widget.bom.outputProductName}.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final bom = widget.bom;
    final available = _availableAt(context);
    final maxRuns = runsFrom(bom, available);
    final runs = _runCount;
    final consumption = bom.consumptionFor(runs);
    final busy = context.watch<BomProvider>().isBusy;
    final locations = context.watch<SettingsProvider>().locations;
    final verb = widget.reverse ? 'Take apart' : 'Make';
    final eachTime = bom.outputQuantity;
    final units = bom.outputFor(runs);
    final outputInStock = available[bom.outputProductId] ?? 0;

    // On an unbuild the flow runs backwards, so the thing that must be in
    // stock is the finished product, not the components.
    final blocked = widget.reverse ? outputInStock < units : runs > maxRuns;
    // A line for each product, not for each line of the recipe: an old one may
    // name a product twice, and [consumption] has both together.
    final parts = {
      for (final part in bom.components) part.productId: part,
    }.values;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SlideUpSheet(
        title: '$verb ${bom.name}',
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _runs,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: InputDecoration(
                        labelText: eachTime == 1
                            ? 'How many'
                            : 'How many times',
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      icon: const Icon(Icons.expand_more_rounded),
                      initialValue: locations.contains(_location)
                          ? _location
                          : null,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Place'),
                      items: [
                        for (final location in locations)
                          DropdownMenuItem(
                            value: location,
                            child: Text(
                              location,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (value) {
                        if (value != null) setState(() => _location = value);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              // Over the whole width: under the box half of it was cut off.
              Text(
                [
                  if (eachTime > 1) '$eachTime each time.',
                  if (widget.reverse)
                    'You have $outputInStock.'
                  else if (maxRuns > 0)
                    'Your stock is enough for $maxRuns'
                        '${eachTime > 1 ? ' times' : ''}.'
                  else
                    'Not enough parts here.',
                ].join(' '),
                style: TextStyle(
                  fontSize: 13,
                  height: 1.4,
                  color: AppTheme.textSec(context),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                widget.reverse ? 'You get back' : 'You use',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 4),
              for (final (i, part) in parts.indexed) ...[
                if (i > 0) const Divider(),
                _ComponentRow(
                  name: part.productName,
                  unit: part.unit,
                  needed: consumption[part.productId] ?? 0,
                  available: available[part.productId] ?? 0,
                  // On an unbuild these come back rather than going out, so a
                  // shortfall is not a blocker.
                  checkStock: !widget.reverse,
                ),
              ],
              const SizedBox(height: 14),
              Text(
                widget.reverse ? 'You take apart' : 'You get',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 4),
              _ComponentRow(
                name: bom.outputProductName,
                unit: '',
                needed: units,
                available: outputInStock,
                checkStock: false,
              ),
              const SizedBox(height: 18),
              ShimmerButton(
                label: busy
                    ? 'Saving…'
                    : blocked && runs > 0
                    ? (widget.reverse
                          ? 'Not enough in stock'
                          : 'Not enough parts')
                    : units > 0
                    ? '$verb $units'
                    : verb,
                icon: busy || blocked ? null : Icons.check_rounded,
                onPressed: busy || runs <= 0 || blocked ? null : _submit,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One product that goes in or comes out: its toy, its name, and how many.
class _ComponentRow extends StatelessWidget {
  const _ComponentRow({
    required this.name,
    required this.unit,
    required this.needed,
    required this.available,
    required this.checkStock,
  });

  final String name;
  final String unit;
  final int needed;
  final int available;
  final bool checkStock;

  @override
  Widget build(BuildContext context) {
    final short = checkStock && needed > available;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          ProductAvatar(look: ProductLook.named(name), size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                if (checkStock)
                  Text(
                    short ? 'You have only $available' : 'You have $available',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: short ? FontWeight.w600 : FontWeight.w400,
                      color: short
                          ? AppTheme.danger(context)
                          : AppTheme.textSec(context),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          // The name keeps the most room: a long unit or a big count is drawn
          // smaller.
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 120),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                '$needed $unit'.trim(),
                style: AppTheme.display(
                  16,
                  color: short
                      ? AppTheme.danger(context)
                      : AppTheme.textPri(context),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
