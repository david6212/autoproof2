import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' show User;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bonnetcheck/app/theme.dart';
import 'package:bonnetcheck/core/constants/app_config.dart';
import 'package:bonnetcheck/core/constants/legal_docs.dart';
import 'package:bonnetcheck/core/utils/meeting_dates.dart';
import 'package:bonnetcheck/data/models/car_meeting.dart';
import 'package:bonnetcheck/data/models/car_model.dart';
import 'package:bonnetcheck/data/repositories/chat_repository.dart';
import 'package:bonnetcheck/data/repositories/meeting_repository.dart';
import 'package:bonnetcheck/presentation/providers/auth_provider.dart';
import 'package:bonnetcheck/presentation/providers/cars_provider.dart';
import 'package:bonnetcheck/presentation/providers/chat_provider.dart';
import 'package:bonnetcheck/presentation/providers/meeting_provider.dart';
import 'package:bonnetcheck/presentation/screens/shared/chat_screen.dart';
import 'package:bonnetcheck/presentation/widgets/meeting_card.dart';
import 'package:bonnetcheck/presentation/widgets/meetings_count_card.dart';

/// Setting a meeting in the chat, and the number of them on the listing. What
/// each side may write is executed against the rules in
/// test/rules/car_meetings.mjs; this is what the app sends and shows.
class _User extends Fake implements User {
  _User(this.uid);
  @override
  final String uid;
}

CarModel car({CarStatus status = CarStatus.active, bool demo = false, int daysAgo = 21}) =>
    CarModel(
      id: 'car1',
      plate: '',
      make: 'מאזדה',
      model: 'CX-5',
      year: 2019,
      price: 98000,
      km: 92000,
      hand: 2,
      area: 'חיפה',
      sellerId: 'seller',
      status: status,
      photos: const [],
      reasonForSelling: '',
      createdAt: DateTime.now().subtract(Duration(days: daysAgo)),
      isDemo: demo,
    );

