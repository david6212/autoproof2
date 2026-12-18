import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_dimens.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/car_due.dart';
import '../../../data/models/vehicle.dart';
import '../../../data/models/vehicle_reminder.dart';
import '../../providers/vehicle_provider.dart';
import '../add_reminder_sheet.dart';
import '../error_retry.dart';
import '../skeleton.dart';
import 'reminder_tile.dart';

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
              child: Text(
                'תזכורות',
                style: AppText.h3.copyWith(fontWeight: FontWeight.w800),
              ),
            ),
            TextButton.icon(
              icon: const Icon(Icons.add, size: 18),
              label: const Text('הוסיפו'),
              onPressed:
                  () => AddReminderSheet.show(
                    context,
                    _id,
                    knownKm: widget.vehicle.knownKm,
                  ),
            ),
          ],
        ),
        const SizedBox(height: AppSpace.sm),
        ...async.when(
          loading: () => const [Skeleton(height: 56)],
          // "None" would be a claim about a list that never arrived.
          error:
              (_, __) => [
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
              ? 'אין תזכורות. תוקף הטסט נוסף מהמרשם כשמוסיפים רכב.'
              : 'אין תזכורות פתוחות.',
          style: context.text.caption,
        ),
      for (final r in sorted) _row(r, km),
      if (done.isNotEmpty) ...[
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: () => setState(() => _showDone = !_showDone),
            icon: Icon(
              _showDone ? Icons.expand_less : Icons.expand_more,
              size: 18,
            ),
            label: Text('כבר בוצעו (${done.length})'),
          ),
        ),
        if (_showDone)
          for (final r in done) _row(r, km),
      ],
    ];
  }

  Widget _row(VehicleReminder r, int km) =>
      ReminderTile(key: ValueKey(r.id), vehicle: widget.vehicle, reminder: r);
}
