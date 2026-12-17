import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/maintenance/maintenance_planner.dart';
import '../../core/maintenance/maintenance_schedule.dart';
import '../../data/models/vehicle.dart';
import 'vehicle_provider.dart';

/// The bundled maker tables. An unreadable file is an empty catalogue, not
/// an error: the owner's booklet interval still works without it.
final maintenanceCatalogProvider = FutureProvider<MaintenanceCatalog>((ref) async {
  try {
    final raw =
        await rootBundle.loadString('assets/data/maintenance_schedules.json');
    return MaintenanceCatalog.fromJson(
      Map<String, dynamic>.from(jsonDecode(raw) as Map),
    );
  } catch (_) {
    return MaintenanceCatalog.empty;
  }
});

/// The clock the plans are computed against. Overridden in tests.
final maintenanceClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

/// The schedule that applies to [vehicle], from the catalogue and the
/// owner's booklet interval. Null when there is neither.
MaintenanceSchedule? scheduleFor(MaintenanceCatalog catalog, Vehicle vehicle) =>
    catalog.forVehicle(
      vehicle.govSnapshot,
      ownerKm: vehicle.serviceIntervalKm,
      ownerMonths: vehicle.serviceIntervalMonths,
    );

/// What is due on one car, or null when nothing can be said about it yet:
/// the car has not loaded, its records have not loaded, or there is no
/// schedule. "Not loaded" is never reported as "nothing due".
final maintenancePlanProvider =
    Provider.family<MaintenancePlan?, String>((ref, vehicleId) {
  final vehicle = ref.watch(vehicleProvider(vehicleId)).valueOrNull;
  if (vehicle == null) return null;
  return watchPlanFor(ref, vehicle);
});

/// The plan for a vehicle the caller already holds. The bell has the whole
/// list and should not open a second stream per car to get it again.
MaintenancePlan? watchPlanFor(Ref ref, Vehicle vehicle) {
  final catalog = ref.watch(maintenanceCatalogProvider).valueOrNull;
  if (catalog == null) return null;
  final schedule = scheduleFor(catalog, vehicle);
  // Checked before the records are asked for: a car with no schedule should
  // not open a stream it has no use for.
  if (schedule == null) return null;
  final services = ref.watch(vehicleServicesProvider(vehicle.id)).valueOrNull;
  if (services == null) return null;
  return MaintenancePlanner.plan(
    schedule: schedule,
    vehicle: vehicle,
    services: services,
    now: ref.watch(maintenanceClockProvider)(),
  );
}
