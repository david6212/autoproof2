import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' show User;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bonnetcheck/app/theme.dart';
import 'package:bonnetcheck/data/models/gov_data_model.dart';
import 'package:bonnetcheck/data/models/vehicle.dart';
import 'package:bonnetcheck/data/repositories/car_repository.dart';
import 'package:bonnetcheck/data/repositories/gov_api_repository.dart';
import 'package:bonnetcheck/data/repositories/transfer_repository.dart';
import 'package:bonnetcheck/data/repositories/vehicle_repository.dart';
import 'package:bonnetcheck/data/sources/remote/gov_api_service.dart';
import 'package:bonnetcheck/presentation/providers/auth_provider.dart';
import 'package:bonnetcheck/presentation/providers/cars_provider.dart';
import 'package:bonnetcheck/presentation/providers/create_listing_provider.dart';
import 'package:bonnetcheck/presentation/providers/gov_api_provider.dart';
import 'package:bonnetcheck/presentation/providers/vehicle_provider.dart';
import 'package:bonnetcheck/presentation/providers/vehicle_publish_provider.dart';
import 'package:bonnetcheck/presentation/screens/buyer/add_vehicle_screen.dart';
import 'package:bonnetcheck/presentation/screens/buyer/claim_vehicle_screen.dart';
import 'package:bonnetcheck/presentation/screens/buyer/sell_vehicle_screen.dart';

/// The four garage flows (12/2026 redesign). Each test here is a bug the
/// redesign found, not a picture of the layout.
class _User extends Fake implements User {
  @override
  String get uid => 'seller';
}

class _Gov extends GovApiRepository {
  _Gov(this.answer);
  final GovData Function() answer;

  @override
  Future<GovData> lookupPlate(String rawPlate) async => answer();
}

class _BrokenVehicles extends VehicleRepository {
  _BrokenVehicles() : super(firestore: FakeFirebaseFirestore());

  @override
  Future<Vehicle?> findMyVehicleByPlate(String uid, String plate) =>
      Future.error(Exception('offline'));
}

GovData gov({String ownership = 'פרטי', int? testKm = 61756}) => GovData(
      plate: '12345678',
      make: 'מאזדה',
      commercialName: 'CX-5',
      model: 'KE8',
      year: 2019,
      color: 'לבן',
      fuelType: 'בנזין',
      ownershipType: ownership,
      trim: '',
      lastTestDate: DateTime(2026, 3, 1),
      licenseExpiry: DateTime(2027, 3, 1),
      safetyRating: '',
      chassis: 'VIN123',
      lastTestKm: testKm,
    );

Vehicle vehicle({String? activeCarId, int services = 2}) => Vehicle(
      id: 'v1',
      plate: '12345678',
      ownerId: 'seller',
      nickname: 'האוטו של אמא',
      currentKm: 70000,
      purchasePrice: 80000,
      purchaseDate: DateTime(2022, 1, 1),
      isListed: activeCarId != null,
      activeCarId: activeCarId,
      serviceCount: services,
      govSnapshot: const {'make': 'מאזדה', 'model': 'CX-5', 'year': 2019},
      createdAt: DateTime(2022, 1, 1),
    );

Widget host(Widget child, List<Override> overrides) => ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        theme: AppTheme.light,
        home: Directionality(textDirection: TextDirection.rtl, child: child),
      ),
    );

