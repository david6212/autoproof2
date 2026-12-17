import '../../data/models/service_record.dart';
import '../../data/models/vehicle.dart';
import '../../data/models/vehicle_reminder.dart';
import 'date_formatter.dart';
import 'money_formatter.dart';

/// One thing coming up on a car: a reminder, or the next periodic service.
///
/// The garage card, the bell and the phone notifications all read this, so a
/// due date cannot mean one thing on one of them and another on the next.
class CarDue {
  const CarDue({
    required this.title,
    this.date,
    this.kmLeft,
    this.leadDays = defaultLeadDays,
    this.today,
  });

  final String title;
  final DateTime? date;

  /// How far to go by the last known odometer. Negative once passed.
  final int? kmLeft;
  final int leadDays;

  /// For tests.
  final DateTime? today;

  static const defaultLeadDays = 21;

  /// A fortnight or so of ordinary driving: time to book, not to forget again.
  static const leadKm = 1000;

  int? get daysLeft =>
      date == null ? null : DateFormatter.daysUntil(date!, now: today);

  bool get isOverdue => (daysLeft ?? 0) < 0 || (kmLeft ?? 1) <= 0;

  bool get isDueSoon =>
      isOverdue ||
      (daysLeft != null && daysLeft! <= leadDays) ||
      (kmLeft != null && kmLeft! <= leadKm);

  /// When, in words: whichever of the two is the reason it is being shown.
  String get when {
    final km = kmLeft, days = daysLeft;
    final kmPressing = km != null && km <= leadKm;
    final daysPressing = days != null && days <= leadDays;
    if (days != null && days < 0) return daysText(days);
    if (km != null && (kmPressing && !daysPressing || km <= 0 || days == null)) {
      return kmText(km);
    }
    return days == null ? '' : daysText(days);
  }

  static String daysText(int days) {
    if (days == 0) return 'היום';
    if (days == 1) return 'מחר';
    if (days > 0) return 'בעוד $days ימים';
    final late = -days;
    return late == 1 ? 'עבר התאריך ביום אחד' : 'עבר התאריך ב-$late ימים';
  }

  static String kmText(int left) {
    if (left > 0) return 'בעוד ${MoneyFormatter.thousands(left)} ק"מ';
    if (left == 0) return 'הגיע הקילומטראז\'';
    return 'עבר ב-${MoneyFormatter.thousands(-left)} ק"מ';
  }

  /// The reminders still open, and the next service, most pressing first.
  static List<CarDue> all({
    required Vehicle vehicle,
    required List<VehicleReminder> reminders,
    required List<ServiceRecord> services,
    DateTime? now,
  }) {
    final next = nextService(vehicle: vehicle, services: services, now: now);
    final out = [
      for (final r in reminders)
        if (!r.isDone) fromReminder(r, vehicle.knownKm, now: now),
      if (next != null) next,
    ];
    int rank(CarDue d) => d.isOverdue ? 0 : (d.isDueSoon ? 1 : 2);
    out.sort((a, b) {
      final r = rank(a).compareTo(rank(b));
      if (r != 0) return r;
      return (a.daysLeft ?? 1 << 30).compareTo(b.daysLeft ?? 1 << 30);
    });
    return out;
  }

  static CarDue fromReminder(VehicleReminder r, int knownKm, {DateTime? now}) =>
      CarDue(
        title: r.title,
        date: r.dueDate,
        // An unknown odometer is not a car at zero.
        kmLeft: r.dueKm == null || knownKm <= 0 ? null : r.dueKm! - knownKm,
        leadDays: r.leadDays,
        today: now,
      );

  /// The last periodic service on record. One that a correction replaced does
  /// not count; the correction does.
  static ServiceRecord? lastRoutine(List<ServiceRecord> services) {
    final replaced = {for (final s in services) s.correctsServiceId};
    ServiceRecord? last;
    for (final s in services) {
      if (s.type != ServiceType.routine || replaced.contains(s.id)) continue;
      if (last == null || s.date.isAfter(last.date)) last = s;
    }
    return last;
  }

  /// When the next periodic service falls, by **the interval the owner copied
  /// from the car's own book** and the last service they recorded.
  ///
  /// Null without both. There is no default interval on purpose: no Israeli
  /// source publishes them per model, and the makers' own manuals give
  /// different figures for different engines and regions (Kia's prints 15,000
  /// km for one market and 10,000 for another). A wrong one from us could
  /// cost somebody their warranty.
  static CarDue? nextService({
    required Vehicle vehicle,
    required List<ServiceRecord> services,
    DateTime? now,
  }) {
    final last = lastRoutine(services);
    if (last == null || !vehicle.hasServicePlan) return null;
    final km = vehicle.serviceEveryKm, months = vehicle.serviceEveryMonths;
    return CarDue(
      title: 'טיפול תקופתי',
      date: months == null ? null : addMonths(last.date, months),
      kmLeft: km == null || last.km <= 0 || vehicle.knownKm <= 0
          ? null
          : last.km + km - vehicle.knownKm,
      today: now,
    );
  }

  /// The same day [months] later, or the month's last day when it is shorter.
  static DateTime addMonths(DateTime d, int months) {
    final lastDay = DateTime(d.year, d.month + months + 1, 0).day;
    return DateTime(d.year, d.month + months, d.day > lastDay ? lastDay : d.day);
  }
}
