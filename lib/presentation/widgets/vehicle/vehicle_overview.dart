import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/guide/car_guide.dart' show Drive;
import '../../../core/theme/app_dimens.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/car_due.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../data/models/vehicle.dart';
import '../../providers/maintenance_provider.dart';
import '../../providers/vehicle_provider.dart';
import '../../screens/buyer/add_expense_screen.dart';
import '../../screens/buyer/add_service_screen.dart';
import '../add_reminder_sheet.dart';
import '../app_card.dart';
import '../garage/my_garages_section.dart';
import '../garage/nearby_washes_section.dart';
import '../icon_tile.dart';
import '../plate_text.dart';
import '../spec_tile.dart';
import 'car_assistant_card.dart';
import 'car_guide_link.dart';
import 'due_strip.dart';
import 'insurance_prompt.dart';
import 'maker_schedule_card.dart';
import 'reminders_section.dart';
import 'service_plan_card.dart';

/// The first tab of a car's page.
///
/// In the order an owner needs it: what is close, what they came to write
/// down, what is coming, and only then the facts that never change.
class VehicleOverview extends ConsumerWidget {
  const VehicleOverview({super.key, required this.vehicle});

  final Vehicle vehicle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gov = vehicle.govSnapshot ?? const {};
    final services =
        ref.watch(vehicleServicesProvider(vehicle.id)).valueOrNull ?? const [];
    final schedule = ref
        .watch(maintenanceCatalogProvider)
        .valueOrNull
        ?.forVehicle(vehicle.govSnapshot);
    final dues = CarDue.all(
      vehicle: vehicle,
      reminders:
          ref.watch(vehicleRemindersProvider(vehicle.id)).valueOrNull ??
              const [],
      services: services,
      projectKm: true,
      schedule: schedule,
    );

    return ListView(
      padding: const EdgeInsets.all(AppSpace.lg),
      children: [
        _Header(vehicle: vehicle),
        // Always one child, drawn or not. Adding and removing it would shift
        // the list, and the sections below would lose their state just as a
        // reminder in one of them is ticked off.
        Padding(
          padding: EdgeInsets.only(
              top: DueStrips.hasAny(dues, vehicle.openRecallCount)
                  ? AppSpace.md
                  : 0),
          child: DueStrips(dues: dues, openRecalls: vehicle.openRecallCount),
        ),
        const SizedBox(height: AppSpace.md),
        _QuickActions(vehicle: vehicle),
        const SizedBox(height: AppSpace.xl),
        ServicePlanCard(vehicle: vehicle),
        if (schedule != null) ...[
          const SizedBox(height: AppSpace.md),
          MakerScheduleCard(
              vehicle: vehicle, schedule: schedule, services: services),
        ],
        const SizedBox(height: AppSpace.xl),
        RemindersSection(vehicle: vehicle),
        const SizedBox(height: AppSpace.md),
        // Asked once, and gone the moment it is answered. Insurance was
        // already an option in the reminder sheet; nobody was being asked.
        InsurancePrompt(vehicleId: vehicle.id),
        _SaleCard(vehicle: vehicle),
        const SizedBox(height: AppSpace.xl),
        _Spec(gov: gov),
        CarAssistantCard(vehicle: vehicle),
        const SizedBox(height: AppSpace.md),
        CarGuideLink(drive: Drive.fromRegistry('${gov['fuelType'] ?? ''}')),
        const SizedBox(height: AppSpace.xl),
        // The garages this car has been to, then the washes anybody can add.
        // Two separate groups with their own headings, never mixed: "somewhere
        // you have been" and "somewhere that exists" are different claims.
        MyGaragesSection(vehicleId: vehicle.id, services: services),
        const NearbyWashesSection(),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.vehicle});

  final Vehicle vehicle;

