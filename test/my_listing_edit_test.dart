import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' show User;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:bonnetcheck/app/theme.dart';
import 'package:bonnetcheck/data/models/car_model.dart';
import 'package:bonnetcheck/data/repositories/car_repository.dart';
import 'package:bonnetcheck/data/repositories/vehicle_repository.dart';
import 'package:bonnetcheck/presentation/providers/auth_provider.dart';
import 'package:bonnetcheck/presentation/providers/cars_provider.dart';
import 'package:bonnetcheck/presentation/providers/listing_stats_provider.dart';
import 'package:bonnetcheck/presentation/providers/vehicle_provider.dart';
import 'package:bonnetcheck/presentation/screens/seller/edit_listing_screen.dart';
import 'package:bonnetcheck/presentation/screens/seller/my_listing_screen.dart';
import 'package:bonnetcheck/presentation/widgets/primary_button_widget.dart';

class _User extends Fake implements User {
  @override
  String get uid => 'seller';
}

CarModel listing() => CarModel(
      id: 'c1',
      plate: '',
      make: 'מאזדה',
      model: 'CX-5',
      year: 2019,
      price: 98000,
      km: 92000,
      hand: 2,
      handStated: true,
      area: 'רמת גן',
      sellerId: 'seller',
      status: CarStatus.active,
      photos: const [],
      reasonForSelling: '',
      description: 'רכב שמור',
      govSnapshot: const {'lastTestKm': 90000},
      govCheckedAt: DateTime(2026, 12, 20),
      createdAt: DateTime.now().subtract(const Duration(days: 3)),
    );

/// Refuses every write, the way the phone does with no connection.
class _Offline extends CarRepository {
  _Offline(FakeFirebaseFirestore db) : super(firestore: db);
  @override
  Future<void> updateDetails(String carId, Map<String, Object> changes) =>
      Future.error('offline');
  @override
  Future<void> closeMyListing({
    required String ownerId,
    required String carId,
    required CarStatus status,
  }) =>
      Future.error('offline');
}

