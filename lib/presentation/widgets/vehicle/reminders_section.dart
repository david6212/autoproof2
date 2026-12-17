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
import '../error_retry.dart';
import '../skeleton.dart';

/// The car's reminders: what is still open, closest first, with the finished
/// ones folded away underneath.
class RemindersSection extends ConsumerStatefulWidget {
  const RemindersSection({super.key, required this.vehicle});

  final Vehicle vehicle;

  @override
  ConsumerState<RemindersSection> createState() => _RemindersSectionState();
}

class _RemindersSectionState extends ConsumerState<RemindersSection> {
  bool _showDone = false;

  String get _id => widget.vehicle.id;

  void _say(String text, {SnackBarAction? action}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text), action: action));
  }

  Future<void> _toggle(VehicleReminder r) async {
    final done = !r.isDone;
    try {
      await ref.read(vehicleRepositoryProvider).setReminderDone(_id, r.id, done);
    } catch (_) {
      _say('לא הצלחנו לעדכן את התזכורת');
      return;
    }
    final date = r.dueDate;
    final yearly =
        r.type == ReminderType.test || r.type == ReminderType.insurance;
    if (!done || !yearly || date == null) return;
    // These two come round again, and nothing else would ask. The sheet opens
    // with the date filled in and the owner decides: an old car's test is
    // sooner than a year, and only they know what the insurer wrote.
    _say(
      'סומן כבוצע',
      action: SnackBarAction(
        label: 'תזכורת לפעם הבאה',
        onPressed: () {
          if (!mounted) return;
          AddReminderSheet.show(
            context,
            _id,
            initialType: r.type,
            initialDate: CarDue.addMonths(date, 12),
          );
        },
      ),
    );
  }

  Future<void> _delete(VehicleReminder r) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('למחוק את התזכורת?'),
        content: Text(r.title, style: AppText.body),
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
    if (ok != true || !mounted) return;
    try {
      await ref.read(vehicleRepositoryProvider).deleteReminder(_id, r.id);
    } catch (_) {
      _say('לא הצלחנו למחוק את התזכורת');
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(vehicleRemindersProvider(_id));
    final km = widget.vehicle.knownKm;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text('תזכורות',
                  style: AppText.h3.copyWith(fontWeight: FontWeight.w800)),
            ),
            TextButton.icon(
              icon: const Icon(Icons.add, size: 18),
              label: const Text('הוסיפו'),
              onPressed: () => AddReminderSheet.show(context, _id),
            ),
          ],
        ),
        const SizedBox(height: AppSpace.sm),
        ...async.when(
          loading: () => const [Skeleton(height: 56)],
          // "None" would be a claim about a list that never arrived.
          error: (_, __) => [
            ErrorRetry(
              compact: true,
              message: 'לא הצלחנו לטעון את התזכורות',
              onRetry: () => ref.invalidate(vehicleRemindersProvider(_id)),
            ),
          ],
          data: (all) => _rows(all, km),
        ),
      ],
    );
  }

  List<Widget> _rows(List<VehicleReminder> all, int km) {
    final open = all.where((r) => !r.isDone).toList();
    final done = all.where((r) => r.isDone).toList();
    int rank(VehicleReminder r) {
      final d = CarDue.fromReminder(r, km);
      return d.isOverdue ? 0 : (d.isDueSoon ? 1 : 2);
    }

    // Dates come sorted from the repository; a reminder by kilometres that is
    // close has to pass a date that is not.
    final sorted = [
      for (final level in [0, 1, 2]) ...open.where((r) => rank(r) == level),
    ];

    return [
      if (open.isEmpty)
        Text(
          all.isEmpty
              ? 'אין תזכורות. תוקף הטסט נוסף אוטומטית כשמוסיפים רכב.'
              : 'אין תזכורות פתוחות.',
          style: context.text.caption,
        ),
      for (final r in sorted) _row(r, km),
      if (done.isNotEmpty) ...[
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: () => setState(() => _showDone = !_showDone),
            icon: Icon(_showDone ? Icons.expand_less : Icons.expand_more,
                size: 18),
            label: Text('כבר בוצעו (${done.length})'),
          ),
        ),
        if (_showDone)
          for (final r in done) _row(r, km),
      ],
    ];
  }

  Widget _row(VehicleReminder r, int km) => _ReminderRow(
        key: ValueKey(r.id),
        reminder: r,
        knownKm: km,
        onToggle: () => _toggle(r),
        onDelete: () => _delete(r),
      );
}

class _ReminderRow extends StatelessWidget {
  const _ReminderRow({
    super.key,
    required this.reminder,
    required this.knownKm,
    required this.onToggle,
    required this.onDelete,
  });

  final VehicleReminder reminder;
  final int knownKm;
  final VoidCallback onToggle;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final done = reminder.isDone;
    final due = CarDue.fromReminder(reminder, knownKm);
    final when = [
      if (reminder.dueDate != null) DateFormatter.format(reminder.dueDate!),
      if (reminder.dueKm != null)
        'ב-${MoneyFormatter.thousands(reminder.dueKm!)} ק"מ',
      // A finished one is not late, whatever its date says.
      if (!done && due.when.isNotEmpty) due.when,
    ].join(' · ');

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.sm),
      child: AppCard(
        padding: const EdgeInsetsDirectional.fromSTEB(
            AppSpace.xs, AppSpace.xs, AppSpace.xs, AppSpace.xs),
        child: Row(
          children: [
            IconButton(
              icon: Icon(
                done ? Icons.check_circle : Icons.radio_button_unchecked,
                color: done ? c.teal : c.textSubtle,
              ),
              tooltip: done ? 'החזירו לפתוחות' : 'סמנו כבוצע',
              onPressed: onToggle,
            ),
            const SizedBox(width: AppSpace.xs),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    reminder.title,
                    style: AppText.body.copyWith(
                      fontWeight: FontWeight.w600,
                      decoration: done ? TextDecoration.lineThrough : null,
                      color: done ? c.textMuted : null,
                    ),
                  ),
                  if (when.isNotEmpty)
                    Text(
                      when,
                      style: context.text.caption.copyWith(
                        color: done
                            ? null
                            : due.isOverdue
                                ? c.errorRed
                                : due.isDueSoon
                                    ? c.warnText
                                    : null,
                      ),
                    ),
                ],
              ),
            ),
            IconButton(
              icon: Icon(Icons.delete_outline, size: 20, color: c.textSubtle),
              tooltip: 'מחקו',
              onPressed: onDelete,
            ),
          ],
        ),
      ),
    );
  }
}
