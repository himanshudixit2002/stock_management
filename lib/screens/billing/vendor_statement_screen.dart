import 'package:flutter/material.dart';

import '../../models/khata_model.dart';
import 'statement_screen.dart';

class VendorStatementScreen extends StatelessWidget {
  const VendorStatementScreen({super.key, this.vendorId});

  final String? vendorId;

  @override
  Widget build(BuildContext context) =>
      StatementScreen(side: KhataSide.supplier, partyId: vendorId);
}
