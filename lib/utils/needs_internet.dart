import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../providers/khata_provider.dart';
import 'dialogs.dart';

/// Whether there is no internet now, and says so. For what has to ask the database
/// before it writes: without a word the button would only turn grey for a while.
bool isWithoutInternet(BuildContext context) {
  if (context.read<KhataProvider?>()?.isOnline ?? true) return false;
  showInfoSnackBar(
    context,
    'This needs the internet. Try again when it is back.',
  );
  return true;
}
