import '../../data/models/service_record.dart';
import '../../data/models/vehicle.dart';
import 'maintenance_schedule.dart';
import 'odometer_estimate.dart';

/// How pressing one line of the schedule is.
enum DueStatus { overdue, soon, later }

/// One line of the schedule, placed against this particular car.
class PlannedItem {
  const PlannedItem({
    required this.item,
    required this.status,
    this.dueKm,
    this.dueDate,
    this.kmLeft,
    this.daysLeft,
    this.estimatedDate,
    required this.anchored,
  });

  final MaintenanceItem item;
  final DueStatus status;
  final int? dueKm;
  final DateTime? dueDate;
  final int? kmLeft;
  final int? daysLeft;

  /// When the car is expected to reach [dueKm] at its usual pace.
  final DateTime? estimatedDate;

  /// Whether the due point counts from a service the owner logged, rather
  /// than from the maker's milestones. Only an anchored line can be called
  /// overdue: without a record the app does not know it was skipped.
  final bool anchored;

  /// Whichever of the two dates comes first — the one the owner plans by.
  DateTime? get effectiveDate {
    final a = dueDate;
    final b = estimatedDate;
    if (a == null) return b;
    if (b == null) return a;
    return a.isBefore(b) ? a : b;
  }
}

/// Everything the app can say about what is due on one car.
class MaintenancePlan {
  const MaintenancePlan({
    required this.schedule,
    required this.items,
    required this.odometer,
    required this.missingPeriodicRecord,
  });

  final MaintenanceSchedule schedule;

  /// Sorted, most pressing first.
  final List<PlannedItem> items;
  final OdometerEstimate odometer;

  /// The schedule has a periodic service but no routine service was ever
  /// logged, so its due point is the maker's milestone, not the owner's last
  /// visit. Worth one line asking for the last service.
  final bool missingPeriodicRecord;

  List<PlannedItem> get pressing =>
      items.where((i) => i.status != DueStatus.later).toList();

  PlannedItem? get next => items.isEmpty ? null : items.first;
}

/// Places a maker's schedule against one car's records and mileage.
///
/// Pure: everything comes in as arguments, including the clock, so every
/// answer it gives is testable.
class MaintenancePlanner {
  const MaintenancePlanner._();

  /// Within this distance or this many days, a line is "soon".
  static const soonKm = 1500;
  static const soonDays = 30;

  static MaintenancePlan plan({
    required MaintenanceSchedule schedule,
    required Vehicle vehicle,
    required List<ServiceRecord> services,
    required DateTime now,
  }) {
    final odo = OdometerEstimate.of(
      vehicle: vehicle,
      services: services,
      now: now,
    );
    final kmNow = odo.kmToday;
    final start = _inServiceSince(vehicle);
    final today = DateTime(now.year, now.month, now.day);

    var missingPeriodic = false;
    final planned = <PlannedItem>[];
    for (final item in schedule.items) {
      final anchor = _lastRecord(services, item.anchoredBy);
      if (item.id == 'periodic' && anchor == null) missingPeriodic = true;

      int? dueKm;
      DateTime? dueDate;
      if (anchor != null) {
        if (item.everyKm != null) dueKm = anchor.km + item.everyKm!;
        if (item.everyMonths != null) {
          dueDate = _addMonths(anchor.date, item.everyMonths!);
        }
      } else {
        if (item.everyKm != null && kmNow != null) {
          dueKm = _nextMilestone(
            current: kmNow,
            first: item.firstKm ?? item.everyKm!,
            every: item.everyKm!,
          );
        }
        if (item.everyMonths != null && start != null) {
          final months = _monthsBetween(start, today);
          final m = _nextMilestone(
            current: months,
            first: item.firstMonths ?? item.everyMonths!,
            every: item.everyMonths!,
          );
          dueDate = _addMonths(start, m);
        }
      }
      if (dueKm == null && dueDate == null) continue;

      final kmLeft = (dueKm != null && kmNow != null) ? dueKm - kmNow : null;
      final daysLeft = dueDate?.difference(today).inDays;
      final est = dueKm == null ? null : odo.dateAtKm(dueKm);
      final estDays = est?.difference(today).inDays;

      final late = anchor != null &&
          ((kmLeft != null && kmLeft < 0) || (daysLeft != null && daysLeft < 0));
      final soon = (kmLeft != null && kmLeft <= soonKm) ||
          (daysLeft != null && daysLeft <= soonDays) ||
          (estDays != null && estDays <= soonDays);
      planned.add(PlannedItem(
        item: item,
        status: late
            ? DueStatus.overdue
            : soon
                ? DueStatus.soon
                : DueStatus.later,
        dueKm: dueKm,
        dueDate: dueDate,
        kmLeft: kmLeft,
        daysLeft: daysLeft,
        estimatedDate: est,
        anchored: anchor != null,
      ));
    }

    planned.sort((a, b) {
      final s = a.status.index.compareTo(b.status.index);
      if (s != 0) return s;
      final da = a.effectiveDate;
      final db = b.effectiveDate;
      if (da != null && db != null) return da.compareTo(db);
      if (da != null) return -1;
      if (db != null) return 1;
      return (a.kmLeft ?? 1 << 30).compareTo(b.kmLeft ?? 1 << 30);
    });

    return MaintenancePlan(
      schedule: schedule,
      items: planned,
      odometer: odo,
      missingPeriodicRecord: missingPeriodic,
    );
  }

  static ServiceRecord? _lastRecord(
    List<ServiceRecord> services,
    ServiceType? type,
  ) {
    if (type == null) return null;
    ServiceRecord? best;
    for (final s in services) {
      if (s.type != type || s.isCorrection) continue;
      if (best == null || s.date.isAfter(best.date)) best = s;
    }
    return best;
  }

  /// The first milestone at or after [current] on the series
  /// first, first + every, first + 2·every, ...
  static int _nextMilestone({
    required int current,
    required int first,
    required int every,
  }) {
    if (current <= first) return first;
    final steps = (current - first + every - 1) ~/ every;
    return first + steps * every;
  }

  /// When the car started its life on the road, from the registry: the month
  /// it went on the road if known, otherwise the first day of its model year.
  static DateTime? _inServiceSince(Vehicle v) {
    final gov = v.govSnapshot ?? const {};
    final onRoad = '${gov['firstOnRoad'] ?? ''}'.trim(); // "2017-8"
    final parts = onRoad.split('-');
    if (parts.length == 2) {
      final y = int.tryParse(parts[0]);
      final m = int.tryParse(parts[1]);
      if (y != null && m != null && m >= 1 && m <= 12) return DateTime(y, m);
    }
    final year = gov['year'] is num
        ? (gov['year'] as num).toInt()
        : int.tryParse('${gov['year']}');
    if (year != null && year > 1900) return DateTime(year);
    return null;
  }

  static int _monthsBetween(DateTime a, DateTime b) =>
      (b.year - a.year) * 12 + (b.month - a.month) - (b.day < a.day ? 1 : 0);

  static DateTime _addMonths(DateTime d, int months) {
    final total = d.month - 1 + months;
    final y = d.year + total ~/ 12;
    final m = total % 12 + 1;
    final lastDay = DateTime(y, m + 1, 0).day;
    return DateTime(y, m, d.day > lastDay ? lastDay : d.day);
  }
}
