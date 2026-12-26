import 'dart:io';
import 'dart:math' as math;

import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'package:bonnetcheck/app/theme.dart';
import 'package:bonnetcheck/core/theme/app_palette.dart';
import 'package:bonnetcheck/data/models/fuel_report.dart';
import 'package:bonnetcheck/data/models/fuel_station.dart';
import 'package:bonnetcheck/data/models/inspection_center.dart';
import 'package:bonnetcheck/presentation/providers/auth_provider.dart';
import 'package:bonnetcheck/presentation/providers/cars_provider.dart';
import 'package:bonnetcheck/presentation/providers/fuel_report_provider.dart';
import 'package:bonnetcheck/presentation/providers/gov_api_provider.dart';
import 'package:bonnetcheck/presentation/screens/buyer/fuel_stations_screen.dart';
import 'package:bonnetcheck/presentation/screens/buyer/inspectors_screen.dart';
import 'package:bonnetcheck/presentation/widgets/fuel_report_sheet.dart';
import 'package:bonnetcheck/presentation/widgets/map_parts.dart';
import 'package:bonnetcheck/presentation/widgets/navigate_sheet.dart';

/// Redesign pass 8 — the two map screens, driven rather than read.
void main() {
  const me = LatLng(32.07, 34.79);
  const stations = [
    FuelStation(
        id: '1', company: 'פז', name: 'יהודית', address: 'א 1',
        city: 'תל אביב', lat: 32.068, lng: 34.793),
    FuelStation(
        id: '2', company: 'טן', name: 'חולון', address: 'ב 2',
        city: 'חולון', lat: 32.01, lng: 34.79),
  ];
  const centers = [
    InspectionCenter(
        id: '1', name: 'מכון א', city: 'תל אביב', address: 'א 1',
        phone: '031234567', lat: 32.066, lng: 34.783),
    InspectionCenter(
        id: '2', name: 'מכון ב', city: 'חולון', address: 'ב 2',
        phone: '031234567', lat: 32.01, lng: 34.78),
    // Beside the first, so something is still grouped and the hint shows.
    InspectionCenter(
        id: '3', name: 'מכון ג', city: 'תל אביב', address: 'א 3',
        phone: '031234567', lat: 32.067, lng: 34.784,
        accuracy: 'street'),
  ];

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 300));
    }
  }

  Future<void> open(WidgetTester t, Widget screen,
      {LatLng? location = me,
      Size size = const Size(390, 800),
      Map<String, int> medians = const {},
      Map<String, FuelPriceTally> tallies = const {},
      FuelReference? reference}) async {
    t.view.physicalSize = size * 2;
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      overrides: [
        authStateProvider
            .overrideWith((_) => Stream.value(MockUser(uid: 'u'))),
        carByIdProvider.overrideWith((_, __) async => null),
        // Resolves before the lists do, which is the order that used to throw.
        userLocationProvider.overrideWith((_) async => location),
        fuelStationsProvider.overrideWith((_) async {
          await Future<void>.delayed(const Duration(milliseconds: 200));
          return stations;
        }),
        inspectionCentersProvider.overrideWith((_) async {
          await Future<void>.delayed(const Duration(milliseconds: 200));
          return centers;
        }),
        dieselReferenceProvider.overrideWith((_) async => reference),
        fuelMediansProvider.overrideWith((_) async => medians),
        fuelTallyProvider
            .overrideWith((_, id) =>
                Stream.value(tallies[id] ?? const FuelPriceTally())),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        home: Directionality(textDirection: TextDirection.rtl, child: screen),
      ),
    ));
    await settle(t);
  }

  final screens = <String, Widget>{
    'fuel': const FuelStationsScreen(),
    'inspectors': const InspectorsScreen(carId: 'x'),
  };

  for (final MapEntry(key: name, value: screen) in screens.entries) {
    group(name, () {
      testWidgets('a location that arrives before the list does not throw',
          (t) async {
        await open(t, screen);
        expect(t.takeException(), isNull);
      });

      testWidgets('opens on individual pins when it opens on the user',
          (t) async {
        await open(t, screen);
        // The zoom the clusters were computed for has to be the zoom shown.
        expect(find.byType(MapPin), findsWidgets);
      });

      testWidgets('an empty search can be undone', (t) async {
        await open(t, screen);
        await t.enterText(find.byType(TextField), 'קקק');
        await settle(t);
        expect(find.byType(TextField), findsOneWidget,
            reason: 'the field that emptied the list must survive it');
        expect(find.textContaining('לא נמצאו'), findsOneWidget);

        await t.ensureVisible(find.text('הציגו הכל'));
        await t.tap(find.text('הציגו הכל'));
        await settle(t);
        expect(find.textContaining('לא נמצאו'), findsNothing);
        expect(t.widget<TextField>(find.byType(TextField)).controller!.text,
            isEmpty);
      });

      testWidgets('tapping a pin raises a lowered sheet to show its card',
          (t) async {
        await open(t, screen);
        await t.tap(find.text('מפה מלאה'));
        await settle(t);
        final lowered = t.getTopLeft(find.byType(TextField)).dy;
        t
            .widgetList<GestureDetector>(find.ancestor(
                of: find.byType(MapPin), matching: find.byType(GestureDetector)))
            .first
            .onTap!();
        await settle(t);
        expect(find.byTooltip('סגרו'), findsOneWidget);
        expect(t.getTopLeft(find.byType(TextField)).dy, lessThan(lowered));
      });

      testWidgets('the missing-location notice is clear of the title bar',
          (t) async {
        await open(t, screen, location: null);
        final hint = find.textContaining('אפשרו גישה למיקום');
        expect(hint, findsOneWidget);
        final bar = t.getBottomLeft(find.byType(AppBar)).dy;
        final credit =
            t.getBottomLeft(find.textContaining('OpenStreetMap')).dy;
        expect(t.getTopLeft(hint).dy, greaterThan(bar));
        expect(t.getTopLeft(hint).dy, greaterThan(credit));
      });

      testWidgets('the words of a search may sit in different fields',
          (t) async {
        await open(t, screen);
        // A name and a town, which no single field holds together.
        await t.enterText(find.byType(TextField),
            name == 'fuel' ? 'פז תל אביב' : 'מכון חולון');
        await settle(t);
        expect(
            find.textContaining(
                name == 'fuel' ? 'תחנה אחת' : 'מכון מורשה אחד'),
            findsOneWidget);
      });

      testWidgets('a card and its button are on screen when it opens',
          (t) async {
        await open(t, screen);
        expect(find.text('ניווט').hitTestable(), findsWidgets);
      });

      testWidgets('fits a 320dp phone', (t) async {
        await open(t, screen, size: const Size(320, 640));
        expect(t.takeException(), isNull);
      });
    });
  }

  group('fuel prices', () {
    FuelPriceTally tally(int daysOld) => FuelPriceTally(reports: [
          FuelReport(
              uid: 'a',
              agorot: 712,
              at: DateTime.now().subtract(Duration(days: daysOld))),
        ]);

    testWidgets('no dead price button while nobody has reported', (t) async {
      await open(t, const FuelStationsScreen());
      expect(find.text('המחיר שדווח'), findsNothing);
      expect(find.textContaining('הקרובות קודם'), findsOneWidget);
      expect(find.textContaining('ישן מדי'), findsNothing);
    });

    testWidgets('ordering by price is said, and can be undone', (t) async {
      await open(t, const FuelStationsScreen(),
          medians: {'2': 712}, tallies: {'2': tally(1)});
      await t.tap(find.text('המחיר שדווח'));
      await settle(t);
      expect(find.textContaining('לפי המחיר שדיווחו נהגים'), findsOneWidget);
      expect(find.textContaining('לתחנה אחת מהן יש דיווח'), findsOneWidget);
      expect(find.textContaining('דיווח אחד'), findsOneWidget);
      await t.tap(find.text('המחיר שדווח'));
      await settle(t);
      expect(find.textContaining('הקרובות קודם'), findsOneWidget);
    });

    testWidgets('an old report is said to be old, without its figure',
        (t) async {
      await open(t, const FuelStationsScreen(), tallies: {'1': tally(40)});
      expect(find.textContaining('ישן מדי'), findsOneWidget);
      expect(find.textContaining('7.12'), findsNothing);
    });

    testWidgets('the wholesale figure is folded, and never without its label',
        (t) async {
      await open(t, const FuelStationsScreen(),
          reference: FuelReference(
              product: 'סולר',
              shekelsPerLitre: 3.43,
              date: DateTime(2026, 12)));
      expect(find.textContaining('בית הזיקוק'), findsNothing);
      await t.tap(find.text('למה אין מחיר ליד כל תחנה?'));
      await settle(t);
      final line =
          t.widget<Text>(find.textContaining('בית הזיקוק')).data!;
      expect(line, contains('סיטונאי'));
      expect(line, contains('לא המחיר במשאבה'));
    });
  });

  group('a centre placed only by its town', () {
    Future<NavigateSheet> navigateTo(WidgetTester t, String name) async {
      await open(t, const InspectorsScreen(carId: 'x'));
      await t.enterText(find.byType(TextField), name);
      await settle(t);
      await t.ensureVisible(find.text('ניווט').first);
      await t.tap(find.text('ניווט').first);
      await settle(t);
      return t.widget<NavigateSheet>(find.byType(NavigateSheet));
    }

    testWidgets('is an estimate, and is navigated to by address', (t) async {
      final sheet = await navigateTo(t, 'מכון א 1');
      expect(find.textContaining('בערך'), findsWidgets);
      expect(sheet.isCoords, isFalse);
      expect(sheet.destination, 'מכון א א 1 תל אביב');
    });

    testWidgets('an exact one still goes by its coordinates', (t) async {
      final sheet = await navigateTo(t, 'מכון ג');
      expect(find.textContaining('בערך'), findsNothing);
      expect(sheet.destination, '32.067,34.784');
    });
  });

  testWidgets('the zoom hint does not run under the location buttons',
      (t) async {
    await open(t, const InspectorsScreen(carId: 'x'));
    final hint = find.textContaining('הקישו על עיר');
    expect(hint, findsOneWidget);
    final buttons = t.getRect(find.byTooltip('המיקום שלי'));
    expect(t.getRect(hint).overlaps(buttons), isFalse);
  });

  testWidgets('the report sheet can reach its button above a keyboard',
      (t) async {
    t.view.physicalSize = const Size(640, 1136);
    t.view.devicePixelRatio = 2;
    t.view.viewInsets = const FakeViewPadding(bottom: 640);
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      overrides: [
        authStateProvider
            .overrideWith((_) => Stream.value(MockUser(uid: 'u'))),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Consumer(builder: (context, ref, _) {
            ref.watch(authStateProvider);
            return TextButton(
              onPressed: () => showFuelReportSheet(context, ref,
                  station: stations.first, current: 729),
              child: const Text('open'),
            );
          }),
        ),
      ),
    ));
    await t.pump();
    await t.tap(find.text('open'));
    await settle(t);
    expect(t.takeException(), isNull);
    await t.ensureVisible(find.text('עדכנו דיווח'));
    expect(find.text('עדכנו דיווח').hitTestable(), findsOneWidget);
  });

  for (final (name, theme) in [
    ('light', AppTheme.light),
    ('dark', AppTheme.dark),
  ]) {
    testWidgets('$name: the count in a bubble is readable', (t) async {
      late Color bg, fg;
      await t.pumpWidget(MaterialApp(
        theme: theme,
        home: Builder(builder: (c) {
          bg = c.colors.tealFill;
          fg = c.colors.onBrand;
          return const SizedBox();
        }),
      ));
      final a = bg.computeLuminance(), b = fg.computeLuminance();
      expect((math.max(a, b) + 0.05) / (math.min(a, b) + 0.05),
          greaterThanOrEqualTo(4.5));
    });
  }

  test('neither screen grows its own copy of a shared part', () {
    for (final f in ['fuel_stations', 'inspectors']) {
      final src =
          File('lib/presentation/screens/buyer/${f}_screen.dart')
              .readAsStringSync();
      for (final own in ['class _MeDot', 'class _Message', 'class _SearchBar',
          'class _Bubble', 'class _ClusterBubble']) {
        expect(src.contains(own), isFalse, reason: '$f: $own');
      }
      expect(src.contains("'© OpenStreetMap'"), isFalse,
          reason: 'the credit is drawn once, by MapAttribution');
    }
  });
}
