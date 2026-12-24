import 'package:firebase_auth/firebase_auth.dart' show User;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bonnetcheck/data/models/car_model.dart';
import 'package:bonnetcheck/data/models/place.dart';
import 'package:bonnetcheck/presentation/providers/auth_provider.dart';
import 'package:bonnetcheck/presentation/providers/cars_provider.dart';
import 'package:bonnetcheck/presentation/providers/operator_inbox_provider.dart';
import 'package:bonnetcheck/presentation/providers/place_provider.dart';
import 'package:bonnetcheck/presentation/providers/vehicle_provider.dart';
import 'package:bonnetcheck/presentation/screens/buyer/vehicle_history_screen.dart';
import 'package:bonnetcheck/presentation/screens/places/add_place_screen.dart';
import 'package:bonnetcheck/presentation/screens/places/place_detail_screen.dart';
import 'package:bonnetcheck/presentation/widgets/registry_refresh_card.dart';

import 'car_compare_test.dart' show gov;

class _User extends Fake implements User {
  @override
  String get uid => 'me';
}

CarModel listing({String seller = 'someone', DateTime? checkedAt}) =>
    CarModel(
      id: 'c1',
      plate: '',
      make: 'מאזדה',
      model: 'CX-5',
      year: 2020,
      price: 100000,
      km: 60000,
      hand: 2,
      area: 'חיפה',
      sellerId: seller,
      status: CarStatus.active,
      photos: const [],
      reasonForSelling: '',
      createdAt: DateTime(2026, 1, 1),
      govSnapshot: gov().toSnapshot(),
      govCheckedAt: checkedAt,
    );

Place place() => Place(
      id: 'p1',
      source: PlaceSource.community,
      category: PlaceCategory.carWash,
      name: 'שטיפת הכרמל',
      city: 'חיפה',
      createdAt: DateTime(2026, 1, 1),
    );

Widget host(Widget screen, List<Override> overrides, {bool signedIn = true}) =>
    ProviderScope(
      overrides: [
        authStateProvider.overrideWith(
            (ref) => Stream<User?>.value(signedIn ? _User() : null)),
        ...overrides,
      ],
      child: MaterialApp(home: screen),
    );

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 5; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  group('vehicle history', () {
    testWidgets('says when the stored registry answer was taken',
        (t) async {
      await t.pumpWidget(host(const VehicleHistoryScreen(carId: 'c1'), [
        carByIdProvider('c1').overrideWith(
            (ref) async => listing(checkedAt: DateTime(2026, 11, 3))),
      ]));
      await settle(t);
      // It used to show the stored answer with no date — the claim of a live one.
      expect(find.textContaining('נבדק במרשם הרכב ב-03/11/2026'), findsOneWidget);
      expect(find.text('המוכר יכול לרענן את הנתונים.'), findsOneWidget);
      expect(find.byType(RegistryRefreshCard), findsNothing);
    });

    testWidgets('no blank pill where the plate used to be', (t) async {
      await t.pumpWidget(host(const VehicleHistoryScreen(carId: 'c1'), [
        carByIdProvider('c1').overrideWith(
            (ref) async => listing(checkedAt: DateTime(2026, 11, 3))),
      ]));
      await settle(t);
      expect(find.text('בנזין'), findsWidgets);
      expect(find.text(''), findsNothing);
    });

    testWidgets('a listing without a date says so instead of hiding it',
        (t) async {
      await t.pumpWidget(host(const VehicleHistoryScreen(carId: 'c1'), [
        carByIdProvider('c1').overrideWith((ref) async => listing()),
      ]));
      await settle(t);
      expect(find.textContaining('תאריך הבדיקה לא נרשם'), findsOneWidget);
    });

    testWidgets('the seller gets the refresh card, once', (t) async {
      await t.pumpWidget(host(const VehicleHistoryScreen(carId: 'c1'), [
        carByIdProvider('c1').overrideWith((ref) async =>
            listing(seller: 'me', checkedAt: DateTime(2026, 11, 3))),
      ]));
      await settle(t);
      expect(find.byType(RegistryRefreshCard), findsOneWidget);
      // The card prints the date itself; the line above it would repeat it.
      expect(find.textContaining('נבדק במרשם הרכב'), findsNothing);
    });

    testWidgets('a removed listing is said to be gone', (t) async {
      await t.pumpWidget(host(const VehicleHistoryScreen(carId: 'c1'), [
        carByIdProvider('c1').overrideWith((ref) async => null),
      ]));
      await settle(t);
      expect(find.text('המודעה כבר לא קיימת'), findsOneWidget);
    });
  });

  group('places', () {
    testWidgets('adding a place signed out says why, not nothing', (t) async {
      await t.pumpWidget(host(const AddPlaceScreen(), const [], signedIn: false));
      await settle(t);
      await t.enterText(find.byType(TextField).at(0), 'מוסך הכרמל');
      await t.enterText(find.byType(TextField).at(1), 'חיפה');
      final button = find.text('הוסיפו לרשימה');
      await t.scrollUntilVisible(button, 200,
          scrollable: find.byType(Scrollable).first);
      await t.tap(button);
      await settle(t);
      expect(find.text('צריך להתחבר כדי להוסיף מקום'), findsOneWidget);
    });

    testWidgets('a failed "does not exist" report is reported as failed',
        (t) async {
      await t.pumpWidget(host(const PlaceDetailScreen(placeId: 'p1'), [
        placeByIdProvider('p1').overrideWith((ref) async => place()),
        placeReviewsProvider('p1').overrideWith((ref) => Stream.value([])),
        myPlaceReviewProvider('p1').overrideWith((ref) async => null),
        placeReportStateProvider('p1')
            .overrideWith((ref) async => (count: 0, mine: false)),
        myVehiclesProvider.overrideWith((ref) => Stream.value([])),
        isOperatorProvider.overrideWithValue(false),
        reportPlaceProvider
            .overrideWithValue((_) async => throw Exception('offline')),
      ]));
      final container = ProviderScope.containerOf(
          t.element(find.byType(PlaceDetailScreen)));
      container.listen(authStateProvider, (_, __) {});
      await settle(t);

      final flag = find.text('המקום לא קיים');
      await t.scrollUntilVisible(flag, 200,
          scrollable: find.byType(Scrollable).first);
      await t.tap(flag);
      await settle(t);
      await t.tap(find.text('דווחו'));
      await settle(t);
      // It used to throw past the handler and leave the reader believing it
      // had been filed.
      expect(find.text('לא הצלחנו לשלוח את הדיווח. נסו שוב.'), findsOneWidget);
      expect(find.text('תודה. הדיווח נרשם.'), findsNothing);
    });

    testWidgets('an empty review list is a card, with the category icon above',
        (t) async {
      await t.pumpWidget(host(const PlaceDetailScreen(placeId: 'p1'), [
        placeByIdProvider('p1').overrideWith((ref) async => place()),
        placeReviewsProvider('p1').overrideWith((ref) => Stream.value([])),
        myPlaceReviewProvider('p1').overrideWith((ref) async => null),
        placeReportStateProvider('p1')
            .overrideWith((ref) async => (count: 0, mine: false)),
        myVehiclesProvider.overrideWith((ref) => Stream.value([])),
        isOperatorProvider.overrideWithValue(false),
      ]));
      await settle(t);
      expect(find.byIcon(Icons.local_car_wash_outlined), findsOneWidget);
      expect(find.text('אין עדיין ביקורות על המקום הזה.'), findsOneWidget);
      expect(find.text('נוסף על ידי הקהילה'), findsOneWidget);
    });
  });
}
