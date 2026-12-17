import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' show User;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:bonnetcheck/app/theme.dart';
import 'package:bonnetcheck/core/utils/chat_dates.dart';
import 'package:bonnetcheck/data/models/car_model.dart';
import 'package:bonnetcheck/data/repositories/chat_repository.dart';
import 'package:bonnetcheck/presentation/providers/auth_provider.dart';
import 'package:bonnetcheck/presentation/providers/cars_provider.dart';
import 'package:bonnetcheck/presentation/providers/chat_provider.dart';
import 'package:bonnetcheck/presentation/screens/shared/chat_list_screen.dart';
import 'package:bonnetcheck/presentation/screens/shared/chat_screen.dart';

/// The conversation and the list of them (12/2026), on a fake database.
class _User extends Fake implements User {
  _User(this.uid);
  @override
  final String uid;
}

CarModel car({CarStatus status = CarStatus.active}) => CarModel(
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
      createdAt: DateTime.now(),
    );

void main() {
  late FakeFirebaseFirestore db;
  final now = DateTime.now();

  setUp(() => db = FakeFirebaseFirestore());

  Future<void> chat({String id = 'c1', Map<String, Object?> extra = const {}}) =>
      db.doc('chats/$id').set({
        'participants': ['buyer', 'seller'],
        'buyerId': 'buyer',
        'sellerId': 'seller',
        'carId': 'car1',
        'carTitle': 'מאזדה CX-5',
        'carPhoto': '',
        'lastMessage': '',
        'lastMessageAt': null,
        'createdAt': now,
        ...extra,
      });

  Future<void> message(String text, DateTime at, {String from = 'buyer'}) =>
      db.collection('chats/c1/messages').add(
          {'senderId': from, 'text': text, 'createdAt': at});

  Future<void> open(WidgetTester t, String path,
      {String uid = 'buyer',
      CarModel? listing,
      bool refuse = false,
      double width = 390,
      double height = 800,
      double scale = 1}) async {
    t.view.physicalSize = Size(width * 2, height * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final router = GoRouter(initialLocation: path, routes: [
      GoRoute(path: '/chats', builder: (_, __) => const ChatListScreen()),
      GoRoute(
          path: '/chat/:id',
          builder: (_, s) => ChatScreen(chatId: s.pathParameters['id']!)),
      GoRoute(
          path: '/car/:id',
          builder: (_, s) => Scaffold(body: Text('CAR ${s.pathParameters['id']}'))),
    ]);
    await t.pumpWidget(ProviderScope(
      overrides: [
        chatRepositoryProvider.overrideWithValue(ChatRepository(firestore: db)),
        authStateProvider.overrideWith((ref) => Stream.value(_User(uid))),
        carByIdProvider.overrideWith((ref, id) async => listing ?? car()),
        if (refuse)
          sendMessageProvider.overrideWithValue(
              (_, __) async => throw StateError('refused')),
      ],
      child: MaterialApp.router(
        theme: AppTheme.light,
        routerConfig: router,
        builder: (c, child) => MediaQuery(
          data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)),
          child:
              Directionality(textDirection: TextDirection.rtl, child: child!),
        ),
      ),
    ));
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
  }

  IconButton sendButton(WidgetTester t) => t.widget<IconButton>(
      find.ancestor(of: find.byIcon(Icons.send_rounded), matching: find.byType(IconButton)));

  group('dates', () {
    final today = DateTime(2026, 12, 17, 9); // a Thursday
    for (final (d, day, stamp) in [
      (DateTime(2026, 12, 17, 8, 5), 'היום', '08:05'),
      (DateTime(2026, 12, 16, 23, 59), 'אתמול', 'אתמול'),
      (DateTime(2026, 12, 12, 10), 'שבת', 'שבת'),
      (DateTime(2026, 12, 13, 10), 'יום ראשון', 'יום ראשון'),
      // A week ago is the same weekday as today, so it takes a date.
      (DateTime(2026, 12, 10, 10), '10/12/2026', '10/12/2026'),
      (DateTime(2026, 12, 18, 0, 5), 'היום', '00:05'),
    ]) {
      test('$d', () {
        expect(ChatDates.day(d, now: today), day);
        expect(ChatDates.stamp(d, now: today), stamp);
      });
    }
  });

  testWidgets('each day is named once, and the newest message is on screen',
      (t) async {
    await chat();
    final yesterday = now.subtract(const Duration(days: 1));
    for (var i = 0; i < 30; i++) {
      await message('ישנה $i', yesterday.subtract(Duration(minutes: 60 - i)));
    }
    await message('מהיום', now);
    await open(t, '/chat/c1');
    expect(find.text('מהיום').hitTestable(), findsOneWidget);
    expect(find.text('היום'), findsOneWidget);
    expect(find.text('ישנה 0'), findsNothing, reason: 'opened at the end');
  });

  testWidgets('a refused message comes back to the field, and it says so',
      (t) async {
    await chat();
    await message('שלום', now);
    await open(t, '/chat/c1', refuse: true);
    await t.enterText(find.byType(TextField), 'אפשר לבוא מחר?');
    await t.pump();
    await t.tap(find.byIcon(Icons.send_rounded));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(t.widget<TextField>(find.byType(TextField)).controller!.text,
        'אפשר לבוא מחר?');
    expect(find.text('ההודעה לא נשלחה. נסו שוב.'), findsOneWidget);
  });

  testWidgets('a sent message is in the thread and on the list entry',
      (t) async {
    await chat();
    await open(t, '/chat/c1');
    expect(sendButton(t).onPressed, isNull, reason: 'nothing to send yet');
    await t.enterText(find.byType(TextField), 'היי');
    await t.pump();
    await t.tap(find.byIcon(Icons.send_rounded));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('היי'), findsOneWidget);
    expect((await db.doc('chats/c1').get()).data()!['lastMessage'], 'היי');
  });

  testWidgets('a tick turns while the conversation is open', (t) async {
    await chat();
    await message('נקראתי?', now.subtract(const Duration(minutes: 1)));
    await open(t, '/chat/c1');
    expect(find.byIcon(Icons.done_all), findsNothing);
    await db.doc('chats/c1').update({
      'lastRead': {'seller': now},
    });
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    expect(find.byIcon(Icons.done_all), findsOneWidget);
  });

  testWidgets('an opener fills the field and sends nothing', (t) async {
    await chat();
    await open(t, '/chat/c1');
    await t.tap(find.text('היי, הרכב עדיין זמין?'));
    await t.pump();
    expect(t.widget<TextField>(find.byType(TextField)).controller!.text,
        'היי, הרכב עדיין זמין?');
    expect((await db.collection('chats/c1/messages').get()).docs, isEmpty);
  });

  testWidgets('a seller is not told to write to the seller', (t) async {
    await chat();
    await open(t, '/chat/c1', uid: 'seller');
    expect(find.textContaining('לשאול את המוכר'), findsNothing);
    expect(find.text('היי, הרכב עדיין זמין?'), findsNothing);
    expect(find.text('עוד לא נשלחה הודעה'), findsOneWidget);
  });

  testWidgets('the header names the car, leads to it, and says if it sold',
      (t) async {
    await chat();
    await open(t, '/chat/c1', listing: car(status: CarStatus.sold));
    expect(find.text('מוכר · הרכב נמכר'), findsOneWidget);
    await t.tap(find.text('מאזדה CX-5'));
    await t.pumpAndSettle();
    expect(find.text('CAR car1'), findsOneWidget);
  });

  testWidgets('a long press copies the message', (t) async {
    final calls = <MethodCall>[];
    t.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (c) async {
      calls.add(c);
      return null;
    });
    addTearDown(() => t.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));
    await chat();
    await message('050-0000000', now);
    await open(t, '/chat/c1');
    await t.longPress(find.text('050-0000000'));
    await t.pump();
    final copied =
        calls.where((c) => c.method == 'Clipboard.setData').single.arguments;
    expect((copied as Map)['text'], '050-0000000');
  });

  testWidgets('the list says which car, whose words, and which day', (t) async {
    await chat(extra: {
      'lastMessage': 'מחר בחמש',
      'lastMessageAt': now.subtract(const Duration(days: 1)),
      'lastSenderId': 'buyer',
    });
    await chat(id: 'c2', extra: {'carTitle': 'טויוטה קורולה'});
    await open(t, '/chats');
    expect(find.text('מאזדה CX-5'), findsOneWidget);
    expect(find.text('אתם: מחר בחמש'), findsOneWidget);
    expect(find.text('אתמול'), findsOneWidget);
    expect(find.text('טויוטה קורולה'), findsOneWidget);
    expect(find.text('עוד לא נשלחה הודעה'), findsOneWidget);
  });

  for (final empty in [true, false]) {
    testWidgets('fits a short narrow phone at large text, empty: $empty',
        (t) async {
      await chat();
      if (!empty) await message('הודעה ארוכה מאוד ' * 20, now);
      await open(t, '/chat/c1', width: 320, height: 420, scale: 1.5);
      expect(t.takeException(), isNull);
    });
  }
}
