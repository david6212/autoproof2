import 'package:firebase_auth/firebase_auth.dart' show User;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:bonnetcheck/app/theme.dart';
import 'package:bonnetcheck/data/models/car_model.dart';
import 'package:bonnetcheck/presentation/providers/auth_provider.dart';
import 'package:bonnetcheck/presentation/providers/cars_provider.dart';
import 'package:bonnetcheck/presentation/screens/buyer/home_screen.dart';
import 'package:bonnetcheck/presentation/widgets/app_card.dart';

import 'car_compare_test.dart' show car;

class _User extends Fake implements User {
  @override
  String get uid => 'me';
}

void main() {
  late List<(String, bool)> calls;

  Future<void> home(
    WidgetTester t, {
    Stream<List<CarModel>>? cars,
    bool failSave = false,
  }) async {
    calls = [];
    t.view.physicalSize = const Size(900, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      overrides: [
        activeCarsProvider.overrideWith(
            (ref) => cars ?? Stream.value([car(id: 'a', price: 90000)])),
        authStateProvider.overrideWith((ref) => Stream.value(_User())),
        savedIdsProvider.overrideWith((ref) => Stream.value(<String>{})),
        toggleSavedProvider.overrideWithValue((id, save, {price}) async {
          if (failSave) throw Exception('offline');
          calls.add((id, save));
        }),
      ],
      child: MaterialApp.router(
        theme: AppTheme.light,
        routerConfig: GoRouter(routes: [
          GoRoute(path: '/', builder: (c, s) => const HomeScreen()),
          GoRoute(path: '/saved', builder: (c, s) => const Text('saved page')),
        ]),
      ),
    ));
    await t.pump();
    await t.pump();
  }

  testWidgets('a save says it was kept, and where', (t) async {
    await home(t);
    await t.tap(find.byTooltip('שמרו'));
    await t.pump();
    expect(calls.single, ('a', true));
    expect(find.text('נשמר ברכבים השמורים'), findsOneWidget);
    await t.pump(const Duration(milliseconds: 600));
    await t.tap(find.text('לשמורים'));
    await t.pumpAndSettle();
    expect(find.text('saved page'), findsOneWidget);
  });

  testWidgets('a save that fails says so', (t) async {
    await home(t, failSave: true);
    await t.tap(find.byTooltip('שמרו'));
    await t.pump();
    expect(find.text('לא הצלחנו לשמור את הרכב. בדקו את החיבור ונסו שוב.'),
        findsOneWidget);
  });

  testWidgets('a fifth type is refused out loud', (t) async {
    await home(t);
    for (final type in ['משפחתי', 'קרוסאובר', 'היברידי', 'חשמלי']) {
      await t.tap(find.text(type));
      await t.pump();
    }
    await t.tap(find.text('ספורט'));
    await t.pump();
    expect(find.textContaining('אפשר לבחור עד 4 סוגים'), findsOneWidget);
  });

  testWidgets('the list ends with a word, not a blank', (t) async {
    await home(t);
    expect(find.text('אלה כל המודעות כרגע'), findsOneWidget);
  });

  testWidgets('a failed load explains itself and retries', (t) async {
    await home(t, cars: Stream.error(Exception('offline')));
    expect(find.text('לא הצלחנו לטעון את המודעות'), findsOneWidget);
    expect(find.text('נסו שוב'), findsOneWidget);
    // Not a slab running to the bottom of a 2400px page, and not a narrow
    // island either: as wide as the list, as tall as its words.
    final card = t.getRect(find
        .ancestor(
            of: find.text('לא הצלחנו לטעון את המודעות'),
            matching: find.byType(AppCard))
        .first);
    expect(card.height, lessThan(400));
    expect(card.width, greaterThan(800));
  });
}
