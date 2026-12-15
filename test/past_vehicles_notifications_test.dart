import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' show User;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bonnetcheck/app/theme.dart';
import 'package:bonnetcheck/data/models/ownership_transfer.dart';
import 'package:bonnetcheck/data/models/past_vehicle.dart';
import 'package:bonnetcheck/data/models/vehicle.dart';
import 'package:bonnetcheck/data/models/vehicle_reminder.dart';
import 'package:bonnetcheck/data/repositories/transfer_repository.dart';
import 'package:bonnetcheck/presentation/providers/alert_prefs_provider.dart';
import 'package:bonnetcheck/presentation/providers/auth_provider.dart';
import 'package:bonnetcheck/presentation/providers/cars_provider.dart';
import 'package:bonnetcheck/presentation/providers/chat_provider.dart';
import 'package:bonnetcheck/presentation/providers/notifications_provider.dart';
import 'package:bonnetcheck/presentation/providers/vehicle_provider.dart';
import 'package:bonnetcheck/presentation/screens/buyer/notifications_screen.dart';
import 'package:bonnetcheck/presentation/screens/buyer/past_vehicles_screen.dart';

/// Past vehicles and notifications (12/2026 redesign).
class _User extends Fake implements User {
  @override
  String get uid => 'me';
}

Vehicle car({int recalls = 0}) => Vehicle(
      id: 'v1',
      plate: '12345678',
      ownerId: 'me',
      openRecallCount: recalls,
      govSnapshot: const {'make': 'מאזדה', 'model': 'CX-5'},
      createdAt: DateTime(2024),
    );

VehicleReminder due(int days) => VehicleReminder(
      id: 'r$days',
      type: ReminderType.test,
      title: 'טסט שנתי',
      dueDate: DateTime.now().add(Duration(days: days)),
      createdAt: DateTime(2024),
    );

OwnershipTransfer transfer({
  TransferStatus status = TransferStatus.pending,
  int daysLeft = 9,
}) =>
    OwnershipTransfer(
      id: 'K7M2QX',
      plate: '12345678',
      vehicleId: 'v1',
      fromUserId: 'me',
      status: status,
      createdAt: DateTime.now(),
      expiresAt: DateTime.now().add(Duration(days: daysLeft)),
    );

PastVehicle keepsake({String? code = 'K7M2QX'}) => PastVehicle(
      id: 'v1',
      plate: '12345678',
      title: 'מאזדה CX-5',
      servicesLogged: 4,
      soldAt: DateTime(2026, 12, 1),
      handoverCode: code,
    );

Widget host(Widget child, List<Override> overrides) => ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        theme: AppTheme.light,
        home: Directionality(textDirection: TextDirection.rtl, child: child),
      ),
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('the keepsake remembers the code', () {
    test('written at handover, in the seller\'s own document', () async {
      final db = FakeFirebaseFirestore();
      final v = car();
      await db.collection('vehicles').doc('v1').set(v.toFirestore());
      final code = await TransferRepository(firestore: db)
          .createTransfer(vehicle: v);
      final kept = await db
          .collection('users')
          .doc('me')
          .collection('past_vehicles')
          .doc('v1')
          .get();
      expect(kept.data()!['handoverCode'], code);
      // …and still never as a field of the transfer itself.
      final t = await db.collection('transfers').doc(code).get();
      expect(t.data()!.values, isNot(contains(code)));
    });

    Future<void> pump(WidgetTester tester, OwnershipTransfer? t,
        {PastVehicle? past}) async {
      await tester.pumpWidget(host(const PastVehiclesScreen(), [
        pastVehiclesProvider
            .overrideWith((ref) => Stream.value([past ?? keepsake()])),
        handoverStatusProvider('K7M2QX').overrideWith((ref) async => t),
      ]));
      await tester.pumpAndSettle();
    }

    testWidgets('a code still waiting is shown again', (tester) async {
      await pump(tester, transfer());
      expect(find.text('K7M2QX'), findsOneWidget);
      expect(find.text('ממתין לקונה'), findsOneWidget);
    });

    testWidgets('a spent code is not', (tester) async {
      await pump(tester, transfer(status: TransferStatus.claimed));
      expect(find.text('K7M2QX'), findsNothing);
      expect(find.text('נמסר'), findsOneWidget);
    });

    testWidgets('a lapsed code offers a new one, and says the car is still '
        'theirs', (tester) async {
      await pump(tester, transfer(daysLeft: -1));
      expect(find.text('K7M2QX'), findsNothing);
      expect(find.text('צרו קוד חדש'), findsOneWidget);
    });

    testWidgets('an old keepsake without a code claims nothing',
        (tester) async {
      await pump(tester, null, past: keepsake(code: null));
      expect(find.text('ממתין לקונה'), findsNothing);
      expect(find.text('צרו קוד חדש'), findsNothing);
    });
  });

  group('the notifications screen', () {
    List<Override> data({int recalls = 1, List<VehicleReminder>? reminders}) => [
          authStateProvider.overrideWith((ref) => Stream<User?>.value(_User())),
          myVehiclesProvider
              .overrideWith((ref) => Stream.value([car(recalls: recalls)])),
          vehicleRemindersProvider('v1').overrideWith(
              (ref) => Stream.value(reminders ?? [due(-3), due(10), due(90)])),
          unreadChatsProvider.overrideWith((ref) => const []),
          savedCarsProvider.overrideWith((ref) => Stream.value(const [])),
          priceDropsProvider.overrideWith((ref) async => const {}),
        ];

    test('lists the overdue test and the recall, not only messages', () async {
      final c = ProviderContainer(overrides: data());
      addTearDown(c.dispose);
      c.listen(noticesProvider, (_, __) {});
      await c.read(myVehiclesProvider.future);
      await c.read(vehicleRemindersProvider('v1').future);
      final kinds = c.read(noticesProvider).map((n) => n.title).toList();
      expect(kinds.first, 'קריאת שירות פתוחה');
      expect(kinds, contains('טסט שנתי · עבר התאריך ב-3 ימים'));
      expect(kinds, contains('טסט שנתי · בעוד 10 ימים'));
      // Three months away is not news yet.
      expect(kinds.where((k) => k.contains('90')), isEmpty);
    });

    test('each switch removes its own kind and nothing else', () async {
      final c = ProviderContainer(overrides: data());
      addTearDown(c.dispose);
      c.listen(noticesProvider, (_, __) {});
      await c.read(myVehiclesProvider.future);
      await c.read(vehicleRemindersProvider('v1').future);
      await c.read(alertPrefsProvider.notifier).set(AlertKind.recalls, false);
      final kinds = c.read(noticesProvider).map((n) => n.kind).toSet();
      expect(kinds, {AlertKind.reminders});
    });

    testWidgets('nothing to report says what would appear', (tester) async {
      await tester.pumpWidget(host(const NotificationsScreen(),
          data(recalls: 0, reminders: const [])));
      await tester.pumpAndSettle();
      expect(find.text('אין כרגע מה לעדכן'), findsOneWidget);
    });
  });
}
