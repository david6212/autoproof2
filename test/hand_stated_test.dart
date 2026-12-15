import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bonnetcheck/core/utils/car_compare.dart';
import 'package:bonnetcheck/data/models/car_model.dart';
import 'package:bonnetcheck/presentation/providers/cars_provider.dart';
import 'package:bonnetcheck/presentation/widgets/car_card_widget.dart';

import 'car_compare_test.dart' show car;

/// Until 0.9.35 both publish paths wrote `hand: 1` for every listing, and
/// apps not yet updated still do. A 1 nobody chose is not an answer.
void main() {
  Map<String, dynamic> doc({Object? stated}) => {
        'make': 'מאזדה',
        'model': 'CX-5',
        'year': 2020,
        'price': 90000,
        'km': 50000,
        'hand': 1,
        'area': 'חיפה',
        'sellerId': 's',
        'status': 'active',
        if (stated != null) 'handStated': stated,
      };

  test('an old listing\'s hand is unknown, not 1', () {
    final c = CarModel.fromFirestore(doc(), 'x');
    expect(c.handStated, isFalse);
    expect(c.handLabel, 'יד לא צוינה');
  });

  test('a stated hand is shown, and survives a round trip', () {
    final c = CarModel.fromFirestore(doc(stated: true), 'x');
    expect(c.handLabel, 'יד 1');
    expect(c.toFirestore()['handStated'], isTrue);
    expect(CarModel.fromFirestore(doc(), 'y').toFirestore(),
        isNot(contains('handStated')));
  });

  test('the compare row treats an unstated hand as unknown', () {
    final rows = buildComparison([
      car(id: 'a', hand: 1, handStated: false),
      car(id: 'b', hand: 3),
    ]);
    final row = rows
        .expand((s) => s.rows)
        .firstWhere((r) => r.label == 'יד');
    expect(row.cells.first.text, 'לא צוינה');
    expect(row.cells.first.rank, isNull);
  });

  testWidgets('the card says the hand was not stated', (t) async {
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 360,
            child: Builder(
              builder: (context) => SizedBox(
                height: CarCard.heightFor(context),
                child: CarCard(car: car(handStated: false), onTap: () {}),
              ),
            ),
          ),
        ),
      ),
    ));
    expect(find.textContaining('יד לא צוינה'), findsOneWidget);
    expect(find.textContaining('יד 1'), findsNothing);
  });

  test('"up to hand 2" leaves out listings whose hand nobody stated', () async {
    final c = ProviderContainer(overrides: [
      activeCarsProvider.overrideWith((ref) => Stream.value([
            car(id: 'stated2', hand: 2),
            car(id: 'unstated', hand: 1, handStated: false),
            car(id: 'stated4', hand: 4),
          ])),
    ]);
    addTearDown(c.dispose);
    c.listen(activeCarsProvider, (_, __) {});
    await c.read(activeCarsProvider.future);
    expect(c.read(filteredCarsProvider).value!.length, 3);
    c.read(carFiltersProvider.notifier).state = const CarFilters(maxHand: 2);
    expect(c.read(filteredCarsProvider).value!.map((x) => x.id), ['stated2']);
  });
}
