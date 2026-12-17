import 'dart:io';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' show User;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bonnetcheck/app/theme.dart';
import 'package:bonnetcheck/core/constants/app_config.dart';
import 'package:bonnetcheck/data/models/car_model.dart';
import 'package:bonnetcheck/data/repositories/listing_stats_repository.dart';
import 'package:bonnetcheck/presentation/providers/analytics_consent_provider.dart';
import 'package:bonnetcheck/presentation/providers/auth_provider.dart';
import 'package:bonnetcheck/presentation/providers/cars_provider.dart';
import 'package:bonnetcheck/presentation/providers/listing_stats_provider.dart';
import 'package:bonnetcheck/presentation/screens/seller/my_listing_screen.dart';
import 'package:bonnetcheck/presentation/screens/seller/seller_home_screen.dart';

/// How many looked at a listing and how many wrote (12/2026).
class _User extends Fake implements User {
  _User(this.uid);
  @override
  final String uid;
  @override
  String? get displayName => null;
}

CarModel car({
  String id = 'c1',
  bool demo = false,
  CarStatus status = CarStatus.active,
  DateTime? created,
}) =>
    CarModel(
      id: id,
      plate: '',
      make: 'מאזדה',
      model: 'CX-5',
      year: 2019,
      price: 132000,
      km: 92000,
      hand: 2,
      handStated: true,
      area: 'חיפה',
      sellerId: 'seller',
      status: status,
      photos: const [],
      reasonForSelling: '',
      createdAt: created ?? DateTime(2026, 12, 18),
      isDemo: demo,
    );

