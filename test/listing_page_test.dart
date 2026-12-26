import 'dart:io';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' show User;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bonnetcheck/app/theme.dart';
import 'package:bonnetcheck/core/constants/app_config.dart';
import 'package:bonnetcheck/core/constants/app_strings.dart';
import 'package:bonnetcheck/data/models/car_model.dart';
import 'package:bonnetcheck/data/models/model_spec.dart';
import 'package:bonnetcheck/data/repositories/car_repository.dart';
import 'package:bonnetcheck/presentation/providers/analytics_consent_provider.dart';
import 'package:bonnetcheck/presentation/providers/auth_provider.dart';
import 'package:bonnetcheck/presentation/providers/cars_provider.dart';
import 'package:bonnetcheck/presentation/screens/buyer/car_detail_screen.dart';
import 'package:bonnetcheck/presentation/widgets/car_notes_section.dart';
import 'package:bonnetcheck/presentation/widgets/car_photo_gallery.dart';
import 'package:bonnetcheck/presentation/widgets/seller_type_badge.dart';

/// The listing page (12/2026), built for real with a fake database.
class _User extends Fake implements User {
  _User(this.uid);
  @override
  final String uid;
}

void main() {
  final thisYear = DateTime.now().year;

  CarModel car({
    CarStatus status = CarStatus.active,
    bool demo = false,
    int? year,
    int km = 50000,
    String ownership = 'פרטי',
    Map<String, dynamic>? gov,
    List<Map<String, dynamic>>? past,
  }) =>
      CarModel(
        id: 'c1',
        plate: '',
        make: 'מאזדה',
        model: 'CX-5',
        year: year ?? thisYear - 5,
        price: 98000,
        km: km,
        hand: 2,
        handStated: true,
        area: 'רמת גן',
        sellerId: 'seller',
        status: status,
        photos: const [],
        reasonForSelling: 'עוברים לרכב גדול יותר',
        description: 'טופל במוסך מורשה.',
        createdAt: DateTime.now(),
        ownership: ownership,
        fuel: 'בנזין',
        color: 'אפור',
        isDemo: demo,
        govSnapshot: gov,
        govCheckedAt: gov == null ? null : DateTime(2026, 12, 20),
        plateHistorySnapshot: past,
        spec: const ModelSpec(seats: 5, automatic: true, engineCc: 1998),
      );

  Future<void> open(WidgetTester t, CarModel c,
      {String? uid = 'buyer', double width = 390, double scale = 1}) async {
    SharedPreferences.setMockInitialValues({});
    t.view.physicalSize = Size(width * 2, 9000);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final router = GoRouter(initialLocation: '/car/c1', routes: [
      GoRoute(
          path: '/car/:id',
          builder: (_, s) => CarDetailScreen(carId: s.pathParameters['id']!)),
      GoRoute(
          path: '/home', builder: (_, __) => const Scaffold(body: Text('HOME'))),
      GoRoute(
          path: '/seller/listing',
          builder: (_, __) => const Scaffold(body: Text('MINE'))),
    ]);
    await t.pumpWidget(ProviderScope(
      key: UniqueKey(),
      overrides: [
        carRepositoryProvider
            .overrideWithValue(CarRepository(firestore: FakeFirebaseFirestore())),
        carByIdProvider.overrideWith((ref, id) async => c),
        activeCarsProvider.overrideWith((ref) => Stream.value([c])),
        analyticsAllowedProvider.overrideWithValue(false),
        authStateProvider.overrideWith(
            (ref) => Stream.value(uid == null ? null : _User(uid))),
      ],
      child: MaterialApp.router(
        theme: AppTheme.light,
        routerConfig: router,
        builder: (ctx, child) => MediaQuery(
          data:
              MediaQuery.of(ctx).copyWith(textScaler: TextScaler.linear(scale)),
          child:
              Directionality(textDirection: TextDirection.rtl, child: child!),
        ),
      ),
    ));
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 300));
    }
  }

  group('the button at the foot fits who is reading', () {
    testWidgets('a buyer and a guest can write to the seller', (t) async {
      for (final uid in ['buyer', null]) {
        await open(t, car(), uid: uid);
        expect(find.text('שלחו הודעה'), findsOneWidget);
      }
    });

    testWidgets('a seller manages the listing instead of writing to themselves',
        (t) async {
      await open(t, car(), uid: 'seller');
      expect(find.text('שלחו הודעה'), findsNothing);
      await t.tap(find.text('לניהול המודעה שלי'));
      await t.pumpAndSettle();
      expect(find.text('MINE'), findsOneWidget);
    });

    testWidgets('a car that was sold says so and offers no message button',
        (t) async {
      await open(t, car(status: CarStatus.sold));
      expect(find.text('הרכב סומן כנמכר'), findsOneWidget);
      expect(find.text('שלחו הודעה'), findsNothing);
      expect(find.textContaining('פורסם'), findsNothing);
      await t.tap(find.text('לרכבים אחרים למכירה'));
      await t.pumpAndSettle();
      expect(find.text('HOME'), findsOneWidget);
    });

    testWidgets('a removed listing is not called sold', (t) async {
      await open(t, car(status: CarStatus.removed));
      expect(find.text('המודעה הוסרה'), findsOneWidget);
      expect(find.text('הרכב סומן כנמכר'), findsNothing);
    });

    testWidgets('a live one carries no such notice', (t) async {
      await open(t, car());
      expect(find.text('המודעה הוסרה'), findsNothing);
      expect(find.text('הרכב סומן כנמכר'), findsNothing);
      expect(find.text('פורסם היום'), findsOneWidget);
    });
  });

  testWidgets('photo and facts, then what is known, then the seller, then the spec',
      (t) async {
    await open(t, car());
    double top(Finder f) => t.getTopLeft(f).dy;
    final order = [
      top(find.text('98,000 ₪')),
      top(find.byType(CarPhotoGallery)),
      top(find.text('רמת גן')),
      top(find.text('מה ידוע על הרכב')),
      top(find.text('היסטוריית רכב רשמית')),
      top(find.text('המוכר מסר שהרכב שלו')),
      top(find.text('טופל במוסך מורשה.')),
      top(find.text('עוברים לרכב גדול יותר')),
      top(find.text('מפרט הרכב')),
      top(find.textContaining('מסע הקנייה')),
    ];
    expect(order, [...order]..sort());
  });

  testWidgets('nobody is asked to report on the car', (t) async {
    // Switched off on 26/12/2026, on the page and in what the site says.
    await open(t, car());
    expect(find.byType(CarNotesSection, skipOffstage: false), findsNothing);
    expect(find.textContaining('ממצא מבדיקה', skipOffstage: false),
        findsNothing);
    final site = File('landing/index.html').readAsStringSync();
    expect(site.contains('יכול לסמן ממצאים'), AppConfig.visitorNotesEnabled);
  });

  testWidgets('ownership is stated once, and the average names its source',
      (t) async {
    await open(t, car());
    expect(find.text('פרטי'), findsOneWidget);
    expect(find.text('10,000 ק"מ'), findsOneWidget);
    expect(find.textContaining('14,700 ק"מ ב-2025 (למ"ס)'), findsOneWidget);

    await open(t, car(ownership: 'ליסינג'));
    expect(find.text('שימוש מסחרי'), findsOneWidget);
  });

  testWidgets('a car from this year has no yearly average', (t) async {
    await open(t, car(year: thisYear, km: 9000));
    expect(find.textContaining('ממוצע'), findsNothing);
    expect(find.text('סוג בעלות'), findsOneWidget);
  });

  testWidgets('a demo does not claim a registry comparison or a date',
      (t) async {
    await open(t, car(demo: true));
    expect(find.text(AppStrings.checkScopeNote), findsNothing);
    expect(find.textContaining('פורסם'), findsNothing);
    await open(t, car());
    expect(find.text(AppStrings.checkScopeNote), findsOneWidget);
  });

  // The registry's answer, as a listing stores it.
  Map<String, dynamic> registry(int km) => {
        'make': 'מאזדה',
        'lastTestKm': km,
        'lastTestDate': '2026-05-04',
        'missing': <String>[],
      };

  testWidgets('the reading from the last test sits with its source',
      (t) async {
    await open(t, car(gov: registry(48000)));
    expect(find.text('48,000 ק"מ'), findsOneWidget);
    expect(find.text('תואם למודעה'), findsOneWidget);
    expect(find.text('מקור: משרד התחבורה, טסט ב-04/05/2026.'), findsOneWidget);
    // Said once: the separate card is for earlier listings, and has none.
    expect(find.text('מודעות קודמות של הרכב'), findsNothing);
    expect(find.text('בדיקת קילומטראז\' והיסטוריה'), findsNothing);
  });

  testWidgets('a higher reading is a finding, and its evidence is one tap away',
      (t) async {
    await open(t, car(gov: registry(80000)));
    expect(find.text('גבוה מהמודעה'), findsOneWidget);
    expect(find.text('תואם למודעה'), findsNothing);
    t.view.physicalSize = const Size(780, 1300);
    await t.pump();
    expect(find.text('גבוה מהמודעה').hitTestable(), findsNothing);
    await t.tap(find.text('הציגו את המקור'));
    await t.pumpAndSettle();
    expect(find.text('גבוה מהמודעה').hitTestable(), findsOneWidget);
  });

  testWidgets('an earlier listing of this car still gets its card', (t) async {
    await open(
        t,
        car(past: [
          {
            'carId': 'old',
            'km': 40000,
            'price': 105000,
            'sellerType': 'private',
            'area': 'חיפה',
            'createdAt': '2025-03-01T00:00:00',
          }
        ]));
    expect(find.text('נמצאה מודעה קודמת אחת באפליקציה'), findsOneWidget);
    expect(find.text('מודעות קודמות של הרכב'), findsOneWidget);
  });

  testWidgets('without photos, the seller badge stays off the words',
      (t) async {
    for (final (width, scale) in [(390.0, 1.0), (320.0, 1.5)]) {
      await open(t, car(), width: width, scale: scale);
      final words = t.getRect(find.text('לא צורפו תמונות למודעה'));
      expect(words.overlaps(t.getRect(find.byType(SellerTypeBadge))), isFalse,
          reason: '$width at $scale');
    }
  });

  testWidgets('fits a narrow phone at large text', (t) async {
    await open(t, car(ownership: 'ליסינג'), width: 320, scale: 1.5);
    expect(t.takeException(), isNull);
  });
}
