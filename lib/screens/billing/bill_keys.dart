import 'package:flutter/widgets.dart';

import 'bill_line.dart';

/// Which number of a line is being typed.
enum BillSlot { packs, loose, price, off, gst }

/// One line of a bill while its numbers are typed on the pad.
///
/// The figures go into the fields of the line itself, so whoever looks at the
/// bill in between sees them there.
class BillKeys {
  BillKeys(this.line, {BillSlot slot = BillSlot.packs}) : _slot = slot;

  final BillLine line;

  BillSlot get slot => _slot;
  BillSlot _slot;

  /// Nothing was typed here yet, so the first figure takes the place of what
  /// stands there.
  bool _fresh = true;

  void goTo(BillSlot next) {
    _slot = next;
    _fresh = true;
  }

  TextEditingController get _field => switch (_slot) {
    BillSlot.packs => line.packs,
    BillSlot.loose => line.loose,
    BillSlot.price => line.price,
    BillSlot.off => line.discount,
    BillSlot.gst => line.tax,
  };

  bool get _isCount => _slot == BillSlot.packs || _slot == BillSlot.loose;
  bool get takesPoint => !_isCount;

  void figure(int figure) => _to('${_fresh ? '' : _field.text}$figure');

  void back() {
    final text = _field.text;
    _to(_fresh || text.isEmpty ? '' : text.substring(0, text.length - 1));
  }

  void point() {
    if (!takesPoint || !_fresh && _field.text.contains('.')) return;
    final text = _fresh ? '' : _field.text;
    _field.text = text.isEmpty ? '0.' : '$text.';
    _fresh = false;
  }

  void _to(String next) {
    final clean = next.replaceFirst(RegExp(r'^0+(?=\d)'), '');
    final parts = clean.split('.');
    final most = _isCount ? 5 : 7;
    if (parts.first.length > most || parts.length > 1 && parts[1].length > 2) {
      return;
    }
    // Nobody gives away more than all of it.
    if ((_slot == BillSlot.off || _slot == BillSlot.gst) &&
        (double.tryParse(clean) ?? 0) > 100) {
      return;
    }
    _field.text = clean;
    _fresh = false;
  }
}
