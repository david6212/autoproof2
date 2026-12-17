import '../../data/models/service_record.dart';
import 'date_formatter.dart';
import 'money_formatter.dart';

/// Whether a reading fits the history it is being added to.
///
/// The rule used to be "not below the car's current mileage", which also
/// refused every service that really did happen earlier: an owner copying old
/// invoices in could only enter them oldest first, and "add the last service"
/// failed for anyone who had already typed today's mileage. What has to hold
/// is that the mileage never goes down as the dates go up.
class ServiceOdometer {
  ServiceOdometer._();

  /// Null when the reading fits, otherwise what it clashes with.
  static String? conflict({
    required List<ServiceRecord> records,
    required DateTime date,
    required int km,
    required int currentKm,
    DateTime? now,
  }) {
    final day = _day(date);
    // A record somebody already corrected is known to be wrong.
    final replaced = {for (final r in records) r.correctsServiceId};

    ServiceRecord? before;
    ServiceRecord? after;
    for (final r in records) {
      if (r.km <= 0 || replaced.contains(r.id)) continue;
      final d = _day(r.date);
      if (d.isBefore(day) && r.km > km && r.km > (before?.km ?? 0)) before = r;
      if (d.isAfter(day) && r.km < km && (after == null || r.km < after.km)) {
        after = r;
      }
    }
    if (before != null) {
      return 'ב-${DateFormatter.format(before.date)} כבר נרשמו '
          '${MoneyFormatter.thousands(before.km)} ק"מ, יותר ממה שהזנתם '
          'לתאריך מאוחר יותר. בדקו את הק"מ ואת התאריך.';
    }
    if (after != null) {
      return 'ב-${DateFormatter.format(after.date)} נרשמו רק '
          '${MoneyFormatter.thousands(after.km)} ק"מ, פחות ממה שהזנתם '
          'לתאריך מוקדם יותר. בדקו את הק"מ ואת התאריך.';
    }
    if (!day.isBefore(_day(now ?? DateTime.now())) && km < currentKm) {
      return 'ברכב כבר רשומים ${MoneyFormatter.thousands(currentKm)} ק"מ. '
          'אם הטיפול נעשה קודם, בחרו את התאריך שלו.';
    }
    return null;
  }

  static DateTime _day(DateTime d) => DateTime.utc(d.year, d.month, d.day);
}
