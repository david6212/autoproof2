import '../../data/models/service_record.dart';
import '../../data/models/vehicle.dart';

/// One dated odometer reading, and where it came from.
class OdometerReading {
  const OdometerReading(this.km, this.at, this.source);

  final int km;
  final DateTime at;
  final String source;
}

/// What the app can say about a car's mileage today.
///
/// **Readings only move forward from a dated fact.** Three sources exist: the
/// owner's service records, the owner's own odometer update, and the reading
/// the Ministry of Transport took at the last test. The latest of them is the
/// floor. A pace is worked out only from two readings at least a month
/// apart, and the projection from it is always labelled an estimate — the app
/// cannot see the dashboard.
class OdometerEstimate {
  const OdometerEstimate({
    required this.latest,
    this.kmPerDay,
    required this.now,
  });

  /// The newest reading, or null when the app holds none at all.
  final OdometerReading? latest;

  /// Average distance a day between the oldest and newest readings.
  final double? kmPerDay;
  final DateTime now;

  /// Readings above this pace are treated as a typo, not a pace.
  static const maxPlausibleKmPerDay = 400.0;

  /// The reading projected to today, or the latest reading if there is no
  /// pace to project with. Null when there is nothing to go on.
  int? get kmToday {
    final l = latest;
    if (l == null) return null;
    final pace = kmPerDay;
    if (pace == null) return l.km;
    final days = now.difference(l.at).inDays;
    if (days <= 0) return l.km;
    return l.km + (pace * days).round();
  }

  /// Whether [kmToday] is a projection rather than a reading.
  bool get isProjected {
    final l = latest;
    return l != null && kmPerDay != null && now.difference(l.at).inDays > 0;
  }

  /// Roughly when the car will have covered [km], given the pace. Null when
  /// there is no pace.
  DateTime? dateAtKm(int km) {
    final pace = kmPerDay;
    final today = kmToday;
    if (pace == null || pace <= 0 || today == null) return null;
    final days = ((km - today) / pace).round();
    return DateTime(now.year, now.month, now.day).add(Duration(days: days));
  }

  factory OdometerEstimate.of({
    required Vehicle vehicle,
    List<ServiceRecord> services = const [],
    required DateTime now,
  }) {
    final readings = <OdometerReading>[
      for (final s in services)
        if (s.km > 0 && !s.isCorrection)
          OdometerReading(s.km, s.date, 'טיפול'),
      // The highest documented reading, dated by the newest service. Lets a
      // caller with no service list (the garage list, the bell) still
      // project, from the vehicle document alone.
      if (vehicle.currentKm > 0 && vehicle.lastServiceAt != null)
        OdometerReading(vehicle.currentKm, vehicle.lastServiceAt!, 'טיפול'),
      if ((vehicle.reportedKm ?? 0) > 0 && vehicle.reportedKmAt != null)
        OdometerReading(vehicle.reportedKm!, vehicle.reportedKmAt!, 'עדכון שלכם'),
    ];
    final gov = vehicle.govSnapshot ?? const {};
    final testKm = gov['lastTestKm'];
    final testAt = DateTime.tryParse('${gov['lastTestDate'] ?? ''}');
    final testKmInt = testKm is num ? testKm.toInt() : int.tryParse('$testKm');
    if (testKmInt != null && testKmInt > 0 && testAt != null) {
      readings.add(OdometerReading(testKmInt, testAt, 'טסט אחרון'));
    }
    // A future-dated reading is a typo; leaving it in would freeze the pace.
    readings.removeWhere((r) => r.at.isAfter(now));
    if (readings.isEmpty) return OdometerEstimate(latest: null, now: now);

    readings.sort((a, b) => a.at.compareTo(b.at));
    // The newest date wins; on the same day, the higher reading.
    var latest = readings.last;
    for (final r in readings) {
      if (r.at == latest.at && r.km > latest.km) latest = r;
    }
    final oldest = readings.first;
    double? pace;
    final days = latest.at.difference(oldest.at).inDays;
    if (days >= 30 && latest.km > oldest.km) {
      final p = (latest.km - oldest.km) / days;
      if (p <= maxPlausibleKmPerDay) pace = p;
    }
    return OdometerEstimate(latest: latest, kmPerDay: pace, now: now);
  }
}
