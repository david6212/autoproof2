import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/maintenance/maintenance_planner.dart';
import '../../../core/maintenance/maintenance_text.dart';
import '../../../core/maintenance/odometer_estimate.dart';
import '../../../core/theme/app_dimens.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_text.dart';
import '../../../data/models/vehicle.dart';
import '../../../data/models/vehicle_reminder.dart';
import '../../providers/alert_prefs_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/maintenance_provider.dart';
import '../../providers/vehicle_draft_provider.dart';
import '../../providers/vehicle_provider.dart';
import '../../widgets/app_card.dart';
import '../../widgets/plate_text.dart';
import '../../widgets/documented_progress_meter.dart';
import '../../widgets/error_retry.dart';
import '../../widgets/guest_garage_intro.dart';
import '../../widgets/primary_button_widget.dart';
import '../../widgets/skeleton.dart';
import '../../widgets/glass.dart';
import '../../widgets/icon_tile.dart';

/// "הרכב שלי" — the owner's garage.
///
/// This is the half of the app that exists after the sale. Everything else
/// here helps someone buy a car and then has no reason to be opened again;
/// this is where a car lives for the years in between, which is the only
/// reason an owner would still have the app installed when they come to sell.
class GarageScreen extends ConsumerStatefulWidget {
  const GarageScreen({super.key});

  @override
  ConsumerState<GarageScreen> createState() => _GarageScreenState();
}

class _GarageScreenState extends ConsumerState<GarageScreen> {
  @override
  void initState() {
    super.initState();
    // Signing in lands back here, and this is where a passport built while
    // signed out becomes real. Post-frame rather than inline: it writes to
    // Firestore and to a provider, neither of which belongs in a build.
    WidgetsBinding.instance.addPostFrameCallback((_) => _claimDraft());
  }

  Future<void> _claimDraft() async {
    if (ref.read(vehicleDraftProvider) == null) return;
    final id = await ref.read(vehicleDraftProvider.notifier).claim();
    if (!mounted || id == null) return;
    context.push('/vehicle/$id');
  }

  @override
  Widget build(BuildContext context) {
    final isGuest = ref.watch(authStateProvider).valueOrNull == null;
    final vehiclesAsync = ref.watch(myVehiclesProvider);

    // No server watches for new recalls while the app is shut, so the check
    // happens here, on open. Watched but never read: it writes what it finds
    // onto the vehicle, and the cards re-render from that.
    ref.watch(recallWatchProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('הרכב שלי'),
        actions: [
          if (!isGuest && (vehiclesAsync.valueOrNull?.isNotEmpty ?? false)) ...[
            IconButton(
              icon: const Icon(Icons.key_outlined),
              tooltip: 'קניתי רכב דרך BonnetCheck',
              onPressed: () => context.push('/garage/claim'),
            ),
            IconButton(
              icon: const Icon(Icons.add),
              tooltip: 'הוסיפו רכב',
              onPressed: () => context.push('/garage/add'),
            ),
          ],
        ],
      ),
      // Not the bottom: the list runs on under the shell's glass bar. The
      // states that do not scroll are lifted clear of it instead.
      body: SafeArea(
        bottom: false,
        child: isGuest
            ? Padding(padding: EdgeInsets.only(bottom: navClearance(context)), child: const GuestGarageIntro())
            : vehiclesAsync.when(
                loading: () => const _GarageSkeleton(),
                error: (_, __) => Padding(
                  padding: EdgeInsets.only(bottom: navClearance(context)),
                  child: ErrorRetry(
                    message: 'לא הצלחנו לטעון את הרכבים',
                    onRetry: () => ref.invalidate(myVehiclesProvider),
                  ),
                ),
                data: (vehicles) => vehicles.isEmpty
                    ? Padding(padding: EdgeInsets.only(bottom: navClearance(context)), child: const _EmptyGarage())
                    : _VehicleList(vehicles: vehicles),
              ),
      ),
    );
  }
}

class _VehicleList extends StatelessWidget {
  const _VehicleList({required this.vehicles});

  final List<Vehicle> vehicles;

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      padding: EdgeInsets.fromLTRB(AppSpace.lg, AppSpace.lg, AppSpace.lg,
          AppSpace.lg + navClearance(context)),
      itemCount: vehicles.length,
      separatorBuilder: (_, __) => const SizedBox(height: AppSpace.md),
      itemBuilder: (_, i) => _VehicleCard(vehicle: vehicles[i]),
    );
  }
}

