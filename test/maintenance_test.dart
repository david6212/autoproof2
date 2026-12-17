import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:bonnetcheck/core/constants/warning_lights.dart';
import 'package:bonnetcheck/core/maintenance/maintenance_planner.dart';
import 'package:bonnetcheck/core/maintenance/maintenance_schedule.dart';
import 'package:bonnetcheck/core/maintenance/odometer_estimate.dart';
import 'package:bonnetcheck/data/models/service_record.dart';
import 'package:bonnetcheck/data/models/vehicle.dart';
import 'package:bonnetcheck/data/models/vehicle_reminder.dart';

/// Manufacturer service schedules, the odometer estimate behind them, and
/// the warning-light reference.
///
/// The rule these guard: the app only ever states a service interval it can
/// point to a source for, and only calls something overdue when it knows
/// when it was last done.
void main() {
  final now = DateTime(2026, 12, 17);

  Vehicle car({
    Map<String, dynamic>? gov,
    int currentKm = 0,
    DateTime? lastServiceAt,
    int? reportedKm,
    DateTime? reportedKmAt,
    int? intervalKm,
    int? intervalMonths,
  }) =>
      Vehicle(
        id: 'v1',
        plate: '1234567',
        ownerId: 'me',
        govSnapshot: gov,
        currentKm: currentKm,
        lastServiceAt: lastServiceAt,
        reportedKm: reportedKm,
        reportedKmAt: reportedKmAt,
        serviceIntervalKm: intervalKm,
        serviceIntervalMonths: intervalMonths,
        createdAt: DateTime(2024, 1, 1),
      );

  ServiceRecord service(ServiceType type, DateTime date, int km,
          {String? corrects}) =>
      ServiceRecord(
        id: '${type.name}-${date.millisecondsSinceEpoch}',
        type: type,
        title: type.label,
        date: date,
        km: km,
        addedByOwnerId: 'me',
        createdAt: date,
        correctsServiceId: corrects,
      );

  group('odometer estimate', () {
    test('needs two readings at least a month apart to project', () {
      final close = OdometerEstimate.of(
        vehicle: car(),
        services: [
          service(ServiceType.repair, DateTime(2026, 12, 1), 50000),
          service(ServiceType.repair, DateTime(2026, 12, 10), 50500),
        ],
        now: now,
      );
      expect(close.kmPerDay, isNull);
      expect(close.kmToday, 50500);
      expect(close.isProjected, isFalse);
    });

    test('projects today from the pace between readings', () {
      final odo = OdometerEstimate.of(
        vehicle: car(),
        services: [
          service(ServiceType.repair, DateTime(2026, 1, 1), 40000),
          service(ServiceType.repair, DateTime(2026, 11, 17), 50000),
        ],
        now: now,
      );
      expect(odo.kmPerDay, isNotNull);
      expect(odo.isProjected, isTrue);
      expect(odo.kmToday, greaterThan(50000));
      expect(odo.dateAtKm(odo.kmToday!), DateTime(2026, 12, 17));
    });

    test('ignores readings dated in the future and corrections', () {
      final odo = OdometerEstimate.of(
        vehicle: car(),
        services: [
          service(ServiceType.repair, DateTime(2026, 6, 1), 30000),
          service(ServiceType.repair, DateTime(2027, 6, 1), 90000),
          service(ServiceType.repair, DateTime(2026, 12, 1), 99999,
              corrects: 'x'),
        ],
        now: now,
      );
      expect(odo.latest?.km, 30000);
    });

    test('an owner reading counts', () {
      final odo = OdometerEstimate.of(
        vehicle: car(reportedKm: 61000, reportedKmAt: DateTime(2026, 12, 16)),
        now: now,
      );
      expect(odo.kmToday, 61000);
    });

    test('an implausible pace is not used', () {
      final odo = OdometerEstimate.of(
        vehicle: car(),
        services: [
          service(ServiceType.repair, DateTime(2026, 9, 1), 10000),
          service(ServiceType.repair, DateTime(2026, 11, 1), 900000),
        ],
        now: now,
      );
      expect(odo.kmPerDay, isNull);
    });
  });

  group('reminders by mileage', () {
    VehicleReminder byKm(int dueKm) => VehicleReminder(
          id: 'r',
          type: ReminderType.timingBelt,
          title: 'רצועת תזמון',
          dueKm: dueKm,
          createdAt: now,
        );

    test('surface when the odometer gets close', () {
      expect(byKm(120000).isDueSoonAt(119000), isTrue);
      expect(byKm(120000).isDueSoonAt(110000), isFalse);
    });

    test('are overdue once driven past', () {
      expect(byKm(120000).isOverdueAt(121000), isTrue);
      expect(byKm(120000).isOverdueAt(119999), isFalse);
    });

    test('without an odometer reading only the date counts', () {
      expect(byKm(120000).isDueSoonAt(null), isFalse);
      expect(byKm(120000).isOverdueAt(null), isFalse);
    });
  });

  group('schedule matching', () {
    final schedule = MaintenanceSchedule.fromJson({
      'id': 't',
      'makeKeywords': ['טסלה', 'tesla'],
      'modelKeywords': ['model y'],
      'fuel': ['חשמל'],
      'source': {'title': 'Manual', 'url': 'https://example.com', 'market': 'EU'},
      'items': [
        {'id': 'a', 'label': 'x', 'action': 'replace', 'everyMonths': 12},
      ],
    })!;

    test('matches make, model and fuel', () {
      expect(
          schedule.matches({
            'make': 'טסלה ארה"ב',
            'commercialName': 'MODEL Y',
            'fuelType': 'חשמל',
          }),
          isTrue);
      expect(
          schedule.matches({
            'make': 'טויוטה',
            'commercialName': 'MODEL Y',
            'fuelType': 'חשמל',
          }),
          isFalse);
      expect(
          schedule.matches({
            'make': 'טסלה',
            'commercialName': 'MODEL 3',
            'fuelType': 'חשמל',
          }),
          isFalse);
    });

    test('a schedule without a source is refused', () {
      expect(
          MaintenanceSchedule.fromJson({
            'id': 'nosource',
            'makeKeywords': ['x'],
            'items': [
              {'id': 'a', 'label': 'x', 'action': 'replace', 'everyKm': 10000},
            ],
          }),
          isNull);
    });

    test('the owner interval replaces the periodic line', () {
      final catalog = MaintenanceCatalog([schedule]);
      final s = catalog.forVehicle(
          {'make': 'טסלה', 'commercialName': 'model y', 'fuelType': 'חשמל'},
          ownerKm: 15000);
      expect(s, isNotNull);
      expect(s!.items.where((i) => i.id == 'periodic').single.fromOwner,
          isTrue);
      expect(s.items.any((i) => i.id == 'a'), isTrue);
    });

    test('no table and no owner interval means no plan', () {
      expect(
          MaintenanceCatalog([schedule])
              .forVehicle({'make': 'סקודה'}),
          isNull);
    });

    test('the shipped catalog parses and every entry has a source', () {
      final raw = jsonDecode(
              File('assets/data/maintenance_schedules.json').readAsStringSync())
          as Map<String, dynamic>;
      final catalog = MaintenanceCatalog.fromJson(raw);
      final entries = (raw['schedules'] as List).length;
      expect(catalog.schedules.length, entries,
          reason: 'an entry was dropped, so it is missing a source or items');
      for (final s in catalog.schedules) {
        expect(s.source.url, startsWith('https://'));
        expect(s.source.checkedAt, isNotNull);
      }
    });
  });

  group('planner', () {
    final gov = {
      'make': 'טסלה',
      'commercialName': 'MODEL Y',
      'fuelType': 'חשמל',
      'firstOnRoad': '2023-3',
    };

    test('an interval with no record is upcoming, never overdue', () {
      final plan = MaintenancePlanner.plan(
        schedule: MaintenanceSchedule.ownerInterval(km: 15000, months: 12),
        vehicle: car(gov: gov, reportedKm: 47000, reportedKmAt: now),
        services: const [],
        now: now,
      );
      final p = plan.items.single;
      expect(p.anchored, isFalse);
      expect(p.status, isNot(DueStatus.overdue));
      expect(p.dueKm, 60000);
      expect(plan.missingPeriodicRecord, isTrue);
    });

    test('counts from the last service and flags it overdue', () {
      final plan = MaintenancePlanner.plan(
        schedule: MaintenanceSchedule.ownerInterval(km: 15000, months: 12),
        vehicle: car(gov: gov, reportedKm: 66000, reportedKmAt: now),
        services: [service(ServiceType.routine, DateTime(2026, 3, 1), 50000)],
        now: now,
      );
      final p = plan.items.single;
      expect(p.anchored, isTrue);
      expect(p.dueKm, 65000);
      expect(p.dueDate, DateTime(2027, 3, 1));
      expect(p.status, DueStatus.overdue);
      expect(plan.pressing, contains(p));
    });

    test('soon within the km margin', () {
      final plan = MaintenancePlanner.plan(
        schedule: MaintenanceSchedule.ownerInterval(km: 15000),
        vehicle: car(gov: gov, reportedKm: 64000, reportedKmAt: now),
        services: [service(ServiceType.routine, DateTime(2026, 3, 1), 50000)],
        now: now,
      );
      expect(plan.items.single.status, DueStatus.soon);
    });

    test('date-based items run from the date the car went on the road', () {
      final schedule = MaintenanceSchedule.fromJson({
        'id': 't',
        'makeKeywords': ['טסלה'],
        'source': {'title': 'Manual', 'url': 'https://example.com'},
        'items': [
          {'id': 'cabin', 'label': 'x', 'action': 'replace', 'everyMonths': 24},
        ],
      })!;
      final plan = MaintenancePlanner.plan(
        schedule: schedule,
        vehicle: car(gov: gov),
        services: const [],
        now: now,
      );
      // On the road March 2023, every 24 months: March 2025, then March 2027.
      expect(plan.items.single.dueDate, DateTime(2027, 3, 1));
      expect(plan.items.single.status, DueStatus.later);
    });

    test('overdue items sort first', () {
      final schedule = MaintenanceSchedule.fromJson({
        'id': 't',
        'makeKeywords': ['טסלה'],
        'source': {'title': 'Manual', 'url': 'https://example.com'},
        'items': [
          {'id': 'cabin', 'label': 'x', 'action': 'replace', 'everyMonths': 24},
          {
            'id': 'tires',
            'label': 'y',
            'action': 'rotate',
            'everyKm': 10000,
            'anchoredBy': 'tires',
          },
        ],
      })!;
      final plan = MaintenancePlanner.plan(
        schedule: schedule,
        vehicle: car(gov: gov, reportedKm: 70000, reportedKmAt: now),
        services: [service(ServiceType.tires, DateTime(2025, 1, 1), 50000)],
        now: now,
      );
      expect(plan.items.first.item.id, 'tires');
      expect(plan.items.first.status, DueStatus.overdue);
    });
  });

  group('warning lights', () {
    test('ids are unique', () {
      final ids = warningLights.map((l) => l.id).toList();
      expect(ids.toSet().length, ids.length);
    });

    test('every light says what it means and what to do', () {
      for (final l in warningLights) {
        expect(l.meaning.trim(), isNotEmpty, reason: l.id);
        expect(l.whatToDo.trim(), isNotEmpty, reason: l.id);
        expect(l.icon != null || l.badge != null, isTrue, reason: l.id);
      }
    });

    test('the red stop lights are covered', () {
      final stop = warningLights
          .where((l) => l.urgency == LightUrgency.stop)
          .map((l) => l.id);
      expect(stop, containsAll(['oil_pressure', 'coolant_temp', 'brake_system']));
    });
  });
}