  @override
  Widget build(BuildContext context) {
    final gov = vehicle.govSnapshot ?? const {};
    final model = [gov['make'], gov['model']]
        .where((v) => v != null && '$v'.trim().isNotEmpty)
        .join(' ');
    final facts = [
      if (gov['year'] != null) '${gov['year']}',
      if (vehicle.knownKm > 0)
        '${MoneyFormatter.thousands(vehicle.knownKm)} ק"מ',
    ].join('‏ · ');

    return AppCard(
      child: Row(
        children: [
          const HeroIcon(icon: Icons.directions_car_rounded, size: 56),
          const SizedBox(width: AppSpace.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  model.isEmpty ? vehicle.displayName : model,
                  style: AppText.h2.copyWith(fontWeight: FontWeight.w800),
                ),
                if (facts.isNotEmpty) ...[
                  const SizedBox(height: AppSpace.xxs),
                  Text(facts, style: context.text.bodySmMuted),
                ],
                const SizedBox(height: AppSpace.xxs),
                // Revealable here and nowhere else: it is the owner's own
                // car, and they need the number for an insurer or a transfer.
                // It returns to stars when the screen closes.
                PlateText(vehicle.plate, revealable: true),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// What an owner opens the page to write down, one tap away.
class _QuickActions extends StatelessWidget {
  const _QuickActions({required this.vehicle});

  final Vehicle vehicle;

  @override
  Widget build(BuildContext context) {
    void open(Widget screen) => Navigator.of(context)
        .push<bool>(MaterialPageRoute(builder: (_) => screen));

    final actions = [
      (Icons.build_outlined, 'טיפול', 'הוספת טיפול',
          () => open(AddServiceScreen(
                    vehicleId: vehicle.id, currentKm: vehicle.currentKm))),
      (Icons.payments_outlined, 'הוצאה', 'הוספת הוצאה',
          () => open(AddExpenseScreen(vehicleId: vehicle.id))),
      (Icons.notification_add_outlined, 'תזכורת', 'הוספת תזכורת',
          () => AddReminderSheet.show(context, vehicle.id,
              knownKm: vehicle.knownKm)),
      (Icons.speed_outlined, 'ק"מ', 'עדכון קילומטראז\'',
          () => showOdometerDialog(context, vehicle)),
    ];

    return Row(
      children: [
        for (final (i, (icon, label, full, onTap)) in actions.indexed) ...[
          if (i > 0) const SizedBox(width: AppSpace.sm),
          Expanded(
            child: Semantics(
              button: true,
              label: full,
              excludeSemantics: true,
              child: AppCard(
                padding: const EdgeInsets.symmetric(
                    vertical: AppSpace.md, horizontal: AppSpace.xs),
                onTap: onTap,
                child: Column(
                  children: [
                    Icon(icon, color: context.colors.tealText2),
                    const SizedBox(height: AppSpace.xs),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(label,
                          style: AppText.bodySm
                              .copyWith(fontWeight: FontWeight.w600)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Selling: putting the car up, or what there is to do once it is.
class _SaleCard extends StatelessWidget {
  const _SaleCard({required this.vehicle});

  final Vehicle vehicle;

  @override
  Widget build(BuildContext context) {
    final listed = vehicle.isListed;
    final carId = vehicle.activeCarId;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const IconTile(icon: Icons.sell_outlined, size: 40),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(listed ? 'הרכב מפורסם למכירה' : 'רוצים למכור?',
                        style: AppText.title
                            .copyWith(fontWeight: FontWeight.w800)),
                    const SizedBox(height: AppSpace.xxs),
                    Text(
                      listed
                          ? 'מכרתם? סמנו, והמודעה תרד.'
                          : 'פרטי הרכב והטיפולים שתיעדתם יעברו למודעה.',
                      style: context.text.caption,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.md),
          if (!listed)
            OutlinedButton(
              onPressed: () => context.push('/vehicle/${vehicle.id}/publish'),
              child: const Text('פרסמו למכירה'),
            )
          else ...[
            if (carId != null) ...[
              OutlinedButton(
                onPressed: () => context.push('/car/$carId'),
                child: const Text('לצפייה במודעה'),
              ),
              const SizedBox(height: AppSpace.xs),
            ],
            TextButton(
              onPressed: () => context.push('/vehicle/${vehicle.id}/sell'),
              child: const Text('סמנו כנמכר'),
            ),
          ],
        ],
      ),
    );
  }
}

/// What the registry said, with where it came from right beneath it.
class _Spec extends StatelessWidget {
  const _Spec({required this.gov});

  final Map<String, dynamic> gov;

  @override
  Widget build(BuildContext context) {
    // SpecTileGrid, not a Wrap of fixed-width boxes: it pairs the tiles,
    // keeps each row's heights equal, and refuses to stretch a lone tile to
    // full width.
    final tiles = [
      for (final (icon, label, key) in const [
        (Icons.local_gas_station_outlined, 'סוג דלק', 'fuelType'),
        (Icons.palette_outlined, 'צבע', 'color'),
        (Icons.tune, 'רמת גימור', 'trim'),
      ])
        if ('${gov[key] ?? ''}'.trim().isNotEmpty)
          SpecTile(icon: icon, label: label, value: '${gov[key]}'),
    ];
    if (tiles.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('מפרט רשמי',
              style: AppText.h3.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: AppSpace.md),
          SpecTileGrid(tiles: tiles),
          const SizedBox(height: AppSpace.sm),
          Text(
            'הנתונים נמשכו ממרשם כלי הרכב של משרד התחבורה בעת הוספת הרכב. '
            'BonnetCheck אינה מאמתת אותם ואינה מעידה על מצב הרכב.',
            style: context.text.caption,
          ),
        ],
      ),
    );
  }
}
