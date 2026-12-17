import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/maintenance/maintenance_planner.dart';
import '../../../core/maintenance/maintenance_text.dart';
import '../../../core/theme/app_dimens.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_text.dart';
import '../../../data/models/vehicle.dart';
import '../../providers/maintenance_provider.dart';
import '../../providers/vehicle_provider.dart';
import '../app_card.dart';
import '../primary_button_widget.dart';

/// "What is due next" on the owner's own car.
///
/// Says something only on a documented authority — the maker's published
/// table, or the interval the owner copied from their booklet — and names
/// which one under every line. With neither, it asks for the booklet
/// interval instead of guessing one.
class MaintenanceCard extends ConsumerWidget {
  const MaintenanceCard({super.key, required this.vehicle});

  final Vehicle vehicle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final catalogLoaded = ref.watch(maintenanceCatalogProvider).hasValue;
    final plan = ref.watch(maintenancePlanProvider(vehicle.id));
    final hasSchedule = catalogLoaded &&
        scheduleFor(
              ref.watch(maintenanceCatalogProvider).requireValue,
              vehicle,
            ) !=
            null;

    final shown = plan == null
        ? const <PlannedItem>[]
        : [
            ...plan.pressing,
            // At least the next line, so a car with nothing pressing still
            // says when its next service is.
            if (plan.pressing.isEmpty && plan.next != null) plan.next!,
          ].take(4).toList();

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.build_outlined, size: 20, color: colors.teal),
              const SizedBox(width: AppSpace.sm),
              const Expanded(child: Text('הטיפול הבא', style: AppText.title)),
            ],
          ),
          const SizedBox(height: AppSpace.sm),
          if (!catalogLoaded)
            Text('טוען…', style: context.text.caption)
          else if (!hasSchedule)
            Text(
              'אין לנו לוח טיפולים מהיצרן לדגם הזה. '
              'הזינו את המרווח מספר השירות של הרכב, ונזכיר לכם לפיו.',
              style: context.text.bodySmMuted,
            )
          else if (plan == null)
            Text('טוען…', style: context.text.caption)
          else ...[
            for (final p in shown)
              _PlanLine(item: p, projected: plan.odometer.isProjected),
            if (plan.missingPeriodicRecord)
              Padding(
                padding: const EdgeInsets.only(top: AppSpace.xs),
                child: Text(
                  'עוד לא נרשם טיפול תקופתי, אז המועד מחושב לפי '
                  'אבני הדרך של היצרן. רשמו את הטיפול האחרון לחישוב מדויק.',
                  style: context.text.caption,
                ),
              ),
            const SizedBox(height: AppSpace.sm),
            Text(
              _sourceLine(plan),
              style: context.text.caption,
            ),
            if (plan.schedule.note.isNotEmpty)
              Text(plan.schedule.note, style: context.text.caption),
            Text(
              _odometerLine(plan),
              style: context.text.caption,
            ),
          ],
          const SizedBox(height: AppSpace.sm),
          Wrap(
            spacing: AppSpace.sm,
            children: [
              TextButton.icon(
                icon: const Icon(Icons.speed_outlined, size: 18),
                label: const Text('עדכון ק"מ'),
                onPressed: () => OdometerSheet.show(context, vehicle),
              ),
              TextButton.icon(
                icon: const Icon(Icons.menu_book_outlined, size: 18),
                label: const Text('מרווח מספר השירות'),
                onPressed: () => ServiceIntervalSheet.show(context, vehicle),
              ),
              TextButton.icon(
                icon: const Icon(Icons.warning_amber_rounded, size: 18),
                label: const Text('מה אומרת הנורה?'),
                onPressed: () => context.push('/warning-lights'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static String _sourceLine(MaintenancePlan plan) {
    final s = plan.schedule.source;
    final fromOwner = plan.items.any((i) => i.item.fromOwner);
    if (s.ownerEntered) return '${s.label}.';
    final base = '${s.label}. בדקו מול ספר השירות שקיבלתם מהיבואן.';
    return fromOwner
        ? '$base הטיפול התקופתי לפי המרווח שהזנתם.'
        : base;
  }

  static String _odometerLine(MaintenancePlan plan) {
    final odo = plan.odometer;
    final km = odo.kmToday;
    final latest = odo.latest;
    if (km == null || latest == null) {
      return 'אין לנו קריאת ק"מ לרכב. עדכנו ק"מ כדי שנדע מתי הטיפול.';
    }
    final read = '${MaintenanceText.km(latest.km)} '
        '(${latest.source}, ${MaintenanceText.date(latest.at)})';
    return odo.isProjected
        ? 'ק"מ משוער היום: ${MaintenanceText.km(km)}, לפי קצב הנסיעה מאז $read.'
        : 'ק"מ אחרון שידוע לנו: $read.';
  }
}

class _PlanLine extends StatelessWidget {
  const _PlanLine({required this.item, required this.projected});

  final PlannedItem item;
  final bool projected;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final (icon, color) = switch (item.status) {
      DueStatus.overdue => (Icons.error_outline, colors.errorRed),
      DueStatus.soon => (Icons.schedule, colors.warnText),
      DueStatus.later => (Icons.event_available_outlined, colors.teal),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: AppSpace.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  MaintenanceText.itemTitle(item.item),
                  style: AppText.bodySm.copyWith(fontWeight: FontWeight.bold),
                ),
                Text(
                  MaintenanceText.planWhen(item, projected: projected),
                  style: context.text.caption,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Lets the owner type in what the dashboard says today.
class OdometerSheet extends ConsumerStatefulWidget {
  const OdometerSheet({super.key, required this.vehicle});

  final Vehicle vehicle;

  static Future<void> show(BuildContext context, Vehicle vehicle) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (_) => Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(context).viewInsets.bottom,
          ),
          child: OdometerSheet(vehicle: vehicle),
        ),
      );

  @override
  ConsumerState<OdometerSheet> createState() => _OdometerSheetState();
}

class _OdometerSheetState extends ConsumerState<OdometerSheet> {
  final _km = TextEditingController();
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _km.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final km = int.tryParse(_km.text);
    if (km == null || km <= 0) {
      setState(() => _error = 'הזינו את המספר שמופיע בלוח המחוונים');
      return;
    }
    // Lower than a reading a service record backs is a typo, not a reading.
    if (km < widget.vehicle.currentKm) {
      setState(() => _error =
          'נמוך מהק"מ שנרשם בטיפול האחרון (${MaintenanceText.km(widget.vehicle.currentKm)})');
      return;
    }
    setState(() => _saving = true);
    await ref
        .read(vehicleRepositoryProvider)
        .reportOdometer(widget.vehicle.id, km);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpace.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('כמה ק"מ יש לרכב היום?', style: AppText.h3),
              const SizedBox(height: AppSpace.sm),
              Text(
                'משמש רק לחישוב הטיפול הבא. לא משנה את היסטוריית הטיפולים.',
                style: context.text.caption,
              ),
              const SizedBox(height: AppSpace.lg),
              TextField(
                controller: _km,
                autofocus: true,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  labelText: 'ק"מ בלוח המחוונים',
                  errorText: _error,
                ),
              ),
              const SizedBox(height: AppSpace.xl),
              SizedBox(
                width: double.infinity,
                child: PrimaryButton(
                  label: 'שמרו',
                  loading: _saving,
                  onPressed: _save,
                ),
              ),
            ],
          ),
        ),
      );
}

