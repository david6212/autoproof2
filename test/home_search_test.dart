import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bonnetcheck/app/theme.dart';
import 'package:bonnetcheck/presentation/providers/cars_provider.dart';
import 'package:bonnetcheck/presentation/screens/buyer/home_screen.dart';

import 'car_compare_test.dart' show car;

final cars = [
  car(id: 'mid', price: 120000, km: 80000, year: 2019),
  car(id: 'cheap', price: 70000, km: 150000, year: 2015),
  car(id: 'dear', price: 190000, km: 20000, year: 2023),
];

void main() {
  group('sortCars', () {
    List<String> ids(CarSort s) => sortCars(cars, s).map((c) => c.id).toList();

    test('each order does what its label says', () {
      expect(ids(CarSort.priceLow), ['cheap', 'mid', 'dear']);
      expect(ids(CarSort.priceHigh), ['dear', 'mid', 'cheap']);
      expect(ids(CarSort.kmLow), ['dear', 'mid', 'cheap']);
      expect(ids(CarSort.yearNew), ['dear', 'mid', 'cheap']);
    });

    test('leaves the list it was given alone', () {
      final before = cars.map((c) => c.id).toList();
      sortCars(cars, CarSort.priceLow);
      expect(cars.map((c) => c.id).toList(), before);
    });
  });

  Future<ProviderContainer> home(WidgetTester t, CarFilters f) async {
    t.view.physicalSize = const Size(420, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      overrides: [
        activeCarsProvider.overrideWith((ref) => Stream.value(cars)),
        carFiltersProvider.overrideWith((ref) => f),
      ],
      child: MaterialApp(theme: AppTheme.light, home: const HomeScreen()),
    ));
    await t.pump();
    await t.pump();
    return ProviderScope.containerOf(t.element(find.byType(HomeScreen)));
  }

  testWidgets('one filter comes off on its own, the others stay', (t) async {
    final c = await home(
        t, const CarFilters(area: 'חיפה', maxHand: 2, maxPrice: 150000));
    expect(find.text('חיפה'), findsOneWidget);

    await t.tap(find.bySemanticsLabel('הסרת חיפה'));
    await t.pump();

    final f = c.read(carFiltersProvider);
    expect(f.area, isNull);
    expect(f.maxHand, 2);
    expect(f.maxPrice, 150000);
  });

  testWidgets('while narrowing, the count says of how many', (t) async {
    await home(t, const CarFilters(maxPrice: 130000));
    expect(find.text('2 מתוך 3'), findsOneWidget);
  });

  testWidgets('choosing a sort reorders the list provider', (t) async {
    final c = await home(t, const CarFilters());
    await t.tap(find.bySemanticsLabel('מיון: החדשות ביותר'));
    await t.pumpAndSettle();
    await t.tap(find.text('מחיר: מהנמוך לגבוה'));
    await t.pumpAndSettle();
    expect(c.read(carSortProvider), CarSort.priceLow);
    expect(c.read(filteredCarsProvider).value!.first.id, 'cheap');
  });
}
