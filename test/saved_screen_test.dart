import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' show User;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bonnetcheck/app/theme.dart';
import 'package:bonnetcheck/data/models/car_model.dart';
import 'package:bonnetcheck/data/repositories/car_repository.dart';
import 'package:bonnetcheck/data/repositories/price_watch_repository.dart';
import 'package:bonnetcheck/presentation/providers/auth_provider.dart';
import 'package:bonnetcheck/presentation/providers/cars_provider.dart';
import 'package:bonnetcheck/presentation/screens/buyer/saved_screen.dart';
import 'package:bonnetcheck/presentation/widgets/car_card_widget.dart';

class _User extends Fake implements User {
  @override
  String get uid => 'me';
}

CarModel car(String id,
        {CarStatus status = CarStatus.active,
        double price = 98000,
        String model = 'CX-5'}) =>
    CarModel(
      id: id,
      plate: '',
      make: 'מאזדה',
      model: model,
      year: 2019,
      price: price,
      km: 92000,
      hand: 2,
      area: 'חיפה',
      sellerId: 'seller',
      status: status,
      photos: const [],
      reasonForSelling: '',
      createdAt: DateTime.now(),
    );

typedef Call = (String id, bool save, double? price);

void main() {
  group('the saved list', () {
    test('is newest save first, and a save still in flight is newest', () {
      expect(
        CarRepository.savedNewestFirst({
          'old': DateTime(2026, 1, 1),
          'pending': null,
          'new': DateTime(2026, 12, 1),
        }),
        ['pending', 'new', 'old'],
      );
    });

    test('says which saved listings no longer open, from one snapshot',
        () async {
      final db = FakeFirebaseFirestore();
      final repo = CarRepository(firestore: db);
      await db.collection('cars').doc('a').set(car('a').toFirestore());
      final saved = db.collection('users').doc('me').collection('saved');
      await saved.doc('a').set({'savedAt': Timestamp.fromDate(DateTime(2026))});
      await saved.doc('gone').set({'savedAt': Timestamp.fromDate(DateTime(2025))});

      final list = await repo.streamSavedList('me').first;
      expect(list.cars.map((c) => c.id), ['a']);
      expect(list.gone, ['gone']);

      await repo.forgetSaved('me', list.gone);
      expect((await saved.get()).docs.map((d) => d.id), ['a']);
    });
  });

  test('a sold car\'s price drop is not news', () async {
    SharedPreferences.setMockInitialValues(
        {'saved_price_a': 100000.0, 'saved_price_s': 100000.0});
    final c = ProviderContainer(overrides: [
      savedCarsProvider.overrideWith((ref) => Stream.value(
          [car('a', price: 90000), car('s', price: 80000, status: CarStatus.sold)])),
      priceWatchRepositoryProvider.overrideWithValue(
          PriceWatchRepository(prefs: await SharedPreferences.getInstance())),
    ]);
    addTearDown(c.dispose);
    await c.read(savedCarsProvider.future);
    expect(await c.read(priceDropsProvider.future), {'a': 10000.0});
  });

  group('the screen', () {
    late List<Call> calls;

    Future<void> open(WidgetTester t, SavedList list,
        {Map<String, Object> prefs = const {}}) async {
      calls = [];
      SharedPreferences.setMockInitialValues(prefs);
      final sp = await SharedPreferences.getInstance();
      t.view.physicalSize = const Size(390, 1400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(ProviderScope(
        overrides: [
          authStateProvider.overrideWith((ref) => Stream.value(_User())),
          savedListProvider.overrideWith((ref) => Stream.value(list)),
          savedIdsProvider.overrideWith((ref) => Stream.value(
              {...list.cars.map((c) => c.id), ...list.gone})),
          priceWatchRepositoryProvider
              .overrideWithValue(PriceWatchRepository(prefs: sp)),
          toggleSavedProvider.overrideWithValue((id, save, {price}) async {
            calls.add((id, save, price));
          }),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          builder: (c, child) =>
              Directionality(textDirection: TextDirection.rtl, child: child!),
          home: const SavedScreen(),
        ),
      ));
      await t.pumpAndSettle();
    }

    testWidgets('sold and withdrawn cars are set apart, not sold as cards',
        (t) async {
      await open(
        t,
        SavedList(cars: [
          car('a'),
          car('b', model: '3'),
          car('s', status: CarStatus.sold, model: 'מזדה 6'),
          car('r', status: CarStatus.removed, model: 'MX-5'),
        ], gone: const ['x']),
      );
      expect(find.byType(CarCard), findsNWidgets(2));
      expect(find.text('2 רכבים שמורים'), findsOneWidget);
      expect(find.text('כבר לא למכירה'), findsOneWidget);
      expect(find.text('הרכב סומן כנמכר'), findsOneWidget);
      expect(find.text('המודעה הוסרה'), findsOneWidget);
      expect(find.text('מודעה אחת ששמרתם כבר לא מוצגת: היא פגה או נמחקה.'),
          findsOneWidget);
    });

    testWidgets('one car for sale is nothing to compare', (t) async {
      await open(
        t,
        SavedList(cars: [
          car('a'),
          car('s', status: CarStatus.sold),
        ], gone: const []),
      );
      expect(find.text('השוואה'), findsNothing);
      expect(find.text('רכב אחד שמור'), findsOneWidget);
    });

    testWidgets('unsaving can be undone, at the price first saved',
        (t) async {
      await open(
        t,
        SavedList(cars: [car('s', status: CarStatus.sold, price: 80000)],
            gone: const []),
        prefs: {'saved_price_s': 95000.0},
      );
      await t.tap(find.byTooltip('הסירו מהשמורים'));
      await t.pumpAndSettle();
      expect(calls.single, ('s', false, null));
      expect(find.text('מאזדה CX-5 הוסר מהשמורים'), findsOneWidget);
      await t.tap(find.text('בטלו'));
      await t.pumpAndSettle();
      expect(calls.last, ('s', true, 95000.0));
    });

    testWidgets('an empty list says how to fill it', (t) async {
      await open(t, const SavedList(cars: [], gone: []));
      expect(find.text('עוד אין רכבים שמורים'), findsOneWidget);
      expect(find.text('לרכבים למכירה'), findsOneWidget);
    });
  });
}
