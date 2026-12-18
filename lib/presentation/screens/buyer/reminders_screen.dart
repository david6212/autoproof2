import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart' show popOrHome;
import '../../../core/theme/app_dimens.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/car_due.dart';
import '../../../data/models/vehicle.dart';
import '../../../data/models/vehicle_reminder.dart';
import '../../providers/auth_provider.dart';
import '../../providers/vehicle_provider.dart';
import '../../widgets/add_reminder_sheet.dart';
import '../../widgets/app_card.dart';
import '../../widgets/error_retry.dart';
import '../../widgets/guest_prompt_view.dart';
import '../../widgets/icon_tile.dart';
import '../../widgets/phone_alerts.dart';
import '../../widgets/primary_button_widget.dart';
import '../../widgets/skeleton.dart';
import '../../widgets/vehicle/reminder_tile.dart';

/// Every car's reminders in one list, by how soon they matter.
///
/// The car's own page shows that car's. This is for the question an owner
/// actually asks, "what do I have coming up", which does not start from a car.
class RemindersScreen extends ConsumerWidget {
  const RemindersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isGuest = ref.watch(authStateProvider).valueOrNull == null;
    final vehicles = ref.watch(myVehiclesProvider);

    return Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: () => popOrHome(context)),
        title: const Text('תזכורות'),
      ),
      floatingActionButton:
          (vehicles.valueOrNull?.isNotEmpty ?? false)
              ? FloatingActionButton.extended(
                onPressed: () => addReminderFor(context, vehicles.value!),
                icon: const Icon(Icons.add),
                label: const Text('תזכורת חדשה'),
              )
              : null,
      body: SafeArea(
        child:
            isGuest
                ? const GuestPromptView(
                  icon: Icons.notifications_none,
                  title: 'התזכורות לרכב שלכם',
                  body: 'התחברו כדי לקבל תזכורת על טסט, ביטוח וטיפולים.',
                )
                : vehicles.when(
                  loading:
                      () => const Padding(
                        padding: EdgeInsets.all(AppSpace.lg),
                        child: Skeleton(height: 70),
                      ),
                  error:
                      (_, __) => ErrorRetry(
                        message: 'לא הצלחנו לטעון את הרכבים',
                        onRetry: () => ref.invalidate(myVehiclesProvider),
                      ),
                  data:
                      (list) =>
                          list.isEmpty
                              ? const _NoCar()
                              : _Lists(vehicles: list),
                ),
      ),
    );
  }

  /// With one car there is nothing to ask.
  static Future<void> addReminderFor(
    BuildContext context,
    List<Vehicle> vehicles,
  ) async {
    final v =
        vehicles.length == 1
            ? vehicles.single
            : await showModalBottomSheet<Vehicle>(
              context: context,
              builder:
                  (c) => SafeArea(
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Padding(
                            padding: EdgeInsets.all(AppSpace.lg),
                            child: Text('לאיזה רכב?', style: AppText.subtitle),
                          ),
                          for (final v in vehicles)
                            ListTile(
                              leading: const IconTile(
                                icon: Icons.directions_car_outlined,
                                size: 36,
                              ),
                              title: Text(v.displayName),
                              onTap: () => Navigator.of(c).pop(v),
                            ),
                        ],
                      ),
                    ),
                  ),
            );
    if (v == null || !context.mounted) return;
    await AddReminderSheet.show(context, v.id, knownKm: v.knownKm);
  }
}

class _NoCar extends StatelessWidget {
  const _NoCar();

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpace.xxl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const HeroIcon(icon: Icons.notifications_none),
          const SizedBox(height: AppSpace.lg),
          const Text('עוד אין כאן רכב', style: AppText.h3),
          const SizedBox(height: AppSpace.sm),
          Text(
            'הוסיפו את הרכב שלכם, ותוקף הטסט ייכנס לכאן מהמרשם.',
            textAlign: TextAlign.center,
            style: context.text.bodyMuted,
          ),
          const SizedBox(height: AppSpace.xl),
          PrimaryButton(
            label: 'הוסיפו רכב',
            onPressed: () => context.push('/garage/add'),
          ),
        ],
      ),
    ),
  );
}

/// One entry in the list: a reminder, or a service the car's book says is
/// coming. The second has nothing to tick: it is done by logging the service.
class _Item {
  _Item.reminder(this.vehicle, VehicleReminder this.reminder)
    : due = CarDue.fromReminder(reminder, vehicle.knownKm);
  _Item.service(this.vehicle, this.due) : reminder = null;

  final Vehicle vehicle;
  final VehicleReminder? reminder;
  final CarDue due;

  int get rank => due.isOverdue ? 0 : (due.isDueSoon ? 1 : 2);
}