/// The periodic-service interval, copied from the owner's own booklet.
class ServiceIntervalSheet extends ConsumerStatefulWidget {
  const ServiceIntervalSheet({super.key, required this.vehicle});

  final Vehicle vehicle;

  static Future<void> show(BuildContext context, Vehicle vehicle) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (_) => Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(context).viewInsets.bottom,
          ),
          child: ServiceIntervalSheet(vehicle: vehicle),
        ),
      );

  @override
  ConsumerState<ServiceIntervalSheet> createState() =>
      _ServiceIntervalSheetState();
}

class _ServiceIntervalSheetState extends ConsumerState<ServiceIntervalSheet> {
  late final _km = TextEditingController(
    text: widget.vehicle.serviceIntervalKm?.toString() ?? '',
  );
  late final _months = TextEditingController(
    text: widget.vehicle.serviceIntervalMonths?.toString() ?? '',
  );
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _km.dispose();
    _months.dispose();
    super.dispose();
  }

  Future<void> _save({bool clear = false}) async {
    final km = clear ? null : int.tryParse(_km.text);
    final months = clear ? null : int.tryParse(_months.text);
    if (!clear && (km ?? 0) <= 0 && (months ?? 0) <= 0) {
      setState(() => _error = 'הזינו ק"מ, חודשים או שניהם');
      return;
    }
    if ((km ?? 0) > 100000 || (months ?? 0) > 60) {
      setState(() => _error = 'המספר נראה גבוה מדי למרווח בין טיפולים');
      return;
    }
    setState(() => _saving = true);
    await ref.read(vehicleRepositoryProvider).setServiceInterval(
          widget.vehicle.id,
          km: km,
          months: months,
        );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final had = widget.vehicle.serviceIntervalKm != null ||
        widget.vehicle.serviceIntervalMonths != null;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(AppSpace.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('כל כמה זמן טיפול?', style: AppText.h3),
            const SizedBox(height: AppSpace.sm),
            Text(
              'העתיקו מספר השירות שקיבלתם עם הרכב, למשל 15,000 ק"מ או 12 '
              'חודשים, המוקדם מביניהם.',
              style: context.text.caption,
            ),
            const SizedBox(height: AppSpace.lg),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _km,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(labelText: 'כל כמה ק"מ'),
                  ),
                ),
                const SizedBox(width: AppSpace.md),
                Expanded(
                  child: TextField(
                    controller: _months,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration:
                        const InputDecoration(labelText: 'כל כמה חודשים'),
                  ),
                ),
              ],
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: AppSpace.sm),
                child: Text(
                  _error!,
                  style: AppText.bodySm.copyWith(color: context.colors.errorRed),
                ),
              ),
            const SizedBox(height: AppSpace.xl),
            SizedBox(
              width: double.infinity,
              child: PrimaryButton(
                label: 'שמרו',
                loading: _saving,
                onPressed: _save,
              ),
            ),
            if (had)
              Center(
                child: TextButton(
                  onPressed: _saving ? null : () => _save(clear: true),
                  child: const Text('מחקו את המרווח'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
