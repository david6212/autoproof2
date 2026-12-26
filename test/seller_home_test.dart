import 'package:firebase_auth/firebase_auth.dart' show User;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:bonnetcheck/app/theme.dart';
import 'package:bonnetcheck/data/models/car_meeting.dart';
import 'package:bonnetcheck/data/models/car_model.dart';
import 'package:bonnetcheck/data/models/chat_model.dart';
import 'package:bonnetcheck/presentation/providers/auth_provider.dart';
import 'package:bonnetcheck/presentation/providers/cars_provider.dart';
import 'package:bonnetcheck/presentation/providers/chat_provider.dart';
import 'package:bonnetcheck/presentation/providers/listing_stats_provider.dart';
import 'package:bonnetcheck/presentation/providers/meeting_provider.dart';
import 'package:bonnetcheck/presentation/screens/seller/seller_home_screen.dart';

/// The seller's home (12/2026): who is waiting, the listing, what it lacks.
class _User extends Fake implements User {
  @override
  String get uid => 'me';
  @override
  String? get displayName => null;
}

void main() {
  CarModel car({bool full = false}) => CarModel(
        id: 'c1',
        plate: '',
        make: 'מאזדה',
        model: 'CX-5',
        year: 2021,
        price: 98000,
        km: 50000,
        hand: 2,
        handStated: full,
        area: 'רמת גן',
        sellerId: 'me',
        status: CarStatus.active,
        photos: const [],
        reasonForSelling: full ? 'רכב גדול יותר' : '',
        description: full ? 'טופל במוסך מורשה.' : ' ',
        createdAt: DateTime.now(),
        govCheckedAt: full ? DateTime(2026, 12, 20) : null,
        serviceCount: full ? 3 : 0,
      );

  ChatModel chat(String buyer,
          {bool unread = false, String carId = 'c1', String seller = 'me'}) =>
      ChatModel(
        id: '${carId}_$buyer',
        participants: [buyer, seller],
        buyerId: buyer,
        sellerId: seller,
        carId: carId,
        carTitle: 'מאזדה CX-5',
        carPhoto: '',
        lastMessage: 'הרכב עדיין למכירה?',
        lastMessageAt: DateTime(2026, 12, 20),
        lastSenderId: unread ? 'other' : 'me',
        createdAt: DateTime(2026, 12, 19),
      );

  CarMeeting meeting(MeetingStatus s, {String by = 'b1', int days = 1}) =>
      CarMeeting(
        at: DateTime.now().add(Duration(days: days)),
        status: s,
        proposedBy: by,
        by: by,
      );

  Future<void> open(
    WidgetTester t, {
    CarModel? listing,
    List<ChatModel>? chats = const [],
    Map<String, CarMeeting> meetings = const {},
    int meetingCount = 0,
    double width = 390,
    double scale = 1,
    ThemeData? theme,
  }) async {
    t.view.physicalSize = Size(width * 2, 3200);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    Widget stub(String s) => Scaffold(body: Text(s));
    final router = GoRouter(initialLocation: '/seller', routes: [
      GoRoute(path: '/seller', builder: (_, __) => const SellerHomeScreen()),
      GoRoute(path: '/seller/listing', builder: (_, __) => stub('LISTING')),
      GoRoute(path: '/seller/listing/edit', builder: (_, __) => stub('EDIT')),
      GoRoute(path: '/seller/create', builder: (_, __) => stub('CREATE')),
      GoRoute(path: '/chats', builder: (_, __) => stub('CHATS')),
      GoRoute(
          path: '/chat/:id',
          builder: (_, s) => stub('CHAT ${s.pathParameters['id']}')),
    ]);
    await t.pumpWidget(ProviderScope(
      key: UniqueKey(),
      overrides: [
        authStateProvider.overrideWith((ref) => Stream.value(_User())),
        currentUserModelProvider.overrideWith((ref) => null),
        myActiveListingProvider.overrideWithValue(AsyncData(listing)),
        userChatsProvider.overrideWith((ref) =>
            chats == null ? Stream.error('offline') : Stream.value(chats)),
        blockedPeopleProvider.overrideWith((ref) => Stream.value(const [])),
        chatMeetingProvider
            .overrideWith((ref, id) => Stream.value(meetings[id])),
        carMeetingsCountProvider
            .overrideWith((ref, id) => Stream.value(meetingCount)),
        listingMessagersProvider.overrideWith((ref, id) => Stream.value(3)),
      ],
      child: MaterialApp.router(
        theme: theme ?? AppTheme.light,
        debugShowCheckedModeBanner: false,
        routerConfig: router,
        builder: (ctx, child) => MediaQuery(
          data:
              MediaQuery.of(ctx).copyWith(textScaler: TextScaler.linear(scale)),
          child:
              Directionality(textDirection: TextDirection.rtl, child: child!),
        ),
      ),
    ));
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
  }

  group('who is waiting', () {
    testWidgets('one new message opens that conversation', (t) async {
      await open(t, listing: car(), chats: [chat('b1', unread: true)]);
      expect(find.text('הרכב עדיין למכירה?'), findsOneWidget);
      await t.tap(find.text('הודעה חדשה מקונה'));
      await t.pumpAndSettle();
      expect(find.text('CHAT c1_b1'), findsOneWidget);
    });

    testWidgets('several open the list', (t) async {
      await open(t, listing: car(), chats: [
        chat('b1', unread: true),
        chat('b2', unread: true),
      ]);
      await t.tap(find.text('הודעות חדשות מ-2 קונים'));
      await t.pumpAndSettle();
      expect(find.text('CHATS'), findsOneWidget);
    });

    testWidgets('only about this car, and only as its seller', (t) async {
      await open(t, listing: car(), chats: [
        chat('b1', unread: true, carId: 'other'),
        chat('me', unread: true, seller: 'x'),
      ]);
      expect(find.textContaining('הודעה חדשה'), findsNothing);
      expect(find.text('אין כרגע הודעות חדשות או פגישות קרובות.'),
          findsOneWidget);
    });

    testWidgets('meetings to answer and to attend, soonest first', (t) async {
      await open(t, listing: car(), chats: [
        chat('b1'),
        chat('b2'),
      ], meetings: {
        'c1_b1': meeting(MeetingStatus.agreed, days: 3),
        'c1_b2': meeting(MeetingStatus.proposed, by: 'b2'),
      });
      final offered = find.text('קונה מציע להיפגש');
      final agreed = find.text('קבעתם להראות את הרכב');
      expect(find.textContaining('מחר בשעה'), findsOneWidget);
      expect(t.getTopLeft(offered).dy, lessThan(t.getTopLeft(agreed).dy));
      await t.tap(offered);
      await t.pumpAndSettle();
      expect(find.text('CHAT c1_b2'), findsOneWidget);
    });

    testWidgets('not what is past, off, or waiting for the buyer', (t) async {
      await open(t, listing: car(), chats: [
        chat('b1'),
        chat('b2'),
        chat('b3'),
      ], meetings: {
        'c1_b1': meeting(MeetingStatus.agreed, days: -1),
        'c1_b2': meeting(MeetingStatus.cancelled),
        'c1_b3': meeting(MeetingStatus.proposed, by: 'me'),
      });
      expect(find.text('קונה מציע להיפגש'), findsNothing);
      expect(find.text('קבעתם להראות את הרכב'), findsNothing);
    });

    testWidgets('an unreachable chat list is not "nothing is waiting"',
        (t) async {
      await open(t, listing: car(), chats: null);
      expect(find.text('מחכה לכם'), findsNothing);
      expect(find.textContaining('אין כרגע הודעות'), findsNothing);
      expect(find.text('מאזדה CX-5'), findsOneWidget);
    });
  });

  group('the listing', () {
    testWidgets('meetings join the numbers once there are any', (t) async {
      await open(t, listing: car());
      expect(find.text('3 פניות'), findsOneWidget);
      await open(t, listing: car(), meetingCount: 1);
      expect(find.text('3 פניות · פגישה אחת'), findsOneWidget);
    });

    testWidgets('what it lacks leads to where it is filled in', (t) async {
      await open(t, listing: car());
      expect(find.text('צרפו את נתוני מרשם הרכב'), findsOneWidget);
      expect(find.text('ציינו כמה ידיים היו לרכב'), findsOneWidget);
      expect(find.text('תעדו את הטיפולים שעשיתם'), findsOneWidget);
      await t.tap(find.text('כתבו למה אתם מוכרים'));
      await t.pumpAndSettle();
      expect(find.text('EDIT'), findsOneWidget);
    });

    testWidgets('a full one is asked for nothing', (t) async {
      await open(t, listing: car(full: true));
      expect(find.text('מה אפשר להוסיף למודעה'), findsNothing);
    });
  });

  testWidgets('without one, how it goes and the way to start', (t) async {
    await open(t);
    expect(find.text('מחכה לכם'), findsNothing);
    expect(find.text('איך זה עובד'), findsOneWidget);
    await t.tap(find.text('פרסמו מודעה'));
    await t.pumpAndSettle();
    expect(find.text('CREATE'), findsOneWidget);
  });

  testWidgets('fits a narrow phone at large text', (t) async {
    for (final c in [car(), null]) {
      await open(t,
          listing: c,
          chats: [chat('b1', unread: true)],
          meetings: {'c1_b1': meeting(MeetingStatus.agreed)},
          width: 320,
          scale: 1.6);
      expect(t.takeException(), isNull);
    }
  });
}