class _Lists extends ConsumerStatefulWidget {
  const _Lists({required this.vehicles});

  final List<Vehicle> vehicles;

  @override
  ConsumerState<_Lists> createState() => _ListsState();
}

class _ListsState extends ConsumerState<_Lists> {
  bool _showDone = false;

  @override
  Widget build(BuildContext context) {
    final many = widget.vehicles.length > 1;
    final open = <_Item>[];
    final done = <_Item>[];
    final failed = <Vehicle>[];
    var loading = false;

    for (final v in widget.vehicles) {
      final async = ref.watch(vehicleRemindersProvider(v.id));
      if (async.hasError && !async.hasValue) failed.add(v);
      if (async.isLoading && !async.hasValue) loading = true;
      for (final r in async.valueOrNull ?? const <VehicleReminder>[]) {
        (r.isDone ? done : open).add(_Item.reminder(v, r));
      }
      if (v.hasServicePlan) {
        final next = CarDue.nextService(
          vehicle: v,
          services:
              ref.watch(vehicleServicesProvider(v.id)).valueOrNull ?? const [],
        );
        if (next != null) open.add(_Item.service(v, next));
      }
    }
    open.sort((a, b) {
      final r = a.rank.compareTo(b.rank);
      if (r != 0) return r;
      return (a.due.daysLeft ?? 1 << 30).compareTo(b.due.daysLeft ?? 1 << 30);
    });

    Widget item(_Item i) =>
        i.reminder != null
            ? ReminderTile(
              key: ValueKey('${i.vehicle.id}/${i.reminder!.id}'),
              vehicle: i.vehicle,
              reminder: i.reminder!,
              showCar: many,
            )
            : _ServiceDue(item: i, showCar: many);

    final groups = [
      ('עבר המועד', open.where((i) => i.rank == 0).toList()),
      ('בקרוב', open.where((i) => i.rank == 1).toList()),
      ('בהמשך', open.where((i) => i.rank == 2).toList()),
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.lg,
        AppSpace.lg,
        96,
      ),
      children: [
        for (final v in failed)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpace.md),
            child: ErrorRetry(
              compact: true,
              message: 'לא הצלחנו לטעון את התזכורות של ${v.displayName}',
              onRetry: () => ref.invalidate(vehicleRemindersProvider(v.id)),
            ),
          ),
        if (loading && open.isEmpty)
          const Skeleton(height: 70)
        else if (open.isEmpty && failed.isEmpty)
          AppCard(
            child: Column(
              children: [
                const HeroIcon(icon: Icons.event_available_outlined, size: 56),
                const SizedBox(height: AppSpace.md),
                const Text('אין תזכורות פתוחות', style: AppText.subtitle),
                const SizedBox(height: AppSpace.xs),
                Text(
                  'אפשר להוסיף תזכורת לביטוח, לרצועת תזמון או לכל דבר אחר.',
                  textAlign: TextAlign.center,
                  style: context.text.caption,
                ),
              ],
            ),
          ),
        for (final (title, items) in groups)
          if (items.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpace.xs,
                AppSpace.sm,
                AppSpace.xs,
                AppSpace.sm,
              ),
              child: Text(title, style: AppText.subtitle),
            ),
            for (final i in items) item(i),
          ],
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
            for (final i in done) item(i),
        ],
        const SizedBox(height: AppSpace.lg),
        const PhoneAlertsTile(),
      ],
    );
  }
}

/// The next service by the owner's own interval. Read only: it moves when the
/// service is logged, and the interval is changed on the car's page.
class _ServiceDue extends StatelessWidget {
  const _ServiceDue({required this.item, required this.showCar});

  final _Item item;
  final bool showCar;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final due = item.due;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.sm),
      child: AppCard(
        onTap: () => context.push('/vehicle/${item.vehicle.id}'),
        padding: const EdgeInsets.all(AppSpace.md),
        child: Row(
          children: [
            Icon(Icons.build_outlined, size: 20, color: c.tealText2),
            const SizedBox(width: AppSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    due.title,
                    style: AppText.body.copyWith(fontWeight: FontWeight.w600),
                  ),
                  Text(
                    [
                      if (due.when.isNotEmpty) due.when,
                      'לפי המרווח שהזנתם מספר הרכב',
                    ].join(' · '),
                    style: context.text.caption.copyWith(
                      color:
                          due.isOverdue
                              ? c.errorRed
                              : due.isDueSoon
                              ? c.warnText
                              : null,
                    ),
                  ),
                  if (showCar)
                    Text(item.vehicle.displayName, style: context.text.micro),
                ],
              ),
            ),
            Icon(Icons.chevron_right, color: c.textSubtle),
          ],
        ),
      ),
    );
  }
}
