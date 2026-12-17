import '../../data/models/vehicle.dart';
import 'car_due.dart';

/// One notification the phone is asked to show later.
class PlannedAlert {
  const PlannedAlert({
    required this.at,
    required this.title,
    required this.body,
    required this.route,
  });

  final DateTime at;
  final String title;
  final String body;
  final String route;
}

/// Which notifications to leave with the phone, worked out from the dates
/// already in the garage.
///
/// The phone keeps them itself, so nothing has to be sent to it: no server,
/// no push token and no paid plan. The price is that it knows only what the
/// app knew the last time it was open, which for a test or an insurance date
/// is enough.
abstract final class PhoneAlertPlan {
  /// Mid-morning: awake, and a garage is open.
  static const hour = 10;

  /// How long an odometer reading is worth anything to a reminder that counts
  /// kilometres. The app cannot see the dashboard, so it asks.
  static const readingDays = 60;

  /// Android caps what one app may have waiting. Nearest first.
  static const max = 50;

  static List<PlannedAlert> build({
    required List<Vehicle> vehicles,
    required List<CarDue> Function(Vehicle) duesOf,
    required DateTime now,
  }) {
    final out = <PlannedAlert>[];
    DateTime morning(DateTime d, int daysBefore) =>
        DateTime(d.year, d.month, d.day - daysBefore, hour);

    for (final v in vehicles) {
      final dues = duesOf(v);
      for (final d in dues) {
        final date = d.date;
        if (date == null) continue;
        // When it starts to matter, a week before, and on the day.
        for (final before in {d.leadDays, 7, 0}) {
          final at = morning(date, before);
          if (!at.isAfter(now)) continue;
          out.add(PlannedAlert(
            at: at,
            title: '${d.title} · ${CarDue.daysText(before)}',
            body: v.displayName,
            route: '/vehicle/${v.id}',
          ));
        }
      }

      if (v.serviceEveryKm != null || dues.any((d) => d.kmLeft != null)) {
        final read = v.odometerAt ?? v.lastServiceAt ?? v.createdAt;
        var at = morning(read, -readingDays);
        if (!at.isAfter(now)) at = morning(now, -1);
        out.add(PlannedAlert(
          at: at,
          title: 'כמה ק"מ עכשיו ברכב?',
          body: '${v.displayName} · עדכנו, ונדע להזכיר על הטיפול בזמן',
          route: '/vehicle/${v.id}',
        ));
      }
    }
    out.sort((a, b) => a.at.compareTo(b.at));
    return out.take(max).toList();
  }
}
