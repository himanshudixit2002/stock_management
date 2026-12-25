import 'package:flutter/material.dart';

import '../../models/khata_model.dart';
import 'statement_screen.dart';

class CustomerStatementScreen extends StatelessWidget {
  const CustomerStatementScreen({super.key, this.customerId});

  final String? customerId;

  @override
  Widget build(BuildContext context) =>
      StatementScreen(side: KhataSide.customer, partyId: customerId);
}
