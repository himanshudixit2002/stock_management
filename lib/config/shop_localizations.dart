import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../utils/date_formats.dart';

/// The words of Flutter's own calendar and clock, and the order of a day as people
/// in India write it.
///
/// Without this they come from America: "Select date", "Sat, Dec 26", and whoever
/// typed 05/12/2026 for the fifth of December got the twelfth of May.
class ShopLocalizations extends DefaultMaterialLocalizations {
  const ShopLocalizations();

  static const LocalizationsDelegate<MaterialLocalizations> delegate =
      _ShopLocalizationsDelegate();

  // -- How a day is written --------------------------------------------------

  @override
  String formatCompactDate(DateTime date) =>
      AppDates.of('dd/MM/yyyy').format(date);

  @override
  String formatShortDate(DateTime date) => AppDates.day.format(date);

  @override
  String formatMediumDate(DateTime date) =>
      AppDates.of('EEE, d MMM').format(date);

  @override
  String formatFullDate(DateTime date) =>
      AppDates.of('EEEE, d MMMM yyyy').format(date);

  @override
  String formatShortMonthDay(DateTime date) => AppDates.shortDay.format(date);

  /// `5/12/2026`, also with dots, dashes or spaces, and with a short year.
  @override
  DateTime? parseCompactDate(String? inputString) {
    final parts = (inputString ?? '').trim().split(RegExp(r'[/.\-\s]+'));
    if (parts.length != 3) return null;
    final day = int.tryParse(parts[0], radix: 10);
    final month = int.tryParse(parts[1], radix: 10);
    var year = int.tryParse(parts[2], radix: 10);
    if (day == null || month == null || year == null) return null;
    if (parts[2].length == 2) year += 2000;
    if (year < 1000) return null;
    final date = DateTime(year, month, day);
    // The 31st of February is no day.
    return date.day == day && date.month == month ? date : null;
  }

  @override
  String get dateHelpText => 'dd/mm/yyyy';

  // -- Words -----------------------------------------------------------------

  @override
  String get datePickerHelpText => 'Choose a day';

  @override
  String get dateRangePickerHelpText => 'Choose the first and the last day';

  @override
  String get dateInputLabel => 'Write the day';

  @override
  String get dateRangeStartLabel => 'First day';

  @override
  String get dateRangeEndLabel => 'Last day';

  @override
  String get invalidDateFormatLabel => 'Write it like 26/12/2026';

  @override
  String get invalidDateRangeLabel => 'The last day is before the first';

  @override
  String get dateOutOfRangeLabel => 'This day cannot be chosen here';

  @override
  String get calendarModeButtonLabel => 'Show the calendar';

  @override
  String get inputDateModeButtonLabel => 'Write the day';

  @override
  String get timePickerDialHelpText => 'Choose a time';

  @override
  String get timePickerInputHelpText => 'Write the time';

  @override
  String get invalidTimeLabel => 'This is no time';

  @override
  String get dialModeButtonLabel => 'Show the clock';

  @override
  String get inputTimeModeButtonLabel => 'Write the time';
}

class _ShopLocalizationsDelegate
    extends LocalizationsDelegate<MaterialLocalizations> {
  const _ShopLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<MaterialLocalizations> load(Locale locale) =>
      SynchronousFuture(const ShopLocalizations());

  @override
  bool shouldReload(_ShopLocalizationsDelegate old) => false;
}
