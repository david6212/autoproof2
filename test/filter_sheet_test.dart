import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bonnetcheck/data/models/car_model.dart';
import 'package:bonnetcheck/presentation/providers/cars_provider.dart';
import 'package:bonnetcheck/presentation/widgets/search_filter_sheet.dart';

import 'car_compare_test.dart' show car;

Future<ProviderContainer> open(
  WidgetTester t,
  List<CarModel> cars,
  CarFilters f,
) async {
  t.view.physicalSize = const Size(400, 900);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    ProviderScope(
      overrides: [carFiltersProvider.overrideWith((ref) => f)],
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder:
                (c) => TextButton(
                  onPressed: () => showSearchFilterSheet(c, cars),
                  child: const Text('open'),
                ),
          ),
        ),
      ),
    ),
  );
  await t.tap(find.text('open'));
  await t.pumpAndSettle();
  return ProviderScope.containerOf(t.element(find.byType(Scaffold).first));
}

Future<void> tapIn(WidgetTester t, String text) async {
  final f = find.text(text);
  await t.scrollUntilVisible(
    f,
    150,
    scrollable:
        find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
  );
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pump();
}

void main() {
  testWidgets('the button counts what the list will show, spec filters too', (
    t,
  ) async {
    // Neither listing has model data, so an engine-size filter excludes both
    // from the list. The sheet's own copy of the rules skipped engine size,
    // seats and drivetrain, and promised "2 cars" here.
    await open(t, [
      car(id: 'a'),
      car(id: 'b'),
    ], const CarFilters(engineRange: '1600-2000'));
    expect(find.text('אין רכבים שמתאימים לסינון'), findsOneWidget);
  });

  testWidgets('choosing a hand updates the count, and apply commits it', (
    t,
  ) async {
    final c = await open(t, [
      car(id: 'a', hand: 1),
      car(id: 'b', hand: 3),
      car(id: 'c', hand: 1, handStated: false),
    ], const CarFilters());
    expect(find.text('הציגו 3 רכבים'), findsOneWidget);

    await tapIn(t, 'עד יד 2');
    expect(find.text('הציגו רכב אחד'), findsOneWidget);
    expect(find.text('סינון אחד פעיל'), findsOneWidget);

    await t.tap(find.text('הציגו רכב אחד'));
    await t.pumpAndSettle();
    expect(c.read(carFiltersProvider).maxHand, 2);
  });

  testWidgets('"clear all" is off until something is chosen', (t) async {
    await open(t, [car(id: 'a')], const CarFilters());
    final clear = find.ancestor(
      of: find.text('נקו הכל'),
      matching: find.byWidgetPredicate((w) => w is TextButton),
    );
    expect(t.widget<TextButton>(clear).onPressed, isNull);
    await tapIn(t, 'בנזין');
    expect(t.widget<TextButton>(clear).onPressed, isNotNull);
  });
}
