import 'date_formatter.dart';

/// Dates as a conversation shows them, by calendar day.
///
/// Until 12/2026 both chat screens printed hours alone, so a message from last
/// month read exactly like one from this morning.
abstract final class ChatDates {
  static const _weekdays = [
    'יום שני',
    'יום שלישי',
    'יום רביעי',
    'יום חמישי',
    'יום שישי',
    'שבת',
    'יום ראשון',
  ];

  static String time(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:'
      '${d.minute.toString().padLeft(2, '0')}';

  static bool sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  /// The separator between two days of a conversation.
  static String day(DateTime d, {DateTime? now}) {
    final ago = -DateFormatter.daysUntil(d, now: now);
    // A phone clock running ahead still means "today", not a date to come.
    if (ago <= 0) return 'היום';
    if (ago == 1) return 'אתמול';
    if (ago < 7) return _weekdays[d.weekday - 1];
    return DateFormatter.format(d);
  }

  /// The stamp on a row of the chat list: the hour today, the day before that.
  static String stamp(DateTime d, {DateTime? now}) =>
      DateFormatter.daysUntil(d, now: now) >= 0 ? time(d) : day(d, now: now);
}
