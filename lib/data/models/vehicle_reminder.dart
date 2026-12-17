import '../../core/utils/insurance_renewal.dart';

enum ReminderType { test, insurance, timingBelt, serviceKm, custom }

extension ReminderTypeX on ReminderType {
  String get label => switch (this) {
        ReminderType.test => 'טסט',
        ReminderType.insurance => 'ביטוח',
        ReminderType.timingBelt => 'רצועת תזמון',
        ReminderType.serviceKm => 'טיפול לפי ק"מ',
        ReminderType.custom => 'תזכורת',
      };
}

/// Where a reminder came from.
enum ReminderSource {
  auto, // derived from official data (test expiry)
  manual, // the owner entered it
}

/// A due date or due mileage the owner wants to be reminded about.
///
/// Only [ReminderType.test] is created automatically, because the test expiry
/// is the one date that comes from the vehicle registry and is therefore a
/// fact. Everything else is entered by the owner. We deliberately do not ship
/// a table of timing-belt intervals per model: we have no licensed source for
/// it, and telling someone their belt is due — on our own authority — would be
/// a claim about the condition of their car, which is exactly what the app
/// does not do.
class VehicleReminder {
  final String id;
  final ReminderType type;
  final String title;
  final DateTime? dueDate;
  final int? dueKm;
  final bool isDone;
  final ReminderSource source;
  final DateTime createdAt;

  const VehicleReminder({
    required this.id,
    required this.type,
    required this.title,
    this.dueDate,
    this.dueKm,
    this.isDone = false,
    this.source = ReminderSource.manual,
    required this.createdAt,
  });

  /// Days until due — negative once overdue. Null when this is a mileage
  /// reminder with no date.
  int? get daysUntilDue {
    final due = dueDate;
    if (due == null) return null;
    final today = DateTime.now();
    final d = DateTime(due.year, due.month, due.day);
    final t = DateTime(today.year, today.month, today.day);
    return d.difference(t).inDays;
  }

  bool get isOverdue => !isDone && (daysUntilDue ?? 1) < 0;

  /// Within this distance a mileage reminder is "soon".
  static const soonKm = 1500;

  /// Kilometres left until [dueKm], given the car's mileage today. Null when
  /// either is unknown.
  int? kmLeftAt(int? kmToday) {
    final due = dueKm;
    if (due == null || kmToday == null) return null;
    return due - kmToday;
  }

  /// [isOverdue], also for a reminder set by mileage.
  ///
  /// A mileage reminder has no date, and the date-only check used to answer
  /// false for it forever: the owner set "timing belt at 120,000", drove past
  /// it, and the bell said nothing. [kmToday] is the app's best reading of
  /// the odometer; null when it has none, and then only the date counts.
  bool isOverdueAt(int? kmToday) {
    if (isDone) return false;
    if (isOverdue) return true;
    final left = kmLeftAt(kmToday);
    return left != null && left < 0;
  }

  /// [isDueSoon], also for a reminder set by mileage.
  bool isDueSoonAt(int? kmToday) {
    if (isDone) return false;
    if (isDueSoon) return true;
    final left = kmLeftAt(kmToday);
    return left != null && left <= soonKm;
  }

  /// Whether this should surface in the garage banner: inside its own notice
  /// period, or already overdue.
  ///
  /// Three weeks for most things, and **[InsuranceRenewal.leadDays] for
  /// insurance**. A test is an appointment you book; insurance renewal is a
  /// market you shop, and knowing early is only worth anything if there is time
  /// to compare before the policy rolls over at whatever the insurer chose.
  /// Three weeks is enough notice to comply and not enough to negotiate.
  bool get isDueSoon {
    if (isDone) return false;
    final days = daysUntilDue;
    if (days == null) return false;
    final lead =
        type == ReminderType.insurance ? InsuranceRenewal.leadDays : 21;
    return days <= lead;
  }

  factory VehicleReminder.fromFirestore(Map<String, dynamic> data, String id) {
    return VehicleReminder(
      id: id,
      type: ReminderType.values.firstWhere(
        (t) => t.name == data['type'],
        orElse: () => ReminderType.custom,
      ),
      title: data['title'] ?? '',
      dueDate: (data['dueDate'] as dynamic)?.toDate(),
      dueKm: data['dueKm'] == null
          ? null
          : (data['dueKm'] is int
              ? data['dueKm']
              : int.tryParse('${data['dueKm']}')),
      isDone: data['isDone'] == true,
      source: ReminderSource.values.firstWhere(
        (s) => s.name == data['source'],
        orElse: () => ReminderSource.manual,
      ),
      createdAt: (data['createdAt'] as dynamic)?.toDate() ?? DateTime.now(),
    );
  }

  Map<String, dynamic> toFirestore() => {
        'type': type.name,
        'title': title,
        'dueDate': dueDate,
        'dueKm': dueKm,
        'isDone': isDone,
        'source': source.name,
        'createdAt': createdAt,
      };
}
