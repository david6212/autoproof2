import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bonnetcheck/app/theme.dart';
import 'package:bonnetcheck/core/theme/app_palette.dart';
import 'package:bonnetcheck/data/models/car_model.dart';
import 'package:bonnetcheck/presentation/providers/cars_provider.dart';
import 'package:bonnetcheck/presentation/screens/buyer/home_screen.dart';
import 'package:bonnetcheck/presentation/widgets/plate_field.dart';

/// Home's header is now the tallest fixed block in the app: brand row, search
/// card, three filter shortcuts. Everything below it — the cars, which are the
/// reason anyone opens the app — lives in what is left.
///
/// Nothing here judges whether it looks right. It measures that the header
/// fits, that it does not eat the screen, and that the shortcuts say what the
/// filters actually are.
void main() {
  CarModel car(String id) => CarModel(
        id: id,
        plate: '1111111$id',
        make: 'מאזדה',
        model: 'CX-5',
        year: 2019,
        price: 132000,
        km: 92000,
        hand: 2,
        area: 'תל אביב',
        sellerId: 's',
        status: CarStatus.active,
        photos: const [],
        reasonForSelling: '',
        createdAt: DateTime(2026, 1, 1),
      );

  Widget host({
    CarFilters filters = const CarFilters(),
    Size size = const Size(390, 844),
    double textScale = 1.0,
  }) {
    return ProviderScope(
      overrides: [
        activeCarsProvider.overrideWith((ref) => Stream.value([car('a')])),
        carFiltersProvider.overrideWith((ref) => filters),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: MediaQuery(
            data: MediaQueryData(
              size: size,
              textScaler: TextScaler.linear(textScale),
            ),
            child: SizedBox(
              width: size.width,
              height: size.height,
              child: const HomeScreen(),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('the header lays out on a small phone', (t) async {
    await t.pumpWidget(host(size: const Size(320, 640)));
    await t.pump();
    expect(t.takeException(), isNull);

    // The title and slogan above the field were dropped (12/2026): they
    // repeated "מודעות למכירה". The field and the sort control replace them.
    expect(find.text('חיפוש לפי יצרן, דגם או אזור'), findsOneWidget);
    expect(find.text('החדשות ביותר'), findsOneWidget);
  });

  testWidgets('nothing filtered, nothing to summarise', (t) async {
    // The row is a summary of an active search, not a set of controls. Three
    // empty buttons that all opened the same sheet were three ways of saying
    // "no filters", above a list already showing everything.
    await t.pumpWidget(host());
    await t.pump();

    expect(find.text('חיפוש לפי יצרן, דגם או אזור'), findsOneWidget,
        reason: 'the search is there');
    for (final label in ['אזור', 'מחיר', 'שנה']) {
      expect(find.text(label), findsNothing, reason: label);
    }
  });

  testWidgets('each active filter appears, saying what it is set to',
      (t) async {
    await t.pumpWidget(host(
      filters: const CarFilters(
        area: 'חיפה',
        maxPrice: 150000,
        minYear: 2018,
        maxKm: 90000,
        colorCat: 'כסף',
      ),
    ));
    await t.pump();

    expect(find.text('חיפה'), findsOneWidget);
    expect(find.text('עד 150,000 ₪'), findsOneWidget);
    expect(find.text('מ-2018'), findsOneWidget);
    expect(find.text('עד 90,000 ק"מ'), findsOneWidget);
    expect(find.text('כסף'), findsOneWidget);
  });

  testWidgets('a range set at both ends reads as a range', (t) async {
    // The point of typing both ends: "between 2018 and 2022" is a thing a
    // buyer means, and a single-ended filter could never say it.
    await t.pumpWidget(host(
      filters: const CarFilters(
        minYear: 2018,
        maxYear: 2022,
        minPrice: 60000,
        maxPrice: 120000,
      ),
    ));
    await t.pump();

    expect(find.text('2018–2022'), findsOneWidget);
    expect(find.text('60,000 ₪–120,000 ₪'), findsOneWidget);
  });

  testWidgets('one end open says so, instead of inventing the other',
      (t) async {
    await t.pumpWidget(host(filters: const CarFilters(minKm: 20000)));
    await t.pump();

    expect(find.text('מ-20,000 ק"מ'), findsOneWidget);
    expect(find.textContaining('עד'), findsNothing);
  });

  testWidgets('the summary wraps rather than overflowing', (t) async {
    // Every filter at once on the narrowest phone. A Row would silently run
    // off the edge; this has to move to another line.
    await t.pumpWidget(host(
      size: const Size(320, 800),
      filters: const CarFilters(
        area: 'ראשון לציון',
        make: 'מאזדה',
        model: 'CX-5',
        maxPrice: 150000,
        minYear: 2018,
        maxKm: 90000,
        fuel: 'היברידי',
        colorCat: 'כסף',
        maxHand: 2,
        ownership: 'פרטית',
        drivetrain: '4X4',
        minSeats: 5,
        engineRange: '1600-2000',
      ),
    ));
    await t.pump();
    expect(t.takeException(), isNull);
  });

  testWidgets('the plate check leads, and fits above the fold', (t) async {
    // Until 12/2026 Home was browse-first and this test held the header to
    // the top half of the screen. David reversed that: the registry answers
    // about every car on the road, the listings are what the app hopes to
    // have, so the plate check is the first thing — and the whole of it,
    // field and button, must be on screen without scrolling, on the smallest
    // phone we support.
    await t.pumpWidget(host(size: const Size(320, 640)));
    await t.pump();

    final screen = t.getRect(find.byType(HomeScreen));
    final button = t.getRect(find.text('בדקו את הרכב'));
    expect(button.bottom, lessThan(screen.height),
        reason: 'the button ends at ${button.bottom} of ${screen.height}');
    expect(t.getRect(find.byType(PlateField)).top,
        lessThan(t.getRect(find.text('חיפוש לפי יצרן, דגם או אזור')).top),
        reason: 'the plate comes before the listings search');
  });

  testWidgets('the listings are still there, below it', (t) async {
    await t.pumpWidget(host());
    await t.pump();
    expect(find.text('מודעות למכירה'), findsOneWidget);
    expect(find.text('מודעה אחת'), findsOneWidget, reason: 'the count');
    // The page, not the horizontal row of type filters inside it.
    await t.scrollUntilVisible(
      find.textContaining('CX-5', skipOffstage: false),
      300,
      scrollable: find
          .descendant(
              of: find.byType(CustomScrollView),
              matching: find.byType(Scrollable))
          .first,
    );
    // The last step jumps to the card; the frame that shows it comes after.
    await t.pump();
    expect(find.textContaining('CX-5'), findsWidgets);
  });

  testWidgets('a bad plate is answered on Home, without leaving it', (t) async {
    await t.pumpWidget(host());
    await t.pump();
    await t.enterText(find.byType(TextField).first, '123');
    await t.tap(find.text('בדקו את הרכב'));
    await t.pump();
    expect(find.text('מספר רישוי חייב להיות 7 או 8 ספרות'), findsOneWidget);
  });

  testWidgets('it survives the largest text scale', (t) async {
    for (final scale in [1.0, 1.3, 1.6]) {
      await t.pumpWidget(host(size: const Size(320, 700), textScale: scale));
      await t.pump();
      expect(t.takeException(), isNull, reason: 'text scale $scale');
    }
  });

  testWidgets('the header tint is a token, not a hardcoded colour', (t) async {
    await t.pumpWidget(host());
    await t.pump();

    final tinted = t.widgetList<Container>(find.byType(Container)).where((c) {
      final d = c.decoration;
      return c.color == AppPalette.light.headerTint ||
          (d is BoxDecoration && d.color == AppPalette.light.headerTint);
    });
    expect(tinted, isNotEmpty, reason: 'the header should use headerTint');
  });
}
