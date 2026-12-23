import '../../data/models/service_record.dart';
import '../maintenance/maintenance_schedule.dart';
import '../maintenance/odometer_estimate.dart';
import '../../data/models/vehicle.dart';
import '../../data/models/vehicle_reminder.dart';
import 'date_formatter.dart';
import 'money_formatter.dart';

/// One thing coming up on a car: a reminder, the next periodic service, or a
/// line of the maker's table when the app carries one for this model.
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
    this.kmEstimated = false,
  });

  /// [kmLeft] rests on a projection of the odometer from the owner's pace,
  /// not on a reading. Said in the text ("כ-"), because the app cannot see
  /// the dashboard.
  final bool kmEstimated;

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
      return kmText(km, estimated: kmEstimated);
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

  static String kmText(int left, {bool estimated = false}) {
    final about = estimated ? 'כ-' : '';
    if (left > 0) return 'בעוד $about${MoneyFormatter.thousands(left)} ק"מ';
    if (left == 0) {
      return estimated ? 'כנראה הגיע הקילומטראז\'' : 'הגיע הקילומטראז\'';
    }
    return 'עבר ב$about${estimated ? '' : '-'}${MoneyFormatter.thousands(-left)} ק"מ';
  }

  /// The reminders still open, the next service and the maker's lines,
  /// most pressing first.
  ///
  /// With [projectKm], distances are counted from today's estimated odometer
  /// (see [OdometerEstimate]) rather than from the last reading, and say so.
  /// [schedule] is the maker's table for this car, when one is bundled.
  static List<CarDue> all({
    required Vehicle vehicle,
    required List<VehicleReminder> reminders,
    required List<ServiceRecord> services,
    DateTime? now,
    bool projectKm = false,
    MaintenanceSchedule? schedule,
  }) {
    final odo = odometerFor(vehicle, services, now: now, project: projectKm);
    final next = nextService(
        vehicle: vehicle, services: services, now: now, odometer: odo);
    final out = [
      for (final r in reminders)
        if (!r.isDone)
          fromReminder(r, odo.km, now: now, kmEstimated: odo.estimated),
      if (next != null) next,
      if (schedule != null)
        ...makerDues(
            schedule: schedule,
            vehicle: vehicle,
            services: services,
            now: now,
            odometer: odo),
    ];
    int rank(CarDue d) => d.isOverdue ? 0 : (d.isDueSoon ? 1 : 2);
    out.sort((a, b) {
      final r = rank(a).compareTo(rank(b));
      if (r != 0) return r;
      return (a.daysLeft ?? 1 << 30).compareTo(b.daysLeft ?? 1 << 30);
    });
    return out;
  }

  static CarDue fromReminder(VehicleReminder r, int knownKm,
          {DateTime? now, bool kmEstimated = false}) =>
      CarDue(
        title: r.title,
        date: r.dueDate,
        // An unknown odometer is not a car at zero.
        kmLeft: r.dueKm == null || knownKm <= 0 ? null : r.dueKm! - knownKm,
        leadDays: r.leadDays,
        today: now,
        kmEstimated: kmEstimated && r.dueKm != null && knownKm > 0,
      );

  /// The odometer the distances are counted from: the last reading, or with
  /// [project] today's estimate, never below the last reading.
  static ({int km, bool estimated}) odometerFor(
    Vehicle vehicle,
    List<ServiceRecord> services, {
    DateTime? now,
    bool project = false,
  }) {
    final known = vehicle.knownKm;
    if (!project) return (km: known, estimated: false);
    final est = OdometerEstimate.of(
            vehicle: vehicle, services: services, now: now ?? DateTime.now())
        .kmToday;
    if (est == null || est <= known) return (km: known, estimated: false);
    return (km: est, estimated: true);
  }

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
    ({int km, bool estimated})? odometer,
  }) {
    final last = lastRoutine(services);
    if (last == null || !vehicle.hasServicePlan) return null;
    final km = vehicle.serviceEveryKm, months = vehicle.serviceEveryMonths;
    final odo = odometer ?? (km: vehicle.knownKm, estimated: false);
    final byKm = km != null && last.km > 0 && odo.km > 0;
    return CarDue(
      title: 'טיפול תקופתי',
      date: months == null ? null : addMonths(last.date, months),
      kmLeft: byKm ? last.km + km - odo.km : null,
      today: now,
      kmEstimated: byKm && odo.estimated,
    );
  }

  /// The last record of [type], with corrections applied as in [lastRoutine].
  static ServiceRecord? lastOfType(
      List<ServiceRecord> services, ServiceType type) {
    final replaced = {for (final s in services) s.correctsServiceId};
    ServiceRecord? last;
    for (final s in services) {
      if (s.type != type || replaced.contains(s.id)) continue;
      if (last == null || s.date.isAfter(last.date)) last = s;
    }
    return last;
  }

  /// The lines of the maker's [schedule], each placed on this car.
  ///
  /// A line whose kind of visit is on record ("anchoredBy") counts from that
  /// visit and can fall overdue. Any other line sits on the maker's own
  /// milestones, counted from the day the car went on the road and from zero
  /// on the odometer: the next one ahead. Such a line is never called
  /// overdue — the app does not know it was skipped, only that the owner
  /// never wrote it down.
  static List<CarDue> makerDues({
    required MaintenanceSchedule schedule,
    required Vehicle vehicle,
    required List<ServiceRecord> services,
    DateTime? now,
    ({int km, bool estimated})? odometer,
  }) {
    final t = now ?? DateTime.now();
    final today = DateTime(t.year, t.month, t.day);
    final odo = odometer ?? (km: vehicle.knownKm, estimated: false);
    final start = inServiceSince(vehicle);
    final out = <CarDue>[];
    for (final item in schedule.items) {
      final anchor = item.anchoredBy == null
          ? null
          : lastOfType(services, item.anchoredBy!);
      DateTime? date;
      int? kmLeft;
      if (anchor != null) {
        if (item.everyMonths != null) {
          date = addMonths(anchor.date, item.everyMonths!);
        }
        if (item.everyKm != null && anchor.km > 0 && odo.km > 0) {
          kmLeft = anchor.km + item.everyKm! - odo.km;
        }
      } else {
        if (item.everyMonths != null && start != null) {
          var m = item.firstMonths ?? item.everyMonths!;
          while (addMonths(start, m).isBefore(today)) {
            m += item.everyMonths!;
          }
          date = addMonths(start, m);
        }
        if (item.everyKm != null && odo.km > 0) {
          var k = item.firstKm ?? item.everyKm!;
          while (k <= odo.km) {
            k += item.everyKm!;
          }
          kmLeft = k - odo.km;
        }
      }
      if (date == null && kmLeft == null) continue;
      out.add(CarDue(
        title: item.action == MaintenanceAction.inspect
            ? 'בדיקת ${item.label}'
            : item.label,
        date: date,
        kmLeft: kmLeft,
        today: now,
        kmEstimated: kmLeft != null && odo.estimated,
      ));
    }
    return out;
  }

  /// When the car first went on the road, by the registry: the month it gives
  /// ("2017-8"), or January of the model year when that is all there is.
  static DateTime? inServiceSince(Vehicle v) {
    final gov = v.govSnapshot ?? const {};
    final parts = '${gov['firstOnRoad'] ?? ''}'.trim().split('-');
    if (parts.length >= 2) {
      final y = int.tryParse(parts[0]), m = int.tryParse(parts[1]);
      if (y != null && m != null && m >= 1 && m <= 12) return DateTime(y, m);
    }
    final year = gov['year'] is num
        ? (gov['year'] as num).toInt()
        : int.tryParse('${gov['year'] ?? ''}');
    return year == null ? null : DateTime(year);
  }

  /// The same day [months] later, or the month's last day when it is shorter.
  static DateTime addMonths(DateTime d, int months) {
    final lastDay = DateTime(d.year, d.month + months + 1, 0).day;
    return DateTime(d.year, d.month + months, d.day > lastDay ? lastDay : d.day);
  }
}