void main() {
  late FakeFirebaseFirestore db;
  setUp(() async {
    db = FakeFirebaseFirestore();
    await db.collection('cars').doc('c1').set(listing().toFirestore());
  });
  Future<Map<String, dynamic>> read(String path) async =>
      (await db.doc(path).get()).data()!;

  group('closing a listing', () {
    test('releases the passport that points at it, and no other', () async {
      Future<void> passport(String id, String carId) =>
          db.collection('vehicles').doc(id).set({
            'ownerId': 'seller',
            'isListed': true,
            'activeCarId': carId,
          });
      await passport('v1', 'c1');
      await passport('v2', 'other');

      await CarRepository(firestore: db).closeMyListing(
          ownerId: 'seller', carId: 'c1', status: CarStatus.sold);

      expect((await read('cars/c1'))['status'], 'sold');
      expect((await read('vehicles/v1'))['isListed'], isFalse,
          reason: 'a listed passport keeps its history open to everyone');
      expect((await read('vehicles/v1'))['activeCarId'], isNull);
      expect((await read('vehicles/v2'))['isListed'], isTrue);
    });
  });

  group('documenting a published listing', () {
    ProviderContainer container() {
      final c = ProviderContainer(overrides: [
        authStateProvider.overrideWith((ref) => Stream.value(_User())),
        carRepositoryProvider.overrideWithValue(CarRepository(firestore: db)),
        vehicleRepositoryProvider
            .overrideWithValue(VehicleRepository(firestore: db)),
      ]);
      addTearDown(c.dispose);
      return c;
    }

    Future<String?> document() async {
      final c = container();
      await c.read(authStateProvider.future);
      return c.read(documentListingProvider)(listing());
    }

    test('finds the passport the owner already has, by the private plate',
        () async {
      await db.doc('cars/c1/private/registry').set({'plate': '12345678'});
      await db.doc('vehicles/mine').set({
        'ownerId': 'seller',
        'plate': '12345678',
        'createdAt': DateTime(2026),
      });
      expect(await document(), 'mine');
      expect((await read('vehicles/mine'))['activeCarId'], 'c1');
    });

    test('never makes a passport without a plate', () async {
      expect(await document(), isNull);
      expect((await db.collection('vehicles').get()).docs, isEmpty);
    });

    test('opening it twice is one passport', () async {
      await db.doc('cars/c1/private/registry').set({'plate': '12345678'});
      final first = await document();
      expect(await document(), first);
      final all = (await db.collection('vehicles').get()).docs;
      expect(all.single.data()['plate'], '12345678');
    });
  });

  test('only what the seller said can be edited', () {
    expect(
      () => CarRepository(firestore: db)
          .updateDetails('c1', {'createdAt': DateTime(2020)}),
      throwsArgumentError,
    );
  });

  group('on screen', () {
    Future<void> open(WidgetTester t,
        {String at = '/seller/listing', bool offline = false}) async {
      t.view.physicalSize = const Size(800, 2600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final router = GoRouter(initialLocation: '/seller/listing', routes: [
        GoRoute(path: '/', builder: (c, s) => const Text('home')),
        GoRoute(path: '/seller', builder: (c, s) => const Text('seller home')),
        GoRoute(
            path: '/seller/listing',
            builder: (c, s) => const MyListingScreen()),
        GoRoute(
            path: '/seller/listing/edit',
            builder: (c, s) => const EditListingScreen()),
        GoRoute(
            path: '/car/:id',
            builder: (c, s) => Text('page ${s.pathParameters['id']}')),
      ]);
      await t.pumpWidget(ProviderScope(
        overrides: [
          authStateProvider.overrideWith((ref) => Stream.value(_User())),
          activeCarsProvider.overrideWith((ref) => Stream.value([listing()])),
          carRepositoryProvider.overrideWithValue(
              offline ? _Offline(db) : CarRepository(firestore: db)),
          viewCountingEnabledProvider.overrideWithValue(false),
          listingMessagersProvider.overrideWith((ref, id) => Stream.value(3)),
        ],
        child: MaterialApp.router(
          theme: AppTheme.light,
          routerConfig: router,
          builder: (c, w) =>
              Directionality(textDirection: TextDirection.rtl, child: w!),
        ),
      ));
      await t.pumpAndSettle();
      if (at.endsWith('edit')) {
        await t.tap(find.text('ערכו מחיר ופרטים'));
        await t.pumpAndSettle();
      }
    }

    testWidgets('the listing can be seen as its page', (t) async {
      await open(t);
      expect(find.text('2019 · יד 2 · 92,000 ק"מ · רמת גן'), findsOneWidget);
      await t.tap(find.text('צפו בעמוד המודעה'));
      await t.pumpAndSettle();
      expect(find.text('page c1'), findsOneWidget);
    });

    testWidgets('a new price is saved, and nothing else is touched',
        (t) async {
      await open(t, at: 'edit');
      expect(find.text('98,000'), findsOneWidget);
      await t.enterText(find.widgetWithText(TextField, 'מחיר'), '95000');
      await t.pump();
      expect(find.textContaining('המחיר במודעה עכשיו'), findsOneWidget);
      expect(find.textContaining('יראה שהמחיר ירד'), findsOneWidget);
      await t.tap(find.text('שמרו שינויים'));
      await t.pumpAndSettle();

      final saved = await read('cars/c1');
      expect(saved['price'], 95000);
      expect(saved['km'], 92000);
      expect(saved['description'], 'רכב שמור');
      expect(find.text('המודעה עודכנה'), findsOneWidget);
      expect(find.byType(MyListingScreen), findsOneWidget);
    });

    testWidgets('a raised price promises savers nothing', (t) async {
      await open(t, at: 'edit');
      await t.enterText(find.widgetWithText(TextField, 'מחיר'), '99000');
      await t.pump();
      expect(find.textContaining('יראה שהמחיר ירד'), findsNothing);
    });

    testWidgets('km below the last test is said before saving', (t) async {
      await open(t, at: 'edit');
      await t.enterText(
          find.widgetWithText(TextField, 'קילומטראז\''), '80000');
      await t.pump();
      expect(find.textContaining('נמוך מהקריאה'), findsOneWidget);
    });

    testWidgets('leaving with changes asks first', (t) async {
      await open(t, at: 'edit');
      await t.enterText(find.widgetWithText(TextField, 'מחיר'), '95000');
      await t.pump();
      await t.tap(find.byTooltip('חזרה למודעה שלי'));
      await t.pumpAndSettle();
      expect(find.text('לצאת בלי לשמור?'), findsOneWidget);
      await t.tap(find.text('להמשיך לערוך'));
      await t.pumpAndSettle();
      expect(find.text('95,000'), findsOneWidget);
    });

    testWidgets('leaving without changes does not', (t) async {
      await open(t, at: 'edit');
      await t.tap(find.byTooltip('חזרה למודעה שלי'));
      await t.pumpAndSettle();
      expect(find.byType(MyListingScreen), findsOneWidget);
    });

    testWidgets('a save that fails keeps the form and says so', (t) async {
      await open(t, at: 'edit', offline: true);
      await t.enterText(find.widgetWithText(TextField, 'מחיר'), '95000');
      await t.pump();
      await t.tap(find.text('שמרו שינויים'));
      await t.pumpAndSettle();
      expect(find.textContaining('לא הצלחנו לשמור'), findsOneWidget);
      expect(find.text('95,000'), findsOneWidget);
    });

    testWidgets('a listing that could not be closed is not called sold',
        (t) async {
      await open(t, offline: true);
      await t.tap(find.text('סמנו כנמכר'));
      await t.pumpAndSettle();
      await t.tap(find.text('כן, נמכר'));
      await t.pumpAndSettle();
      expect(find.textContaining('המודעה עדיין פעילה'), findsOneWidget);
      expect(find.textContaining('מזל טוב'), findsNothing);
    });

    testWidgets('a sold listing leaves for the seller home', (t) async {
      await open(t);
      await t.tap(find.text('סמנו כנמכר'));
      await t.pumpAndSettle();
      await t.tap(find.text('כן, נמכר'));
      await t.pumpAndSettle();
      expect((await read('cars/c1'))['status'], 'sold');
      expect(find.text('seller home'), findsOneWidget);
    });

    testWidgets('save waits for a change', (t) async {
      await open(t, at: 'edit');
      expect(t.widget<PrimaryButton>(find.byType(PrimaryButton)).onPressed, isNull);
    });
  });
}
