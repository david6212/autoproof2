import 'dart:typed_data';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' show User;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'package:bonnetcheck/app/theme.dart';
import 'package:bonnetcheck/core/utils/document_redactor.dart';
import 'package:bonnetcheck/core/utils/service_odometer.dart';
import 'package:bonnetcheck/data/models/service_record.dart';
import 'package:bonnetcheck/data/models/vehicle.dart';
import 'package:bonnetcheck/data/repositories/service_repository.dart';
import 'package:bonnetcheck/presentation/providers/auth_provider.dart';
import 'package:bonnetcheck/presentation/providers/vehicle_provider.dart';
import 'package:bonnetcheck/presentation/screens/buyer/add_service_screen.dart';
import 'package:bonnetcheck/presentation/widgets/service_timeline.dart';
import 'package:bonnetcheck/presentation/widgets/vehicle/service_history_view.dart';

/// The services tab and its form (12/2026).
class _User extends Fake implements User {
  @override
  String get uid => 'me';
}

void main() {
  ServiceRecord s(String id, DateTime date, int km,
          {ServiceType type = ServiceType.routine,
          int cost = 0,
          String? corrects,
          bool hasReceipt = false,
          bool shared = false}) =>
      ServiceRecord(
        id: id,
        type: type,
        title: 'רשומה $id',
        date: date,
        km: km,
        cost: cost,
        hasReceipt: hasReceipt,
        receiptShared: shared,
        addedByOwnerId: 'me',
        createdAt: date,
        correctsServiceId: corrects,
      );

  final today = DateTime(2026, 12, 17);
  final photo = Uint8List.fromList(img.encodeJpg(img.Image(width: 40, height: 40)));

  group('mileage has to rise with the dates, and nothing more', () {
    String? check(DateTime date, int km,
            {List<ServiceRecord> records = const [], int current = 84300}) =>
        ServiceOdometer.conflict(
            records: records, date: date, km: km, currentKm: current, now: today);

    test('a service from last year may be below today\'s reading', () {
      expect(check(DateTime(2025, 12, 1), 70000), isNull);
    });

    test('one from today may not', () {
      expect(check(today, 70000), contains('84,300'));
      expect(check(today, 84300), isNull);
    });

    test('it has to fit between its neighbours', () {
      final records = [
        s('late', DateTime(2026, 6, 1), 80000),
        s('early', DateTime(2025, 6, 1), 60000),
      ];
      final mid = DateTime(2026, 1, 1);
      expect(check(mid, 70000, records: records), isNull);
      expect(check(mid, 50000, records: records), contains('01/06/2025'));
      expect(check(mid, 81000, records: records), contains('01/06/2026'));
    });

    test('a record that was corrected does not block the next one', () {
      final records = [
        s('wrong', DateTime(2025, 6, 1), 684000),
        s('fix', DateTime(2025, 6, 1), 68400, corrects: 'wrong'),
      ];
      expect(check(DateTime(2026, 1, 1), 75000, records: records), isNull);
    });
  });

  group('the repository', () {
    late FakeFirebaseFirestore db;
    late ServiceRepository repo;
    setUp(() async {
      db = FakeFirebaseFirestore();
      repo = ServiceRepository(firestore: db);
      await db.doc('vehicles/v1').set(
          {'ownerId': 'me', 'currentKm': 84300, 'serviceCount': 0});
    });
    Future<int> km() async =>
        (await db.doc('vehicles/v1').get()).data()!['currentKm'] as int;

    test('an old service goes in and leaves the mileage alone', () async {
      await repo.addService('v1', s('a', DateTime(2024, 5, 1), 60000));
      expect((await repo.getServices('v1')).single.km, 60000);
      expect(await km(), 84300);
    });

    test('an old service moves the start of the history back, and only back',
        () async {
      await db.doc('cars/c1').set({'sellerId': 'me'});
      await db
          .doc('vehicles/v1')
          .update({'isListed': true, 'activeCarId': 'c1'});
      await repo.addService('v1', s('b', DateTime(2026, 5, 1), 80000));
      await repo.addService('v1', s('c', DateTime(2026, 6, 1), 82000));
      Future<DateTime> first() async =>
          ((await db.doc('vehicles/v1').get()).data()!['firstServiceAt']
                  as dynamic)
              .toDate() as DateTime;
      expect(await first(), DateTime(2026, 5, 1));

      await repo.addService('v1', s('a', DateTime(2024, 6, 1), 60000));
      expect(await first(), DateTime(2024, 6, 1));
      // The live listing says the same thing, or the rules refuse the batch.
      final car = (await db.doc('cars/c1').get()).data()!;
      expect(car['historySpanMonths'], 24);
      expect(car['hasDocumentedHistory'], isTrue);
    });

    test('editing an old record keeps a higher reading from elsewhere',
        () async {
      await repo.addService('v1', s('a', DateTime(2024, 5, 1), 60000));
      await repo.updateService('v1', s('a', DateTime(2024, 5, 1), 61000));
      expect(await km(), 84300);
    });

    test('fixing the record that set the mileage does bring it down', () async {
      await repo.addService('v1', s('a', DateTime(2024, 5, 1), 60000));
      await repo.addService('v1', s('b', DateTime(2025, 5, 1), 168400));
      expect(await km(), 168400);
      await repo.updateService('v1', s('b', DateTime(2025, 5, 1), 68400));
      expect(await km(), 68400);
    });

    test('a receipt added while editing is saved, and is not shown by itself',
        () async {
      final old = s('a', DateTime(2024, 5, 1), 60000);
      await repo.addService('v1', old);
      await repo.setReceipt(vehicleId: 'v1', serviceId: 'a', bytes: photo);
      await repo.shareReceipt(
          vehicleId: 'v1',
          serviceId: 'a',
          redacted: DocumentRedactor.prepare(photo, const [])!);

      final c = ProviderContainer(overrides: [
        serviceRepositoryProvider.overrideWithValue(repo),
        authStateProvider.overrideWith((ref) => Stream.value(_User())),
      ]);
      addTearDown(c.dispose);
      await c.read(authStateProvider.future);
      c.listen(addServiceControllerProvider, (_, __) {});
      final current = (await repo.getServices('v1')).single;
      expect(current.receiptShared, isTrue);
      final other =
          Uint8List.fromList(img.encodeJpg(img.Image(width: 80, height: 20)));
      final ok = await c.read(addServiceControllerProvider.notifier).saveEdit(
            vehicleId: 'v1',
            original: current,
            type: current.type,
            title: current.title,
            date: current.date,
            km: current.km,
            cost: 0,
            receiptBytes: other,
          );
      expect(ok, isTrue);
      final blob = await db.doc('vehicles/v1/services/a/file/blob').get();
      expect(blob.data()!['width'], 80);
      // The copy buyers had was of the previous image.
      expect((await db.doc('vehicles/v1/services/a/file/shared').get()).exists,
          isFalse);
      expect((await repo.getServices('v1')).single.receiptShared, isFalse);
    });
  });

  group('between routine services', () {
    final records = [
      s('c', DateTime(2026, 6, 1), 75000),
      s('x', DateTime(2026, 1, 1), 70000, type: ServiceType.tires),
      s('a', DateTime(2025, 6, 1), 60000),
    ];
    test('counts from the last one of its kind', () {
      expect(sinceLastRoutine(records, records[0]),
          '15,000 ק"מ ו-12 חודשים אחרי הטיפול התקופתי הקודם');
      expect(sinceLastRoutine(records, records[1]), isNull);
      expect(sinceLastRoutine(records, records[2]), isNull);
    });
  });

  Widget host(Widget child, {double scale = 1}) => ProviderScope(
        child: MaterialApp(
          theme: AppTheme.light,
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: Scaffold(body: child),
            ),
          ),
        ),
      );

  Widget view(List<ServiceRecord> records) => ServiceHistoryView(
        vehicle: Vehicle(
          id: 'v1',
          plate: '12345678',
          ownerId: 'me',
          currentKm: 84300,
          serviceCount: records.length,
          createdAt: DateTime(2024),
        ),
        records: records,
        onEdit: (_) {},
        onOpenReceipt: (_) {},
        onToggleReceiptShare: (_, __) {},
      );

  final many = [
    s('e', DateTime(2026, 6, 1), 80000, cost: 900, hasReceipt: true),
    s('d', DateTime(2026, 3, 1), 75000, type: ServiceType.tires, cost: 1600),
    s('c', DateTime(2025, 12, 1), 70000),
    s('b', DateTime(2025, 6, 1), 65000, type: ServiceType.tires),
    s('a', DateTime(2025, 1, 1), 60000),
  ];

  testWidgets('the history is grouped by year and adds up', (t) async {
    t.view.physicalSize = const Size(500, 3000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(host(view(many)));
    expect(find.text('2026'), findsOneWidget);
    expect(find.text('2025'), findsOneWidget);
    expect(find.text('2,500 ₪'), findsOneWidget);
    expect(find.text('01/06/2026'), findsOneWidget);

    await t.tap(find.widgetWithText(ChoiceChip, 'צמיגים'));
    await t.pump();
    expect(find.text('רשומה d'), findsOneWidget);
    expect(find.text('רשומה e'), findsNothing);
  });

  testWidgets('a short list has no filter, and one record is singular',
      (t) async {
    await t.pumpWidget(host(view([many.first])));
    expect(find.byType(ChoiceChip), findsNothing);
    expect(find.text('רשומה אחת'), findsOneWidget);
  });

  testWidgets('nothing overflows on a narrow phone with large text',
      (t) async {
    t.view.physicalSize = const Size(320, 3200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(host(view(many), scale: 1.5));
    expect(t.takeException(), isNull);
  });

  group('the form', () {
    void tall(WidgetTester t) {
      t.view.physicalSize = const Size(500, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
    }

    Finder field(String label) => find.widgetWithText(TextField, label);

    testWidgets('agorot are rounded, not read as a hundred times more',
        (t) async {
      tall(t);
      await t.pumpWidget(host(const AddServiceScreen(vehicleId: 'v1')));
      await t.enterText(field('עלות (₪)'), '1243.50');
      await t.pump();
      expect(find.text('יישמר 1,244 ₪'), findsOneWidget);
    });

    testWidgets('a missing mileage is said on the field itself', (t) async {
      tall(t);
      await t.pumpWidget(
          host(const AddServiceScreen(vehicleId: 'v1', currentKm: 84300)));
      expect(find.textContaining('84,300'), findsOneWidget);
      await t.tap(find.text('שמרו רשומה'));
      await t.pump();
      expect(find.text('צריך למלא קילומטראז\''), findsOneWidget);
    });

    testWidgets('editing a record with a receipt says it has one', (t) async {
      tall(t);
      await t.pumpWidget(
          host(AddServiceScreen(vehicleId: 'v1', editing: many.first)));
      expect(find.text('החליפו את הקבלה השמורה'), findsOneWidget);
    });

    testWidgets('a nameless record takes the name of its kind', (t) async {
      tall(t);
      final db = FakeFirebaseFirestore();
      await db.doc('vehicles/v1').set(
          {'ownerId': 'me', 'currentKm': 84300, 'serviceCount': 0});
      await t.pumpWidget(ProviderScope(
        overrides: [
          serviceRepositoryProvider
              .overrideWithValue(ServiceRepository(firestore: db)),
          authStateProvider.overrideWith((ref) => Stream.value(_User())),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          // The app keeps the signed-in user watched; so does this.
          home: Consumer(builder: (_, ref, __) {
            ref.watch(authStateProvider);
            return const AddServiceScreen(vehicleId: 'v1', currentKm: 84300);
          }),
        ),
      ));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(ChoiceChip, 'בלמים'));
      // Below the car's reading, today: refused, under the field.
      await t.enterText(field('קילומטראז\''), '80000');
      await t.tap(find.text('שמרו רשומה'));
      await t.pumpAndSettle();
      expect(find.textContaining('בחרו את התאריך שלו'), findsOneWidget);

      await t.enterText(field('קילומטראז\''), '85000');
      await t.tap(find.text('שמרו רשומה'));
      await t.pumpAndSettle();
      final saved = await db.collection('vehicles/v1/services').get();
      expect(saved.docs.single.data()['title'], 'בלמים');
    });
  });
}
