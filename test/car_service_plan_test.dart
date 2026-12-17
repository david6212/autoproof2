import 'dart:io';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' show User;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bonnetcheck/app/theme.dart';
import 'package:bonnetcheck/core/guide/car_guide.dart';
import 'package:bonnetcheck/core/utils/car_due.dart';
import 'package:bonnetcheck/core/utils/phone_alert_plan.dart';
import 'package:bonnetcheck/data/models/service_record.dart';
import 'package:bonnetcheck/data/models/vehicle.dart';
import 'package:bonnetcheck/data/models/vehicle_reminder.dart';
import 'package:bonnetcheck/data/repositories/vehicle_repository.dart';
import 'package:bonnetcheck/data/sources/local/phone_notifier.dart';
import 'package:bonnetcheck/presentation/providers/auth_provider.dart';
import 'package:bonnetcheck/presentation/providers/cars_provider.dart';
import 'package:bonnetcheck/presentation/providers/chat_provider.dart';
import 'package:bonnetcheck/presentation/providers/notifications_provider.dart';
import 'package:bonnetcheck/presentation/providers/phone_alerts_provider.dart';
import 'package:bonnetcheck/presentation/providers/vehicle_provider.dart';
import 'package:bonnetcheck/presentation/screens/shared/car_guide_screen.dart';
import 'package:bonnetcheck/presentation/widgets/phone_alerts.dart';
import 'package:bonnetcheck/presentation/widgets/vehicle/service_plan_card.dart';

/// The next service by the car's own book, the reminders that count
/// kilometres, the phone's notifications and the dashboard guide (12/2026).
class _User extends Fake implements User {
  @override
  String get uid => 'me';
}

class _Phone extends PhoneNotifier {
  _Phone({this.grants = true});
  final bool grants;
  final sent = <List<PlannedAlert>>[];
  @override
  bool get supported => true;
  @override
  Future<bool> askPermission() async => grants;
  @override
  Future<void> replaceAll(List<PlannedAlert> alerts) async => sent.add(alerts);
}

final now = DateTime(2026, 12, 17, 9);

Vehicle car({
  int km = 70000,
  int? everyKm,
  int? everyMonths,
  int? odometer,
  DateTime? odometerAt,
  String make = 'מאזדה',
}) =>
    Vehicle(
      id: 'v1',
      plate: '12345678',
      ownerId: 'me',
      currentKm: km,
      serviceEveryKm: everyKm,
      serviceEveryMonths: everyMonths,
      odometerKm: odometer,
      odometerAt: odometerAt,
      govSnapshot: {'make': make, 'model': 'CX-5'},
      createdAt: DateTime(2024),
    );

ServiceRecord service(String id, DateTime date, int km,
        {ServiceType type = ServiceType.routine, String? corrects}) =>
    ServiceRecord(
      id: id,
      type: type,
      title: 'טיפול',
      date: date,
      km: km,
      addedByOwnerId: 'me',
      createdAt: date,
      correctsServiceId: corrects,
    );