class _VehicleCard extends ConsumerWidget {
  const _VehicleCard({required this.vehicle});

  final Vehicle vehicle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gov = vehicle.govSnapshot ?? const {};
    final modelName = [gov['make'], gov['model']]
        .where((v) => v != null && '$v'.trim().isNotEmpty)
        .join(' ');
    final title = vehicle.titleWith(
      modelName.isNotEmpty ? modelName : 'הרכב שלי',
    );

    final reminders = ref.watch(vehicleRemindersProvider(vehicle.id));
    // A switch that changes nothing is worse than no switch: it tells the
    // reader they are in control when they are not.
    final remindersOn = ref.watch(alertEnabledProvider(AlertKind.reminders));
    final plan =
        remindersOn ? ref.watch(maintenancePlanProvider(vehicle.id)) : null;
    final odo = plan?.odometer ??
        OdometerEstimate.of(vehicle: vehicle, now: DateTime.now());
    final next = remindersOn
        ? _nextReminder(reminders.valueOrNull ?? const [], odo.kmToday)
        : null;
    // One strip per card. A reminder the owner set outranks the maker's
    // schedule, because it is the one they asked for.
    final nextService =
        next == null && plan != null && plan.pressing.isNotEmpty
            ? plan.pressing.first
            : null;
    final showRecalls = ref.watch(alertEnabledProvider(AlertKind.recalls));

    return AppCard(
      onTap: () => context.push('/vehicle/${vehicle.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const IconTile(icon: Icons.directions_car_rounded, size: 44),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: AppText.h3.copyWith(fontWeight: FontWeight.w800)),
                    const SizedBox(height: AppSpace.xxs),
                    PlateText(vehicle.plate),
                  ],
                ),
              ),
              if (vehicle.hasDocumentedHistory) const _DocumentedBadge(),
              Icon(Icons.chevron_left, color: context.colors.textSubtle),
            ],
          ),
          const SizedBox(height: AppSpace.lg),
          // Two figures in tiles rather than a run of grey text: the count
          // and the odometer are what an owner opens this tab to see.
          Row(
            children: [
              Expanded(
                child: _Stat(
                  icon: Icons.build_outlined,
                  value: '${vehicle.serviceCount}',
                  label: vehicle.serviceCount == 1 ? 'טיפול מתועד' : 'טיפולים מתועדים',
                ),
              ),
              const SizedBox(width: AppSpace.sm),
              Expanded(
                child: _Stat(
                  icon: Icons.speed_outlined,
                  value: vehicle.currentKm > 0
                      ? _thousands(vehicle.currentKm)
                      : '—',
                  label: 'ק"מ אחרון שנרשם',
                ),
              ),
            ],
          ),
          // Sits directly under the stats, so an owner who has started logging
          // sees how close the badge is without opening the car. This is the
          // only screen most owners look at between services.
          // Gated on the first record only: the meter draws nothing before
          // it, and a spacer around a widget that renders nothing is how the
          // listing page ended up with a hole in it. What to draw after that
          // is the widget's decision — under way, or earned and counting
          // depth. A call site that decided too is how a screen ends up
          // hiding the half the owner wanted to see.
          if (vehicle.documentedProgress.started) ...[
            const SizedBox(height: AppSpace.md),
            DocumentedProgressMeter(
              progress: vehicle.documentedProgress,
              compact: true,
            ),
          ],
          if (showRecalls && vehicle.openRecallCount > 0) ...[
            const SizedBox(height: AppSpace.md),
            _Strip(
              icon: Icons.campaign_outlined,
              text: vehicle.openRecallCount == 1
                  ? 'קריאת שירות פתוחה — התיקון ללא תשלום'
                  : '${vehicle.openRecallCount} קריאות שירות פתוחות',
              foreground: context.colors.errorRed,
              background: context.colors.errorBg,
            ),
          ],
          if (next != null) ...[
            const SizedBox(height: AppSpace.md),
            _ReminderStrip(
              reminder: next,
              kmToday: odo.kmToday,
              projected: odo.isProjected,
            ),
          ],
          if (nextService != null) ...[
            const SizedBox(height: AppSpace.md),
            _Strip(
              icon: Icons.build_outlined,
              text: '${MaintenanceText.itemTitle(nextService.item)} · '
                  '${MaintenanceText.planWhen(nextService, projected: odo.isProjected)}',
              foreground: nextService.status == DueStatus.overdue
                  ? context.colors.errorRed
                  : context.colors.warnText,
              background: nextService.status == DueStatus.overdue
                  ? context.colors.errorBg
                  : context.colors.warnBg,
            ),
          ],
        ],
      ),
    );
  }

  static VehicleReminder? _nextReminder(
    List<VehicleReminder> all,
    int? kmToday,
  ) {
    for (final r in all) {
      if (r.isDueSoonAt(kmToday)) return r;
    }
    return null;
  }
}

