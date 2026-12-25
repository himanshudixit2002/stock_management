import 'package:flutter/material.dart';

import '../../services/day_list.dart';
import '../../services/khata_service.dart';
import '../../widgets/khata/khata_remind.dart';
import '../../widgets/khata/khata_round.dart' show partyOfOwed;
import '../../widgets/khata/take_money_sheet.dart';

// Loaded with the first tap. The sheets for money and reminders are big, and
// Home is the first thing everybody waits for.

/// Reminds whoever [task] is about of what they owe.
Future<void> remindOf(BuildContext context, DayTask task) async {
  final owed = task.owed!;
  await remindParty(context, partyOfOwed(context, owed), owed.total);
}

/// Writes down that the bill of [task] was paid.
Future<void> payBillOf(BuildContext context, DayTask task) async {
  final bill = task.bill!;
  await showTakeMoney(context, KhataParty.ofBill(bill), first: bill.id);
}