void main() {
  late FakeFirebaseFirestore db;
  setUp(() => db = FakeFirebaseFirestore());

  Future<int?> count([String id = 'c1']) async =>
      (await db.doc('cars/$id/stats/views').get()).data()?['count'] as int?;

  /// One run of the app.
  ProviderContainer launch({String? uid, bool allowed = true, bool counting = true}) {
    final c = ProviderContainer(overrides: [
      listingStatsRepositoryProvider
          .overrideWithValue(ListingStatsRepository(firestore: db)),
      authStateProvider.overrideWith(
          (ref) => Stream.value(uid == null ? null : _User(uid))),
      analyticsAllowedProvider.overrideWithValue(allowed),
      viewCountingEnabledProvider.overrideWithValue(counting),
    ]);
    addTearDown(c.dispose);
    return c;
  }

  group('paused until the privacy policy covers it', () {
    test('nothing is recorded', () async {
      await launch(uid: 'a', counting: false)
          .read(listingViewRecorderProvider)
          .record(car());
      expect(await count(), isNull);
      expect((await db.doc('cars/c1/viewers/a').get()).exists, isFalse);
    });

    test('the app and the rules are paused, or running, together', () {
      // On in the app alone: every view refused. On in the rules alone: an
      // old copy of the app records what the new one says it does not.
      final rules = File('firestore.rules')
          .readAsStringSync()
          .replaceAll(RegExp(r'\s+'), ' ');
      expect(
          rules,
          contains('function viewCountingOn() { '
              'return ${AppConfig.viewCountingEnabled}; }'));
    });
  });

  group('what counts as a view', () {
    test('an account counts once, however often it comes back', () async {
      final first = launch(uid: 'a').read(listingViewRecorderProvider);
      await Future.wait([first.record(car()), first.record(car())]);
      // A later launch, or the same account on another phone.
      await launch(uid: 'a').read(listingViewRecorderProvider).record(car());
      expect(await count(), 1);
      await launch(uid: 'b').read(listingViewRecorderProvider).record(car());
      expect(await count(), 2);
    });

    test('a guest is not counted', () async {
      await launch().read(listingViewRecorderProvider).record(car());
      expect(await count(), isNull);
    });

    test('a guest who signs in on the page is', () async {
      User? user;
      final c = ProviderContainer(overrides: [
        listingStatsRepositoryProvider
            .overrideWithValue(ListingStatsRepository(firestore: db)),
        authStateProvider.overrideWith((ref) => Stream.value(user)),
        analyticsAllowedProvider.overrideWithValue(true),
        viewCountingEnabledProvider.overrideWithValue(true),
      ]);
      addTearDown(c.dispose);
      await c.read(listingViewRecorderProvider).record(car());
      user = _User('a');
      c.invalidate(authStateProvider);
      await c.read(listingViewRecorderProvider).record(car());
      expect(await count(), 1);
    });

    test('nothing is sent without consent', () async {
      await launch(uid: 'a', allowed: false)
          .read(listingViewRecorderProvider)
          .record(car());
      expect(await count(), isNull);
      expect((await db.doc('cars/c1/viewers/a').get()).exists, isFalse);
    });

    test('the seller is not their own audience', () async {
      await launch(uid: 'seller').read(listingViewRecorderProvider).record(car());
      expect(await count(), isNull);
    });

    test('nor is a demo or a sold car counted', () async {
      final r = launch(uid: 'a').read(listingViewRecorderProvider);
      await r.record(car(demo: true));
      await r.record(car(id: 'c2', status: CarStatus.sold));
      expect(await count(), isNull);
      expect(await count('c2'), isNull);
    });

    test('what the seller can read is a number and nothing else', () async {
      await launch(uid: 'a').read(listingViewRecorderProvider).record(car());
      expect((await db.doc('cars/c1/stats/views').get()).data(), {'count': 1});
      expect((await db.doc('cars/c1/viewers/a').get()).data(), {'uid': 'a'});
    });
  });

  test('writers are counted, not opened chats, and hiding changes nothing',
      () async {
    Future<void> chat(String buyer, String carId,
            {bool wrote = true, bool hidden = false}) =>
        db.doc('chats/${carId}_$buyer').set({
          'participants': [buyer, 'seller'],
          'buyerId': buyer,
          'sellerId': 'seller',
          'carId': carId,
          'lastMessage': wrote ? 'זמין?' : '',
          'lastMessageAt': wrote ? DateTime(2026, 12, 18) : null,
          'createdAt': DateTime(2026, 12, 18),
          if (hidden) 'hiddenAt': {'seller': DateTime(2026, 12, 19)},
        });
    await chat('a', 'c1');
    await chat('b', 'c1', hidden: true);
    await chat('opened-only', 'c1', wrote: false);
    await chat('a', 'other-car');

    final n = await ListingStatsRepository(firestore: db)
        .streamMessagers(carId: 'c1', sellerId: 'seller')
        .first;
    expect(n, 2);
  });

  group('what the seller sees', () {
    Future<void> open(WidgetTester t, Widget screen, CarModel c,
        {Stream<int>? views, int writers = 3, double scale = 1, bool counting = true}) async {
      t.view.physicalSize = const Size(720, 2400);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await t.pumpWidget(ProviderScope(
        overrides: [
          authStateProvider.overrideWith((ref) => Stream.value(_User('seller'))),
          viewCountingEnabledProvider.overrideWithValue(counting),
          activeCarsProvider.overrideWith((ref) => Stream.value([c])),
          listingViewsProvider
              .overrideWith((ref, id) => views ?? Stream.value(12)),
          listingMessagersProvider
              .overrideWith((ref, id) => Stream.value(writers)),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          builder: (ctx, child) => MediaQuery(
            data: MediaQuery.of(ctx)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: Directionality(
                textDirection: TextDirection.rtl, child: child!),
          ),
          home: screen,
        ),
      ));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
    }

    testWidgets('both numbers, and how they were counted', (t) async {
      await open(t, const MyListingScreen(), car(), scale: 1.4);
      expect(t.takeException(), isNull);
      expect(find.text('12'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
      expect(find.textContaining('כל חשבון נספר פעם אחת'), findsOneWidget);
      expect(find.textContaining('נספרות מ-'), findsNothing);
    });

    testWidgets('a listing older than the counter says since when', (t) async {
      await open(t, const MyListingScreen(), car(created: DateTime(2026, 11)));
      expect(find.textContaining('צפיות נספרות מ-17/12/2026'), findsOneWidget);
    });

    testWidgets('a number that did not arrive is a dash, not a zero',
        (t) async {
      await open(t, const MyListingScreen(), car(),
          views: Stream.error('offline'));
      expect(find.text('—'), findsOneWidget);
    });

    testWidgets('paused: the messages stay and no view count is shown',
        (t) async {
      await open(t, const MyListingScreen(), car(), counting: false);
      expect(t.takeException(), isNull);
      expect(find.text('שלחו הודעה'), findsOneWidget);
      expect(find.text('צפו במודעה'), findsNothing);
      expect(find.textContaining('מדידת שימוש'), findsNothing);
      await open(t, const SellerHomeScreen(), car(), counting: false);
      expect(find.text('3 פניות'), findsOneWidget);
      expect(find.textContaining('צפיות'), findsNothing);
    });

    testWidgets('the seller home has them under the price', (t) async {
      await open(t, const SellerHomeScreen(), car(), writers: 1);
      expect(find.text('12 צפיות · פנייה אחת'), findsOneWidget);
    });
  });
}
