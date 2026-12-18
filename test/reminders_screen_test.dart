import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' show User;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bonnetcheck/app/theme.dart';
import 'package:bonnetcheck/data/models/vehicle.dart';
import 'package:bonnetcheck/data/models/vehicle_reminder.dart';
import 'package:bonnetcheck/data/repositories/vehicle_repository.dart';
import 'package:bonnetcheck/presentation/providers/auth_provider.dart';
import 'package:bonnetcheck/presentation/providers/vehicle_provider.dart';
import 'package:bonnetcheck/presentation/screens/buyer/reminders_screen.dart';
import 'package:bonnetcheck/presentation/widgets/add_reminder_sheet.dart';

/// Every car's reminders in one place, and the sheet that writes them
/// (12/2026).
class _User extends Fake implements User {
  @override
  String get uid => 'me';
}

void main() {
  final now = DateTime.now();
  late FakeFirebaseFirestore db;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    db = FakeFirebaseFirestore();
  });

  Vehicle car(String id, String name, {int km = 70000}) => Vehicle(
        id: id,
        plate: '1234567$id',
        ownerId: 'me',
        nickname: name,
        currentKm: km,
        createdAt: DateTime(2024),
      );

  VehicleReminder r(String id, String title,
          {int? days, int? km, bool done = false,
          ReminderType type = ReminderType.custom}) =>
      VehicleReminder(
        id: id,
        type: type,
        title: title,
        dueDate: days == null ? null : now.add(Duration(days: days)),
        dueKm: km,
        isDone: done,
        createdAt: DateTime(2024),
      );

  Future<void> pump(WidgetTester t, Widget child,
      {Map<String, List<VehicleReminder>> reminders = const {},
      List<Vehicle> vehicles = const [],
      double scale = 1,
      double width = 420}) async {
    t.view.physicalSize = Size(width, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    for (final e in reminders.entries) {
      for (final x in e.value) {
        await db.doc('vehicles/${e.key}/reminders/${x.id}').set(x.toFirestore());
      }
    }
    final repo = VehicleRepository(firestore: db);
    await t.pumpWidget(ProviderScope(
      overrides: [
        authStateProvider.overrideWith((ref) => Stream<User?>.value(_User())),
        vehicleRepositoryProvider.overrideWithValue(repo),
        myVehiclesProvider.overrideWith((ref) => Stream.value(vehicles)),
        for (final v in vehicles) ...[
          vehicleRemindersProvider(v.id)
              .overrideWith((ref) => repo.watchReminders(v.id)),
          vehicleServicesProvider(v.id)
              .overrideWith((ref) => Stream.value(const [])),
        ],
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        builder: (c, ch) => MediaQuery(
          data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)),
          child: Directionality(textDirection: TextDirection.rtl, child: ch!),
        ),
        home: child,
      ),
    ));
    await t.pumpAndSettle();
  }

  double y(WidgetTester t, String s) => t.getTopLeft(find.text(s)).dy;

  testWidgets('every car, by how soon, and whose it is', (t) async {
    await pump(t, const RemindersScreen(),
        vehicles: [car('a', 'הלבנה'), car('b', 'האדומה')],
        reminders: {
          'a': [r('1', 'פוליש', days: 120), r('2', 'צמיגים', days: -3)],
          'b': [r('3', 'ביטוח', days: 10), r('4', 'ישן', days: -90, done: true)],
        });
    expect(y(t, 'עבר המועד'), lessThan(y(t, 'צמיגים')));
    expect(y(t, 'צמיגים'), lessThan(y(t, 'בקרוב')));
    expect(y(t, 'ביטוח'), lessThan(y(t, 'בהמשך')));
    expect(y(t, 'בהמשך'), lessThan(y(t, 'פוליש')));
    expect(find.text('האדומה'), findsOneWidget);
    expect(find.text('ישן'), findsNothing);
    expect(find.text('כבר בוצעו (1)'), findsOneWidget);
  });

  testWidgets('ticking one off can be taken back', (t) async {
    await pump(t, const RemindersScreen(),
        vehicles: [car('a', 'הלבנה')],
        reminders: {'a': [r('1', 'פוליש', days: 20)]});
    await t.tap(find.byTooltip('סמנו כבוצע'));
    await t.pumpAndSettle();
    expect(
        (await db.doc('vehicles/a/reminders/1').get()).data()!['isDone'], true);
    await t.tap(find.text('בטלו'));
    await t.pumpAndSettle();
    expect(
        (await db.doc('vehicles/a/reminders/1').get()).data()!['isDone'], false);
  });

  testWidgets('a reminder can be changed, and keeps where it came from',
      (t) async {
    await pump(t, const RemindersScreen(),
        vehicles: [car('a', 'הלבנה')],
        reminders: {'a': [r('1', 'פוליש', days: 20)]});
    await t.tap(find.text('פוליש'));
    await t.pumpAndSettle();
    expect(find.text('עריכת תזכורת'), findsOneWidget);
    await t.enterText(find.widgetWithText(TextField, 'על מה להזכיר'), 'ווקס');
    await t.tap(find.text('בעוד חצי שנה'));
    await t.tap(find.text('שמרו שינויים'));
    await t.pumpAndSettle();
    final saved = (await db.doc('vehicles/a/reminders/1').get()).data()!;
    expect(saved['title'], 'ווקס');
    expect((saved['dueDate'] as dynamic).toDate().isAfter(
        now.add(const Duration(days: 170))), isTrue);
    expect((await db.collection('vehicles/a/reminders').get()).docs.length, 1);
  });

  group('the sheet', () {
    Widget sheet({ReminderType? type}) => Scaffold(
          body: AddReminderSheet(
              vehicleId: 'a', initialType: type, knownKm: 84300),
        );

    testWidgets('a belt takes a mileage, a date, or both', (t) async {
      await pump(t, sheet(type: ReminderType.timingBelt));
      expect(find.text('ברכב רשומים עכשיו 84,300 ק"מ'), findsOneWidget);
      await t.tap(find.text('שמרו תזכורת'));
      await t.pump();
      expect(find.text('בחרו תאריך או כתבו קילומטראז\''), findsOneWidget);

      await t.enterText(find.byType(TextField).last, '80000');
      await t.tap(find.text('שמרו תזכורת'));
      await t.pump();
      expect(find.textContaining('כתבו קילומטראז\' גבוה יותר'), findsOneWidget);

      await t.enterText(find.byType(TextField).last, '120000');
      await t.pump();
      expect(find.text('עוד 35,700 ק"מ מהיום'), findsOneWidget);
      await t.tap(find.text('שמרו תזכורת'));
      await t.pumpAndSettle();
      final saved =
          (await db.collection('vehicles/a/reminders').get()).docs.single.data();
      expect(saved['dueKm'], 120000);
      expect(saved['dueDate'], isNull);
      expect(saved['title'], 'רצועת תזמון');
    });

    testWidgets('"other" needs to say what it is about', (t) async {
      await pump(t, sheet());
      await t.tap(find.text('בעוד חודש'));
      await t.tap(find.text('שמרו תזכורת'));
      await t.pump();
      expect(find.text('כתבו על מה להזכיר'), findsOneWidget);
    });
  });

  testWidgets('nothing overflows on a narrow phone with large text',
      (t) async {
    await pump(t, const RemindersScreen(),
        width: 320,
        scale: 1.5,
        vehicles: [car('a', 'הלבנה'), car('b', 'האדומה', km: 0)],
        reminders: {
          'a': [r('1', 'החלפת רצועת תזמון ומשאבת מים', km: 70500, days: 300)],
          'b': [r('2', 'רצועה', km: 90000)],
        });
    expect(t.takeException(), isNull);
    expect(find.textContaining('חסר הק"מ של הרכב'), findsOneWidget);
  });
}
