import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' show User;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bonnetcheck/app/theme.dart';
import 'package:bonnetcheck/data/models/vehicle.dart';
import 'package:bonnetcheck/data/models/vehicle_reminder.dart';
import 'package:bonnetcheck/data/repositories/vehicle_repository.dart';
import 'package:bonnetcheck/presentation/providers/auth_provider.dart';
import 'package:bonnetcheck/presentation/providers/place_provider.dart';
import 'package:bonnetcheck/presentation/providers/vehicle_provider.dart';
import 'package:bonnetcheck/presentation/screens/buyer/garage_screen.dart';
import 'package:bonnetcheck/presentation/screens/buyer/vehicle_detail_screen.dart';

/// The owner's car page and the garage card that leads to it (12/2026).
class _User extends Fake implements User {
  @override
  String get uid => 'me';
}

class _NoDelete extends VehicleRepository {
  _NoDelete(FakeFirebaseFirestore db) : super(firestore: db);
  @override
  Future<void> deleteReminder(String vehicleId, String reminderId) =>
      Future.error('offline');
}

void main() {
  final now = DateTime.now();
  late FakeFirebaseFirestore db;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    db = FakeFirebaseFirestore();
  });

  Vehicle car({bool listed = false, int recalls = 0}) => Vehicle(
        id: 'v1',
        plate: '12345678',
        ownerId: 'me',
        currentKm: 70000,
        isListed: listed,
        activeCarId: listed ? 'c1' : null,
        openRecallCount: recalls,
        lastRecallCheckAt: now,
        govSnapshot: const {
          'make': 'מאזדה',
          'model': 'CX-5',
          'year': 2019,
          'fuelType': 'בנזין',
        },
        createdAt: DateTime(2024),
      );

  VehicleReminder r(ReminderType type, String title,
          {int? days, int? km, bool done = false}) =>
      VehicleReminder(
        id: title,
        type: type,
        title: title,
        dueDate: days == null ? null : now.add(Duration(days: days)),
        dueKm: km,
        isDone: done,
        createdAt: DateTime(2024),
      );

  Future<void> open(
    WidgetTester t, {
    Vehicle? v,
    List<VehicleReminder> reminders = const [],
    bool garage = false,
    bool broken = false,
    VehicleRepository? repo,
    Size size = const Size(400, 3200),
    double scale = 1,
  }) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final vehicle = v ?? car();
    await db.doc('vehicles/v1').set(vehicle.toFirestore());
    for (final x in reminders) {
      await db.doc('vehicles/v1/reminders/${x.id}').set(x.toFirestore());
    }
    final router = GoRouter(
      initialLocation: garage ? '/garage' : '/vehicle/v1',
      routes: [
        GoRoute(path: '/garage', builder: (_, __) => const GarageScreen()),
        GoRoute(
            path: '/vehicle/:id',
            builder: (_, s) =>
                VehicleDetailScreen(vehicleId: s.pathParameters['id']!)),
        for (final p in ['/vehicle/:id/publish', '/vehicle/:id/sell', '/car/:id'])
          GoRoute(path: p, builder: (_, s) => Text('at ${s.uri.path}')),
      ],
    );
    addTearDown(router.dispose);
    await t.pumpWidget(ProviderScope(
      overrides: [
        authStateProvider.overrideWith((ref) => Stream<User?>.value(_User())),
        vehicleRepositoryProvider
            .overrideWithValue(repo ?? VehicleRepository(firestore: db)),
        recallWatchProvider.overrideWith((ref) async {}),
        vehicleServicesProvider('v1')
            .overrideWith((ref) => Stream.value(const [])),
        vehicleExpensesProvider('v1')
            .overrideWith((ref) => Stream.value(const [])),
        if (broken)
          vehicleRemindersProvider('v1')
              .overrideWith((ref) => Stream.error('offline')),
        washesProvider.overrideWith((ref) async => const []),
      ],
      child: MaterialApp.router(
        theme: AppTheme.light,
        routerConfig: router,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: Directionality(
              textDirection: TextDirection.rtl, child: child!),
        ),
      ),
    ));
    await t.pumpAndSettle();
  }

  double y(WidgetTester t, String s) => t.getTopLeft(find.text(s)).dy;

  testWidgets('what is close comes before what never changes', (t) async {
    await open(t, v: car(recalls: 1), reminders: [
      r(ReminderType.insurance, 'ביטוח', days: 5),
    ]);
    expect(y(t, 'קריאת שירות פתוחה'), lessThan(y(t, 'הטיפול הבא')));
    expect(y(t, 'ביטוח · בעוד 5 ימים'), lessThan(y(t, 'הטיפול הבא')));
    expect(y(t, 'תזכורות'), lessThan(y(t, 'מפרט רשמי')));
  });

  testWidgets('a finished reminder is folded away and never called late',
      (t) async {
    await open(t, reminders: [
      r(ReminderType.custom, 'צמיגים', days: -20, done: true),
      r(ReminderType.custom, 'פוליש', days: 90),
    ]);
    expect(find.text('צמיגים'), findsNothing);
    await t.tap(find.text('כבר בוצעו (1)'));
    await t.pumpAndSettle();
    expect(find.text('צמיגים'), findsOneWidget);
    expect(find.textContaining('עבר התאריך'), findsNothing);
  });

  testWidgets('a close reminder by kilometres passes a far date', (t) async {
    await open(t, reminders: [
      r(ReminderType.custom, 'פוליש', days: 90),
      r(ReminderType.serviceKm, 'רצועה', km: 70500),
    ]);
    expect(y(t, 'רצועה'), lessThan(y(t, 'פוליש')));
  });

  testWidgets('deleting a reminder asks first', (t) async {
    await open(t, reminders: [r(ReminderType.custom, 'פוליש', days: 90)]);
    Future<int> left() async =>
        (await db.collection('vehicles/v1/reminders').get()).docs.length;
    await t.tap(find.byTooltip('מחקו'));
    await t.pumpAndSettle();
    await t.tap(find.text('ביטול'));
    await t.pumpAndSettle();
    expect(await left(), 1);
    await t.tap(find.byTooltip('מחקו'));
    await t.pumpAndSettle();
    await t.tap(find.text('מחקו'));
    await t.pumpAndSettle();
    expect(await left(), 0);
  });

  testWidgets('a delete that failed says so', (t) async {
    await open(t,
        repo: _NoDelete(db),
        reminders: [r(ReminderType.custom, 'פוליש', days: 90)]);
    await t.tap(find.byTooltip('מחקו'));
    await t.pumpAndSettle();
    await t.tap(find.text('מחקו'));
    await t.pumpAndSettle();
    expect(find.text('לא הצלחנו למחוק את התזכורת'), findsOneWidget);
  });

  testWidgets('a finished yearly test offers the next one', (t) async {
    await open(t, reminders: [r(ReminderType.test, 'טסט שנתי', days: 3)]);
    await t.tap(find.byTooltip('סמנו כבוצע'));
    await t.pumpAndSettle();
    await t.tap(find.text('תזכורת לפעם הבאה'));
    await t.pumpAndSettle();
    expect(find.text('תזכורת חדשה'), findsOneWidget);
    await t.tap(find.text('שמרו תזכורת'));
    await t.pumpAndSettle();
    final open_ = (await db
            .collection('vehicles/v1/reminders')
            .where('isDone', isEqualTo: false)
            .get())
        .docs
        .single
        .data();
    expect(open_['type'], 'test');
    expect((open_['dueDate'] as dynamic).toDate().year,
        now.add(const Duration(days: 3)).year + 1);
  });

  testWidgets('reminders that did not load are not "none"', (t) async {
    await open(t, broken: true);
    expect(find.text('לא הצלחנו לטעון את התזכורות'), findsOneWidget);
    expect(find.textContaining('אין תזכורות'), findsNothing);
  });

  testWidgets('a reminder with no date says what is missing', (t) async {
    await open(t);
    await t.tap(find.text('תזכורת'));
    await t.pumpAndSettle();
    await t.tap(find.text('שמרו תזכורת'));
    await t.pumpAndSettle();
    expect(find.text('בחרו תאריך'), findsNWidgets(2));
  });

  testWidgets('selling: publish when it is not up, the listing when it is',
      (t) async {
    await open(t);
    await t.tap(find.text('פרסמו למכירה'));
    await t.pumpAndSettle();
    expect(find.text('at /vehicle/v1/publish'), findsOneWidget);
  });

  testWidgets('a listed car leads to its listing', (t) async {
    await open(t, v: car(listed: true));
    expect(find.text('פרסמו למכירה'), findsNothing);
    await t.tap(find.text('לצפייה במודעה'));
    await t.pumpAndSettle();
    expect(find.text('at /car/c1'), findsOneWidget);
  });

  testWidgets('the garage shows everything close, not only the first',
      (t) async {
    await open(t, garage: true, reminders: [
      r(ReminderType.insurance, 'ביטוח', days: 5),
      r(ReminderType.serviceKm, 'רצועה', km: 70500),
    ]);
    expect(find.text('ביטוח · בעוד 5 ימים'), findsOneWidget);
    expect(find.text('רצועה · בעוד 500 ק"מ'), findsOneWidget);
  });

  testWidgets('and the next date when nothing is close', (t) async {
    await open(t,
        garage: true, reminders: [r(ReminderType.test, 'טסט', days: 140)]);
    expect(find.textContaining('הבא בתור: טסט'), findsOneWidget);
  });

  for (final garage in [true, false]) {
    testWidgets('fits a narrow phone with large text, garage: $garage',
        (t) async {
      await open(t,
          garage: garage,
          v: car(listed: true, recalls: 2),
          size: const Size(320, 4200),
          scale: 1.5,
          reminders: [
            r(ReminderType.insurance, 'ביטוח', days: 5),
            r(ReminderType.test, 'טסט', days: -3),
          ]);
      expect(t.takeException(), isNull);
    });
  }
}
