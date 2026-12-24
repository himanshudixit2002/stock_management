import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../providers/billing_settings_provider.dart';

/// `GST`, or whatever the shop calls its tax.
String taxNameOf(BuildContext context) {
  final label = context
      .select<BillingSettingsProvider, String>((b) => b.settings.taxLabel)
      .trim();
  return label.isEmpty ? 'tax' : label;
}
