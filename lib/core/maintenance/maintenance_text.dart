import '../../data/models/vehicle_reminder.dart';
import '../utils/money_formatter.dart';
import 'maintenance_planner.dart';
import 'maintenance_schedule.dart';

/// The words for "when", written once for the bell, the garage card and the
/// vehicle page, so the three never disagree about the same reminder.
class MaintenanceText {
  const MaintenanceText._();

  static String km(int value) => '${MoneyFormatter.thousands(value)} ק"מ';

  static String days(int d) {
    if (d == 0) return 'היום';
    if (d == 1) return 'מחר';
    if (d == -1) return 'עבר התאריך ביום אחד';
    if (d < 0) return 'עבר התאריך ב-${d.abs()} ימים';
    return 'בעוד $d ימים';
  }

  static String date(DateTime d) => '${d.day}/${d.month}/${d.year}';

  /// What the line is, as the owner would say it.
  static String itemTitle(MaintenanceItem i) => switch (i.action) {
        MaintenanceAction.inspect => 'בדיקת ${i.label}',
        _ => i.label,
      };

  /// When a reminder is due, by date or by mileage. A mileage figure that
  /// rests on a projection says so.
  static String reminderWhen(
    VehicleReminder r, {
    int? kmToday,
    bool projected = false,
  }) {
    final d = r.daysUntilDue;
    if (d != null) return days(d);
    final due = r.dueKm;
    if (due == null) return '';
    final left = r.kmLeftAt(kmToday);
    if (left == null) return 'ב-${km(due)}';
    final about = projected ? 'כ-' : '';
    if (left < 0) return 'עברתם את ה-${km(due)} ב$about${km(-left)}';
    if (left == 0) return 'הגעתם ל-${km(due)}';
    return 'בעוד $about${km(left)} (ב-${km(due)})';
  }

  /// When one line of a maker's schedule falls due on this car.
  static String planWhen(PlannedItem p, {bool projected = false}) {
    final parts = <String>[];
    final left = p.kmLeft;
    final due = p.dueKm;
    final about = projected ? 'כ-' : '';
    if (due != null) {
      if (left == null) {
        parts.add('ב-${km(due)}');
      } else if (left < 0) {
        parts.add('עברתם את ה-${km(due)} ב$about${km(-left)}');
      } else {
        parts.add('בעוד $about${km(left)} (ב-${km(due)})');
      }
    }
    final dl = p.daysLeft;
    if (dl != null) {
      parts.add(dl < 0 ? days(dl) : 'עד ${date(p.dueDate!)}');
    } else if (p.estimatedDate != null && (left ?? 0) >= 0) {
      parts.add('בערך ב-${date(p.estimatedDate!)} לפי קצב הנסיעה');
    }
    return parts.join(' · ');
  }
}