VehicleReminder reminder({DateTime? date, int? km, bool done = false}) =>
    VehicleReminder(
      id: 'r',
      type: km == null ? ReminderType.custom : ReminderType.serviceKm,
      title: 'תזכורת',
      dueDate: date,
      dueKm: km,
      isDone: done,
      createdAt: DateTime(2024),
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('the next service', () {
    CarDue? next(Vehicle v, List<ServiceRecord> s) =>
        CarDue.nextService(vehicle: v, services: s, now: now);

    test('counts from the last periodic service, not from a tyre change', () {
      final due = next(car(km: 80000, everyKm: 15000, everyMonths: 12), [
        service('a', DateTime(2026, 2, 10), 70000),
        service('b', DateTime(2026, 11, 1), 80000, type: ServiceType.tires),
      ])!;
      expect(due.date, DateTime(2027, 2, 10));
      expect(due.kmLeft, 5000);
      expect(due.isDueSoon, isFalse);
    });

    test('whichever comes first is the one shown', () {
      final last = [service('a', DateTime(2026, 2, 10), 70000)];
      expect(next(car(km: 84500, everyKm: 15000, everyMonths: 12), last)!.when,
          'בעוד 500 ק"מ');
      expect(next(car(km: 85200, everyKm: 15000, everyMonths: 12), last)!.when,
          'עבר ב-200 ק"מ');
      expect(next(car(km: 71000, everyKm: 15000, everyMonths: 11), last)!.when,
          'בעוד 24 ימים');
    });

    test('nothing is said without the interval or without a service', () {
      expect(next(car(), [service('a', DateTime(2026), 70000)]), isNull);
      expect(next(car(everyKm: 15000), const []), isNull);
    });

    test('a corrected record does not count, its correction does', () {
      final due = next(car(km: 70000, everyKm: 10000), [
        service('a', DateTime(2026, 5, 1), 99000),
        service('b', DateTime(2026, 5, 1), 69000, corrects: 'a'),
      ])!;
      expect(due.kmLeft, 9000);
    });

    test('a year after the 31st lands inside the month', () {
      expect(CarDue.addMonths(DateTime(2026, 8, 31), 6), DateTime(2027, 2, 28));
      expect(CarDue.addMonths(DateTime(2026, 12, 5), 1), DateTime(2027, 1, 5));
    });
  });

  group('a reminder by kilometres', () {
    test('comes up when the car gets close', () {
      // It was stored and shown, and compared to nothing: it never came up.
      CarDue at(int km) => CarDue.fromReminder(reminder(km: 100000), km);
      expect(at(90000).isDueSoon, isFalse);
      expect(at(99300).isDueSoon, isTrue);
      expect(at(99300).when, 'בעוד 700 ק"מ');
      expect(at(100000).when, 'הגיע הקילומטראז\'');
      expect(at(100400).isOverdue, isTrue);
      expect(at(0).isDueSoon, isFalse, reason: 'unknown is not zero');
    });

    test('and reaches the bell', () async {
      final c = ProviderContainer(overrides: [
        authStateProvider.overrideWith((ref) => Stream<User?>.value(_User())),
        myVehiclesProvider
            .overrideWith((ref) => Stream.value([car(odometer: 99500)])),
        vehicleRemindersProvider('v1')
            .overrideWith((ref) => Stream.value([reminder(km: 100000)])),
        unreadChatsProvider.overrideWith((ref) => const []),
        savedCarsProvider.overrideWith((ref) => Stream.value(const [])),
        priceDropsProvider.overrideWith((ref) async => const {}),
      ]);
      addTearDown(c.dispose);
      c.listen(noticesProvider, (_, __) {});
      for (var i = 0; i < 5; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(c.read(noticesProvider).map((n) => n.title),
          contains('תזכורת · בעוד 500 ק"מ'));
    });
  });

  test('a reading typed between services leaves the service log alone',
      () async {
    final db = FakeFirebaseFirestore();
    await db.doc('vehicles/v1').set(car(km: 70000).toFirestore());
    await VehicleRepository(firestore: db).updateOdometer('v1', 75000);
    final v = Vehicle.fromFirestore(
        (await db.doc('vehicles/v1').get()).data()!, 'v1');
    expect(v.currentKm, 70000);
    expect(v.knownKm, 75000);
  });

  group('what is left with the phone', () {
    List<PlannedAlert> plan(Vehicle v, List<CarDue> dues) =>
        PhoneAlertPlan.build(vehicles: [v], duesOf: (_) => dues, now: now);

    test('three for a date: when it nears, a week before, on the day', () {
      final p = plan(car(), [
        CarDue(title: 'טסט', date: DateTime(2027, 3, 10), today: now),
      ]);
      expect(p.map((a) => a.at), [
        DateTime(2027, 2, 17, 10),
        DateTime(2027, 3, 3, 10),
        DateTime(2027, 3, 10, 10),
      ]);
      expect(p.map((a) => a.title),
          ['טסט · בעוד 21 ימים', 'טסט · בעוד 7 ימים', 'טסט · היום']);
      expect(p.first.body, 'מאזדה CX-5');
    });

    test('never in the past', () {
      expect(
          plan(car(), [
            CarDue(title: 'x', date: DateTime(2026, 12, 20), today: now),
            CarDue(title: 'y', date: DateTime(2026, 11, 1), today: now),
          ]).map((a) => a.title),
          ['x · היום']);
    });

    test('a car counted in kilometres is asked how far it has gone', () {
      final fresh = plan(
          car(everyKm: 15000, odometer: 75000, odometerAt: DateTime(2026, 12, 1)),
          const []);
      expect(fresh.single.at, DateTime(2027, 1, 30, 10));
      final stale = plan(car(everyKm: 15000), const []);
      expect(stale.single.at, DateTime(2026, 12, 18, 10));
    });

    test('the number plate is never in a notification', () {
      for (final a in plan(car(everyKm: 15000), [
        CarDue(title: 'טסט', date: DateTime(2027, 3, 10), today: now),
      ])) {
        expect('${a.title}${a.body}${a.route}', isNot(contains('12345678')));
      }
    });
  });

  group('the phone switch', () {
    ProviderContainer container(_Phone phone, {User? user}) {
      final c = ProviderContainer(overrides: [
        phoneNotifierProvider.overrideWithValue(phone),
        authStateProvider.overrideWith((ref) => Stream<User?>.value(user)),
        myVehiclesProvider.overrideWith((ref) => Stream.value([car()])),
        vehicleRemindersProvider('v1').overrideWith((ref) => Stream.value([
              reminder(date: DateTime.now().add(const Duration(days: 90))),
            ])),
      ]);
      addTearDown(c.dispose);
      c.listen(phoneAlertSyncProvider, (_, __) {});
      return c;
    }

    Future<void> settle() async {
      for (var i = 0; i < 8; i++) {
        await Future<void>.delayed(Duration.zero);
      }
    }

    test('nothing is scheduled until it is switched on', () async {
      final phone = _Phone();
      final c = container(phone, user: _User());
      await settle();
      expect(phone.sent, isEmpty);
      expect(await c.read(phoneAlertsProvider.notifier).set(true), isTrue);
      await settle();
      expect(phone.sent.last, hasLength(3));
    });

    test('a refusal leaves it off', () async {
      final c = container(_Phone(grants: false), user: _User());
      expect(await c.read(phoneAlertsProvider.notifier).set(true), isFalse);
      expect(c.read(phoneAlertsProvider), isFalse);
    });

    test('signing out takes them off the phone', () async {
      SharedPreferences.setMockInitialValues({'alerts.phone': true});
      final phone = _Phone();
      container(phone);
      await settle();
      expect(phone.sent.last, isEmpty);
    });

    testWidgets('a tap that starts the app lands on the car, after the splash',
        (t) async {
      final router = GoRouter(initialLocation: '/splash', routes: [
        for (final r in ['/splash', '/home', '/vehicle/:id'])
          GoRoute(path: r, builder: (_, s) => Text('at ${s.uri.path}')),
      ]);
      addTearDown(router.dispose);
      await t.pumpWidget(ProviderScope(
        overrides: [
          phoneNotifierProvider.overrideWithValue(_Tapped()),
          authStateProvider.overrideWith((ref) => Stream<User?>.value(_User())),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          builder: (_, child) => PhoneAlertsGate(router: router, child: child!),
        ),
      ));
      await t.pumpAndSettle();
      expect(find.text('at /splash'), findsOneWidget);
      router.go('/home');
      await t.pumpAndSettle();
      expect(find.text('at /vehicle/v1'), findsOneWidget);
      router.pop();
      await t.pumpAndSettle();
      expect(find.text('at /home'), findsOneWidget);
    });

    testWidgets('the browser says where it works instead of a dead switch',
        (t) async {
      await t.pumpWidget(ProviderScope(
        overrides: [
          phoneNotifierProvider.overrideWithValue(_Unsupported()),
        ],
        child: MaterialApp(
            theme: AppTheme.light, home: const Scaffold(body: PhoneAlertsTile())),
      ));
      expect(find.byType(Switch), findsNothing);
      expect(find.textContaining('באפליקציה לאנדרואיד'), findsOneWidget);
    });
  });

  test('a release build can still find the icon and read its reminders', () {
    // Both fail in release only, where nobody would see why.
    expect(File('android/app/src/main/res/raw/keep.xml').readAsStringSync(),
        contains('ic_stat_car'));
    expect(File('android/app/proguard-rules.pro').readAsStringSync(),
        contains('com.dexterous.flutterlocalnotifications'));
    final manifest =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(manifest, contains('ScheduledNotificationReceiver'));
    expect(manifest, contains('ScheduledNotificationBootReceiver'));
    expect(manifest, isNot(contains('EXACT_ALARM"')));
  });

  group('the service card', () {
    late FakeFirebaseFirestore db;

    Future<void> open(WidgetTester t, Vehicle v, List<ServiceRecord> s) async {
      db = FakeFirebaseFirestore();
      await db.doc('vehicles/v1').set(v.toFirestore());
      await t.pumpWidget(ProviderScope(
        overrides: [
          vehicleRepositoryProvider
              .overrideWithValue(VehicleRepository(firestore: db)),
          vehicleServicesProvider('v1').overrideWith((ref) => Stream.value(s)),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
                body: SingleChildScrollView(child: ServicePlanCard(vehicle: v))),
          ),
        ),
      ));
      await t.pumpAndSettle();
    }

    testWidgets('the interval is the owner\'s: nothing is filled in',
        (t) async {
      await open(t, car(), const []);
      await t.tap(find.text('מילוי לפי ספר הרכב'));
      await t.pumpAndSettle();
      for (final f in t.widgetList<TextField>(find.byType(TextField))) {
        expect(f.controller!.text, isEmpty);
      }
      await t.enterText(find.byType(TextField).first, '15');
      await t.tap(find.text('שמירה'));
      await t.pumpAndSettle();
      expect(find.textContaining('בין 1,000'), findsOneWidget);
      await t.enterText(find.byType(TextField).first, '15000');
      await t.enterText(find.byType(TextField).last, '12');
      await t.tap(find.text('שמירה'));
      await t.pumpAndSettle();
      final saved = (await db.doc('vehicles/v1').get()).data()!;
      expect(saved['serviceEveryKm'], 15000);
      expect(saved['serviceEveryMonths'], 12);
    });

    testWidgets('without a last service it asks for one', (t) async {
      await open(t, car(everyKm: 15000), const []);
      expect(find.text('הוספת הטיפול האחרון'), findsOneWidget);
    });

    testWidgets('a reading below the log is refused', (t) async {
      await open(t, car(everyKm: 15000),
          [service('a', DateTime.now(), 70000)]);
      expect(find.textContaining('85,000'), findsOneWidget);
      await t.tap(find.text('עדכון קילומטראז\''));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), '7000');
      await t.pump();
      await t.tap(find.text('שמירה'));
      await t.pumpAndSettle();
      expect(find.textContaining('כבר רשום 70,000'), findsOneWidget);
    });
  });

  group('the guide', () {
    test('the registry\'s fuel names', () {
      expect(Drive.fromRegistry('בנזין'), Drive.petrol);
      expect(Drive.fromRegistry('דיזל'), Drive.diesel);
      expect(Drive.fromRegistry('חשמל'), Drive.electric);
      expect(Drive.fromRegistry('חשמל/בנזין'), Drive.hybrid);
      expect(Drive.fromRegistry(''), isNull);
    });

    test('an electric car is not told about engine oil', () {
      final ev =
          dashboardLights.where((l) => l.appliesTo(Drive.electric)).toList();
      expect(ev.map((l) => l.glyph), isNot(contains(LightGlyph.oil)));
      expect(ev.map((l) => l.glyph), contains(LightGlyph.evFault));
      expect(
          serviceParts
              .where((p) => p.appliesTo(Drive.electric))
              .map((p) => p.name)
              .join(),
          isNot(contains('שמן')));
    });

    test('every symbol is explained once', () {
      expect(dashboardLights.map((l) => l.glyph).toSet(),
          LightGlyph.values.toSet());
      expect(dashboardLights, hasLength(LightGlyph.values.length));
    });

    test('it gives no intervals', () {
      for (final p in serviceParts) {
        expect(p.what, isNot(matches(RegExp(r'\d{4,}|כל \d|ק"מ'))));
      }
    });

    testWidgets('the chosen engine is readable on its fill', (t) async {
      await t.pumpWidget(MaterialApp(
          theme: AppTheme.light,
          home: const CarGuideScreen(drive: Drive.petrol)));
      Color? ink(String s) =>
          DefaultTextStyle.of(t.element(find.text(s))).style.color;
      expect(ink('בנזין'), Colors.white);
      expect(ink('דיזל'), isNot(Colors.white));
    });

    for (final scale in [1.0, 1.6]) {
      testWidgets('builds on a narrow phone at x$scale', (t) async {
        t.view.physicalSize = const Size(640, 1200);
        t.view.devicePixelRatio = 2;
        addTearDown(t.view.reset);
        await t.pumpWidget(MaterialApp(
          theme: AppTheme.light,
          home: MediaQuery(
            data: MediaQueryData(
                size: const Size(320, 600),
                textScaler: TextScaler.linear(scale)),
            child: const Directionality(
                textDirection: TextDirection.rtl, child: CarGuideScreen()),
          ),
        ));
        await t.pumpAndSettle();
        for (var i = 0; i < 30; i++) {
          await t.drag(find.byType(ListView).first, const Offset(0, -500));
          await t.pump();
        }
        expect(find.text('READY'), findsOneWidget);
        await t.tap(find.text('מה מחליפים'));
        await t.pumpAndSettle();
        await t.drag(find.byType(ListView).last, const Offset(0, -200));
        await t.pump();
        expect(find.text('מסנן אוויר'), findsOneWidget);
        expect(t.takeException(), isNull);
      });
    }
  });
}

class _Tapped extends PhoneNotifier {
  @override
  bool get supported => false;
  @override
  Future<String?> listen(void Function(String route) onOpen) async =>
      '/vehicle/v1';
}

class _Unsupported extends PhoneNotifier {
  @override
  bool get supported => false;
}
