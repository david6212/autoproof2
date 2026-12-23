import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/maintenance/maintenance_schedule.dart';
import '../../../core/theme/app_dimens.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/car_due.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../data/models/service_record.dart';
import '../../../data/models/vehicle.dart';
import '../app_card.dart';
import '../icon_tile.dart';

/// The lines of the maker's own maintenance table, for the few models the app
/// carries one for. Every one names its document and the market it was
/// written for, because an Israeli importer's booklet can differ.
class MakerScheduleCard extends StatelessWidget {
  const MakerScheduleCard({
    super.key,
    required this.vehicle,
    required this.schedule,
    required this.services,
  });

  final Vehicle vehicle;
  final MaintenanceSchedule schedule;
  final List<ServiceRecord> services;

  @override
  Widget build(BuildContext context) {
    final odo = CarDue.odometerFor(vehicle, services, project: true);
    final dues = CarDue.makerDues(
      schedule: schedule,
      vehicle: vehicle,
      services: services,
      odometer: odo,
    );
    final url = schedule.source.url;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const IconTile(icon: Icons.fact_check_outlined, size: 40),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: Text('עוד לפי היצרן',
                    style: AppText.title.copyWith(fontWeight: FontWeight.w800)),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.md),
          for (final d in dues) _Line(due: d),
          if (schedule.note.isNotEmpty) ...[
            const SizedBox(height: AppSpace.xs),
            Text(schedule.note, style: context.text.caption),
          ],
          const SizedBox(height: AppSpace.xs),
          Text(
            '${schedule.source.label}. בדקו מול ספר השירות שקיבלתם מהיבואן.',
            style: context.text.caption,
          ),
          if (odo.estimated)
            Text('הק"מ היום הוא הערכה לפי הקצב שלכם עד עכשיו.',
                style: context.text.caption),
          if (url != null && url.isNotEmpty)
            TextButton.icon(
              icon: const Icon(Icons.open_in_new, size: 16),
              label: const Text('המקור'),
              onPressed: () => launchUrl(Uri.parse(url),
                  mode: LaunchMode.externalApplication),
            ),
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.due});

  final CarDue due;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final color = due.isOverdue
        ? c.errorRed
        : due.isDueSoon
            ? c.warnText
            : null;
    final detail = [
      due.when,
      if (due.date != null) 'עד ${DateFormatter.format(due.date!)}',
    ].where((s) => s.isNotEmpty).join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            due.isOverdue ? Icons.error_outline : Icons.schedule,
            size: 18,
            color: color ?? c.teal,
          ),
          const SizedBox(width: AppSpace.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(due.title, style: AppText.bodySm),
                Text(detail,
                    style: context.text.caption.copyWith(color: color)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