void main() {
  late FakeFirebaseFirestore db;
  const path = 'cars/car1/meetings/buyer';

  setUp(() async {
    db = FakeFirebaseFirestore();
    await db.doc('chats/car1_buyer').set({
      'participants': ['buyer', 'seller'],
      'buyerId': 'buyer',
      'sellerId': 'seller',
      'carId': 'car1',
      'carTitle': 'מאזדה CX-5',
      'carPhoto': '',
      'lastMessage': '',
      'lastMessageAt': null,
      'createdAt': DateTime.now(),
    });
  });

  Future<void> meeting(String status, {String proposedBy = 'buyer', Duration away = const Duration(days: 2)}) =>
      db.doc(path).set({
        'at': Timestamp.fromDate(DateTime.now().add(away)),
        'status': status,
        'proposedBy': proposedBy,
        'by': proposedBy,
        'updatedAt': Timestamp.now(),
      });
  Future<String?> status() async => (await db.doc(path).get()).data()?['status'] as String?;
  Future<int?> count() async =>
      (await db.doc('cars/car1/stats/meetings').get()).data()?['count'] as int?;
  Future<List<String>> texts() async => [
        for (final d in (await db.collection('chats/car1_buyer/messages').get()).docs)
          d.data()['text'] as String,
      ];

  Future<void> show(WidgetTester t, Widget child,
      {String uid = 'buyer', bool on = true, double width = 390, double scale = 1}) async {
    t.view.physicalSize = Size(width * 2, 1700);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      key: UniqueKey(),
      overrides: [
        chatRepositoryProvider.overrideWithValue(ChatRepository(firestore: db)),
        meetingRepositoryProvider.overrideWithValue(MeetingRepository(firestore: db)),
        meetingsEnabledProvider.overrideWithValue(on),
        authStateProvider.overrideWith((ref) => Stream.value(_User(uid))),
        carByIdProvider.overrideWith((ref, id) async => car()),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        builder: (c, w) => MediaQuery(
          data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)),
          child: Directionality(textDirection: TextDirection.rtl, child: w!),
        ),
        home: child,
      ),
    ));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
  }

  const chat = ChatScreen(chatId: 'car1_buyer');
  Finder calendar() => find.byTooltip('קביעת פגישה לראות את הרכב');

  testWidgets('a day and an hour become a proposal and a message', (t) async {
    await show(t, chat);
    await t.tap(calendar());
    await settle(t);
    expect(find.text('בחרו יום ושעה'), findsOneWidget);
    await t.tap(find.text('מחר'));
    await t.pump();
    await t.tap(find.text('17:00'));
    await t.pump();
    await t.tap(find.textContaining('הציעו '));
    await settle(t);

    final now = DateTime.now();
    final at = DateTime(now.year, now.month, now.day + 1, 17);
    final saved = (await db.doc(path).get()).data()!;
    expect((saved['at'] as Timestamp).toDate(), at);
    expect(saved['status'], 'proposed');
    expect(saved['proposedBy'], 'buyer');
    expect(await count(), isNull, reason: 'one side alone does not count');
    expect(await texts(), ['אפשר להיפגש לראות את הרכב ב${MeetingDates.full(at)}?']);
    expect(find.text('הצעתם להיפגש'), findsOneWidget);
    expect(find.text('מתאים לי'), findsNothing);
  });

  testWidgets('the other side agrees, and it counts', (t) async {
    await meeting('proposed');
    await show(t, chat, uid: 'seller');
    await t.tap(find.text('מתאים לי'));
    await settle(t);
    expect(await status(), 'agreed');
    expect(await count(), 1);
    expect((await db.doc('cars/car1/private/lastMeeting').get()).data(),
        {'buyerId': 'buyer'});
    expect((await texts()).single, startsWith('קבענו: '));
    expect(find.text('נקבעה פגישה לראות את הרכב'), findsOneWidget);
    expect(calendar(), findsNothing);
  });

  testWidgets('a buyer who agrees leaves nothing in the seller\'s private notes',
      (t) async {
    await meeting('proposed', proposedBy: 'seller');
    await show(t, chat);
    await t.tap(find.text('מתאים לי'));
    await settle(t);
    expect(await count(), 1);
    expect((await db.doc('cars/car1/private/lastMeeting').get()).exists, isFalse);
  });

  testWidgets('called off is asked first, and then no longer counts', (t) async {
    await meeting('agreed');
    await db.doc('cars/car1/stats/meetings').set({'count': 3});
    await show(t, chat);
    await t.tap(find.text('ביטול הפגישה'));
    await settle(t);
    await t.tap(find.text('חזרה'));
    await settle(t);
    expect(await status(), 'agreed');

    await t.tap(find.text('ביטול הפגישה'));
    await settle(t);
    await t.tap(find.widgetWithText(FilledButton, 'ביטול הפגישה'));
    await settle(t);
    expect(await status(), 'cancelled');
    expect(await count(), 2);
    expect((await texts()).single, contains('מבוטלת מצידי'));
    expect(find.byType(OutlinedButton), findsNothing);
    expect(calendar(), findsOneWidget, reason: 'another time can be set');
  });

  testWidgets('turning a proposal down counts nothing', (t) async {
    await meeting('proposed');
    await show(t, chat, uid: 'seller');
    await t.tap(find.text('לא מתאים'));
    await settle(t);
    expect(await status(), 'cancelled');
    expect(await count(), isNull);
    expect((await texts()).single, contains('לא מתאים לי'));
  });

  testWidgets('afterwards only the buyer may say it did not happen', (t) async {
    await meeting('agreed', away: const Duration(days: -1));
    await db.doc('cars/car1/stats/meetings').set({'count': 1});
    await show(t, chat, uid: 'seller');
    expect(find.textContaining('פגישה'), findsNothing);

    await show(t, chat);
    await t.tap(find.text('לא נפגשנו'));
    await settle(t);
    await t.tap(find.widgetWithText(FilledButton, 'לא נפגשנו'));
    await settle(t);
    expect(await count(), 0);
    expect((await texts()).single, startsWith('סימנתי שלא נפגשנו'));
  });

  testWidgets('a proposal nobody answered in time is gone', (t) async {
    await meeting('proposed', away: const Duration(hours: -1));
    await show(t, chat, uid: 'seller');
    expect(find.text('מתאים לי'), findsNothing);
    expect(calendar(), findsOneWidget);
  });

  testWidgets('after a block nothing new is set, and what was can be called off',
      (t) async {
    await meeting('agreed');
    await db.doc('users/buyer/blocked/seller').set({'chatId': 'car1_buyer'});
    await show(t, chat);
    expect(calendar(), findsNothing);
    expect(find.text('ביטול הפגישה'), findsOneWidget);
  });

  testWidgets('switched off, the chat has none of it', (t) async {
    await meeting('agreed');
    await show(t, chat, on: false);
    expect(calendar(), findsNothing);
    expect(find.textContaining('פגישה'), findsNothing);
  });

  testWidgets('today offers only hours still ahead', (t) async {
    await show(t, Scaffold(body: MeetingSheet(now: DateTime(2026, 12, 27, 16, 20))));
    await t.tap(find.text('היום'));
    await t.pump();
    expect(find.text('16:00'), findsNothing);
    expect(find.text('17:00'), findsOneWidget);
    await t.tap(find.text('מחר'));
    await t.pump();
    await t.tap(find.text('09:00'));
    await t.pump();
    expect(find.text('הציעו יום שני, 28/12/2026, בשעה 09:00'), findsOneWidget);
    // Back to today: nine in the morning has passed, so it is not kept.
    await t.tap(find.text('היום'));
    await t.pump();
    expect(find.text('בחרו יום ושעה'), findsOneWidget);
  });

  testWidgets('it fits a narrow phone at large text', (t) async {
    await meeting('proposed');
    await show(t, chat, uid: 'seller', width: 320, scale: 1.6);
    expect(t.takeException(), isNull);
    await show(t, const Scaffold(body: MeetingSheet()), width: 320, scale: 1.6);
    expect(t.takeException(), isNull);
  });

  group('the listing', () {
    Future<void> listing(WidgetTester t, CarModel c, {bool on = true}) =>
        show(t, Scaffold(body: MeetingsCountCard(car: c)), on: on, uid: 'x');

    testWidgets('says how many set a meeting, and how long the car is up',
        (t) async {
      await db.doc('cars/car1/stats/meetings').set({'count': 7});
      await listing(t, car());
      expect(find.text('7 אנשים קבעו לראות את הרכב'), findsOneWidget);
      expect(find.text('הרכב מפורסם 21 ימים ועדיין למכירה.'), findsOneWidget);
      // Set, not seen: nobody checked who came or why they did not buy.
      for (final claim in ['ראו את', 'לא קנו', 'בעיה', 'חשוד']) {
        expect(find.textContaining(claim), findsNothing, reason: claim);
      }
    });

    testWidgets('one is said as one', (t) async {
      await db.doc('cars/car1/stats/meetings').set({'count': 1});
      await listing(t, car(daysAgo: 0));
      expect(find.text('אדם אחד קבע לראות את הרכב'), findsOneWidget);
      expect(find.text('הרכב פורסם היום ועדיין למכירה.'), findsOneWidget);
    });

    testWidgets('silent at zero, on a demo, when sold, and switched off',
        (t) async {
      final nothing = find.byIcon(Icons.event_available_rounded);
      await listing(t, car());
      expect(nothing, findsNothing);
      await db.doc('cars/car1/stats/meetings').set({'count': 4});
      await listing(t, car(demo: true));
      expect(nothing, findsNothing);
      await listing(t, car(status: CarStatus.sold));
      expect(nothing, findsNothing);
      await listing(t, car(), on: false);
      expect(nothing, findsNothing);
    });
  });

  test('while it is on, the privacy policy says a meeting is stored', () {
    final policy = LegalDocs.byId(LegalDocs.privacy)!
        .sections
        .expand((s) => s.paragraphs);
    expect(policy, contains(startsWith('בקביעת פגישה בצ\'אט:')));
    expect(policy,
        contains(allOf(contains('כמה אנשים קבעו'), contains('בלי שמות'))));
    expect(AppConfig.meetingsEnabled, isTrue);
  });

  test('a document this version cannot read is no meeting', () {
    expect(CarMeeting.fromFirestore(null), isNull);
    expect(CarMeeting.fromFirestore({'status': 'agreed'}), isNull);
    expect(CarMeeting.fromFirestore({'at': 'x', 'status': 'agreed'}), isNull);
    expect(CarMeeting.fromFirestore({'at': Timestamp.now(), 'status': 'new'}), isNull);
  });
}
