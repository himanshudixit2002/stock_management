/// The day by which a bill of [day] is to be paid.
///
/// Real udhaar is seldom "15 days". It is "on the 5th, when the salary comes":
/// that is [payDay], a day of the month. Else the customer's own days, or those of
/// the shop. Without any it is the day of the bill, which means that no day was
/// agreed.
DateTime dueDateFor({
  required DateTime day,
  int payDay = 0,
  int termDays = 0,
  int shopDays = 0,
}) {
  if (payDay > 0) {
    // No later than the 28th, which every month has.
    final wanted = payDay > 28 ? 28 : payDay;
    return day.copyWith(
      month: day.day < wanted ? day.month : day.month + 1,
      day: wanted,
    );
  }
  // By the calendar: a day is not always 24 hours long.
  return day.copyWith(day: day.day + (termDays > 0 ? termDays : shopDays));
}

/// `on the 5th of the month`, `after 15 days`, or nothing when no day is agreed.
String payRuleWords({int payDay = 0, int termDays = 0}) => payDay > 0
    ? 'on the ${nth(payDay)} of the month'
    : switch (termDays) {
        <= 0 => '',
        1 => 'the next day',
        _ => 'after $termDays days',
      };

/// `1st`, `2nd`, `11th`, `23rd`.
String nth(int n) => switch (n % 100) {
  11 || 12 || 13 => '${n}th',
  _ => switch (n % 10) {
    1 => '${n}st',
    2 => '${n}nd',
    3 => '${n}rd',
    _ => '${n}th',
  },
};