class _ReminderStrip extends StatelessWidget {
  const _ReminderStrip({
    required this.reminder,
    this.kmToday,
    this.projected = false,
  });

  final VehicleReminder reminder;
  final int? kmToday;
  final bool projected;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final overdue = reminder.isOverdueAt(kmToday);

    return _Strip(
      icon: overdue ? Icons.error_outline : Icons.schedule,
      text: '${reminder.title} — ${MaintenanceText.reminderWhen(
        reminder,
        kmToday: kmToday,
        projected: projected,
      )}',
      foreground: overdue ? colors.errorRed : colors.warnText,
      background: overdue ? colors.errorBg : colors.warnBg,
    );
  }
}

/// One line of tinted status on a vehicle card.
class _Strip extends StatelessWidget {
  const _Strip({
    required this.icon,
    required this.text,
    required this.foreground,
    required this.background,
  });

  final IconData icon;
  final String text;
  final Color foreground;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.md,
        vertical: AppSpace.sm,
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: foreground),
          const SizedBox(width: AppSpace.sm),
          Expanded(
            child: Text(
              text,
              style: AppText.bodySm.copyWith(
                color: foreground,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DocumentedBadge extends StatelessWidget {
  const _DocumentedBadge();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.sm,
        vertical: AppSpace.xxs,
      ),
      decoration: BoxDecoration(
        color: colors.tealLight,
        borderRadius: BorderRadius.circular(AppRadius.xs),
      ),
      child: Text(
        'תיק מתועד',
        style: AppText.bodySm.copyWith(
          color: colors.tealText,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.icon, required this.value, required this.label});

  final IconData icon;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.md, vertical: AppSpace.md),
      decoration: BoxDecoration(
        color: c.background,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: c.tealText2),
          const SizedBox(width: AppSpace.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(value,
                    style: AppText.title.copyWith(fontWeight: FontWeight.w800)),
                Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.micro),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyGarage extends StatelessWidget {
  const _EmptyGarage();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpace.xxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const HeroIcon(icon: Icons.directions_car_rounded),
            const SizedBox(height: AppSpace.xl),
            Text('אין כאן רכב עדיין',
                style: AppText.h1.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: AppSpace.sm),
            Text(
              'הוסיפו את הרכב שלכם ותוכלו לתעד טיפולים, לעקוב אחרי ההוצאות '
              'ולשמור מסמכים במקום אחד. כשתרצו למכור — הכול כבר יהיה שם.',
              textAlign: TextAlign.center,
              style: context.text.bodyMuted,
            ),
            const SizedBox(height: AppSpace.xl),
            PrimaryButton(
              label: 'הוסיפו רכב',
              onPressed: () => context.push('/garage/add'),
            ),
            const SizedBox(height: AppSpace.sm),
            TextButton(
              onPressed: () => context.push('/garage/claim'),
              child: const Text('קניתי רכב דרך BonnetCheck'),
            ),
          ],
        ),
      ),
    );
  }
}

class _GarageSkeleton extends StatelessWidget {
  const _GarageSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      padding: const EdgeInsets.all(AppSpace.lg),
      itemCount: 3,
      separatorBuilder: (_, __) => const SizedBox(height: AppSpace.md),
      itemBuilder: (_, __) => const AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Skeleton(width: 160, height: 18),
            SizedBox(height: AppSpace.sm),
            Skeleton(width: 90),
            SizedBox(height: AppSpace.lg),
            Skeleton(width: 200),
          ],
        ),
      ),
    );
  }
}


String _thousands(int n) {
  final s = n.toString();
  final buf = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
    buf.write(s[i]);
  }
  return buf.toString();
}
