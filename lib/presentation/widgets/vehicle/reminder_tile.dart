import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_dimens.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/car_due.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../data/models/vehicle.dart';
import '../../../data/models/vehicle_reminder.dart';
import '../../providers/vehicle_provider.dart';
import '../add_reminder_sheet.dart';
import '../app_card.dart';

IconData reminderIcon(ReminderType type) => switch (type) {
  ReminderType.test => Icons.fact_check_outlined,
  ReminderType.insurance => Icons.shield_outlined,
  ReminderType.timingBelt => Icons.settings_outlined,
  ReminderType.serviceKm => Icons.build_outlined,
  ReminderType.custom => Icons.notifications_none,
};

/// One reminder: tick it, tap it to change it, or delete it.
///
/// The car's page and the list of every car's reminders both draw this, so
/// ticking one off means the same thing on both.
class ReminderTile extends ConsumerWidget {
  const ReminderTile({
    super.key,
    required this.vehicle,
    required this.reminder,
    this.showCar = false,
  });

  final Vehicle vehicle;
  final VehicleReminder reminder;

  /// Say whose it is: only where reminders of several cars are mixed.
  final bool showCar;

  // Everything the snack bar needs is taken before the write. Ticking one off
  // moves it to another part of the list, and by the time the answer is back
  // this widget may be gone.
  Future<void> _toggle(BuildContext context, WidgetRef ref) async {
    final r = reminder;
    final repo = ref.read(vehicleRepositoryProvider);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final done = !r.isDone;

    void say(String text, {SnackBarAction? action}) =>
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(text), action: action));

    Future<bool> set(bool value) async {
      try {
        await repo.setReminderDone(vehicle.id, r.id, value);
        return true;
      } catch (_) {
        say('לא הצלחנו לעדכן את התזכורת');
        return false;
      }
    }

    if (!await set(done) || !done) return;

    final date = r.dueDate;
    final yearly =
        r.type == ReminderType.test || r.type == ReminderType.insurance;
    if (!yearly || date == null) {
      say(
        'סומן כבוצע',
        action: SnackBarAction(label: 'בטלו', onPressed: () => set(false)),
      );
      return;
    }
    // These two come round again, and nothing else would ask. The sheet opens
    // with the date filled in and the owner decides: an old car's test is
    // sooner than a year, and only they know what the insurer wrote.
    say(
      'סומן כבוצע',
      action: SnackBarAction(
        label: 'תזכורת לפעם הבאה',
        onPressed: () {
          if (!navigator.mounted) return;
          AddReminderSheet.show(
            navigator.context,
            vehicle.id,
            initialType: r.type,
            initialDate: CarDue.addMonths(date, 12),
            knownKm: vehicle.knownKm,
          );
        },
      ),
    );
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final repo = ref.read(vehicleRepositoryProvider);
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder:
          (c) => AlertDialog(
            title: const Text('למחוק את התזכורת?'),
            content: Text(reminder.title, style: AppText.body),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(c).pop(false),
                child: const Text('ביטול'),
              ),
              TextButton(
                onPressed: () => Navigator.of(c).pop(true),
                child: const Text('מחקו'),
              ),
            ],
          ),
    );
    if (ok != true) return;
    try {
      await repo.deleteReminder(vehicle.id, reminder.id);
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('לא הצלחנו למחוק את התזכורת')),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final r = reminder;
    final done = r.isDone;
    final due = CarDue.fromReminder(r, vehicle.knownKm);
    final when = [
      if (r.dueDate != null) DateFormatter.format(r.dueDate!),
      if (r.dueKm != null) 'ב-${MoneyFormatter.thousands(r.dueKm!)} ק"מ',
      // A finished one is not late, whatever its date says.
      if (!done && due.when.isNotEmpty) due.when,
      // Counting towards a mileage nobody told us cannot warn anybody.
      if (!done && r.dueKm != null && vehicle.knownKm <= 0) 'חסר הק"מ של הרכב',
    ].join(' · ');

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.sm),
      child: AppCard(
        padding: const EdgeInsets.all(AppSpace.xs),
        child: Row(
          children: [
            IconButton(
              icon: Icon(
                done ? Icons.check_circle : Icons.radio_button_unchecked,
                color: done ? c.teal : c.textSubtle,
              ),
              tooltip: done ? 'החזירו לפתוחות' : 'סמנו כבוצע',
              onPressed: () => _toggle(context, ref),
            ),
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(AppRadius.sm),
                onTap:
                    () => AddReminderSheet.show(
                      context,
                      vehicle.id,
                      editing: r,
                      knownKm: vehicle.knownKm,
                    ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: AppSpace.sm,
                    horizontal: AppSpace.xs,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        reminderIcon(r.type),
                        size: 20,
                        color: done ? c.textSubtle : c.tealText2,
                      ),
                      const SizedBox(width: AppSpace.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              r.title,
                              style: AppText.body.copyWith(
                                fontWeight: FontWeight.w600,
                                decoration:
                                    done ? TextDecoration.lineThrough : null,
                                color: done ? c.textMuted : null,
                              ),
                            ),
                            if (when.isNotEmpty)
                              Text(
                                when,
                                style: context.text.caption.copyWith(
                                  color:
                                      done
                                          ? null
                                          : due.isOverdue
                                          ? c.errorRed
                                          : due.isDueSoon
                                          ? c.warnText
                                          : null,
                                ),
                              ),
                            if (showCar)
                              Text(
                                vehicle.displayName,
                                style: context.text.micro,
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            IconButton(
              icon: Icon(Icons.delete_outline, size: 20, color: c.textSubtle),
              tooltip: 'מחקו',
              onPressed: () => _delete(context, ref),
            ),
          ],
        ),
      ),
    );
  }
}