void main() {
  group('handing the car over', () {
    late FakeFirebaseFirestore db;

    setUp(() async {
      db = FakeFirebaseFirestore();
      final v = db.collection('vehicles').doc('v1');
      await v.set(vehicle().toFirestore());
      await v.collection('documents').doc('d1').set({'title': 'רישיון רכב'});
      await v.collection('documents').doc('d1').collection('file').doc('blob')
          .set({'bytes': 'id number and address'});
      await v.collection('expenses').doc('e1').set({'amount': 300});
      await v.collection('services').doc('s1').set({
        'title': 'טיפול',
        'hasReceipt': true,
      });
      await v.collection('services').doc('s1').collection('file').doc('blob')
          .set({'bytes': 'invoice with a name'});
      await v.collection('reminders').doc('r1').set({'title': 'טסט שנתי'});
    });

    test('the seller\'s private papers do not pass to the buyer', () async {
      await TransferRepository(firestore: db)
          .createTransfer(vehicle: vehicle(), vehicleTitle: 'מאזדה CX-5');
      final v = db.collection('vehicles').doc('v1');

      // The buyer becomes the owner of everything left under the vehicle.
      expect((await v.collection('documents').get()).docs, isEmpty);
      expect(
          (await v.collection('documents').doc('d1').collection('file')
                  .doc('blob').get())
              .exists,
          isFalse);
      expect((await v.collection('expenses').get()).docs, isEmpty);
      expect(
          (await v.collection('services').doc('s1').collection('file')
                  .doc('blob').get())
              .exists,
          isFalse);

      final data = (await v.get()).data()!;
      expect(data['nickname'], '');
      expect(data['purchasePrice'], isNull);
      expect(data['purchaseDate'], isNull);
    });

    test('what the passport is for still goes with the car', () async {
      await TransferRepository(firestore: db).createTransfer(vehicle: vehicle());
      final v = db.collection('vehicles').doc('v1');
      expect((await v.collection('services').get()).docs, hasLength(1));
      expect((await v.collection('reminders').get()).docs, hasLength(1));
    });
  });

  group('publishing from the garage', () {
    late FakeFirebaseFirestore db;
    late ProviderContainer container;

    ProviderContainer make(GovData Function() answer) => ProviderContainer(
          overrides: [
            authStateProvider.overrideWith((ref) => Stream.value(_User())),
            carRepositoryProvider
                .overrideWithValue(CarRepository(firestore: db)),
            govApiRepositoryProvider.overrideWithValue(_Gov(answer)),
          ],
        );

    setUp(() async {
      db = FakeFirebaseFirestore();
      await db.collection('vehicles').doc('v1').set(vehicle().toFirestore());
    });
    tearDown(() => container.dispose());

    Future<String> publish({int hand = 2}) async {
      await container.read(authStateProvider.future);
      final p = container.read(vehiclePublisherProvider);
      final answer = await p.registry(vehicle());
      return p.publish(
        vehicle: vehicle(),
        gov: answer,
        price: 92000,
        km: 72000,
        hand: hand,
        area: 'חיפה',
      );
    }

    test('the listing carries what the ordinary flow writes', () async {
      container = make(gov);
      final id = await publish(hand: 3);
      final car = (await db.collection('cars').doc(id).get()).data()!;

      // The hand the seller chose — every garage listing used to say "יד 1".
      expect(car['hand'], 3);
      // The registry's answer, so a buyer without the plate sees it…
      expect(car['govSnapshot'], isA<Map>());
      expect(car['govSnapshot']['make'], 'מאזדה');
      // …but never the plate or the VIN.
      expect('${car['govSnapshot']}', isNot(contains('VIN123')));
      expect('$car', isNot(contains('12345678')));
      expect(car['ownership'], 'פרטי');
      expect(car['vehicleId'], 'v1');
    });

    test('one active listing per seller holds here too', () async {
      container = make(gov);
      await publish();
      await expectLater(
        publish(),
        throwsA(isA<PublishRefused>().having(
            (e) => e.message, 'message', contains('כבר יש לכם מודעה פעילה'))),
      );
    });

    test('a car the registry holds as leasing is not labelled private',
        () async {
      container = make(() => gov(ownership: 'ליסינג'));
      await expectLater(publish(), throwsA(isA<PublishRefused>()));
      expect((await db.collection('cars').get()).docs, isEmpty);
    });

    test('an outage refuses to publish, and says it was the registry',
        () async {
      container = make(() => throw GovApiException('timeout',
          kind: GovApiErrorKind.unreachable));
      await expectLater(
        publish(),
        throwsA(isA<PublishRefused>().having(
            (e) => e.message, 'message', contains('לא קיבלנו תשובה'))),
      );
    });
  });

  group('the ordinary publish form', () {
    test('cannot go on without the hand', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final n = c.read(createListingControllerProvider.notifier);
      n.setPrice('90000');
      n.setKm('60000');
      n.setArea('חיפה');
      expect(n.detailsValid, isFalse);
      n.setHand(2);
      expect(n.detailsValid, isTrue);
    });
  });

  group('adding a car', () {
    testWidgets('a rejected car does not leave its reading for the next one',
        (tester) async {
      await tester.pumpWidget(host(const AddVehicleScreen(), [
        authStateProvider.overrideWith((ref) => Stream<User?>.value(null)),
        govApiRepositoryProvider.overrideWithValue(_Gov(gov)),
      ]));
      await tester.enterText(find.byType(TextField), '12345678');
      await tester.tap(find.text('חפשו רכב'));
      await tester.pumpAndSettle();
      expect(find.text('61756'), findsOneWidget);

      await tester.scrollUntilVisible(find.text('זה לא הרכב שלי'), 200,
          scrollable: find.byType(Scrollable).first);
      await tester.tap(find.text('זה לא הרכב שלי'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '12345678');
      await tester.tap(find.text('חפשו רכב'));
      await tester.pumpAndSettle();
      // Filled again from THIS answer, not carried over.
      expect(find.text('61756'), findsOneWidget);
    });

    testWidgets('a car never tested gets no "from the last test" note',
        (tester) async {
      await tester.pumpWidget(host(const AddVehicleScreen(), [
        authStateProvider.overrideWith((ref) => Stream<User?>.value(null)),
        govApiRepositoryProvider
            .overrideWithValue(_Gov(() => gov(testKm: 0))),
      ]));
      await tester.enterText(find.byType(TextField), '12345678');
      await tester.tap(find.text('חפשו רכב'));
      await tester.pumpAndSettle();
      expect(find.textContaining('הושלם מהטסט'), findsNothing);
    });

    testWidgets('a failed duplicate check is an error, not an endless wait',
        (tester) async {
      await tester.pumpWidget(host(const AddVehicleScreen(), [
        authStateProvider.overrideWith((ref) => Stream<User?>.value(_User())),
        vehicleRepositoryProvider.overrideWithValue(_BrokenVehicles()),
        govApiRepositoryProvider.overrideWithValue(_Gov(gov)),
      ]));
      // The screen reads the account at the moment of the lookup; keep the
      // stream subscribed so it has arrived by then.
      final scope = tester.element(find.byType(AddVehicleScreen));
      ProviderScope.containerOf(scope).listen(authStateProvider, (_, __) {});
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '12345678');
      await tester.tap(find.text('חפשו רכב'));
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('לא הצלחנו לשלוף את נתוני הרכב'), findsOneWidget);
    });
  });

  group('marking it sold', () {
    testWidgets('nothing is deleted until the seller agrees', (tester) async {
      await tester.pumpWidget(host(const SellVehicleScreen(vehicleId: 'v1'), [
        vehicleProvider('v1')
            .overrideWith((ref) => Stream.value(vehicle(activeCarId: 'c1'))),
      ]));
      await tester.pumpAndSettle();
      await tester.tap(find.text('לקונה שמשתמש באפליקציה'));
      await tester.pumpAndSettle();

      expect(find.text('ליצור קוד מסירה?'), findsOneWidget);
      expect(find.textContaining('יימחקו מהתיק'), findsOneWidget);
      await tester.tap(find.text('עוד לא'));
      await tester.pumpAndSettle();
      expect(find.text('מסרו לקונה את הקוד'), findsNothing);
    });

    testWidgets('no "sold elsewhere" card when there is no listing to remove',
        (tester) async {
      await tester.pumpWidget(host(const SellVehicleScreen(vehicleId: 'v1'), [
        vehicleProvider('v1').overrideWith((ref) => Stream.value(vehicle())),
      ]));
      await tester.pumpAndSettle();
      expect(find.text('מכרתי מחוץ לאפליקציה'), findsNothing);
    });
  });

  testWidgets('the buyer is not told the history could not be changed',
      (tester) async {
    // Records have been correctable since 25/08; the screen still said
    // they were not.
    await tester.pumpWidget(host(const ClaimVehicleScreen(), []));
    expect(find.textContaining('אי אפשר היה לשנות'), findsNothing);
  });
}
