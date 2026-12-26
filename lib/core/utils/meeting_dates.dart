import 'chat_dates.dart';
import 'date_formatter.dart';

/// A time to come, as people say it: the weekday, the date and the hour.
abstract final class MeetingDates {
  static const weekdays = [
    'יום שני',
    'יום שלישי',
    'יום רביעי',
    'יום חמישי',
    'יום שישי',
    'שבת',
    'יום ראשון',
  ];

  /// Always the full date, because it is also sent as a message and read on
  /// another day: "מחר" would then be wrong.
  static String full(DateTime d) =>
      '${weekdays[d.weekday - 1]}, ${DateFormatter.format(d)}, '
      'בשעה ${ChatDates.time(d)}';

  /// On a button, where it is read now.
  static String chip(DateTime d, {DateTime? now}) =>
      switch (DateFormatter.daysUntil(d, now: now)) {
        0 => 'היום',
        1 => 'מחר',
        _ => '${weekdays[d.weekday - 1]} ${d.day}/${d.month}',
      };
}
