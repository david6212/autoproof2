import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bonnetcheck/app/theme.dart';

import 'package:bonnetcheck/core/maintenance/maintenance_schedule.dart';
import 'package:bonnetcheck/core/maintenance/odometer_estimate.dart';
import 'package:bonnetcheck/core/utils/car_due.dart';
import 'package:bonnetcheck/data/models/service_record.dart';
import 'package:bonnetcheck/data/models/vehicle.dart';
import 'package:bonnetcheck/data/models/vehicle_reminder.dart';
import 'package:bonnetcheck/presentation/widgets/vehicle/maker_schedule_card.dart';

/// The maker's own maintenance lines, and the odometer estimate the
/// distances are counted from (12/2026).
///
/// The rule these guard: a line is shown only from a table with a source,
/// and only a line counted from a visit on record can be called overdue.
void main() {
  final now = DateTime(2026, 12, 17);

  const teslaGov = {
    'make': 'טסלה',
    'commercialName': 'MODEL Y',
    'fuelType': 'חשמל',
    'firstOnRoad': '2023-3',
  };

  Vehicle car({
    Map<String, dynamic>? gov = teslaGov,
    int currentKm = 0,
    DateTime? lastServiceAt,
    int? odometerKm,
    DateTime? odometerAt,
  }) =>
      Vehicle(
        id: 'v1',
        plate: '1234567',
        ownerId: 'me',
        govSnapshot: gov,
        currentKm: currentKm,
        lastServiceAt: lastServiceAt,
        odometerKm: odometerKm,
        odometerAt: odometerAt,
        createdAt: DateTime(2024, 1, 1),
      );

  ServiceRecord service(ServiceType type, DateTime date, int km,
          {String? corrects}) =>
      ServiceRecord(
        id: '${type.name}-${date.millisecondsSinceEpoch}-$km',
        type: type,
        title: type.label,
        date: date,
        km: km,
        addedByOwnerId: 'me',
        createdAt: date,
        correctsServiceId: corrects,
      );

  MaintenanceSchedule table(List<Map<String, dynamic>> items) =>
      MaintenanceSchedule.fromJson({
        'id': 't',
        'makeKeywords': ['טסלה', 'tesla'],
        'modelKeywords': ['model y'],
        'fuel': ['חשמל'],
        'source': {
          'title': 'Manual',
          'url': 'https://example.com',
          'market': 'EU',
        },
        'items': items,
      })!;

  group('odometer estimate', () {
    test('needs two readings at least a month apart to project', () {
      final odo = OdometerEstimate.of(
        vehicle: car(),
        services: [
          service(ServiceType.repair, DateTime(2026, 12, 1), 50000),
          service(ServiceType.repair, DateTime(2026, 12, 10), 50500),
        ],
        now: now,
      );
      expect(odo.kmPerDay, isNull);
      expect(odo.kmToday, 50500);
      expect(odo.isProjected, isFalse);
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
      expect(odo.isProjected, isTrue);
      expect(odo.kmToday, greaterThan(50000));
    });

    test('drops readings dated in the future and corrections', () {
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

    test('the owner\'s own reading counts', () {
      final odo = OdometerEstimate.of(
        vehicle: car(odometerKm: 61000, odometerAt: DateTime(2026, 12, 16)),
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

  group('reminders by km, projected', () {
    final reminder = VehicleReminder(
      id: 'r',
      type: ReminderType.timingBelt,
      title: 'רצועת תזמון',
      dueKm: 60000,
      createdAt: now,
    );
    // 10,000 km in 300 days, last read 46 days ago at 50,000.
    final readings = [
      service(ServiceType.repair, DateTime(2026, 1, 5), 40000),
      service(ServiceType.repair, DateTime(2026, 11, 1), 50000),
    ];

    test('without projectKm the last reading counts, as before', () {
      final d = CarDue.all(
        vehicle: car(currentKm: 50000, lastServiceAt: DateTime(2026, 11, 1)),
        reminders: [reminder],
        services: readings,
        now: now,
      ).single;
      expect(d.kmLeft, 10000);
      expect(d.kmEstimated, isFalse);
      expect(d.when, isNot(contains('כ-')));
    });

    test('with projectKm the distance shrinks and says it is an estimate', () {
      final d = CarDue.all(
        vehicle: car(currentKm: 50000, lastServiceAt: DateTime(2026, 11, 1)),
        reminders: [reminder],
        services: readings,
        now: now,
        projectKm: true,
      ).single;
      expect(d.kmLeft, lessThan(10000));
      expect(d.kmEstimated, isTrue);
      expect(CarDue.kmText(d.kmLeft!, estimated: true), contains('כ-'));
    });

    test('a projection never goes below the last reading', () {
      final odo = CarDue.odometerFor(
        car(odometerKm: 70000, odometerAt: DateTime(2026, 12, 16)),
        [service(ServiceType.repair, DateTime(2026, 1, 1), 40000)],
        now: now,
        project: true,
      );
      expect(odo.km, greaterThanOrEqualTo(70000));
    });
  });

  group('maker table', () {
    test('matches make, model and fuel only', () {
      final t = table([
        {'id': 'a', 'label': 'x', 'everyMonths': 12},
      ]);
      expect(t.matches(teslaGov), isTrue);
      expect(t.matches({...teslaGov, 'make': 'טויוטה'}), isFalse);
      expect(t.matches({...teslaGov, 'commercialName': 'MODEL 3'}), isFalse);
      expect(t.matches({...teslaGov, 'fuelType': 'בנזין'}), isFalse);
    });

    test('a table without a source is not loaded', () {
      expect(
        MaintenanceSchedule.fromJson({
          'id': 'nosource',
          'makeKeywords': ['x'],
          'items': [
            {'id': 'a', 'label': 'x', 'everyKm': 10000},
          ],
        }),
        isNull,
      );
    });

    test('the shipped file parses, and every entry has a source', () {
      final raw = jsonDecode(
        File('assets/data/maintenance_schedules.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      final catalog = MaintenanceCatalog.fromJson(raw);
      expect(catalog.schedules.length, (raw['schedules'] as List).length,
          reason: 'an entry was dropped: missing source or items');
      for (final s in catalog.schedules) {
        expect(s.source.url, startsWith('https://'));
        expect(s.source.checkedAt, isNotNull);
        expect(s.items.any((i) => i.id == 'periodic'), isFalse,
            reason: 'the periodic service comes from the owner\'s book');
      }
      expect(catalog.forVehicle(teslaGov), isNotNull);
      expect(catalog.forVehicle({'make': 'סקודה'}), isNull);
    });
  });

  group('maker lines on a car', () {
    test('a dated line runs from the day the car went on the road', () {
      final d = CarDue.makerDues(
        schedule: table([
          {'id': 'cabin', 'label': 'מסנן', 'everyMonths': 24},
        ]),
        vehicle: car(),
        services: const [],
        now: now,
      ).single;
      // On the road March 2023: March 2025 has passed, so March 2027.
      expect(d.date, DateTime(2027, 3, 1));
      expect(d.isOverdue, isFalse);
    });

    test('with nothing on record a line is never overdue', () {
      final d = CarDue.makerDues(
        schedule: table([
          {'id': 'rot', 'label': 'סבב צמיגים', 'everyKm': 10000,
            'anchoredBy': 'tires'},
        ]),
        vehicle: car(odometerKm: 70000, odometerAt: now),
        services: const [],
        now: now,
      ).single;
      expect(d.kmLeft, 10000);
      expect(d.isOverdue, isFalse);
    });

    test('a line counts from its visit on record and can fall overdue', () {
      final d = CarDue.makerDues(
        schedule: table([
          {'id': 'rot', 'label': 'סבב צמיגים', 'everyKm': 10000,
            'anchoredBy': 'tires'},
        ]),
        vehicle: car(odometerKm: 62000, odometerAt: now),
        services: [service(ServiceType.tires, DateTime(2026, 1, 1), 50000)],
        now: now,
      ).single;
      expect(d.kmLeft, -2000);
      expect(d.isOverdue, isTrue);
    });

    test('an inspect line is worded as a check', () {
      final d = CarDue.makerDues(
        schedule: table([
          {'id': 'bf', 'label': 'נוזל בלמים', 'action': 'inspect',
            'everyMonths': 48},
        ]),
        vehicle: car(),
        services: const [],
        now: now,
      ).single;
      expect(d.title, 'בדיקת נוזל בלמים');
    });

    test('CarDue.all adds the maker lines, most pressing first', () {
      final dues = CarDue.all(
        vehicle: car(odometerKm: 62000, odometerAt: now),
        reminders: const [],
        services: [service(ServiceType.tires, DateTime(2026, 1, 1), 50000)],
        now: now,
        schedule: table([
          {'id': 'cabin', 'label': 'מסנן', 'everyMonths': 24},
          {'id': 'rot', 'label': 'סבב צמיגים', 'everyKm': 10000,
            'anchoredBy': 'tires'},
        ]),
      );
      expect(dues.map((d) => d.title), ['סבב צמיגים', 'מסנן']);
    });

    test('a car with no table gets no maker lines', () {
      final dues = CarDue.all(
        vehicle: car(gov: {'make': 'מאזדה'}),
        reminders: const [],
        services: const [],
        now: now,
      );
      expect(dues, isEmpty);
    });
  });

  testWidgets('the card names its source and builds on a phone',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    final raw = jsonDecode(
      File('assets/data/maintenance_schedules.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final schedule = MaintenanceCatalog.fromJson(raw).forVehicle(teslaGov)!;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          body: SingleChildScrollView(
            child: MakerScheduleCard(
              vehicle: car(odometerKm: 30000, odometerAt: now),
              schedule: schedule,
              services: const [],
            ),
          ),
        ),
      ),
    ));
    expect(tester.takeException(), isNull);
    expect(find.text('סבב צמיגים'), findsOneWidget);
    expect(find.textContaining('לפי מדריך הבעלים של Tesla Model Y'),
        findsOneWidget);
    expect(find.text('המקור'), findsOneWidget);
  });
}
